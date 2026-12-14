#!/usr/bin/env bash
# Builds touchHLE as iDared 32bit ships it (github.com/iDared32bit-emu/iDared32bit, MPL-2.0; old iPhone OS 2-4 apps and
# games) for the iPhone, at its v1.6.0 release (the same revision and patches as Kestrel Lab for Windows and Android).
# The Rust crate as a static library with its bundled SDL2 fork, for the device and the arm64 simulator. Its CPU is an
# interpreter: no JIT. On iOS the guest libraries are built into the library (include_bytes! from dylibs/), so the three
# built from source (build_touchhle_guest_libs.sh, read from build/touchhle-guest) replace the shipped ones first;
# libstdc++.6.0.9 and libgcc_s.1 stay as they are, with their GPL licences, as the owner allowed (2026-12-13).
# Output: build/touchhle-ios (libtouchHLE-ios.a, libtouchHLE-sim.a, fonts, default options, licences, SOURCE.txt).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
repo=iDared32bit-emu/iDared32bit
tag=v1.6.0
rev=343b16d607859b9e35c6f89c49e4ea9bd1e38566
src="$root/build/src-touchhle"
guest="$root/build/touchhle-guest"
out="$root/build/touchhle-ios"
for lib in libz.1.2.3.dylib libsqlite3.dylib libxml2.2.dylib; do
  [[ -s "$guest/$lib" ]] || { echo "$guest/$lib is missing: run build_touchhle_guest_libs.sh first"; exit 1; }
done
rm -rf "$src"
git init -q "$src"
git -C "$src" remote add origin "https://github.com/$repo.git"
git -C "$src" fetch -q --depth=1 origin "$rev"
git -C "$src" -c advice.detachedHead=false checkout -q --detach "$rev"
git -C "$src" submodule update -q --init --depth=1 --recursive
for patch in "$here"/patches/touchhle-*.patch; do git -C "$src" apply --ignore-whitespace "$patch"; done
cp "$guest/libz.1.2.3.dylib" "$guest/libsqlite3.dylib" "$guest/libxml2.2.dylib" "$src/dylibs/"
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
# Build scripts and proc macros run on the Mac.
export CARGO_TARGET_AARCH64_APPLE_DARWIN_LINKER=/usr/bin/ld
export IPHONEOS_DEPLOYMENT_TARGET=17.0
# SDL 2.26's CMakeLists asks for a cmake older than the runner's accepts.
export CMAKE_POLICY_VERSION_MINIMUM=3.5
rm -rf "$out" && mkdir -p "$out/fonts" "$out/licenses"
for pair in "aarch64-apple-ios iphoneos ios" "aarch64-apple-ios-sim iphonesimulator sim"; do
  read -r triple sdk name <<<"$pair"
  (cd "$src" && SDKROOT=$(xcrun --sdk "$sdk" --show-sdk-path) cargo build --release --locked --lib --target "$triple")
  cp "$src/target/$triple/release/libtouchHLE.a" "$out/libtouchHLE-$name.a"
done
cp "$src/touchHLE_default_options.txt" "$src/OPTIONS_HELP.txt" "$out/"
cp "$src/fonts/"* "$out/fonts/"
cp "$src/dylibs/COPYING.libstdcxx" "$src/dylibs/COPYING.libgcc" "$src/dylibs/README.md" "$guest/"COPYING.* "$out/licenses/"
cp "$src/LICENSE" "$out/LICENSE.txt"
cp "$src/src/licenses/"* "$out/licenses/" 2>/dev/null || true
cat > "$out/SOURCE.txt" <<TXT
touchHLE as iDared 32bit $tag ships it: https://github.com/$repo/tree/$rev
MPL-2.0 (LICENSE.txt). touchHLE (c) touchHLE project contributors; iDared 32bit (c) iDared 32bit project contributors.
Kestrel Lab's changes: Tools/patches/touchhle-*.patch in https://github.com/kestrellab/kestrel-iphone
Guest libraries built here: $(cat "$guest/SOURCE.txt" | tr '\n' ' ')
libstdc++.6.0.9 and libgcc_s.1: Apple's iPhoneOS 4.0 SDK, GPL v2 or later (licenses/COPYING.libstdcxx, COPYING.libgcc).
Their source (Apple libstdcxx-39, gcc-5664): https://github.com/kestrellab/kestrel-third-party-source/releases/tag/touchhle-guest-libs
The iDared 32bit name, logo and icon are not used.
TXT
ls -la "$out"
