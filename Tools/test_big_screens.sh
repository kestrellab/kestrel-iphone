#!/bin/bash
# Builds the app for the simulator with the iOS 27 tools and takes pictures of it on the iPhone Duo, iPads and an iPhone.
# Needs a Mac with Xcode 27.2 (the xcode-27 runner). Usage: Tools/test_big_screens.sh [all | "iPhone Duo" | ...]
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

systems="nes snes gba n64 ps1 ps2 nds n3ds psp wii appleII"
python3 - "$work/art/screenshots.json" $systems <<'PY'
import json, sys
json.dump({"games": [{"title": "Test " + s, "system": s, "frames": [], "playedDaysAgo": i} for i, s in enumerate(sys.argv[2:])]}, open(sys.argv[1], "w"))
PY
(cd Tools/big-screens-test && xcodegen generate -q &&
 xcodebuild build-for-testing -quiet -project BigScreens.xcodeproj -scheme Shots -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work/shots")
run=$(ls "$work"/shots/Build/Products/*.xctestrun)

failed=0
shoot() {
  local name=$1 id folder
  folder=$out/$(tr -cd 'A-Za-z0-9' <<<"$name"); mkdir -p "$folder"
  id=$(xcrun simctl list devices available | grep -F "    $name (" | tail -1 | grep -oE '[0-9A-F-]{36}') || { echo "FAIL no simulator: $name"; return 1; }
  xcrun simctl bootstatus "$id" -b >/dev/null
  xcrun simctl io "$id" enumerate > "$folder/displays.txt" 2>&1 || true
  xcrun simctl install "$id" "$app"
  TEST_RUNNER_SHOTS_OUT="$folder" TEST_RUNNER_SHOTS_ART="$work/art" TEST_RUNNER_SHOTS_SYSTEMS="$systems" \
    xcodebuild test-without-building -xctestrun "$run" -destination "id=$id" > "$folder/log.txt" 2>&1 || { echo "FAIL $name"; grep -E "error:" "$folder/log.txt" | head; failed=1; }
  grep "^SHOT" "$folder/log.txt" | sed "s/^/$name: /"
  # Smaller to look through.
  for p in "$folder"/*.png; do sips -Z 1100 "$p" >/dev/null 2>&1 || true; done
  xcrun simctl shutdown "$id" || true
}
if [ "${1:-all}" = all ]; then
  for d in "iPhone Duo" "iPad mini (A20 Pro)" "iPad Pro 13-inch (M5)" "iPhone 18 Pro"; do shoot "$d" || failed=1; done
else shoot "$1" || failed=1; fi
exit $failed
