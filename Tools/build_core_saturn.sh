#!/bin/bash
# Build the Sega Saturn cores for iPhone and the arm64 simulator (run by .github/workflows/cores.yml on a Mac).
#   beetle_saturn: Beetle Saturn (Mednafen), the accurate one. Needs the player's own Saturn BIOS.
#   yabause:       Yabause, lighter, with a built-in stand-in BIOS, for players without one.
# Both are interpreters; neither uses a recompiler, which iOS doesn't allow.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jobs=${JOBS:-6}
case "${1:-}" in
  beetle_saturn) repo=libretro/beetle-saturn-libretro; rev=673f3e5bd5f410bb8a824f27fb591c904e365fcf; name=mednafen_saturn_libretro ;;
  yabause)       repo=libretro/yabause; rev=8926b0c6c347f8c5c755911ddb0ac695420ffbf8; name=yabause_libretro ;;
  all) for core in beetle_saturn yabause; do "$0" "$core"; done; exit ;;
  *) echo "Usage: $0 {beetle_saturn|yabause|all}" >&2; exit 2 ;;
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
for patch in "$root"/Tools/patches/"$core"-*.patch; do
  [[ -f "$patch" ]] || continue
  if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$src" apply "$patch"
  fi
done

build_slice() {
  local sdk=$1 triple=$2 slice="$work/$1" sdkpath file license
  sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
  mkdir -p "$slice/source"
  # The makefiles write objects beside their sources. Keep the two targets independent.
  rsync -a --exclude=.git "$src/" "$slice/source/"
  local cc="$(xcrun -f clang) -target $triple -isysroot $sdkpath"
  local cxx="$(xcrun -f clang++) -target $triple -isysroot $sdkpath"
  # Command-line values win over the makefiles' own: the target triple carries the OS and minimum version.
  local -a args=("CC=$cc" "CXX=$cxx" "IOSSDK=$sdkpath" "MINVERSION=" "IPHONEMINVER=")
  case "$core" in
    beetle_saturn)
      # Online rooms: no fused multiply-adds (clang fuses on arm64 unless told not to; the PC's build doesn't), so the
      # same frames come out on every device. Room build label k2 (Texel/Emulation/Netplay/PCNetplay.swift).
      make -C "$slice/source" -j"$jobs" platform=ios-arm64 HAVE_OPENGL=0 HAVE_CDROM=0 "${args[@]}" \
        "CC=$cc -ffp-contract=off" "CXX=$cxx -ffp-contract=off"
      file="$slice/source/mednafen_saturn_libretro_ios.dylib"
      license=COPYING ;;
    yabause)
      # Its bundled zlib 1.2.11 redefines fdopen on Apple systems, which current SDK headers reject. Drop that line.
      find "$slice/source" -path '*zlib*' -name zutil.h -exec sed -i '' '/define fdopen(fd,mode) NULL/d' {} +
      make -C "$slice/source/yabause/src/libretro" -j"$jobs" platform=ios-arm64 HAVE_SSE=0 "CC_AS=$cc" "${args[@]}"
      file="$slice/source/yabause/src/libretro/yabause_libretro_ios.dylib"
      license=yabause/COPYING ;;
  esac
  local fw="$slice/$name.framework" platform=IOS
  [[ $sdk == iphoneos ]] || platform=IOSSIMULATOR
  mkdir -p "$fw"
  cp "$file" "$fw/$name"
  install_name_tool -id "@rpath/$name.framework/$name" "$fw/$name"
  echo "Fused multiply-add instructions left in $name ($sdk): $(xcrun otool -tv "$fw/$name" | grep -cE '[[:space:]](fn?m(add|sub)|fml[as])[[:space:]]' || true)" >&2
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
  echo "Building $name ($sdk)"
  (set -e; build_slice "$sdk" "$triple") > "$work/$sdk.log" 2>&1 &
  pid=$!
  wait "$pid" || { tail -40 "$work/$sdk.log" >&2; exit 1; }
done
grep -h "Fused multiply-add" "$work"/iphoneos.log "$work"/iphonesimulator.log || true
out="$name.xcframework"
rm -rf "$work/$out" 2>/dev/null
xcodebuild -create-xcframework -framework "$work/iphoneos/$name.framework" \
  -framework "$work/iphonesimulator/$name.framework" -output "$work/$out"
mkdir -p "$root/Cores/$out"
"$root/Tools/privacy/package-core-manifest.sh" "$work/$out"
rsync -a --delete "$work/$out/" "$root/Cores/$out/"
du -sh "$root/Cores/$out"
