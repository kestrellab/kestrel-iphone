#!/usr/bin/env bash
# Builds the Apple Watch app's cores for watchOS and packages each as Cores/watch_<core>_libretro.xcframework (its own name beside the iPhone's): a device slice with
# arm64_32 (Series 4 to 8, SE) and arm64 (Series 9 and later, Ultra 2) together, and an arm64 simulator slice. The same
# upstream revisions and patches as the iPhone's cores.
#   gambatte:   Game Boy and Game Boy Color (GPL-2).
#   mgba:       Game Boy Advance (MPL-2.0), mGBA 0.10.5's libretro target with its CMake build.
#   fceumm:     NES (GPL-2).
#   gearsystem: Master System, Game Gear and SG-1000 (GPL-3).
#   pce_fast:   PC Engine / TurboGrafx-16 HuCards (GPL-2).
#   ngp:        Neo Geo Pocket and Color (GPL-2).
#   wswan:      WonderSwan and Color (GPL-2).
#   handy:      Atari Lynx (zlib).
#   pokemini:   Pokémon mini (GPL-3).
# Usage: Tools/build_core_watch.sh {<core>|all}
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jobs=${JOBS:-6}
min=10.0
all="gambatte mgba fceumm gearsystem pce_fast ngp wswan handy pokemini"
dir=.; makefile=Makefile
case "${1:-}" in
  gambatte)   url=https://github.com/libretro/gambatte-libretro;       rev=b14881d382d251c75dcf465ccc9e0f1e1bb39ca9; license=COPYING; makefile=Makefile.libretro ;;
  mgba)       url=https://github.com/mgba-emu/mgba;                    rev=0.10.5; license=LICENSE ;;
  fceumm)     url=https://github.com/libretro/libretro-fceumm;         rev=fb919fb6fa881aaa6279b765d480220579e5c606; license=Copying; makefile=Makefile.libretro ;;
  gearsystem) url=https://github.com/drhelius/Gearsystem;              rev=82c7ed2319afab047633a9df4a72b18ac03fe1df; license=LICENSE; dir=platforms/libretro ;;
  pce_fast)   url=https://github.com/libretro/beetle-pce-fast-libretro; rev=2e08e70fdb558ad865b738d48ffab5b03c4716e7; license=COPYING ;;
  ngp)        url=https://github.com/libretro/beetle-ngp-libretro;     rev=a50d5ac288a81f2104ddf43195a4efdd15c72227; license=COPYING ;;
  wswan)      url=https://github.com/libretro/beetle-wswan-libretro;   rev=4b01295838ea89e3f1355bbe4cb5cf98aa6108cd; license=COPYING ;;
  handy)      url=https://github.com/libretro/libretro-handy;          rev=bc55d462f0b2d6b073ea93dc552ebd73cec60fd1; license=lynx/license.txt ;;
  pokemini)   url=https://github.com/libretro/PokeMini;                rev=132111b76343559860532a1ccc094f93f1ed5650; license=LICENSE; makefile=Makefile.libretro ;;
  all)
    failed=()
    for core in $all; do "$0" "$core" || failed+=("$core"); done
    if (( ${#failed[@]} )); then echo "Failed: ${failed[*]}" >&2; exit 1; fi
    exit ;;
  *) echo "Usage: $0 {${all// /|}|all}" >&2; exit 2 ;;
esac
core=$1
name=watch_${core}_libretro
src="$root/Vendor/watch-src-$core"
work="$root/Vendor/build-watch-$core"
rm -rf "$work"
mkdir -p "$work" "$root/Cores"
if [[ ! -d "$src/.git" ]]; then
  git init -q "$src"
  git -C "$src" remote add origin "$url.git"
fi
git -C "$src" fetch -q --depth=1 origin "$rev"
git -C "$src" checkout -q --detach FETCH_HEAD
for patch in "$root"/Tools/patches/"$core"-*.patch; do
  [[ -f "$patch" ]] || continue
  git -C "$src" apply --reverse --check "$patch" 2>/dev/null || git -C "$src" apply "$patch"
done

# One build per architecture: <sdk> <arch> <triple>. Prints the built dylib's path.
build_arch() {
  local sdk=$1 arch=$2 triple=$3 out="$work/$1-$2" sdkpath
  sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
  mkdir -p "$out"
  if [[ $core == mgba ]]; then
    cmake -S "$src" -B "$out" -DCMAKE_SYSTEM_NAME=watchOS -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_ARCHITECTURES="$arch" \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=$min -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
      -DBUILD_LIBRETRO=ON -DBUILD_QT=OFF -DBUILD_SDL=OFF -DBUILD_SHARED=OFF -DBUILD_STATIC=OFF \
      -DBUILD_GL=OFF -DBUILD_GLES2=OFF -DBUILD_GLES3=OFF -DBUILD_TEST=OFF -DBUILD_SUITE=OFF \
      -DBUILD_PERF=OFF -DBUILD_EXAMPLE=OFF -DBUILD_PYTHON=OFF -DBUILD_HEADLESS=OFF -DBUILD_UPDATER=OFF \
      -DUSE_FFMPEG=OFF -DUSE_ZLIB=OFF -DUSE_MINIZIP=OFF -DUSE_PNG=OFF -DUSE_LIBZIP=OFF -DUSE_SQLITE3=OFF \
      -DUSE_ELF=OFF -DUSE_LUA=OFF -DUSE_JSON_C=OFF -DUSE_LZMA=OFF -DUSE_DISCORD_RPC=OFF -DUSE_EPOXY=OFF \
      -DUSE_GDB_STUB=OFF -DUSE_EDITLINE=OFF -DUSE_DEBUGGERS=OFF -DENABLE_SCRIPTING=OFF -DSKIP_GIT=ON >&2
    cmake --build "$out" --target mgba_libretro --parallel "$jobs" >&2
    find "$out" -name 'mgba_libretro*.dylib' | head -1
  else
    rsync -a --exclude=.git "$src/" "$out/source/"
    # The makefiles' iOS rules add an arch and an iOS minimum; the target triple carries both for the watch.
    find "$out/source" -maxdepth 4 -name 'Makefile*' -exec sed -i '' 's/-miphoneos-version-min=[0-9.]*//g; s/-arch arm64//g' {} +
    # A bundled zlib 1.2.11 (Beetle PCE Fast's) redefines fdopen on Apple systems, which current SDK headers reject.
    find "$out/source" -path '*zlib*' -name zutil.h -exec sed -i '' '/define fdopen(fd,mode) NULL/d' {} +
    local cc="$(xcrun -f clang) -target $triple -isysroot $sdkpath"
    local cxx="$(xcrun -f clang++) -target $triple -isysroot $sdkpath"
    make -C "$out/source/$dir" -f "$makefile" -j"$jobs" platform=ios-arm64 "CC=$cc" "CXX=$cxx" "IOSSDK=$sdkpath" \
      MINVERSION= IPHONEMINVER= IOS_MIN_VERSION= >&2
    find "$out/source/$dir" -maxdepth 1 \( -name '*_libretro_ios.dylib' -o -name '*_libretro.dylib' \) | head -1
  fi
}

# A framework from one or more architectures' dylibs: <slice folder> <platform name for vtool> <dylib>...
package() {
  local slice=$1 platform=$2; shift 2
  local fw="$slice/$name.framework"
  mkdir -p "$fw"
  lipo -create "$@" -output "$fw/$name"
  install_name_tool -id "@rpath/$name.framework/$name" "$fw/$name"
  strip -x "$fw/$name"
  xcrun vtool -show-build "$fw/$name" | awk -v expected="$platform" '$1=="platform" && $2==expected {ok=1} END {exit !ok}'
  cp "$src/$license" "$fw/LICENSE"
  echo "$url/tree/$rev" > "$fw/SOURCE"
  cat > "$fw/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.samgoldsteinm.kestrellab.watchcore.${core//_/-}</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>$min</string>
</dict></plist>
EOF
}

echo "Building $core for watchOS"
a32=$(build_arch watchos arm64_32 arm64_32-apple-watchos$min)
a64=$(build_arch watchos arm64 arm64-apple-watchos$min)
sim=$(build_arch watchsimulator arm64 arm64-apple-watchos$min-simulator)
[[ -f $a32 && -f $a64 && -f $sim ]]
package "$work/watchos" WATCHOS "$a32" "$a64"
package "$work/watchsimulator" WATCHOSSIMULATOR "$sim"
lipo -info "$work/watchos/$name.framework/$name"
out="$name.xcframework"
xcodebuild -create-xcframework -framework "$work/watchos/$name.framework" \
  -framework "$work/watchsimulator/$name.framework" -output "$work/$out"
"$root/Tools/privacy/package-core-manifest.sh" "$work/$out"
mkdir -p "$root/Cores/$out"
rsync -a --delete "$work/$out/" "$root/Cores/$out/"
du -sh "$root/Cores/$out"
