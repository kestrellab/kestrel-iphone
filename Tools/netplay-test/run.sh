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
# The lines to compare: the memory hash where the core gives one, else the state hash (FreeIntv writes pointers into its
# states, so its state hashes differ between processes).
lines() { tail -n +2 "$1" | awk '{print $1, ($3 != "-" ? $3 : $2)}'; }
run() {  # name, core, program, system files (space-separated, or empty), extra runner flags
  local name=$1 core=$2 program=$3 bios=$4 extra=${5:-}
  for mode in halfway plain again; do
    local sys save
    sys=$(mktemp -d) save=$(mktemp -d)
    for file in $bios; do
      # @bluemsx: the machine and database files the app ships beside blueMSX (Cores/bluemsx_assets).
      if [[ $file == @bluemsx ]]; then cp -R "$here/../../Cores/bluemsx_assets/Machines" "$here/../../Cores/bluemsx_assets/Databases" "$sys/"
      else cp "$here/content/$file" "$sys/"; fi
    done
    mkdir -p "$out/dump/$name-$mode"
    local flags=(--dump "$out/dump/$name-$mode")
    [[ $mode == plain ]] && flags+=(--no-halfway)
    for flag in $extra; do flags+=("${flag//\~/ }"); done  # ~ stands for a space inside an option value
    xcrun simctl spawn "$udid" "$PWD/$runner" --core "$cores/${core}_libretro.dylib" --content "$here/content/$program" \
      --kinp "$here/content/recording.kinp" --result "$out/$name-$mode.txt" --system-dir "$sys" --save-dir "$save" \
      -o kestrel_seed=1 -o a5200_bios=internal --timeout 600 ${flags[@]+"${flags[@]}"} > "$out/$name-$mode.log" 2>&1
    if [[ ! -s $out/$name-$mode.txt ]] || grep -q '^error:' "$out/$name-$mode.txt"; then
      echo "::error::$name ($mode) failed"; tail -20 "$out/$name-$mode.log"; status=1
    fi
    rm -rf "$sys" "$save"
  done
  if cmp -s <(lines "$out/$name-halfway.txt") <(lines "$out/$name-plain.txt"); then
    echo "$name: the halfway save and load changed nothing"
  else
    echo "$name: the runs differ after the halfway save and load (first differing line below)"
    diff <(lines "$out/$name-halfway.txt") <(lines "$out/$name-plain.txt") | head -4
  fi
  if cmp -s <(lines "$out/$name-halfway.txt") <(lines "$out/$name-again.txt"); then echo "$name: a second halfway run gave the same"
  else echo "::error::$name: a second halfway run differs"; status=1; fi
  head -3 "$out/$name-halfway.txt"
}
run atari2600 stella atari2600/stir.a26 ""
run colecoVision gearcoleco colecoVision/stir.col colecoVision/colecovision.rom
run intellivision freeintv intellivision/stir.int "intellivision/exec.bin intellivision/grom.bin"
run atari5200 a5200 atari5200/stir.a52 ""
# As Android's host: options the app doesn't set read as nothing, so the core keeps its compiled-in defaults.
run atari5200-given a5200 atari5200/stir.a52 "" --given-options-only
# The app's own Geolith and ClownMDEmu (the workflow copies their simulator slices). Geolith's state holds its clock, set
# from the time of day, so compare its memory lines only (lines() does). ClownMDEmu starts the .iso with its own boot ROM,
# and only from a path: handed the bytes, it loads the disc as a cartridge. Both cores ask for the path, as the app gives.
run neoGeo geolith neoGeo/stir.neo neoGeo/aes.zip "-o geolith_system_type=aes --fullpath"
run segaCD clownmdemu segaCD/stir.iso "" --fullpath
# blueMSX with bluemsx-0001 (no host clock or leftover heap bytes in its states), the clock fixed at 1985-01-01.
run msx bluemsx msx/stir.rom @bluemsx "-o bluemsx_msxtype=Auto -o bluemsx_rtc_source=fixed~epoch"
# PlayStation: a PS-X EXE on the interpreter with the core's own BIOS, the room's two forced options. Compared by memory.
run ps1 pcsx_rearmed ps1/stir.exe "" "-o pcsx_rearmed_drc=disabled -o pcsx_rearmed_bios=HLE --fullpath"
cp "$cores"/*.revision "$out/" 2>/dev/null || true
exit $status
