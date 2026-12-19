#!/bin/bash
# Checks which files count as the same game (Texel/Import/SameGame.swift), by name only. Needs a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
xcrun swiftc -swift-version 5 Tools/same-game-test/main.swift Texel/Import/SameGame.swift -o "$out/test"
"$out/test"
mkdir -p Cores/same-game.xcframework && echo passed > Cores/same-game.xcframework/result.txt
