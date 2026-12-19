#!/bin/bash
# Records real taps on the Apple II keyboard in the iPhone simulator. Needs a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$PWD/Cores/key-presses.xcframework
mkdir -p "$out"
device=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone.*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$device" & boot=$!
command -v xcodegen >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q xcodegen
cd Tools/key-press-test
xcodegen generate -q
build=$(mktemp -d)
run() { xcodebuild "$1" -quiet -project KeyPress.xcodeproj -scheme KeyPress -destination "id=$device" -derivedDataPath "$build"; }
run build-for-testing
wait $boot || true
xcrun simctl bootstatus "$device"
xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/taps.mov" & film=$!
sleep 2
result=0
run test-without-building || result=$?
kill -INT $film; wait $film || true
ls -l "$out"
[ $result = 0 ] && echo "All passed"
exit $result
