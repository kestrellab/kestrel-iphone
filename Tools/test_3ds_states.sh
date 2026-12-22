#!/bin/bash
# Checks that a 3DS save state made on another kind of device loads (patch azahar-0015). Needs a Mac.
# boost's binary archives record the size of long, which is 4 bytes on Windows and 8 here; Azahar refused a state
# whose recorded size differed. The test saves a state on the simulator, rewrites that one byte to 4 as Windows
# writes it, and loads it: with the committed core (expected to refuse it) and with the core rebuilt with the patch
# (which must take it, and still take the unchanged state).
# Usage: Tools/test_3ds_states.sh   (from the cores workflow: script=test_3ds_states.sh)
set -euo pipefail
cd "$(dirname "$0")/.."
work="$PWD/build/3ds-states"
rm -rf "$work"; mkdir -p "$work"
python3 -m pip install --quiet --user zstandard 2>/dev/null || python3 -m pip install --quiet --break-system-packages zstandard

Tools/boot-tests/build_runner.sh build/boot_runner
read -r runtime device < <(xcrun simctl list runtimes -j | python3 -c '
import json, sys
r = [x for x in json.load(sys.stdin)["runtimes"] if x.get("platform") == "iOS" and x.get("isAvailable")][-1]
d = [t["identifier"] for t in r.get("supportedDeviceTypes", []) if t.get("productFamily") == "iPhone"]
print(r["identifier"], d[-1])')
udid=$(xcrun simctl create kestrel-3ds-states "$device" "$runtime")
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b > /dev/null

# run <name> [KEY=VALUE...]: one 3DS boot test; prints its result.
run() {
  local name=$1; shift
  local args=(--runner build/boot_runner --udid "$udid" --only 3ds --out "$work/$name")
  for e in "$@"; do args+=(--env "$e"); done
  python3 Tools/boot-tests/run.py "${args[@]}" > "$work/$name.txt" 2>&1 || true
  python3 - "$work/$name/results.json" "$name" <<'EOF'
import json, sys
r = json.load(open(sys.argv[1]))["3ds"]
print("%-28s status %s, state %s/%s, given state loaded %s" % (sys.argv[2], r.get("status"), r.get("state_saved"),
      r.get("state_loaded"), r.get("given_state_loaded", "-")))
EOF
}

# windows <in> <out>: the same state with the size of long recorded as 4.
windows() {
  python3 - "$1" "$2" <<'EOF'
import sys, zstandard
data = open(sys.argv[1], "rb").read()
header, body = data[:256], zstandard.ZstdDecompressor().decompress(data[256:])
at = body.find(b"serialization::archive")
assert at >= 0, "no boost signature"
start = at + len("serialization::archive")
for i in range(start, start + 8):
    if body[i] == 4 and body[i + 1] in (4, 8) and body[i + 2:i + 8] == b"\x04\x08\x01\x00\x00\x00":
        break
else:
    sys.exit("no size record")
print("size record at %d: int %d long %d float %d double %d" % (i, *body[i:i + 4]))
body = body[:i + 1] + b"\x04" + body[i + 2:]
open(sys.argv[2], "wb").write(header + zstandard.ZstdCompressor(write_content_size=True).compress(body))
EOF
}

# folders <state>: whether the folders of the core's archives in a state are this device's or still another's (patch
# azahar-0016). Prints "here <n>, elsewhere <n>".
folders() {
  python3 - "$1" "$work" <<'EOF'
import re, sys, zstandard
body = zstandard.ZstdDecompressor().decompress(open(sys.argv[1], "rb").read()[256:])
here = elsewhere = 0
for m in re.finditer(rb"[/\\]Azahar/(sdmc|nand|load)/", body):
    # The string starts right after its length, eight bytes, little-endian.
    for back in range(0, 400):
        at = m.start() - back - 8
        if at < 0: break
        n = int.from_bytes(body[at:at + 8], "little")
        if back + 8 < n < 500 and all(31 < c < 127 for c in body[at + 8:at + 8 + n]):
            if sys.argv[2].encode() in body[at + 8:at + 8 + n]: here += 1
            else: elsewhere += 1
            break
print("here %d, elsewhere %d" % (here, elsewhere))
EOF
}
real=$PWD/Tools/boot-tests/states/yahtzee3ds-windows.state

echo "== committed core"
run old-save "BOOTTEST_STATE_OUT=$work/old.state"
windows "$work/old.state" "$work/old-windows.state"
run old-loads-windows "BOOTTEST_STATE_IN=$work/old-windows.state"
run old-loads-real-windows "BOOTTEST_STATE_IN=$real" "BOOTTEST_STATE_OUT=$work/old-real"
echo "folders in the PC state: $(folders "$real")"
if [ -f "$work/old-real.after" ]; then echo "folders after the committed core loaded it: $(folders "$work/old-real.after")"; fi

echo "== core rebuilt with the patch"
Tools/build_core_3ds.sh
grep -q "LocalPath" Vendor/azahar/src/common/file_util.cpp || { echo "patch azahar-0016 was not applied"; exit 1; }
grep -q "MatchNativeLongSize" Vendor/azahar/src/core/savestate.cpp || { echo "patch azahar-0015 was not applied"; exit 1; }
run new-save "BOOTTEST_STATE_OUT=$work/new.state"
windows "$work/new.state" "$work/new-windows.state"
run new-loads-windows "BOOTTEST_STATE_IN=$work/new-windows.state"
run new-loads-own "BOOTTEST_STATE_IN=$work/new.state"
run new-loads-old-windows "BOOTTEST_STATE_IN=$work/old-windows.state"
# A real state written by Kestrel for Windows (azahar 6f293a2 built with MSVC, before the patch).
run new-loads-real-windows "BOOTTEST_STATE_IN=$real" "BOOTTEST_STATE_OUT=$work/new-real"
moved=$(folders "$work/new-real.after")
echo "folders after the new core loaded it: $moved"

out=Cores/3ds-states.xcframework
mkdir -p "$out"
cp -R "$work" "$out/results"
cat "$work"/*.txt > /dev/null
for n in old-loads-windows old-loads-real-windows new-loads-windows new-loads-own new-loads-old-windows new-loads-real-windows; do
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["3ds"]; print(sys.argv[2], r.get("given_state_loaded"))' \
    "$work/$n/results.json" "$n"
done | tee "$out/result.txt"
echo "folders $moved" | tee -a "$out/result.txt"
[[ "$moved" != "here 0,"* && "$moved" == *"elsewhere 0" ]] || { echo "folders of another device are left"; exit 1; }
grep -q "^new-loads-windows True$" "$out/result.txt" && grep -q "^new-loads-own True$" "$out/result.txt" && grep -q "^new-loads-real-windows True$" "$out/result.txt"
