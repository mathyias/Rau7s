#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -f RAU7S/GoogleService-Info.plist ]]; then
  echo "Run UI tests in a clean checkout without a Firebase client file." >&2
  exit 1
fi
choose_device() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
phones = [d for runtime, rows in devices.items()
            if ".iOS-27-" in runtime for d in rows
            if d["name"].startswith(sys.argv[1])]
phones.sort(key=lambda d: ("Duo" not in d["name"], "11-inch" not in d["name"]))
print(phones[0]["udid"] if phones else "")
' "$1"
}
device=$(choose_device iPhone)
if [[ -z "$device" ]]; then
  xcodebuild -downloadPlatform iOS -buildVersion "$(xcrun --sdk iphonesimulator --show-sdk-version)"
  device=$(choose_device iPhone)
fi
tablet=$(choose_device iPad)
test -n "$device"
test -n "$tablet"
xcrun simctl list devices available | grep -F "$tablet"
xcrun simctl list devices available | grep -F "$device"
xcodegen generate --spec project-ui.yml
xcodebuild test -project RAU7S.xcodeproj -scheme RAU7SUI \
  -destination "platform=iOS Simulator,id=$device" -destination "platform=iOS Simulator,id=$tablet" \
  -maximum-concurrent-test-simulator-destinations 1 -parallel-testing-enabled NO \
  -resultBundlePath "$PWD/build/Feed-$(date +%s).xcresult" -derivedDataPath "$PWD/build"
