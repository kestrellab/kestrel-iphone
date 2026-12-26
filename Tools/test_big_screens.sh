#!/bin/bash
# Builds the app for the simulator with the iOS 27 tools and takes pictures of it on the iPhone Duo, iPads and an iPhone.
# Needs a Mac with Xcode 27.2 (the xcode-27 runner). Usage: Tools/test_big_screens.sh [all | duo | duo-<pose> | pads | phone | <simulator name>]
# A Duo pose is closed, closed-turned, open, open-turned, half or half-turned; one per job, all six are too much for one builder.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
out=$PWD/Cores/big-screens.xcframework
mkdir -p "$out"
export DEVELOPER_DIR=${SCREENS_XCODE:-/Applications/Xcode_27.2.app/Contents/Developer}
xcodebuild -version | tee "$out/notes.txt"
sim=$(xcrun simctl help 2>&1 || true)
{ echo "$sim"; xcrun simctl list devices available
  for c in ui io device; do echo "== $c"; xcrun simctl help $c 2>&1 || true; done
  grep -rhoiE ".*(hinge|fold|posture|pose).*" "$DEVELOPER_DIR/Platforms/iPhoneSimulator.platform/Developer/Library/Frameworks/XCUIAutomation.framework" --include='*.h' --include='*.swiftinterface' || true
} >> "$out/notes.txt"
command -v xcodegen >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q xcodegen

# The simulator has no MAME build, and the pictures don't need the Apple Watch app.
cp project.yml "$RUNNER_TEMP/project.yml.kept"
python3 - <<'PY'
import re
s = open('project.yml', encoding='utf-8').read()
a = len(s)
s = s.replace('      - target: KestrelWatch\n', '')
s = re.sub(r'      - framework: Cores/mame_libretro\.xcframework\n(        .*\n)+', '', s)
assert len(s) < a - 60
open('project.yml', 'w', encoding='utf-8').write(s)
PY
xcodegen generate -q
cp "$RUNNER_TEMP/project.yml.kept" project.yml
work=$RUNNER_TEMP/screens; mkdir -p "$work/art"
xcodebuild build -project Texel.xcodeproj -scheme Texel -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$work/app" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$work/build.log" 2>&1 || {
  grep -E "error:" "$work/build.log" | sort -u | head -60; cp "$work/build.log" "$out/"; tail -30 "$work/build.log"; exit 1; }
