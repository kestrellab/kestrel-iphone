#!/usr/bin/env bash
# Builds the Apple Watch app's cores for watchOS and packages each as Cores/watch_<core>_libretro.xcframework (its own name beside the iPhone's): a device slice with
# arm64_32 (Series 4 to 8, SE) and arm64 (Series 9 and later, Ultra 2) together, and an arm64 simulator slice. The same
# upstream revisions and patches as the iPhone's cores.
#   gambatte:  Game Boy and Game Boy Color (GPL-2), libretro/gambatte-libretro's Makefile.
#   mgba:      Game Boy Advance (MPL-2.0), mGBA 0.10.5's libretro target with its CMake build.
# Usage: Tools/build_core_watch.sh {gambatte|mgba|all}
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jobs=${JOBS:-6}
min=10.0
case "${1:-}" in
  gambatte) url=https://github.com/libretro/gambatte-libretro; rev=b14881d382d251c75dcf465ccc9e0f1e1bb39ca9; license=COPYING; name=watch_gambatte_libretro ;;
  mgba)     url=https://github.com/mgba-emu/mgba; rev=0.10.5; license=LICENSE; name=watch_mgba_libretro ;;
  all)
    for core in gambatte mgba; do "$0" "$core"; done
    exit ;;
  *) echo "Usage: $0 {gambatte|mgba|all}" >&2; exit 2 ;;
esac
core=$1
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
  local sdk=$1 arch=$2 triple=$3 dir="$work/$1-$2" sdkpath
  sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
  mkdir -p "$dir"
  if [[ $core == mgba ]]; then
    cmake -S "$src" -B "$dir" -DCMAKE_SYSTEM_NAME=watchOS -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_ARCHITECTURES="$arch" \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=$min -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
      -DBUILD_LIBRETRO=ON -DBUILD_QT=OFF -DBUILD_SDL=OFF -DBUILD_SHARED=OFF -DBUILD_STATIC=OFF \
      -DBUILD_GL=OFF -DBUILD_GLES2=OFF -DBUILD_GLES3=OFF -DBUILD_TEST=OFF -DBUILD_SUITE=OFF \
      -DBUILD_PERF=OFF -DBUILD_EXAMPLE=OFF -DBUILD_PYTHON=OFF -DBUILD_HEADLESS=OFF -DBUILD_UPDATER=OFF \
      -DUSE_FFMPEG=OFF -DUSE_ZLIB=OFF -DUSE_MINIZIP=OFF -DUSE_PNG=OFF -DUSE_LIBZIP=OFF -DUSE_SQLITE3=OFF \
      -DUSE_ELF=OFF -DUSE_LUA=OFF -DUSE_JSON_C=OFF -DUSE_LZMA=OFF -DUSE_DISCORD_RPC=OFF -DUSE_EPOXY=OFF \
      -DUSE_GDB_STUB=OFF -DUSE_EDITLINE=OFF -DUSE_DEBUGGERS=OFF -DENABLE_SCRIPTING=OFF -DSKIP_GIT=ON >&2
    cmake --build "$dir" --target mgba_libretro --parallel "$jobs" >&2
    find "$dir" -name 'mgba_libretro*.dylib' | head -1
  else
    rsync -a --exclude=.git "$src/" "$dir/source/"
    find "$dir/source" -maxdepth 2 -name 'Makefile*' -exec sed -i '' 's/-miphoneos-version-min=[0-9.]*//g; s/-arch arm64//g' {} +
    local cc="$(xcrun -f clang) -target $triple -isysroot $sdkpath"
    local cxx="$(xcrun -f clang++) -target $triple -isysroot $sdkpath"
    make -C "$dir/source" -f Makefile.libretro -j"$jobs" platform=ios-arm64 "CC=$cc" "CXX=$cxx" "IOSSDK=$sdkpath" \
      MINVERSION= IPHONEMINVER= >&2
    find "$dir/source" -maxdepth 1 \( -name '*_libretro_ios.dylib' -o -name '*_libretro.dylib' \) | head -1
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
<key>CFBundleIdentifier</key><string>com.samgoldsteinm.kestrellab.watchcore.$core</string>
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
