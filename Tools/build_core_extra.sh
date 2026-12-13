#!/bin/bash
# Build the cores for the extra consoles for iPhone and the arm64 simulator (run by .github/workflows/cores.yml).
#   gearsystem: Master System, Game Gear and SG-1000 (GPL-3).
#   pce_fast:   Beetle PCE Fast, PC Engine / TurboGrafx-16 and its CD (GPL-2). The CD needs the player's own BIOS.
#   ngp:        Beetle NeoPop, Neo Geo Pocket and Color (GPL-2).
#   wswan:      Beetle Cygne, WonderSwan and Color (GPL-2).
#   handy:      Handy, Atari Lynx (zlib licence). Needs the player's own lynxboot.img.
#   stella:     Stella, Atari 2600 (GPL-2).
#   vb:         Beetle VB, Virtual Boy (GPL-2).
#   geolith:    Geolith, Neo Geo AES/MVS (.neo cartridges) and Neo Geo CD (BSD-3). Needs the player's own BIOS zips.
#   virtualjaguar: Virtual Jaguar, Atari Jaguar cartridges (GPL-3). Boots without a BIOS (its HLE BIOS); release v3.9.1.
#   prosystem:  ProSystem, Atari 7800 (GPL-2; its BupChip sound library is zlib). The 7800 BIOS is optional.
#   a5200:      a5200 (atari800-based), Atari 5200 (GPL-2). Has Altirra's free 5200 OS built in; 5200.rom optional.
#   gearcoleco: Gearcoleco, ColecoVision (GPL-3); release 1.8.2. Needs the player's own colecovision.rom.
#   freeintv:   FreeIntv, Intellivision (GPL-2 or later). Needs the player's own exec.bin and grom.bin.
#   pcfx:       Beetle PC-FX, NEC PC-FX discs (GPL-2). Needs the player's own pcfx.rom.
#   pokemini:   PokeMini, Pokemon Mini (GPL-3). Has its own free BIOS; bios.min optional.
# All are interpreters; none uses a recompiler, which iOS doesn't allow.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jobs=${JOBS:-6}
consoles2="prosystem a5200 gearcoleco freeintv pcfx pokemini"
# The four whose builds match Android and Windows for online play (kestrel-android docs/online-cores.md, patch set k1).
online2="stella a5200 gearcoleco freeintv"
all="gearsystem pce_fast ngp wswan handy stella vb geolith virtualjaguar $consoles2"
# repo, commit, folder with the libretro Makefile, licence file (paths inside the repo)
case "${1:-}" in
  gearsystem) repo=drhelius/Gearsystem;                rev=82c7ed2319afab047633a9df4a72b18ac03fe1df; dir=platforms/libretro; license=LICENSE ;;
  pce_fast)   repo=libretro/beetle-pce-fast-libretro;  rev=2e08e70fdb558ad865b738d48ffab5b03c4716e7; dir=.;                 license=COPYING ;;
  ngp)        repo=libretro/beetle-ngp-libretro;       rev=a50d5ac288a81f2104ddf43195a4efdd15c72227; dir=.;                 license=COPYING ;;
  wswan)      repo=libretro/beetle-wswan-libretro;     rev=4b01295838ea89e3f1355bbe4cb5cf98aa6108cd; dir=.;                 license=COPYING ;;
  handy)      repo=libretro/libretro-handy;            rev=bc55d462f0b2d6b073ea93dc552ebd73cec60fd1; dir=.;                 license=lynx/license.txt ;;
  stella)     repo=stella-emu/stella;                  rev=f8fa2f1f10d4495a2fee99ca7a2eb2bf92c247af; dir=src/os/libretro;   license=License.txt ;;
  vb)         repo=libretro/beetle-vb-libretro;        rev=3d8052cfee21bf3987545edc684c37f150155d4f; dir=.;                 license=COPYING ;;
  geolith)    repo=libretro/geolith-libretro;          rev=b165a0dfbfcb3b048f6da3f61cbeab2cc57f9a43; dir=libretro;          license=LICENSE ;;
  virtualjaguar) repo=libretro/virtualjaguar-libretro; rev=aaf09407217ce9e3b0f68108ea6af33665a31a08; dir=.;                 license=LICENSE ;;
  prosystem)  repo=libretro/prosystem-libretro;       rev=8a88014287c7a01cd568067e5a557d0a2b2a051f; dir=.;                 license=License.txt ;;
  a5200)      repo=libretro/a5200;                     rev=40c6f2f1ad4a3145b328d5baaf010fae6c7e752b; dir=.;                 license=License.txt ;;
  gearcoleco) repo=drhelius/Gearcoleco;                rev=cc4bea36410d185f97a706f78caf0a96b2d59095; dir=platforms/libretro; license=LICENSE ;;
  freeintv)   repo=libretro/FreeIntv;                  rev=23fdc03330c31dc7c866ef216a74baf25e4095e5; dir=.;                 license=LICENSE ;;
  pcfx)       repo=libretro/beetle-pcfx-libretro;      rev=c1650bad5fbdcc3c3ccd45e29e3983e1ccf16cff; dir=.;                 license=COPYING ;;
  pokemini)   repo=libretro/PokeMini;                  rev=132111b76343559860532a1ccc094f93f1ed5650; dir=.;                 license=LICENSE ;;
  all|consoles2|online2)
    failed=()
    list=$all; [[ $1 == consoles2 ]] && list=$consoles2; [[ $1 == online2 ]] && list=$online2
    for core in $list; do "$0" "$core" || failed+=("$core"); done
    if (( ${#failed[@]} )); then echo "Failed: ${failed[*]}" >&2; exit 1; fi
    exit ;;
  *) echo "Usage: $0 {${all// /|}|all}" >&2; exit 2 ;;
esac
core=$1
src="$root/Vendor/${repo##*/}"
work="$root/Vendor/build-$core"
mkdir -p "$work" "$root/Cores"
if [[ ! -d "$src/.git" ]]; then
  git init -q "$src"
  git -C "$src" remote add origin "https://github.com/$repo.git"
fi
if ! git -C "$src" cat-file -e "$rev^{commit}" 2>/dev/null; then
  git -C "$src" fetch -q --depth=1 origin "$rev"
fi
git -C "$src" checkout -q --detach "$rev"
git -C "$src" submodule update -q --init --depth=1 2>/dev/null || true
for patch in "$root"/Tools/patches/"$core"-*.patch; do
  [[ -f "$patch" ]] || continue
  if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$src" apply "$patch"
  fi
done

# Per-core make arguments. Geolith's iOS rule appends -miphoneos-version-min=8.0 to SHARED, which clashes with the
# simulator triple; the triple already carries the OS version.
extra_make_args=()
case $core in
  geolith|prosystem|a5200) extra_make_args=(SHARED=-dynamiclib) ;;
  pokemini) extra_make_args=(-f Makefile.libretro) ;;
