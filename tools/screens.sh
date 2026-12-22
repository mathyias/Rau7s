#!/usr/bin/env bash
# Pictures of the real app, one per screen, taken in the simulator with the test account. The debug build opens each
# screen by itself (RAU7S/ScreenTour.swift), so no UI-test target is needed. The pictures are written to screenshots/
# and, small, into the log: IMG <name> <base64 jpeg>.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f RAU7S/GoogleService-Info.plist || -z "${TOUR_EMAIL:-}" || -z "${TOUR_PASSWORD:-}" ]]; then
  echo "Skipping: needs RAU7S/GoogleService-Info.plist and TOUR_EMAIL / TOUR_PASSWORD."
  exit 0
fi
choose_device() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
rows = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if ".iOS-27-" in runtime
        for d in ds if d["name"].startswith(sys.argv[1])]
rows.sort(key=lambda d: ("Duo" not in d["name"], "11-inch" not in d["name"]))
print(rows[0]["udid"] if rows else "")' "$1"
}
xcodegen generate
xcodebuild -project RAU7S.xcodeproj -scheme RAU7S -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/build" build | grep -E "error:|BUILD" || true
app="build/Build/Products/Debug-iphonesimulator/RAU7S.app"
test -x "$app/RAU7S"
mkdir -p screenshots
xcrun simctl help io | sed -n '1,40p'
languages="${TOUR_LANGUAGES:-pl}"
shoot() { # device, prefix, screen, language, wait
  SIMCTL_CHILD_TOUR_SCREEN="$3" SIMCTL_CHILD_TOUR_EMAIL="$TOUR_EMAIL" SIMCTL_CHILD_TOUR_PASSWORD="$TOUR_PASSWORD" \
    xcrun simctl launch --terminate-running-process "$1" pl.rauls -pushAsked YES -AppleLanguages "($4)" >/dev/null
  sleep "$5"
  local name="$2-$3-$4"
  if xcrun simctl io "$1" screenshot "screenshots/$name.png" >/dev/null 2>&1; then
    sips -Z 1000 -s format jpeg -s formatOptions 55 "screenshots/$name.png" --out "$name.jpg" >/dev/null
    echo "IMG $name $(base64 -i "$name.jpg" | tr -d '\n')"
  else
    echo "no picture: $name"
  fi
}
for family in iPhone iPad; do
  device=$(choose_device "$family")
  [[ -n "$device" ]] || { echo "no $family simulator"; continue; }
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b >/dev/null
  xcrun simctl io "$device" enumerate | grep -iE "class|size|display|port" | head -30 || true
  xcrun simctl install "$device" "$app"
  xcrun simctl ui "$device" appearance dark
  shoot "$device" "$family-dark" feed pl 28 # signs in
  for screen in ${TOUR_SCREENS:-feed post comments discover tags messages newmessage chat profile frames person notifications settings camera}; do
    for language in $languages; do shoot "$device" "$family-dark" "$screen" "$language" 12; done
  done
  xcrun simctl ui "$device" appearance light
  for screen in ${TOUR_LIGHT:-feed comments discover chat profile}; do shoot "$device" "$family-light" "$screen" pl 12; done
  shoot "$device" "$family-light" discover en 12
  xcrun simctl shutdown "$device" || true
done
