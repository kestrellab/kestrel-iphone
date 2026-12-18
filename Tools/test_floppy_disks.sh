#!/bin/bash
# Checks how floppy disks are joined into games (Texel/Import/FloppyDiskSet.swift), with blank files. Needs a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
xcrun swiftc -swift-version 5 Tools/floppy-test/main.swift Texel/Import/FloppyDiskSet.swift Texel/Import/DiscFiles.swift -o "$out/test"
"$out/test"