grep -E "warning:.*(deprecated|will be|unavailable)" "$work/build.log" | sort -u | head -60 >> "$out/notes.txt" || true
app=$(ls -d "$work"/app/Build/Products/Debug-iphonesimulator/*.app | head -1)

systems=${SCREENS_SYSTEMS:-nes snes gba n64 ps1 ps2 nds n3ds psp gamecube wii appleII}
python3 - "$work/art/screenshots.json" $systems <<'PY'
import json, sys
json.dump({"games": [{"title": "Test " + s, "system": s, "frames": [], "playedDaysAgo": i} for i, s in enumerate(sys.argv[2:])]}, open(sys.argv[1], "w"))
PY
(cd Tools/big-screens-test && xcodegen generate -q &&
 xcodebuild build-for-testing -quiet -project BigScreens.xcodeproj -scheme Shots -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/shots")
run=$(ls "$work"/shots/Build/Products/*.xctestrun)

failed=0
# The test runner or the app sometimes stalls on a busy builder: then once more, all pictures again.
limited() { perl -e 'alarm shift; exec @ARGV' "${SCREENS_LIMIT:-2100}" "$@"; }
pictures() {
  local log; log=$(mktemp)
  limited xcodebuild test-without-building "$@" 2>&1 | tee "$log" && return 0
  sleep 20; limited xcodebuild test-without-building "$@" 2>&1
}
# The Duo opens, closes and turns only with Device Hub's buttons (Xcode 27.2, a 1024 by 768 screen).
hub() {
  case $1 in turn) x=638;; closed) x=675;; half) x=709;; open) x=743;; esac
  "$RUNNER_TEMP/click" click "$x" 679 >/dev/null || { echo "FAIL click $1"; failed=1; }
  sleep 10
}
# Takes the pictures of the Duo's inner screen that the test asks for.
inner() {
  local want try=0 shot=$RUNNER_TEMP/inner.png
  while :; do
    for want in "$2"/*.wanted; do
      [ -e "$want" ] && xcrun simctl io "$1" screenshot --display="$3" "$shot" >/dev/null 2>&1 || continue
      # Still black: the app hasn't drawn yet on a slow builder, so look again a few times.
      if [ "$(stat -f %z "$shot")" -lt 60000 ] && [ $((try += 1)) -lt 8 ]; then sleep 3; continue; fi
      try=0
      [ ! -e "$want" ] || { mv "$shot" "${want%.wanted}"; rm -f "$want"; }
    done
    sleep 0.5
  done
}
duo() {
  local id folder=$out/iPhoneDuo way screen watcher p; mkdir -p "$folder"
  id=$(xcrun simctl list devices available | grep -F "    iPhone Duo (" | tail -1 | grep -oE '[0-9A-F-]{36}')
  xcrun simctl bootstatus "$id" -b >/dev/null
  xcrun simctl install "$id" "$app"
  xcrun simctl install "$id" "$(ls -d "$work"/shots/Build/Products/*/Host.app | head -1)"
  open "$DEVELOPER_DIR/../Applications/DeviceHub.app"; sleep 15
  xcrun swiftc -O Tools/big-screens-test/click.swift -o "$RUNNER_TEMP/click"
  for way in "$@"; do
    hub "${way%-turned}"
    case $way in *-turned) hub turn;; esac
    xcrun simctl launch "$id" lab.kestrel.Host >/dev/null 2>&1 || true; sleep 4
    screencapture -x "$folder/9-hub-$way.png"
    unset TEST_RUNNER_SHOTS_INNER; watcher=
    if [[ $way != closed* ]]; then
      xcrun simctl io "$id" enumerate > "$folder/displays-$way.txt" 2>&1 || true
      screen=$(awk '/UUID:/{u=$2} /Default width: 2007$/{print u; exit}' "$folder/displays-$way.txt")
      echo "inner screen: $screen"
      xcrun simctl io "$id" screenshot --display="$screen" "$folder/9-inner-$way.png" || { echo "FAIL inner screen"; failed=1; continue; }
      export TEST_RUNNER_SHOTS_INNER=1
      inner "$id" "$folder" "$screen" & watcher=$!
    fi
    TEST_RUNNER_SHOTS_WAY=$way TEST_RUNNER_SHOTS_OUT="$folder" TEST_RUNNER_SHOTS_ART="$work/art" TEST_RUNNER_SHOTS_SYSTEMS="${SCREENS_SYSTEMS:-snes gba ps1 nds n3ds wii appleII}" \
      pictures -xctestrun "$run" -destination "id=$id" > "$folder/log-$way.txt" 2>&1 || { echo "FAIL Duo $way"; grep -E "error:" "$folder/log-$way.txt" | head -5; failed=1; }
    [ -z "$watcher" ] || kill "$watcher" || true
    grep "^SHOT" "$folder/log-$way.txt" | sed "s/^/Duo: /"
  done
  # A black picture packs down to almost nothing.
  for p in "$folder"/[012]*.png; do [ "$(stat -f %z "$p")" -gt 60000 ] || { echo "FAIL black: ${p##*/}"; failed=1; }; done
  for p in "$folder"/[012]*.png; do sips -Z 1100 "$p" >/dev/null 2>&1 || true; done
}
shoot() {
  local name=$1 id folder
  folder=$out/$(tr -cd 'A-Za-z0-9' <<<"$name"); mkdir -p "$folder"
  id=$(xcrun simctl list devices available | grep -F "    $name (" | tail -1 | grep -oE '[0-9A-F-]{36}') || { echo "FAIL no simulator: $name"; return 1; }
  xcrun simctl bootstatus "$id" -b >/dev/null
  xcrun simctl io "$id" enumerate > "$folder/displays.txt" 2>&1 || true
  xcrun simctl install "$id" "$app"
  TEST_RUNNER_SHOTS_OUT="$folder" TEST_RUNNER_SHOTS_ART="$work/art" TEST_RUNNER_SHOTS_SYSTEMS="$systems" \
    pictures -xctestrun "$run" -destination "id=$id" > "$folder/log.txt" 2>&1 || { echo "FAIL $name"; grep -E "error:" "$folder/log.txt" | head; failed=1; }
  grep "^SHOT" "$folder/log.txt" | sed "s/^/$name: /"
  # Smaller to look through.
  for p in "$folder"/*.png; do sips -Z 1100 "$p" >/dev/null 2>&1 || true; done
  xcrun simctl shutdown "$id" || true
}
case ${1:-all} in
  duo) duo closed open half || failed=1;;
  duo-*) duo "${1#duo-}" || failed=1;;
  pads) for d in "iPad mini (A20 Pro)" "iPad Pro 13-inch (M5)"; do shoot "$d" || failed=1; done;;
  phone) shoot "iPhone 18 Pro" || failed=1;;
  all) duo closed open half || failed=1; for d in "iPad mini (A20 Pro)" "iPad Pro 13-inch (M5)" "iPhone 18 Pro"; do shoot "$d" || failed=1; done;;
  *) shoot "$1" || failed=1;;
esac
exit $failed
