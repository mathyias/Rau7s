#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The tests sign in to the real Firebase project with a dedicated test account.
if [[ ! -f Trendy/GoogleService-Info.plist || -z "${TEST_RUNNER_UITEST_EMAIL:-}" || -z "${TEST_RUNNER_UITEST_PASSWORD:-}" ]]; then
  echo "Skipping UI tests: they need Trendy/GoogleService-Info.plist and TEST_RUNNER_UITEST_EMAIL / TEST_RUNNER_UITEST_PASSWORD."
  exit 0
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
# A clean build directory: the UI-test build reusing the simulator build above hung on CI,
# while a fresh build passed (Xcode 27.2).
rm -rf build
xcodebuild test -project Trendy.xcodeproj -scheme TrendyUI \
  -destination "platform=iOS Simulator,id=$device" -destination "platform=iOS Simulator,id=$tablet" \
  -maximum-concurrent-test-simulator-destinations 1 -parallel-testing-enabled NO \
  -resultBundlePath "$PWD/build/Feed-$(date +%s).xcresult" -derivedDataPath "$PWD/build"
