#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -f RAU7S/GoogleService-Info.plist ]]; then
  echo "Run UI tests in a clean checkout without a Firebase client file." >&2
  exit 1
fi
choose_phone() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next((d["udid"] for runtime, rows in devices.items()
            if runtime.endswith(".iOS-27-0") for d in rows
            if d["name"].startswith("iPhone")), ""))
'
}
device=$(choose_phone)
if [[ -z "$device" ]]; then
  xcodebuild -downloadPlatform iOS -buildVersion 27.0
  device=$(choose_phone)
fi
test -n "$device"
xcodegen generate --spec project-ui.yml
xcodebuild test -project RAU7S.xcodeproj -scheme RAU7SUI \
  -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
  -resultBundlePath "$PWD/build/Feed-$(date +%s).xcresult" -derivedDataPath "$PWD/build"
