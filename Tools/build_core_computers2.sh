#!/bin/bash
# Build the second set of home computer cores for iPhone and the arm64 simulator (run by .github/workflows/cores.yml).
# Each is an interpreter (no recompiler, which iOS doesn't allow).
#   fuse:        Fuse, ZX Spectrum 16K/48K/128K/+2/+2A/+3 and clones (GPL-3). Amstrad's Spectrum ROMs are built in: Amstrad
#                allows them to be shared, not sold (fuse/roms/README.copyright).
#   cap32:       Caprice32, Amstrad CPC 464/664/6128/6128+ (GPL-2). Amstrad's CPC ROMs are built in (same permission).
#   atari800:    Atari800, Atari 400/800/XL/XE/5200 (GPL-2). The player's own OS and BASIC ROMs when there are; otherwise
#                the built-in AltirraOS and Altirra BASIC (Avery Lee, all-permissive licence).
#   hatari:      Hatari, Atari ST/STE/TT/Falcon (GPL-2). Built without the IPF library (not free software). The app
#                gives it EmuTOS (GPL-2) as tos.img unless the player added a TOS of their own.
#   vice_xvic, vice_x128, vice_xplus4, vice_xpet: VICE, Commodore VIC-20, C128, Plus/4 and PET (GPL-2). Built with no
#                Commodore ROMs inside (patches vice-0002 and vice-0003): the player's own come from system/vice/<machine>.
#   81:          EightyOne, Sinclair ZX81 (GPL-3). The ZX81 ROM (Amstrad, same permission) is built in.
#   minivmac:    Mini vMac, Macintosh II (GPL-2). Needs the player's own MacII.ROM.
#   x1:          X millennium, Sharp X1 (BSD-3). Needs the player's own IPL ROM (system/xmil).
#   np2kai:      Neko Project II kai, NEC PC-9801 (MIT, with GPL parts). Built without fmgen (its licence forbids
#                commercial use) and without the GPL MAME FM code (the BSD ymfm is used): patch np2kai-0001. Needs the
#                player's own BIOS (system/np2kai).
#   applewin:    AppleWin, Apple II/II+/IIe (GPL-2). Built with only AppleWin's own firmware inside (patch applewin-0001):
#                patch applewin-0002 lets it start where its build folder is missing (every phone: it refused every game).
#                Apple's ROMs come from the player's files in system/applewin.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jobs=${JOBS:-6}
all="fuse cap32 atari800 hatari vice_xvic vice_x128 vice_xplus4 vice_xpet 81 minivmac x1 np2kai applewin"
makefile=Makefile
patchset=${1:-}
cmake=
extra_make_args=()
# repo, commit, folder with the libretro Makefile, licence file (paths inside the repo)
case "${1:-}" in
  fuse)      repo=libretro/fuse-libretro;      rev=17dc5532aa29448a764a922a1b99f57d5e308dde; dir=.;   license=LICENSE; makefile=Makefile.libretro ;;
  cap32)     repo=libretro/libretro-cap32;     rev=06ad0da5d003ab8f2359300ebce4cf31d4c55b6e; dir=.;   license=cap32/COPYING.txt ;;
  atari800)  repo=libretro/libretro-atari800;  rev=87ed799f7c7f4366f4253169a1cddc7efb9ab80d; dir=.;   license=atari800/COPYING ;;
  hatari)    repo=libretro/hatari;             rev=97182f74909036b99ac898f9fc6b6f420a6a7941; dir=.;   license=gpl.txt; cmake=hatari_libretro ;;
  vice_xvic|vice_x128|vice_xplus4|vice_xpet)
             repo=libretro/vice-libretro;      rev=9dba3735d988a857a596cabcc0281ad20bcc90e4; dir=.;   license=COPYING
             patchset=vice; extra_make_args=(EMUTYPE="${1#vice_}") ;;
  81)        repo=libretro/81-libretro;        rev=fa7094910d040baa5fd8b11dbf6a1a618330ecd9; dir=.;   license=LICENSE; makefile=Makefile.libretro ;;
  minivmac)  repo=libretro/libretro-minivmac;  rev=babdf7b53d361a7225858b68a8a64efe8b06f5e5; dir=.;   license=minivmac/COPYING.txt ;;
  x1)        repo=libretro/xmil-libretro;      rev=3106aa54ffb244cca4019a6e95dacaa698781bc3; dir=libretro; license=LICENSE; makefile=Makefile.libretro ;;
  np2kai)    repo=libretro/NP2kai;             rev=1ea561cd7fd62b33f4e7b3f1c2e30fc3e6089f28; dir=sdl; license=LICENSE; makefile=Makefile.libretro
             extra_make_args=(SUPPORT_ASYNC_CPU=0 SUPPORT_NET=0) ;;
  applewin)  repo=audetto/AppleWin;            rev=6e6df2cb7503af105422a01cfa08a0ebc48486a3; dir=.;   license=LICENSE; cmake=applewin_libretro ;;
  all|computers2)
    failed=()
    for core in $all; do "$0" "$core" || failed+=("$core"); done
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
# A fresh tree each time: the VICE machines share one checkout.
git -C "$src" checkout -q --force --detach "$rev"
git -C "$src" clean -qfdx
git -C "$src" submodule update -q --init --depth=1 2>/dev/null || true
for patch in "$root"/Tools/patches/"$patchset"-*.patch; do
  [[ -f "$patch" ]] || continue
  git -C "$src" apply "$patch"
