#!/bin/bash
# How to open and turn the simulated iPhone Duo on the builder: looks at Device Hub's window, menus and buttons.
set -uo pipefail
cd "$(dirname "$0")/.."
out=$PWD/Cores/big-screens.xcframework; mkdir -p "$out"
export DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer
command -v xcodegen >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q xcodegen
id=$(xcrun simctl list devices available | grep -F "    iPhone Duo (" | tail -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$id" & 
(cd Tools/big-screens-test && xcodegen generate -q && xcodebuild build -quiet -project BigScreens.xcodeproj -target Host -sdk iphonesimulator -configuration Debug SYMROOT="$RUNNER_TEMP/host") 2>&1 | grep -E "error|FAILED" | head -20
xcrun simctl bootstatus "$id" -b >/dev/null
xcrun simctl install "$id" "$RUNNER_TEMP/host/Debug-iphonesimulator/Host.app"
bundle=$(defaults read "$RUNNER_TEMP/host/Debug-iphonesimulator/Host.app/Info" CFBundleIdentifier)
xcrun simctl launch "$id" "$bundle"; sleep 4
measure() { echo "== $1"; xcrun simctl spawn "$id" log show --last 25s --style compact --predicate 'eventMessage BEGINSWITH "MEASURE"' 2>/dev/null | grep -o "MEASURE.*" | tail -3; xcrun simctl io "$id" screenshot "$out/$1.png" >/dev/null 2>&1; }
measure closed
echo "== apps"; ls "$DEVELOPER_DIR/Applications" "$DEVELOPER_DIR/../Applications" 2>/dev/null
hub=$(ls -d "$DEVELOPER_DIR"/Applications/{DeviceHub,Device\ Hub,Simulator}.app "$DEVELOPER_DIR"/../Applications/Device*.app 2>/dev/null | head -1)
echo "hub: $hub"
open "$hub" --args -CurrentDeviceUDID "$id"; sleep 12
screencapture -x "$out/hub.png"
name=$(defaults read "$hub/Contents/Info" CFBundleExecutable)
cat > "$RUNNER_TEMP/ax.applescript" <<'AS'
on run argv
  tell application "System Events" to tell process (item 1 of argv)
    set frontmost to true
    set t to "WINDOWS " & (count windows) & linefeed
    repeat with m in menu bar items of menu bar 1
      set t to t & "MENU " & (name of m) & ": "
      try
        repeat with i in menu items of menu 1 of m
          set t to t & (name of i) & ", "
        end repeat
      end try
      set t to t & linefeed
    end repeat
    repeat with w in windows
      set t to t & "WINDOW " & (name of w) & linefeed
      repeat with e in (entire contents of w)
        try
          set t to t & (role of e) & " | " & (description of e) & " | " & (name of e) & " | " & (help of e) & linefeed
        end try
      end repeat
    end repeat
    return t
  end tell
end run
AS
perl -e 'alarm 90; exec @ARGV' osascript "$RUNNER_TEMP/ax.applescript" "$name" > "$out/ax.txt" 2>&1; head -c 9000 "$out/ax.txt"
echo "== words in the tools"
for f in "$hub/Contents/MacOS/$name" $(find "$hub/Contents" "$DEVELOPER_DIR/../SharedFrameworks" /Library/Developer/PrivateFrameworks/CoreSimulator.framework -type f -perm +111 2>/dev/null | grep -iE "devicehub|simulator|coresim|devicekit|simctl" | head -60); do
  s=$(strings -a "$f" 2>/dev/null | grep -iE "hinge|unfold|posture|foldstate|foldangle" | sort -u | head -25); [ -n "$s" ] && echo "-- ${f##*/}" && echo "$s"; done
xcrun devicectl help device 2>&1 | head -60
exit 0
