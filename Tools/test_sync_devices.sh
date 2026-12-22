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
for _ in $(seq 180); do [ -s "$out/result.txt" ] && break; sleep 1; done
sleep 2
xcrun simctl io "$device" screenshot "$out/screen.png"
data=$(xcrun simctl get_app_container "$device" lab.kestrel.syncdevices data)
cp "$data/Library/Application Support/CloudSync/sync-log.txt" "$out/" || true
cat "$out/result.txt"
grep -q "^All passed" "$out/result.txt"
