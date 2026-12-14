#!/usr/bin/env bash
# Builds three of the five libraries that touchHLE's emulated CPU runs beside an old iPhone game (zlib, SQLite 3.6.10,
# libxml2), from source at pinned revisions with iDared 32bit's build files and touchHLE's common-3.0 SDK (an iPhone OS
# 3.0 sysroot and linker made from open-source code; a build tool, nothing of it is shipped). They are 32-bit ARM
# Mach-O files. Runs on Linux with the system's clang.
# The other two, libstdc++ and libgcc_s, can't practically be rebuilt (Apple's 2010 GCC); build_touchhle_ios.sh takes them
# as they are from the emulator's source, with their GPL licences, as the owner allowed.
# Output: build/touchhle-guest (libz.1.2.3.dylib, libsqlite3.dylib, libxml2.2.dylib, their licences, SOURCE.txt).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
work="$root/build/touchhle-guest-src"
out="$root/build/touchhle-guest"
sdk_version=0.3.7
sdk_sha256=b72fdbe2f9104ee4886fb76a977fd617cb5d5b168b4225e1b4fd582d99c65e9b
zlib_rev=1e0e03ce0040815b678d96f5c6e8a2f08e98fe2f     # iDared32bit-emu/zlib-dylib v0.3.0
sqlite_rev=5d960d99b632b08cb11af9196ad374919ade59ed   # iDared32bit-emu/sqlite-dylib
libxml2_rev=4b51e8c1ac1afacc983b72ac107069435a71dbc9  # iDared32bit-emu/libxml2-dylib
rm -rf "$work" "$out" && mkdir -p "$work" "$out"

curl -fsSL -o "$work/sdk.tar.gz" \
  "https://github.com/touchHLE/common-3.0-sdk/releases/download/v$sdk_version/common-3.0.sdk-linux-x86_64.tar.gz"
echo "$sdk_sha256  $work/sdk.tar.gz" | sha256sum -c -
tar -xzf "$work/sdk.tar.gz" -C "$work"
toolchain="$work/common-3.0.sdk/cmake/Toolchain/common-3.0.cmake"

fetch() { # repo rev dir: the commit and its submodules at the revisions it records
  git init -q "$3"
  git -C "$3" remote add origin "https://github.com/iDared32bit-emu/$1.git"
  git -C "$3" fetch -q --depth=1 origin "$2"
  git -C "$3" -c advice.detachedHead=false checkout -q --detach "$2"
  git -C "$3" submodule update -q --init --depth=1 --recursive
}
build() { # dir
  CC=clang CXX=clang++ cmake -DCMAKE_TOOLCHAIN_FILE="$toolchain" -DCMAKE_BUILD_TYPE=Release -S "$1" -B "$1/build"
  cmake --build "$1/build"
}

fetch zlib-dylib "$zlib_rev" "$work/zlib"
build "$work/zlib"
cp "$work/zlib/build/libz.1.2.3.dylib" "$out/"
cp "$work/zlib/LICENSE.zlib" "$out/COPYING.libz"

fetch sqlite-dylib "$sqlite_rev" "$work/sqlite"
build "$work/sqlite"
cp "$work/sqlite/build/libsqlite.3.6.10.dylib" "$out/libsqlite3.dylib"
printf 'SQLite 3.6.10 is in the public domain: https://www.sqlite.org/copyright.html\n' > "$out/COPYING.libsqlite3"

fetch libxml2-dylib "$libxml2_rev" "$work/libxml2"
cp "$out/libz.1.2.3.dylib" "$work/libxml2/"  # it links against the zlib built above
build "$work/libxml2"
cp "$work/libxml2/build/libxml2.2.dylib" "$out/"
cp "$work/libxml2/LICENSE.libxml2" "$out/COPYING.libxml2"

for lib in libz.1.2.3.dylib libsqlite3.dylib libxml2.2.dylib; do
  [[ -s "$out/$lib" ]] || { echo "$lib is missing"; exit 1; }
  file "$out/$lib"
done
cat > "$out/SOURCE.txt" <<EOF
Built from source with touchHLE's common-3.0 SDK v$sdk_version (github.com/touchHLE/common-3.0-sdk):
  libz.1.2.3.dylib   github.com/iDared32bit-emu/zlib-dylib $zlib_rev (zlib from apple-oss-distributions/zlib)
  libsqlite3.dylib   github.com/iDared32bit-emu/sqlite-dylib $sqlite_rev (SQLite 3.6.10 amalgamation)
  libxml2.2.dylib    github.com/iDared32bit-emu/libxml2-dylib $libxml2_rev (apple-oss-distributions/libxml2)
EOF
ls -la "$out"
