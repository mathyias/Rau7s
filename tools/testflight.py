"""Publish RAU7S on a disposable GitHub-hosted macOS runner. Uses only stdlib + system tools."""

import base64
import hashlib
import json
import os
import plistlib
import re
import secrets
import shlex
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from contextlib import ExitStack
from pathlib import Path


PROJECT = ["xcodebuild", "-project", "RAU7S.xcodeproj", "-scheme", "RAU7S",
           "-configuration", "Release", "-destination", "generic/platform=iOS"]


def run(*args, capture=True, **kwargs):
    # Never include arguments (e.g. temporary keychain password) in exception messages.
    result = subprocess.run(args, stdout=subprocess.PIPE if capture else None, **kwargs)
    if result.returncode:
        raise RuntimeError(f"{args[0]} exited with status {result.returncode}")
    return result.stdout


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def es256_signature(der):
    """Convert OpenSSL's DER sequence of two ASN.1 INTEGERs to the 64-byte JWS form."""
    if len(der) < 8 or der[:2] != bytes([0x30, len(der) - 2]):
        raise ValueError("Invalid ECDSA signature")
    pos = 2
    raw = bytearray()
    for _ in range(2):
        tag, size = der[pos:pos + 2]
        pos += 2
        if tag != 2 or not 1 <= size <= 33 or pos + size > len(der):
            raise ValueError("Invalid ECDSA integer")
        raw.extend(int.from_bytes(der[pos:pos + size], "big").to_bytes(32, "big"))
        pos += size
    if pos != len(der):
        raise ValueError("Unexpected trailing ECDSA data")
    return bytes(raw)


class Connect:
    def __init__(self, work):
        self.key_id = os.environ.pop("ASC_KEY_ID", "").strip()
        self.issuer = os.environ.pop("ASC_ISSUER_ID", "").strip()
        pem = os.environ.pop("ASC_KEY_P8", "").strip()
        if not (re.fullmatch(r"[a-zA-Z0-9]+", self.key_id) and self.issuer and pem):
            raise RuntimeError("Set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8 in GitHub Secrets")
        self.key = work / "private_keys" / f"AuthKey_{self.key_id}.p8"
        self.key.parent.mkdir()
        self.key.touch(mode=0o600)
        self.key.write_text(pem + "\n")

    def token(self):
        now = int(time.time())
        header = {"alg": "ES256", "kid": self.key_id, "typ": "JWT"}
        payload = {"iss": self.issuer, "iat": now - 10, "exp": now + 600, "aud": "appstoreconnect-v1"}
        message = b".".join(b64url(json.dumps(v).encode()) for v in (header, payload))
        der = run("openssl", "dgst", "-sha256", "-sign", self.key, input=message)
        return (message + b"." + b64url(es256_signature(der))).decode()

    def request(self, method, path, *, query=None, data=None):
        url = "https://api.appstoreconnect.apple.com/v1/" + path
        if query:
            url += "?" + urllib.parse.urlencode(query)
        headers = {"Authorization": f"Bearer {self.token()}", "Content-Type": "application/json"}
        body = json.dumps({"data": data}).encode() if data else None
        req = urllib.request.Request(url, body, headers, method=method)
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=60) as response:
                    raw = response.read()
                    # DELETE and relationship POSTs answer 204 with no body.
                    if method == "DELETE" or not raw:
                        return None
                    return json.loads(raw)["data"]
            except urllib.error.HTTPError as err:
                if method == "GET" and attempt < 2 and err.code in (429, 500, 502, 503, 504):
                    time.sleep(int(err.headers.get("Retry-After", "15")))
                    continue
                raise RuntimeError(f"ASC {method} {path}: {err.code} {err.read().decode()}") from None

    def lookup(self, path, field, value):
        rows = self.request("GET", path, query={f"filter[{field}]": value})
        matches = [r["id"] for r in rows if r["attributes"][field] == value]
        if len(matches) != 1:
            raise RuntimeError(f"Expected one registered {path} record for {value}")
        return matches[0]

    def builds(self, app_id, **params):
        return self.request("GET", "builds", query={
            "filter[app]": app_id, "filter[preReleaseVersion.platform]": "IOS",
            "sort": "-uploadedDate", **params
        })

    def wait_for_processing(self, app_id, marketing, number):
        deadline = time.monotonic() + 30 * 60
        while time.monotonic() < deadline:
            builds = self.builds(app_id, **{"filter[version]": number,
                                           "filter[preReleaseVersion.version]": marketing})
            if builds:
                state = builds[0]["attributes"]["processingState"]
                if state in ("VALID", "INVALID", "FAILED"):
                    return state, builds[0]["id"]
            time.sleep(20)
        raise TimeoutError("TestFlight has not confirmed processing within 30 minutes")


    def add_to_group(self, app_id, build_id, name):
        """Hand a processed build to a TestFlight group (its testers see it without a manual step).

        Right after processing App Store Connect can still answer 404 for the new build, so retry for
        several minutes, alternating between the two endpoints that create the same link."""
        groups = self.request("GET", "betaGroups", query={"filter[app]": app_id, "limit": "200"})
        ids = [g["id"] for g in groups if g["attributes"]["name"] == name]
        if len(ids) != 1:
            raise RuntimeError(f"Expected one TestFlight group named {name}, found {len(ids)}")
        group = ids[0]
        last = None
        for attempt in range(20):
            try:
                if attempt % 2 == 0:
                    self.request("POST", f"betaGroups/{group}/relationships/builds",
                                 data=[{"type": "builds", "id": build_id}])
                else:
                    self.request("POST", f"builds/{build_id}/relationships/betaGroups",
                                 data=[{"type": "betaGroups", "id": group}])
                return
            except RuntimeError as err:
                if ": 409 " in str(err):  # already assigned
                    return
                if ": 404 " not in str(err) and ": 422 " not in str(err):
                    raise
                last = err
                time.sleep(30)
        raise last


