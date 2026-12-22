#!/usr/bin/env bash
# Unsigned simulator build with a clean output directory. No Apple account needed.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
test -s RAU7S.xcodeproj/xcshareddata/xcschemes/RAU7S.xcscheme
xcodebuild -project RAU7S.xcodeproj -scheme RAU7S -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/build" \
  ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO clean build
app="build/Build/Products/Debug-iphonesimulator/RAU7S.app"
test -x "$app/RAU7S"
test -f "$app/Assets.car"
/usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName" "$app/Info.plist" | grep -Fx AppIcon
test -s "$app/PrivacyInfo.xcprivacy"
for name in coast ridge; do
  for index in {0..4}; do test -s "$app/$name$index.jpg"; done
done
