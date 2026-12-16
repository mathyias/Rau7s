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
                    if method != "DELETE":
                        return json.load(response)["data"]
                    return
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
                    return state
            time.sleep(20)
        raise TimeoutError("TestFlight has not confirmed processing within 30 minutes")


def next_build(builds):
    # Increment past recent uploads, even if a newer marketing version restarted numbering.
    return str(1 + max((int(row["attributes"]["version"].split(".")[0]) for row in builds), default=0))


def install_identity(work, certificate, private, stack):
    keychain = work / "ci.keychain-db"
    password = secrets.token_hex(24)
    p12 = work / "identity.p12"
    pem = run("openssl", "x509", "-inform", "der", input=certificate)
    # Use a transient PKCS#12 container compatible with macOS Security.framework.
    run("openssl", "pkcs12", "-export", "-inkey", private, "-out", p12,
        "-certpbe", "PBE-SHA1-3DES", "-keypbe", "PBE-SHA1-3DES", "-macalg", "sha1",
        "-passout", "env:CI_PASSWORD", env={**os.environ, "CI_PASSWORD": password}, input=pem)
    previous = shlex.split(run("security", "list-keychains", "-d", "user").decode())
    run("security", "create-keychain", "-p", password, keychain)
    stack.callback(run, "security", "delete-keychain", keychain)
    stack.callback(run, "security", "list-keychains", "-d", "user", "-s", *previous)
    run("security", "list-keychains", "-d", "user", "-s", keychain, *previous)
    run("security", "set-keychain-settings", "-lut", "7200", keychain)
    run("security", "unlock-keychain", "-p", password, keychain)
    run("security", "import", p12, "-P", password, "-k", keychain, "-T", "/usr/bin/codesign")
    run("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s",
        "-k", password, keychain)
    fingerprint = hashlib.sha1(certificate).hexdigest().upper()
    if fingerprint not in run("security", "find-identity", "-v", "-p", "codesigning", keychain).decode():
        raise RuntimeError("Distribution identity not trusted by the runner")
    return fingerprint


def install_profile(work, profile, certificate, bundle_id, stack):
    raw = base64.b64decode(profile["attributes"]["profileContent"])
    file_path = work / "distribution.mobileprovision"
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
    return info["TeamIdentifier"][0], info["Name"]


def export_ipa(work, bundle_id, build, team, profile_name, fingerprint):
    archive = work / "RAU7S.xcarchive"
    # Only the app target maps these to Xcode signing settings. Swift package resource
    # bundles must not inherit the app's provisioning profile or distribution identity.
    run(*PROJECT, "-archivePath", archive, "archive", f"CURRENT_PROJECT_VERSION={build}",
        f"RAU7S_TEAM={team}", "RAU7S_SIGN_STYLE=Manual", "RAU7S_SIGN_IDENTITY=Apple Distribution",
        f"RAU7S_PROFILE={profile_name}", capture=False)
    options = work / "ExportOptions.plist"
    options.write_bytes(plistlib.dumps({
        "method": "app-store-connect", "teamID": team, "destination": "export",
        "signingStyle": "manual", "signingCertificate": fingerprint,
        "provisioningProfiles": {bundle_id: profile_name}, "manageAppVersionAndBuildNumber": False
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
    number = next_build(api.builds(app_id, limit=200))
    print(f"Preparing {bundle} build {number}")
    private = work / "distribution.key"
    csr = run("openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes", "-sha256",
              "-subj", "/CN=RAU7S CI", "-keyout", private)
    # Remember only identifiers returned by this invocation's successful POSTs.
    owned = []
    in_flight = False
    try:
        cert = api.request("POST", "certificates", data={
            "type": "certificates", "attributes": {"certificateType": "DISTRIBUTION",
                                                   "csrContent": csr.decode()}
        })
        owned.append("certificates/" + cert["id"])
        print("Created", owned[-1])
        certificate = base64.b64decode(cert["attributes"]["certificateContent"])
        profile = api.request("POST", "profiles", data={
            "type": "profiles",
            "attributes": {"name": "RAU7S CI " + secrets.token_hex(8), "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}
            }
        })
        owned.append("profiles/" + profile["id"])
        print("Created", owned[-1])
        with ExitStack() as stack:
            fingerprint = install_identity(work, certificate, private, stack)
            team, name = install_profile(work, profile, certificate, bundle, stack)
            ipa, marketing = export_ipa(work, bundle, number, team, name, fingerprint)
        in_flight = True
        run("xcrun", "altool", "--upload-app", "--type", "ios", "-f", ipa,
            "--apiKey", api.key_id, "--apiIssuer", api.issuer, capture=False,
            cwd=work, env={**os.environ, "API_PRIVATE_KEYS_DIR": str(api.key.parent)})
        print(f"Waiting for TestFlight to process {marketing} ({number})")
        state = api.wait_for_processing(app_id, marketing, number)
        in_flight = False
        if state != "VALID":
            raise RuntimeError(f"TestFlight processing status: {state}")
        print(f"TestFlight accepted {marketing} ({number})")
    finally:
        # Never revoke a certificate while Apple may still be checking its signature.
        if in_flight:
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
