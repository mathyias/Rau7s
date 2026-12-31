#!/usr/bin/env bash
# Pictures of the real app, one per screen, taken in the simulator with the test account. The debug build opens each
# screen by itself (Trendy/ScreenTour.swift), so no UI-test target is needed.
# The logs of a public repository are public and the pictures show people's photos and messages, so they only ever
# leave the machine encrypted: AES for the pictures, and the AES key for the holder of the private half of TOUR_KEY
# (a base64 public key in PEM; by default tools/pictures-public-key.txt). Log lines: KEY <base64>, IMG <name> <iv> <base64 part>.
# The screens are taken on the iPhone Duo, first folded and then unfolded (tools/hinge.c moves the hinge); with
# TOUR_PHONE=plain on an ordinary iPhone, upright.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f Trendy/GoogleService-Info.plist || -z "${TOUR_EMAIL:-}" || -z "${TOUR_PASSWORD:-}" ]]; then
  echo "Skipping: needs Trendy/GoogleService-Info.plist and TOUR_EMAIL / TOUR_PASSWORD."
  exit 0
fi
secret=$(openssl rand -hex 32)
echo "::add-mask::$secret"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
if [[ -n "${TOUR_KEY:-}" ]]; then printf '%s' "$TOUR_KEY" | openssl base64 -d -A > "$temp/pub.pem"
else cp tools/pictures-public-key.txt "$temp/pub.pem"; fi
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
import json, re, sys
rows = [dict(d, runtime=runtime) for runtime, ds in json.load(sys.stdin)["devices"].items() if ".iOS-27-" in runtime
        for d in ds if d["name"].startswith(sys.argv[1])]
rows.sort(key=lambda d: d["runtime"], reverse=True) # the newest system first
if sys.argv[2] == "plain": # an ordinary iPhone, the small one of its year
    rows = [d for d in rows if re.fullmatch(r"iPhone \d+", d["name"])] or [d for d in rows if "Duo" not in d["name"]]
else: rows.sort(key=lambda d: "Duo" not in d["name"])
if rows: print(rows[0]["name"], file=sys.stderr)
print(rows[0]["udid"] if rows else "")' "$1" "${TOUR_PHONE:-duo}"
}
xcodegen generate
step build
limit 900 xcodebuild -project Trendy.xcodeproj -scheme Trendy -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/build" \
  ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO build | grep -E "error:|BUILD" || true
