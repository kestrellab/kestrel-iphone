#!/bin/bash
# Checks the Apple II keyboard skin and draws it to pictures. Needs a Mac.
# Usage: Tools/test_apple_keyboard.sh [folder]. Run by the cores workflow, the folder goes out with its artifact.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-all}
[ "$out" = all ] && out=Cores/keyboard-preview.xcframework
mkdir -p "$out"
bin=$(mktemp -d)
xcrun swiftc -O -swift-version 5 Tools/keyboard-test/main.swift Tools/keyboard-test/film.swift Texel/Skins/AppleIIKeyboard.swift Texel/Skins/KeyClack.swift \
  Texel/Emulation/ComputerInput.swift -o "$bin/test"
"$bin/test" "$out"