esac

build_slice() {
  local sdk=$1 triple=$2 slice="$work/$1" sdkpath file
  sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
  mkdir -p "$slice/source"
  # The makefiles write objects beside their sources. Keep the two targets independent.
  rsync -a --exclude=.git "$src/" "$slice/source/"
  # A bundled zlib 1.2.11 (Beetle PCE Fast's) redefines fdopen on Apple systems, which current SDK headers reject.
  find "$slice/source" -path '*zlib*' -name zutil.h -exec sed -i '' '/define fdopen(fd,mode) NULL/d' {} +
  # Old makefiles add -miphoneos-version-min=5.0/8.0 to CFLAGS or SHARED; the triple already sets the version.
  case $core in
    prosystem|a5200|gearcoleco|freeintv|pcfx|pokemini)
      find "$slice/source" -maxdepth 3 -name 'Makefile*' -exec sed -i '' 's/-miphoneos-version-min=[0-9.]*//g' {} + ;;
  esac
  local cc="$(xcrun -f clang) -target $triple -isysroot $sdkpath"
  local cxx="$(xcrun -f clang++) -target $triple -isysroot $sdkpath"
  # Command-line values win over the makefiles' own: the target triple carries the OS and minimum version.
  make -C "$slice/source/$dir" -j"$jobs" platform=ios-arm64 "CC=$cc" "CXX=$cxx" "IOSSDK=$sdkpath" \
    MINVERSION= IPHONEMINVER= IOS_MIN_VERSION=18.0 ${extra_make_args[@]+"${extra_make_args[@]}"}
  file=$(ls "$slice/source/$dir"/*_libretro_ios.dylib | head -1)
  [[ -f $file ]]
  local name; name=$(basename "$file" _ios.dylib)
  echo "$name" > "$slice/name"
  local fw="$slice/$name.framework" platform=IOS
  [[ $sdk == iphoneos ]] || platform=IOSSIMULATOR
  rm -rf "$fw"
  mkdir -p "$fw"
  cp "$file" "$fw/$name"
  install_name_tool -id "@rpath/$name.framework/$name" "$fw/$name"
  strip -x "$fw/$name"
  xcrun vtool -show-build "$fw/$name" | awk -v expected="$platform" '$1=="platform" && $2==expected {ok=1} END {exit !ok}'
  cp "$src/$license" "$fw/LICENSE"
  echo "https://github.com/$repo/tree/$rev" > "$fw/SOURCE"
  cat > "$fw/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.samgoldsteinm.kestrellab.core.${core//_/-}</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
</dict></plist>
EOF
}

for sdk in iphoneos iphonesimulator; do
  triple=arm64-apple-ios18.0
  [[ $sdk == iphoneos ]] || triple+=-simulator
  echo "Building $core ($sdk)"
  (set -e; build_slice "$sdk" "$triple") > "$work/$sdk.log" 2>&1 &
  pid=$!
  wait "$pid" || { tail -40 "$work/$sdk.log" >&2; exit 1; }
done
name=$(cat "$work/iphoneos/name")
out="$name.xcframework"
rm -rf "$work/$out" 2>/dev/null
xcodebuild -create-xcframework -framework "$work/iphoneos/$name.framework" \
  -framework "$work/iphonesimulator/$name.framework" -output "$work/$out"
mkdir -p "$root/Cores/$out"
"$root/Tools/privacy/package-core-manifest.sh" "$work/$out"
rsync -a --delete "$work/$out/" "$root/Cores/$out/"
du -sh "$root/Cores/$out"
