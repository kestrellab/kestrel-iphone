#!/bin/bash
# Build the arcade core (MAME, libretro port) for iPhone (run by .github/workflows/cores.yml on a Mac).
# Only a chosen set of drivers is compiled (MAME's SOURCES= mechanism), so the core stays small and builds in CI.
# MAME's recompilers are not used: NOASM=1 makes MAME use its portable C back end for the CPUs that have a
# recompiler (e.g. the SH-2 in CPS3), which iOS allows because it writes no executable code.
# ROM sets must match this MAME version (0.289). The app never provides ROM or BIOS files.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jobs=${JOBS:-6}
repo=libretro/mame
rev=cbcc82810e126c0fdb6fbae4ecef66bf71ff3dde   # MAME 0.289 plus libretro fixes (2026-12-01)
name=mame_libretro
case "${1:-all}" in
  all|mame|arcade) ;;
  *) echo "Usage: $0 [all]" >&2; exit 2 ;;
esac
# The drivers. Each file brings every game it defines (clones and bootlegs included) and the devices it needs.
sources=$(grep -v '^\s*#' "$root/Tools/arcade/sources.txt" | grep . | paste -sd, -)
src="$root/Vendor/mame"
work="$root/Vendor/build-arcade"
mkdir -p "$work" "$root/Cores"
if [[ ! -d "$src/.git" ]]; then
  git init -q "$src"
  git -C "$src" remote add origin "https://github.com/$repo.git"
fi
if [[ "$(git -C "$src" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$rev" ]]; then
  git -C "$src" cat-file -e "$rev^{commit}" 2>/dev/null || git -C "$src" fetch -q --depth=1 origin "$rev"
  git -C "$src" checkout -q --detach "$rev"
fi
for patch in "$root"/Tools/patches/mame-*.patch; do
  [[ -f "$patch" ]] || continue
  if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$src" apply "$patch"
  fi
done

sdk=$(xcrun --sdk iphoneos --show-sdk-path)
# With ccache installed (the CI job restores its cache), compile through it: MAME takes long to build.
if command -v ccache >/dev/null; then
  mkdir -p "$work/bin"
  for tool in clang clang++; do
    printf '#!/bin/sh
exec ccache %s "$@"
' "$(xcrun -f "$tool")" > "$work/bin/$tool"
    chmod +x "$work/bin/$tool"
  done
  export PATH="$work/bin:$PATH"
  ccache -z >/dev/null || true
fi
triple=arm64-apple-ios18.0
log="$work/iphoneos.log"
echo "Building MAME ($triple), drivers: $sources"
# Command-line values win over Makefile.libretro's own: the target triple carries the OS and minimum version.
# -ffp-contract=off: clang fuses multiply-adds by default on arm64 and the PC's compiler doesn't, so online rooms
# (build text k2) on iPhone, Android and PC compute the same floating-point results.
if ! make -C "$src" -f Makefile.libretro -j"$jobs" platform=ios-arm64 SUBTARGET=arcade "SOURCES=$sources" \
    "ARCHOPTS=-target $triple -isysroot $sdk -arch arm64 -ffp-contract=off" "LIBRETRO_APPLE_ISYSROOT=$sdk" \
    PYTHON_EXECUTABLE=python3 > "$log" 2>&1; then
  grep -n -B2 -A8 'error:' "$log" | head -150 >&2 || true
  tail -60 "$log" >&2
  exit 1
fi
tail -5 "$log"
command -v ccache >/dev/null && ccache -s || true
file=$(find "$src" -maxdepth 4 -name '*_libretro_ios.dylib' -newer "$src/makefile" | head -1)
[[ -f $file ]]
fw="$work/iphoneos/$name.framework"
rm -rf "$work/iphoneos"
mkdir -p "$fw"
cp "$file" "$fw/$name"
install_name_tool -id "@rpath/$name.framework/$name" "$fw/$name"
strip -x "$fw/$name"
xcrun vtool -show-build "$fw/$name" | awk '$1=="platform" && $2=="IOS" {ok=1} END {exit !ok}'
# For the privacy declaration: which required-reason APIs the core imports.
nm -u "$fw/$name" | grep -E '_(f?stat|lstat|statfs|fstatfs|getattrlist|mach_absolute_time|NSUserDefaults|systemUptime)' | sort -u || true
cp "$src/COPYING" "$fw/LICENSE"
echo "https://github.com/$repo/tree/$rev" > "$fw/SOURCE"
cat > "$fw/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.samgoldsteinm.kestrellab.core.mame</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.289</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
</dict></plist>
EOF
out="$name.xcframework"
rm -rf "$work/$out"
# Device slice only: the app is built for iPhone, never for the simulator, and a MAME build takes long enough.
xcodebuild -create-xcframework -framework "$fw" -output "$work/$out"
mkdir -p "$root/Cores/$out"
"$root/Tools/privacy/package-core-manifest.sh" "$work/$out"
rsync -a --delete "$work/$out/" "$root/Cores/$out/"
du -sh "$root/Cores/$out"