def next_build(builds):
    # Increment past recent uploads, even if a newer marketing version restarted numbering.
    return str(1 + max((int(row["attributes"]["version"].split(".")[0]) for row in builds), default=0))


def load_identity(work):
    """Read the fixed Apple Distribution identity (PKCS#12) from GitHub Secrets."""
    encoded = os.environ.pop("DISTRIBUTION_CERT_P12", "").strip()
    password = os.environ.pop("DISTRIBUTION_CERT_PASSWORD", "")
    if not (encoded and password):
        raise RuntimeError("Set DISTRIBUTION_CERT_P12 and DISTRIBUTION_CERT_PASSWORD in GitHub Secrets")
    try:
        raw = base64.b64decode("".join(encoded.split()), validate=True)
    except ValueError:
        raise RuntimeError("DISTRIBUTION_CERT_P12 must be the .p12 file encoded as Base64") from None
    p12 = work / "distribution.p12"
    p12.touch(mode=0o600)
    p12.write_bytes(raw)
    try:
        pem = run("openssl", "pkcs12", "-in", p12, "-clcerts", "-nokeys", "-passin", "env:P12_PASSWORD",
                  env={**os.environ, "P12_PASSWORD": password})
        certificate = run("openssl", "x509", "-outform", "der", input=pem)
    except RuntimeError:
        raise RuntimeError("Could not read the certificate. Check DISTRIBUTION_CERT_P12 and its password") from None
    return p12, password, certificate


def install_identity(work, p12, p12_password, certificate, stack):
    keychain = work / "ci.keychain-db"
    password = secrets.token_hex(24)
    previous = shlex.split(run("security", "list-keychains", "-d", "user").decode())
    run("security", "create-keychain", "-p", password, keychain)
    stack.callback(run, "security", "delete-keychain", keychain)
    stack.callback(run, "security", "list-keychains", "-d", "user", "-s", *previous)
    run("security", "list-keychains", "-d", "user", "-s", keychain, *previous)
    run("security", "set-keychain-settings", "-lut", "7200", keychain)
    run("security", "unlock-keychain", "-p", password, keychain)
    run("security", "import", p12, "-P", p12_password, "-k", keychain, "-T", "/usr/bin/codesign")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s",
        "-k", password, keychain)
    fingerprint = hashlib.sha1(certificate).hexdigest().upper()
    if fingerprint not in run("security", "find-identity", "-v", "-p", "codesigning", keychain).decode():
        raise RuntimeError("Distribution identity not trusted by the runner")
    return fingerprint


def find_certificate_id(api, certificate):
    rows = api.request("GET", "certificates", query={
        "filter[certificateType]": "DISTRIBUTION,IOS_DISTRIBUTION", "limit": "200"})
    for row in rows:
        if base64.b64decode(row["attributes"]["certificateContent"]) == certificate:
            return row["id"]
    raise RuntimeError("The certificate in DISTRIBUTION_CERT_P12 is not an active Distribution "
                       "certificate of this team")


OPTIONAL_ENTITLEMENTS = ("aps-environment", "com.apple.developer.applesignin")


