#!/bin/bash
# How to open and turn the simulated iPhone Duo on the builder: tries ways of pressing Device Hub's buttons.
set -uo pipefail
cd "$(dirname "$0")/.."
out=$PWD/Cores/big-screens.xcframework; mkdir -p "$out"
export DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer
xcrun swiftc -O Tools/big-screens-test/click.swift -o "$RUNNER_TEMP/click" || exit 1
click=$RUNNER_TEMP/click
for c in orientation simulate "device orientation" "device simulate"; do echo "== devicectl $c"; xcrun devicectl help $c 2>&1 | head -40; done
id=$(xcrun simctl list devices available | grep -F "    iPhone Duo (" | tail -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl bootstatus "$id" -b >/dev/null
open "$DEVELOPER_DIR/../Applications/DeviceHub.app"; sleep 20
look() { sleep 5; screencapture -x "$out/$1.png"; xcrun simctl io "$id" screenshot "$out/$1-phone.png" >/dev/null 2>&1; echo "$1 $(sips -g pixelWidth -g pixelHeight "$out/$1-phone.png" 2>/dev/null | tail -2 | tr -s ' \n' ' ')"; }
look start
perl -e 'alarm 120; exec @ARGV' "$click" menus > "$out/menus.txt" 2>&1; wc -l "$out/menus.txt"; head -c 15000 "$out/menus.txt"
"$click" click 743 679; look a-open
"$click" click 638 679; look b-turn
"$click" click 709 679; look c-half
for p in DeviceHub DevicesTrampoline "Device Hub"; do echo "$p: $(perl -e 'alarm 30; exec @ARGV' osascript -e "tell application \"System Events\" to tell process \"$p\" to click at {743, 679}" 2>&1)"; done
look d-osascript
exit 0
