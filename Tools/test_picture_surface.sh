#!/bin/bash
# Checks in the iPhone simulator that a game's frames reach the view on screen when the layout changes. Needs a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
out=Cores/surface-test.xcframework
mkdir -p "$out"
device=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone.*\([0-9A-F-]{36}\)' | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$device" & boot=$!
app=$(mktemp -d)/SurfaceTest.app
mkdir -p "$app"
xcrun -sdk iphonesimulator swiftc -swift-version 5 -target "$(uname -m)-apple-ios18.0-simulator" \
  Tools/surface-test/main.swift Texel/Emulation/PictureSurfaceView.swift -o "$app/SurfaceTest"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>lab.kestrel.surfacetest</string>
<key>CFBundleExecutable</key><string>SurfaceTest</string>
<key>CFBundleName</key><string>SurfaceTest</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
wait $boot || true
xcrun simctl bootstatus "$device"
xcrun simctl install "$device" "$app"
xcrun simctl launch --console-pty "$device" lab.kestrel.surfacetest 2>&1 | tee "$out/log.txt" &
launch=$!
for _ in $(seq 60); do grep -q "SURFACE TEST" "$out/log.txt" 2>/dev/null && break; kill -0 $launch 2>/dev/null || break; sleep 1; done
grep -q "SURFACE TEST PASSED" "$out/log.txt"
echo "All passed"