done

build_slice() {
  local sdk=$1 triple=$2 slice="$work/$1" sdkpath file
  sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
  mkdir -p "$slice/source"
  # The makefiles write objects beside their sources. Keep the two targets independent.
  rsync -a --delete --exclude=.git "$src/" "$slice/source/"
  # A bundled zlib that redefines fdopen on Apple systems, which current SDK headers reject.
  find "$slice/source" -path '*zlib*' -name zutil.h -exec sed -i '' '/define fdopen(fd,mode) NULL/d' {} +
  local cc="$(xcrun -f clang) -target $triple -isysroot $sdkpath"
  local cxx="$(xcrun -f clang++) -target $triple -isysroot $sdkpath"
  if [[ -n $cmake ]]; then
    cmake -S "$slice/source" -B "$slice/cmake" -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdkpath" -DCMAKE_OSX_ARCHITECTURES=arm64 \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_C_FLAGS="-target $triple" -DCMAKE_CXX_FLAGS="-target $triple" \
      -DCMAKE_C_COMPILER="$(xcrun -f clang)" -DCMAKE_CXX_COMPILER="$(xcrun -f clang++)" \
      -DENABLE_LIBRETRO=ON -DENABLE_HATARI=OFF -DENABLE_TOOLS=OFF -DCMAKE_DISABLE_FIND_PACKAGE_CapsImage=ON \
      -DCMAKE_DISABLE_FIND_PACKAGE_SDL2=ON -DCMAKE_DISABLE_FIND_PACKAGE_PNG=ON -DCMAKE_DISABLE_FIND_PACKAGE_Readline=ON \
      -DBUILD_LIBRETRO=ON -DBUILD_APPLEN=OFF -DBUILD_QAPPLE=OFF -DBUILD_SA2=OFF -DENABLE_NETWORKING=OFF
    cmake --build "$slice/cmake" --target "$cmake" -j"$jobs"
    file=$(find "$slice/cmake" -name "${cmake}.dylib" | head -1)
    [[ -f $file ]]
    cp "$file" "$slice/${cmake}_ios.dylib"
    file="$slice/${cmake}_ios.dylib"
  else
    # Command-line values win over the makefiles' own: the target triple carries the OS and minimum version.
    make -C "$slice/source/$dir" -f "$makefile" -j"$jobs" platform=ios-arm64 "CC=$cc" "CXX=$cxx" "CC_AS=$cc" "IOSSDK=$sdkpath" \
      MINVERSION= IPHONEMINVER= IOS_MIN_VERSION=18.0 ${extra_make_args[@]+"${extra_make_args[@]}"}
    file=$(ls "$slice/source/$dir"/*_libretro_ios.dylib | head -1)
  fi
  [[ -f $file ]]
  local name; name=$(basename "$file" _ios.dylib)
  # One framework per VICE machine.
  [[ $core == vice_* ]] && name=${core}_libretro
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
  # For the privacy manifest review: the required-reason APIs the core imports (stat family, disk space, boot time).
  echo "Imported required-reason APIs ($sdk):"
  nm -u "$fw/$name" | grep -E '^_(stat|fstat|lstat|fstatat|getattrlist|getattrlistbulk|fgetattrlist|statfs|fstatfs|statvfs|fstatvfs|getattrlistat|mach_absolute_time|clock_gettime|clock_gettime_nsec_np)($|[$])' | tr '\n' ' ' || true
  echo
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
  wait "$pid" || { tail -60 "$work/$sdk.log" >&2; exit 1; }
  grep -A1 "Imported required-reason" "$work/$sdk.log" || true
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
