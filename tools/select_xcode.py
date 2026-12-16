"""Log the hosted runner inventory and select a release Xcode with an iPhoneOS SDK."""
import os
import re
import subprocess
from pathlib import Path


def tool(developer, *args):
    return subprocess.check_output(
        args, text=True, env={**os.environ, "DEVELOPER_DIR": str(developer)}, timeout=40
    ).strip()


def version(value):
    return tuple(int(part) for part in value.split("."))


def select(applications):
    candidates = []
    paths = sorted({app.resolve() for app in applications.glob("Xcode*.app")})
    for app in paths:
        # A runner may also have beta/RC versions. Never submit one to TestFlight.
        if not re.fullmatch(r"Xcode_[0-9]+(?:\.[0-9]+)*\.app", app.name):
            print(f"{app}: skipped (not a versioned release)")
            continue
        developer = app / "Contents/Developer"
        try:
            xcode = tool(developer, "xcodebuild", "-version").splitlines()[0]
            sdk = tool(developer, "xcrun", "--sdk", "iphoneos", "--show-sdk-version")
            print(f"{app}: {xcode}, iOS SDK {sdk}")
            if not re.fullmatch(r"Xcode [0-9]+(?:\.[0-9]+)*", xcode):
                continue
            release = version(xcode.split()[1])
            ios = version(sdk)
            if release[0] >= 26 and ios[0] >= 26:
                candidates.append((ios, release, developer))
        except (ValueError, IndexError, subprocess.SubprocessError) as error:
            print(f"Skipping {app}: {error}")
    if not candidates:
        raise SystemExit("No usable release of Xcode with iOS SDK 26 or newer found.")
    # Prefer 27 or later. Compare actual SDK versions rather than Xcode file names.
    preferred = [c for c in candidates if c[0][0] >= 27 and c[1][0] >= 27]
    if not preferred:
        print("::notice::Stable Xcode 27+ with iOS SDK 27+ unavailable. Using the newest stable SDK on this runner.")
    return max(preferred or candidates)


if __name__ == "__main__":
    print("Runner image:", os.getenv("ImageOS"), os.getenv("ImageVersion"))
    sdk, release, developer = select(Path("/Applications"))
    selection = f"Xcode {'.'.join(map(str, release))} · iOS SDK {'.'.join(map(str, sdk))}"
    print(f"Selected {selection}")
    with open(os.environ["GITHUB_ENV"], "a") as env:
        print(f"DEVELOPER_DIR={developer}", file=env)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(selection, file=summary)
