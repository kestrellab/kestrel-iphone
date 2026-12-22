#!/bin/bash
# Packed save states unpack whatever their block size, as Kestrel for Windows and the system write them. Needs a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
python3 -m venv "$work/venv"; "$work/venv/bin/pip" install -q lz4
mkdir "$work/data"; "$work/venv/bin/python" Tools/state-pack-test/make.py "$work/data"
xcrun swiftc -O -swift-version 5 Tools/state-pack-test/main.swift Texel/Emulation/AppleLZ4.swift -o "$work/test"
mkdir -p Cores/state-packing.xcframework
"$work/test" "$work/data" | tee Cores/state-packing.xcframework/result.txt
