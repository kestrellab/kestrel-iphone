#!/bin/bash
# Syncs the app's own sync code with two other devices at once, in the iPhone simulator. Needs a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$PWD/Cores/sync-devices.xcframework
mkdir -p "$out"
work=$(mktemp -d)
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install -q cryptography
for n in 2 3; do sudo ifconfig lo0 alias 127.0.0.$n up; done
"$work/venv/bin/python" Tools/sync-devices-test/server.py "$work/devices" & server=$!
trap 'kill $server 2>/dev/null || true' EXIT
device=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone.*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$device" & boot=$!
command -v xcodegen >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q xcodegen
cd Tools/sync-devices-test
xcodegen generate -q
xcodebuild build -quiet -project SyncDevices.xcodeproj -scheme SyncDevices -destination "id=$device" -derivedDataPath "$work/build"
wait $boot || true
xcrun simctl bootstatus "$device"
xcrun simctl install "$device" "$work/build/Build/Products/Debug-iphonesimulator/SyncDevices.app"
SIMCTL_CHILD_SYNC_FOLDER="$work/devices" SIMCTL_CHILD_SYNC_OUT="$out/result.txt" xcrun simctl launch "$device" lab.kestrel.syncdevices
for _ in $(seq 300); do [ -s "$out/result.txt" ] && break; sleep 1; done
sleep 2
xcrun simctl io "$device" screenshot "$out/screen.png"
data=$(xcrun simctl get_app_container "$device" lab.kestrel.syncdevices data)
cp "$data/Library/Application Support/CloudSync/sync-log.txt" "$out/" || true
cat "$out/result.txt"

# Two iPhones: one lets the other connect.
xcrun simctl uninstall "$device" lab.kestrel.syncdevices
second=$(xcrun simctl list devices available | grep -oE 'iPhone.*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}' | grep -v "$device" | head -1)
xcrun simctl boot "$second"
xcrun simctl bootstatus "$second"
mkdir -p "$work/share"
for pair in "host $device" "guest $second"; do
  set -- $pair
  xcrun simctl install "$2" "$work/build/Build/Products/Debug-iphonesimulator/SyncDevices.app"
  SIMCTL_CHILD_SYNC_ROLE=$1 SIMCTL_CHILD_SYNC_FOLDER="$work/share" SIMCTL_CHILD_SYNC_OUT="$out/$1.txt" xcrun simctl launch "$2" lab.kestrel.syncdevices
done
for _ in $(seq 300); do
  [ -e "$work/share/picture" ] && [ ! -e "$out/host.png" ] && sleep 1 && xcrun simctl io "$device" screenshot "$out/host.png" && touch "$work/share/pictured"
  [ -s "$out/host.txt" ] && [ -s "$out/guest.txt" ] && break
  sleep 1
done
for pair in "host $device" "guest $second"; do
  set -- $pair
  data=$(xcrun simctl get_app_container "$2" lab.kestrel.syncdevices data)
  cp "$data/Library/Application Support/CloudSync/sync-log.txt" "$out/$1-log.txt" || true
  echo "== $1"; cat "$out/$1.txt" || true
done
for result in result host guest; do grep -q "^All passed" "$out/$result.txt"; done