app="build/Build/Products/Debug-iphonesimulator/Trendy.app"
test -x "$app/Trendy"
step built
languages="${TOUR_LANGUAGES:-pl}"
display="" # the screen of the Duo that is lit: 1 outside, 3 inside
capture() { # device, file, display
  limit 30 xcrun simctl io "$1" screenshot ${3:+--display=$3} "$2" >/dev/null 2>&1
}
size() { if [[ -f "$1" ]]; then stat -f %z "$1"; else echo 0; fi; }
shoot() { # device, prefix, screen, language, wait
  awake "$1"
  SIMCTL_CHILD_TOUR_SCREEN="$3" SIMCTL_CHILD_TOUR_EMAIL="$TOUR_EMAIL" SIMCTL_CHILD_TOUR_PASSWORD="$TOUR_PASSWORD" \
    limit 60 xcrun simctl launch --terminate-running-process "$1" pl.rauls -pushAsked YES -AppleLanguages "($4)" >/dev/null ||
    { echo "no launch: $2-$3-$4"; return 0; }
  sleep "$5"
  [[ "$3" != ad ]] || sleep 8 # the feed has to come first, then it moves on to the advertisement
  [[ "$3" != phonecopy ]] || sleep 20 # a whole film has to be made
  [[ "$3" != *caption-long-open ]] || sleep 8 # it opens by itself after a while
  [[ "$3" != *-down ]] || sleep 8 # the page has to come, then it moves
  [[ "$3" != dropagain ]] || sleep 12 # the picture has to come, then the Drop begins anew
  [[ "$3" != dropvisit ]] || sleep 6 # the Drop closes first, then the profile opens
  [[ "$3" != film-studio* && "$3" != camera-film-* ]] || sleep 14 # the sample film has to be made first
  local name="$2-$3-$4"
  if [[ "$3" == swipe || "$3" == reel ]]; then # what the app measured about itself (FeedFocus.probe, ScreenTour.make): numbers only
    local probe try
    probe="$(limit 30 xcrun simctl get_app_container "$1" pl.rauls data)/Documents/probe.txt"
    if [[ "$3" == swipe ]]; then sleep 14; else
      for try in {1..14}; do grep -qE "done|failed" "$probe" 2>/dev/null && break; sleep 5; done
      sleep 4
    fi
    sed "s/^/PROBE $2: /" "$probe" || true
    echo
    [[ "$3" == swipe ]] || rm -f "$probe" # the next start writes its own
  fi
  # A busy machine sometimes gives no picture in time: once more, and what the app was doing meanwhile.
  if ! capture "$1" "$temp/$name.png" "$display"; then
    step "$name: again; $(ps -Ao %cpu,comm | grep -E 'Trendy\.app/Trendy$' | awk '{print "the app uses " $1 "% cpu"}' | head -1)"
    sleep 5
    capture "$1" "$temp/$name.png" "$display" || rm -f "$temp/$name.png"
  fi
  if [[ -s "$temp/$name.png" ]]; then
    local side=1100 quality=55
    [[ "$3" != web-* ]] || { side=1800; quality=80; } # these go on the website
    sips -Z "$side" -s format jpeg -s formatOptions "$quality" "$temp/$name.png" --out "$temp/$name.jpg" >/dev/null
    local iv
    iv=$(openssl rand -hex 16)
    openssl enc -aes-256-cbc -K "$secret" -iv "$iv" -in "$temp/$name.jpg" | openssl base64 -A | fold -w 6000 |
      while IFS= read -r part || [[ -n "$part" ]]; do echo "IMG $name $iv $part"; done
  else
    echo "no picture: $name"
  fi
}
# On a busy machine the simulator sometimes goes off in the middle of the work: it is started again, the app is still there.
awake() { # device
  ! limit 30 xcrun simctl list devices | grep "$1" | grep -q "(Booted)" || return 0
  step "the simulator went off"
  limit 120 xcrun simctl boot "$1" || true
  limit 420 xcrun simctl bootstatus "$1" -b >/dev/null || true
}
# Moves the hinge and waits until the screen of that posture is lit. The one that is off is captured as plain black,
# which makes a very small file.
posture() { # device, degrees, display
  local try
  for try in 1 2 3 4 5 6; do
    awake "$1"
    limit 30 xcrun simctl spawn "$1" "$temp/hinge" "$2" || true
    sleep 6
    if capture "$1" "$temp/posture.png" "$3" && [[ $(size "$temp/posture.png") -gt 90000 ]]; then
      display="$3"; step "hinge at $2, display $3 lit"; return 0
    fi
  done
  step "hinge at $2: display $3 stays dark ($(size "$temp/posture.png") bytes)"
  return 1
}
screens="${TOUR_SCREENS:-feed trend trendpost swipe song post comments discover tags messages newmessage chat profile person notifications settings camera studio-start studio-look studio-adjust studio-text studio-stickers studio-draw studio-songs studio-music studio-caption film-camera film-studio film-studio-look film-studio-caption reel}"
device=$(choose_device "iPhone")
[[ -n "$device" ]] || { echo "no iPhone simulator"; exit 1; }
step "boot"
limit 120 xcrun simctl boot "$device" || true
limit 420 xcrun simctl bootstatus "$device" -b >/dev/null || { echo "the simulator did not start"; exit 1; }
step "started"
xcrun -sdk iphonesimulator clang -arch arm64 -mios-simulator-version-min=17.0 -O2 -o "$temp/hinge" tools/hinge.c \
  -framework IOKit -framework CoreFoundation && codesign -f -s - "$temp/hinge" 2>/dev/null || echo "no hinge helper"
limit 180 xcrun simctl install "$device" "$app" || { echo "no install"; exit 1; }
# The question about the place would lie over every page that follows.
limit 30 xcrun simctl privacy "$device" grant location pl.rauls || true
step "installed"
limit 30 xcrun simctl ui "$device" appearance dark || true
shoot "$device" "start" feed pl 40 # signs in, in whatever posture the simulator started
turns=("folded 0 1" "open 180 3")
[[ "${TOUR_PHONE:-}" != plain ]] || turns=("plain - -")
for turn in "${turns[@]}"; do
  read -r name degrees screen_id <<< "$turn"
  [[ "$name" == plain ]] || posture "$device" "$degrees" "$screen_id" || continue
  [[ "$name" != folded ]] || shoot "$device" "$name-first" feed pl 25 # the first start on a screen takes longer
  for screen in $screens; do
    # The website is in English first; "fallback" is a phone in a language the app does not have, which gets English too.
    list="$languages"
    case "$screen" in web-*) list=en ;; fallback) list=ja ;; esac
    for language in $list; do shoot "$device" "$name-dark" "$screen" "$language" 9; done
  done
  limit 30 xcrun simctl ui "$device" appearance light || true
  for screen in ${TOUR_LIGHT-feed comments profile}; do shoot "$device" "$name-light" "$screen" pl 9; done
  limit 30 xcrun simctl ui "$device" appearance dark || true
done
step "done"
limit 60 xcrun simctl shutdown "$device" || true
