#!/bin/bash
# Films the Apple II keyboard skin's key presses. Needs a Mac. The parts are put together with ffmpeg afterwards.
# Usage: Tools/film_apple_keyboard.sh [folder]. Run by the cores workflow, the folder goes out with its artifact.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-all}
[ "$out" = all ] && out=Cores/keyboard-film.xcframework
mkdir -p "$out"
bin=$(mktemp -d)
xcrun swiftc -O -swift-version 5 Tools/keyboard-test/main.swift Tools/keyboard-test/film.swift Texel/Skins/AppleIIKeyboard.swift \
  Texel/Skins/KeyClack.swift Texel/Emulation/ComputerInput.swift -o "$bin/test"
# The checks and the still pictures first, then the film's parts side by side.
"$bin/test" "$out"
jobs=()
for part in 0 1; do "$bin/test" "$out" film 1 $part 2 & jobs+=($!); done
"$bin/test" "$out" film 5 0 1 & jobs+=($!)
for job in "${jobs[@]}"; do wait "$job"; done
ls -l "$out"