def enable_capabilities(api, bundle_id):
    """A profile carries a capability only if the App ID has it. Enabling one a second time is harmless."""
    wanted = [
        ("PUSH_NOTIFICATIONS", None),
        ("APPLE_ID_AUTH", [{"key": "APPLE_ID_AUTH_APP_CONSENT", "options": [{"key": "PRIMARY_APP_CONSENT"}]}]),
    ]
    for capability, settings in wanted:
        for attempt in ([settings, None] if settings else [None]):
            attributes = {"capabilityType": capability}
            if attempt:
                attributes["settings"] = attempt
            try:
                api.request("POST", "bundleIdCapabilities", data={
                    "type": "bundleIdCapabilities", "attributes": attributes,
                    "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_id}}}
                })
                print("Enabled", capability, "on the App ID")
                break
            except RuntimeError as err:
                if ": 409 " in str(err):
                    print(capability, "already enabled on the App ID")
                    break
                if attempt is None:
                    print(f"::warning::Could not enable {capability} on the App ID: {err}")


def ensure_bundle_id(api, identifier, name):
    """The App ID of the Live Activity extension is registered the first time it is needed."""
    try:
        return api.lookup("bundleIds", "identifier", identifier)
    except RuntimeError:
        created = api.request("POST", "bundleIds", data={
            "type": "bundleIds",
            "attributes": {"identifier": identifier, "name": name, "platform": "IOS"}
        })
        print("Registered App ID", identifier)
        return created["id"]


def profile_bytes(api, bundle_id, certificate, owned, use_fixed=True):
    """Use the fixed profile from Secrets (main app only), or create a temporary one for the fixed certificate."""
    fixed = os.environ.pop("DISTRIBUTION_PROFILE", "").strip() if use_fixed else ""
    if fixed:
        try:
            return base64.b64decode("".join(fixed.split()), validate=True)
        except ValueError:
            raise RuntimeError("DISTRIBUTION_PROFILE must be the .mobileprovision file encoded as Base64") from None
    certificate_id = find_certificate_id(api, certificate)
    profile = api.request("POST", "profiles", data={
        "type": "profiles",
        "attributes": {"name": "RAU7S CI " + secrets.token_hex(8), "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
            "certificates": {"data": [{"type": "certificates", "id": certificate_id}]}
        }
    })
    # Only this temporary profile is ever deleted. The certificate is never touched.
    owned.append("profiles/" + profile["id"])
    print("Created", owned[-1])
    return base64.b64decode(profile["attributes"]["profileContent"])


def install_profile(work, raw, certificate, bundle_id, stack):
    file_path = work / (bundle_id + ".mobileprovision")
    file_path.write_bytes(raw)
    info = plistlib.loads(run("security", "cms", "-D", "-i", file_path))
    if (certificate not in info["DeveloperCertificates"] or
            not info["Entitlements"]["application-identifier"].endswith("." + bundle_id)):
        raise RuntimeError("Profile does not match the app or certificate")
    directory = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / (info["UUID"] + ".mobileprovision")
    with path.open("xb") as file:
        stack.callback(path.unlink, missing_ok=True)
        file.write(raw)
    # Only entitlements the profile really grants may be signed in, or the archive fails.
    granted = {key: info["Entitlements"][key] for key in OPTIONAL_ENTITLEMENTS if key in info["Entitlements"]}
    for key in OPTIONAL_ENTITLEMENTS:
        if key not in granted:
            print(f"::warning::The provisioning profile has no {key}. The build goes out without it. "
                  "A temporary profile is made after the capability is enabled; a fixed DISTRIBUTION_PROFILE "
                  "secret has to be regenerated in Apple Developer.")
    return info["TeamIdentifier"][0], info["Name"], granted


