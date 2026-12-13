#!/bin/bash
# Builds the simulator slices of the cores the online test compares (Tools/netplay-test/README.md), at the shared
# revisions of kestrel-android's docs/online-cores.md, with the same patches and make rules as the app's cores
# (Tools/build_core_extra.sh on the cores branches). Usage: build_cores.sh <output folder> [core ...]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(mkdir -p "$1" && cd "$1" && pwd)
shift
cores=("${@:-stella gearcoleco freeintv a5200}")
work=${WORK:-$PWD/build/netplay-cores}
mkdir -p "$work"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
triple=arm64-apple-ios18.0-simulator
cc="$(xcrun -f clang) -target $triple -isysroot $sdk"
cxx="$(xcrun -f clang++) -target $triple -isysroot $sdk"

for core in ${cores[@]}; do
  case $core in
    # The shared build: f8fa2f1f, five commits after the app's fb8838d8 (online-cores.md, section 6).
    stella)     repo=stella-emu/stella;   rev=f8fa2f1f;  dir=src/os/libretro ;;
    gearcoleco) repo=drhelius/Gearcoleco; rev=cc4bea36410d185f97a706f78caf0a96b2d59095; dir=platforms/libretro ;;
    freeintv)   repo=libretro/FreeIntv;   rev=23fdc03330c31dc7c866ef216a74baf25e4095e5; dir=. ;;
    a5200)      repo=libretro/a5200;      rev=40c6f2f1ad4a3145b328d5baaf010fae6c7e752b; dir=. ;;
    bluemsx)    repo=libretro/blueMSX-libretro; rev=75de53a3c851e1e951f09add6b59314cdf06b46b; dir=. ;;
    *) echo "unknown core $core" >&2; exit 2 ;;
  esac
  src="$work/$core"
  rm -rf "$src"
  git clone -q --filter=blob:none "https://github.com/$repo.git" "$src"
  git -C "$src" checkout -q --detach "$rev"
  git -C "$src" submodule update -q --init --depth=1 2>/dev/null || true
  for patch in "$here"/patches/"$core"-*.patch; do
    [[ -f "$patch" ]] && git -C "$src" apply "$patch"
  done
  extra=()
  [[ $core == a5200 ]] && extra=(SHARED=-dynamiclib)
  if [[ $core == gearcoleco || $core == freeintv || $core == a5200 || $core == bluemsx ]]; then
    find "$src" -maxdepth 3 -name 'Makefile*' -exec sed -i '' 's/-miphoneos-version-min=[0-9.]*//g' {} +
  fi
  echo "Building $core at $(git -C "$src" rev-parse HEAD)"
  make -C "$src/$dir" -j"$(sysctl -n hw.ncpu)" platform=ios-arm64 "CC=$cc" "CXX=$cxx" "IOSSDK=$sdk" \
    MINVERSION= IPHONEMINVER= IOS_MIN_VERSION=18.0 ${extra[@]+"${extra[@]}"} > "$work/$core.log" 2>&1 || { tail -40 "$work/$core.log" >&2; exit 1; }
  file=$(ls "$src/$dir"/*_libretro_ios.dylib | head -1)
  cp "$file" "$out/${core}_libretro.dylib"
  codesign -f -s - "$out/${core}_libretro.dylib"
  git -C "$src" rev-parse HEAD > "$out/${core}.revision"
done
ls -l "$out"
