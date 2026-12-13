#!/bin/bash
# Runs each test program twice on the booted simulator: once saving and loading the state halfway (the result to
# compare with the other apps), once without (to see whether that changes anything). Fails if any run fails.
# Usage: run.sh <simulator udid> <cores folder> <boot_runner> <results folder>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
udid=$1 cores=$(cd "$2" && pwd) runner=$3 out=$4
mkdir -p "$out"
out=$(cd "$out" && pwd)
status=0
run() {  # name, core, program, system folder with its BIOS (or empty)
  local name=$1 core=$2 program=$3 bios=$4
  for mode in halfway plain again; do
    local sys save
    sys=$(mktemp -d) save=$(mktemp -d)
    [[ -n $bios ]] && cp "$here/content/$bios" "$sys/"
    mkdir -p "$out/dump/$name-$mode"
    local flags=(--dump "$out/dump/$name-$mode")
    [[ $mode == plain ]] && flags+=(--no-halfway)
    xcrun simctl spawn "$udid" "$PWD/$runner" --core "$cores/${core}_libretro.dylib" --content "$here/content/$program" \
      --kinp "$here/content/recording.kinp" --result "$out/$name-$mode.txt" --system-dir "$sys" --save-dir "$save" \
      -o kestrel_seed=1 --timeout 600 ${flags[@]+"${flags[@]}"} > "$out/$name-$mode.log" 2>&1
    if [[ ! -s $out/$name-$mode.txt ]] || grep -q '^error:' "$out/$name-$mode.txt"; then
      echo "::error::$name ($mode) failed"; tail -20 "$out/$name-$mode.log"; status=1
    fi
    rm -rf "$sys" "$save"
  done
  if cmp -s <(tail -n +2 "$out/$name-halfway.txt") <(tail -n +2 "$out/$name-plain.txt"); then
    echo "$name: the halfway save and load changed nothing"
  else
    echo "$name: the runs differ after the halfway save and load (first differing line below)"
    diff <(tail -n +2 "$out/$name-halfway.txt") <(tail -n +2 "$out/$name-plain.txt") | head -4
  fi
  if cmp -s "$out/$name-halfway.txt" "$out/$name-again.txt"; then echo "$name: a second halfway run gave the same"
  else echo "::error::$name: a second halfway run differs"; status=1; fi
  head -3 "$out/$name-halfway.txt"
}
run atari2600 stella atari2600/stir.a26 ""
run colecoVision gearcoleco colecoVision/stir.col colecoVision/colecovision.rom
cp "$cores"/*.revision "$out/" 2>/dev/null || true
exit $status
