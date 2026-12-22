#!/usr/bin/env bash
# Pictures of the real app, one per screen, taken in the simulator with the test account. The debug build opens each
# screen by itself (RAU7S/ScreenTour.swift), so no UI-test target is needed.
# The logs of a public repository are public and the pictures show people's photos and messages, so they only ever
# leave the machine encrypted: AES for the pictures, and the AES key for the holder of the private half of TOUR_KEY
# (a base64 public key in PEM). Log lines: KEY <base64>, IMG <name> <iv> <base64 part>. Without TOUR_KEY nothing runs.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f RAU7S/GoogleService-Info.plist || -z "${TOUR_EMAIL:-}" || -z "${TOUR_PASSWORD:-}" ]]; then
  echo "Skipping: needs RAU7S/GoogleService-Info.plist and TOUR_EMAIL / TOUR_PASSWORD."
  exit 0
fi
if [[ -z "${TOUR_KEY:-}" ]]; then
  echo "TOUR_KEY is empty: no pictures are taken, because they could not be handed over safely."
  exit 1
fi
secret=$(openssl rand -hex 32)
echo "::add-mask::$secret"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
printf '%s' "$TOUR_KEY" | openssl base64 -d -A > "$temp/pub.pem"
printf '%s' "$secret" > "$temp/secret"
openssl pkeyutl -encrypt -pubin -inkey "$temp/pub.pem" -pkeyopt rsa_padding_mode:oaep -in "$temp/secret" -out "$temp/secret.enc"
echo "KEY $(openssl base64 -A -in "$temp/secret.enc")"
# The simulator tools sometimes never come back, and a job that runs into its time limit loses its whole log. So every
# call gets a number of seconds (macOS has no timeout command), and says when it ran out.
limit() {
  local seconds="$1" code=0; shift
  perl -e 'alarm shift; exec @ARGV or exit 127' "$seconds" "$@" || code=$?
  [[ $code -ne 142 ]] || echo "$(date -u +%T) gave up after ${seconds}s: $1 $2 ${3:-}" >&2
  return $code
}
step() { echo "$(date -u +%T) $*"; }
choose_device() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
rows = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if ".iOS-27-" in runtime
        for d in ds if d["name"].startswith(sys.argv[1])]
rows.sort(key=lambda d: ("Duo" not in d["name"], "11-inch" not in d["name"]))
print(rows[0]["udid"] if rows else "")' "$1"
}
xcodegen generate
step build
limit 900 xcodebuild -project RAU7S.xcodeproj -scheme RAU7S -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/build" build | grep -E "error:|BUILD" || true
app="build/Build/Products/Debug-iphonesimulator/RAU7S.app"
test -x "$app/RAU7S"
step built
languages="${TOUR_LANGUAGES:-pl}"
shoot() { # device, prefix, screen, language, wait
  SIMCTL_CHILD_TOUR_SCREEN="$3" SIMCTL_CHILD_TOUR_EMAIL="$TOUR_EMAIL" SIMCTL_CHILD_TOUR_PASSWORD="$TOUR_PASSWORD" \
    limit 60 xcrun simctl launch --terminate-running-process "$1" pl.rauls -pushAsked YES -AppleLanguages "($4)" >/dev/null ||
    { echo "no launch: $2-$3-$4"; return 0; }
  sleep "$5"
  local name="$2-$3-$4"
  if limit 30 xcrun simctl io "$1" screenshot "$temp/$name.png" >/dev/null; then
    sips -Z 1000 -s format jpeg -s formatOptions 55 "$temp/$name.png" --out "$temp/$name.jpg" >/dev/null
    local iv
    iv=$(openssl rand -hex 16)
    openssl enc -aes-256-cbc -K "$secret" -iv "$iv" -in "$temp/$name.jpg" | openssl base64 -A | fold -w 6000 |
      while IFS= read -r part || [[ -n "$part" ]]; do echo "IMG $name $iv $part"; done
  else
    echo "no picture: $name"
  fi
}
for family in iPhone iPad; do
  device=$(choose_device "$family")
  [[ -n "$device" ]] || { echo "no $family simulator"; continue; }
  step "boot $family"
  limit 120 xcrun simctl boot "$device" || true
  limit 360 xcrun simctl bootstatus "$device" -b >/dev/null || { echo "$family did not start"; continue; }
  step "started $family"
  limit 30 xcrun simctl io "$device" enumerate | grep -iE "class|size|display|port" | head -30 || true
  limit 180 xcrun simctl install "$device" "$app" || { echo "no install on $family"; continue; }
  step "installed $family"
  limit 30 xcrun simctl ui "$device" appearance dark || true
  shoot "$device" "$family-dark" feed pl 28 # signs in
  for screen in ${TOUR_SCREENS:-feed post comments discover tags messages newmessage chat profile frames person notifications settings camera}; do
    for language in $languages; do shoot "$device" "$family-dark" "$screen" "$language" 12; done
  done
  limit 30 xcrun simctl ui "$device" appearance light || true
  for screen in ${TOUR_LIGHT:-feed comments discover chat profile}; do shoot "$device" "$family-light" "$screen" pl 12; done
  shoot "$device" "$family-light" discover en 12
  limit 60 xcrun simctl shutdown "$device" || true
done
