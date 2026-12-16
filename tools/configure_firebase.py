"""Install the optional iOS Firebase config on a fresh TestFlight runner, before XcodeGen."""
import base64
import os
import plistlib
from pathlib import Path


def configure():
    target = Path("RAU7S/GoogleService-Info.plist")
    if target.exists() or target.is_symlink():
        raise SystemExit("Unexpected GoogleService-Info.plist in checkout. Use a repository secret.")
    encoded = os.environ.pop("GOOGLE_SERVICE_INFO_PLIST_BASE64", "")
    if not encoded:
        print("::notice::GOOGLE_SERVICE_INFO_PLIST_BASE64 is not set. This build uses local mode.")
        return "Local mode (no Firebase configuration)"
    try:
        raw = base64.b64decode("".join(encoded.split()), validate=True)
        config = plistlib.loads(raw)
    except Exception:
        raise SystemExit("Expected a base64-encoded iOS GoogleService-Info.plist.") from None
    required = ("GOOGLE_APP_ID", "GCM_SENDER_ID", "API_KEY", "PROJECT_ID", "STORAGE_BUCKET")
    if (not isinstance(config, dict) or config.get("BUNDLE_ID") != "pl.rauls"
            or any(not isinstance(config.get(key), str) or not config[key].strip() for key in required)
            or ":ios:" not in config["GOOGLE_APP_ID"]
            or "private_key" in config):
        raise SystemExit("Invalid Firebase iOS configuration. Check pl.rauls and enable Storage.")
    target.touch(mode=0o600, exist_ok=False)
    target.write_bytes(raw)
    return "Firebase client configured for pl.rauls"


if __name__ == "__main__":
    result = configure()
    print(result)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"\n{result}", file=summary)
