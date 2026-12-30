"""Install the raw Firebase iOS plist on the TestFlight runner before XcodeGen."""
import os
import plistlib
from pathlib import Path


def configure():
    target = Path("Trendy/GoogleService-Info.plist")
    if target.exists() or target.is_symlink():
        raise SystemExit("Unexpected GoogleService-Info.plist in checkout. Use a repository secret.")
    raw = os.environ.pop("GOOGLE_SERVICE_INFO_PLIST", "").encode("utf-8")
    if not raw.strip():
        raise SystemExit("Missing GOOGLE_SERVICE_INFO_PLIST. TestFlight requires the Firebase iOS XML.")
    try:
        # Keep the original file contents, without shell interpolation or reserialization.
        config = plistlib.loads(raw, fmt=plistlib.FMT_XML)
    except Exception:
        raise SystemExit("Invalid GOOGLE_SERVICE_INFO_PLIST. Paste the complete XML file as plain text.") from None
    if not isinstance(config, dict) or "private_key" in config:
        raise SystemExit("Expected a Firebase iOS configuration plist.")
    if config.get("BUNDLE_ID") != "pl.rauls":
        raise SystemExit("The Firebase Apple app must have bundle ID pl.rauls.")
    for key in ("GOOGLE_APP_ID", "GCM_SENDER_ID", "API_KEY", "PROJECT_ID", "STORAGE_BUCKET"):
        if not isinstance(config.get(key), str) or not config[key].strip():
            raise SystemExit(f"Missing {key}. Enable Firebase Storage and download a fresh iOS plist.")
    if ":ios:" not in config["GOOGLE_APP_ID"]:
        raise SystemExit("Expected the Google app ID of an iOS application.")
    with open(target, "xb", opener=lambda path, flags: os.open(path, flags, 0o600)) as output:
        output.write(raw)
    return "Firebase client configured for pl.rauls"


if __name__ == "__main__":
    result = configure()
    print(result)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"\n{result}", file=summary)