def export_ipa(work, bundle_id, build, team, profile_name, fingerprint, granted, live_id, live_profile):
    archive = work / "RAU7S.xcarchive"
    entitlements = work / "RAU7S.entitlements"
    entitlements.write_bytes(plistlib.dumps(granted))
    # Only the app target maps these to Xcode signing settings. Swift package resource
    # bundles must not inherit the app's provisioning profile or distribution identity.
    run(*PROJECT, "-archivePath", archive, "archive", f"CURRENT_PROJECT_VERSION={build}",
        f"RAU7S_TEAM={team}", "RAU7S_SIGN_STYLE=Manual", "RAU7S_SIGN_IDENTITY=Apple Distribution",
        f"RAU7S_PROFILE={profile_name}", f"RAU7S_LIVE_PROFILE={live_profile}",
        f"RAU7S_ENTITLEMENTS={entitlements if granted else ''}", capture=False)
    options = work / "ExportOptions.plist"
    options.write_bytes(plistlib.dumps({
        "method": "app-store-connect", "teamID": team, "destination": "export",
        "signingStyle": "manual", "signingCertificate": fingerprint,
        "provisioningProfiles": {bundle_id: profile_name, live_id: live_profile},
        "manageAppVersionAndBuildNumber": False
    }))
    output = work / "export"
    run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportPath", output,
        "-exportOptionsPlist", options, capture=False)
    ipa, = output.glob("*.ipa")
    with zipfile.ZipFile(ipa) as package:
        info = plistlib.loads(package.read("Payload/RAU7S.app/Info.plist"))
        source = Path("RAU7S/GoogleService-Info.plist")
        resource = "Payload/RAU7S.app/GoogleService-Info.plist"
        if not source.is_file() or package.namelist().count(resource) != 1:
            raise RuntimeError("TestFlight requires one GoogleService-Info.plist in the app bundle")
        if plistlib.loads(package.read(resource)) != plistlib.loads(source.read_bytes()):
            raise RuntimeError("Unexpected Firebase configuration in the exported IPA")
        print("Firebase configuration verified in IPA")
        if not any(n.startswith("Payload/RAU7S.app/PlugIns/") and n.endswith("Info.plist") for n in package.namelist()):
            raise RuntimeError("The Live Activity extension is missing from the exported IPA")
        print("Exported IPA SDK:", info.get("DTSDKName", "unknown"))
        if info.get("DTSDKName") != "iphoneos" + run("xcrun", "--sdk", "iphoneos", "--show-sdk-version").decode().strip():
            raise RuntimeError("The exported IPA must match the selected iOS 27 SDK")
    if info["CFBundleIdentifier"] != bundle_id or info["CFBundleVersion"] != build:
        raise RuntimeError("Unexpected bundle identifier or build number in exported IPA")
    return ipa, info["CFBundleShortVersionString"]


def publish(work):
    api = Connect(work)
    targets = json.loads(run(*PROJECT, "-showBuildSettings", "-json"))
    settings = next(t["buildSettings"] for t in targets if t["target"] == "RAU7S")
    bundle = settings["PRODUCT_BUNDLE_IDENTIFIER"]
    app_id = api.lookup("apps", "bundleId", bundle)
    bundle_id = api.lookup("bundleIds", "identifier", bundle)
    enable_capabilities(api, bundle_id)
    live = bundle + ".live"
    live_bundle_id = ensure_bundle_id(api, live, "RAU7S Live Activity")
    number = next_build(api.builds(app_id, limit=200))
    print(f"Preparing {bundle} build {number}")
    p12, p12_password, certificate = load_identity(work)
    # Temporary profiles created by this invocation are the only thing cleaned up afterwards.
    owned = []
    in_flight = False
    try:
        raw_profile = profile_bytes(api, bundle_id, certificate, owned)
        raw_live = profile_bytes(api, live_bundle_id, certificate, owned, use_fixed=False)
        with ExitStack() as stack:
            fingerprint = install_identity(work, p12, p12_password, certificate, stack)
            team, name, granted = install_profile(work, raw_profile, certificate, bundle, stack)
            _, live_name, _ = install_profile(work, raw_live, certificate, live, stack)
            ipa, marketing = export_ipa(work, bundle, number, team, name, fingerprint, granted, live, live_name)
        in_flight = True
        run("xcrun", "altool", "--upload-app", "--type", "ios", "-f", ipa,
            "--apiKey", api.key_id, "--apiIssuer", api.issuer, capture=False,
            cwd=work, env={**os.environ, "API_PRIVATE_KEYS_DIR": str(api.key.parent)})
        print(f"Waiting for TestFlight to process {marketing} ({number})")
        state, build_id = api.wait_for_processing(app_id, marketing, number)
        in_flight = False
        if state != "VALID":
            raise RuntimeError(f"TestFlight processing status: {state}")
        print(f"TestFlight accepted {marketing} ({number})")
        group = os.environ.get("TESTFLIGHT_GROUP", "First").strip()
        if group:
            # A distribution hiccup must not fail an upload that Apple already accepted.
            try:
                api.add_to_group(app_id, build_id, group)
                print(f"Added the build to TestFlight group {group}")
            except Exception as err:
                print(f"::warning::Could not add the build to TestFlight group {group}: {err}")
    finally:
        # Never remove a profile while Apple may still be checking the upload.
        if in_flight and owned:
            print("::warning::Check processing in App Store Connect before removing " + ", ".join(owned))
        else:
            for path in reversed(owned):
                try:
                    api.request("DELETE", path)
                    print("Removed", path)
                except Exception as error:
                    print(f"::warning::Check {path} in Apple Developer. Cleanup failed: {error}")


if __name__ == "__main__":
    try:
        with tempfile.TemporaryDirectory(dir=os.environ["RUNNER_TEMP"]) as folder:
            publish(Path(folder))
    except Exception as error:
        sys.exit(f"TestFlight: {error}")
