#!/usr/bin/env bash
# libmt32emu 2.8.6, from Munt 2.8.4, the emulation of Roland's MT-32, CM-32L and LAPC-I synthesisers, as a static C++
# library for DOSBox Staging (components/ossys-dos), whose MT-32 MIDI device it is. Unpatched. Licence:
# LGPL-2.1-or-later (mt32emu/COPYING.LESSER.txt). It plays nothing without the synthesiser's control and PCM ROMs,
# which are Roland's and never shipped: the user supplies them.
#
# Threads and C++ exceptions, as DOSBox is built: compiled with ossys-c++ -pthread -fexceptions by Munt's CMake and
# ninja (the build machine's) as a cross build, static, with the C and C++ interfaces and the internal resampler, no
# tests. Installed under .cache/ports/dev-threads with its CMake package (MT32Emu::mt32emu) and mt32emu.pc. Nothing
# of it goes in the image unless a program links it. Test: test/mt32.cpp, built here into .cache/programs/mt32emu and
# run by this component's tests/tools.test.ts: the library's version, and a synthesiser opened with no ROMs, which
# it refuses.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
here="$(port mt32emu)"
OSSYS_PORT_THREADS=1 "$(port libcxx)/build.sh"
export OSSYS_CC_THREADS=1 OSSYS_CXX_EXCEPTIONS=1
dev="$ports/dev-threads" version=2.8.4
tests="$repo/.cache/programs/mt32emu"
up_to_date mt32emu "$repo/.cache/sysroot-threads/.built-from" "$here/test/mt32.cpp" && [ -f "$dev/lib/libmt32emu.a" ] && [ -f "$tests/mt32.wasm" ] && exit 0
command -v cmake >/dev/null && command -v ninja >/dev/null || { echo "port: mt32emu: needs cmake and ninja (scripts/setup-dev.sh installs them)" >&2; exit 1; }

file="$ports/munt-$version.tar.gz"
[ -f "$file" ] || curl -fsSL -o "$file" "https://github.com/munt/munt/archive/refs/tags/munt_${version//./_}.tar.gz"
echo "75f29ed4b56c830e71005ce2d3ffc0b6b19a89ca8e3119054fa0d315b8bcc384  $file" | sha256sum -c - >/dev/null
src="$ports/munt-$version"
rm -rf "$src" && mkdir -p "$src" && tar -xzf "$file" -C "$src" --strip-components=1
build="$ports/mt32emu-build"
rm -rf "$build" && mkdir -p "$build"
cat > "$build/ossys.cmake" <<EOF
# Written by components/ossys-lgpl/ports/mt32emu/build.sh: OSSys as CMake's target.
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR wasm32)
set(CMAKE_C_COMPILER "$CC")
set(CMAKE_CXX_COMPILER "$repo/toolchains/musl/ossys-c++")
set(CMAKE_AR "$AR")
set(CMAKE_RANLIB "$RANLIB")
set(CMAKE_FIND_ROOT_PATH "$dev")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF
quietly "$build/configure.log" cmake -S "$src/mt32emu" -B "$build" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$build/ossys.cmake" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$dev" -DCMAKE_C_FLAGS="-pthread" -DCMAKE_CXX_FLAGS="-pthread -fexceptions" \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -Dlibmt32emu_C_INTERFACE=ON -Dlibmt32emu_CPP_INTERFACE=ON
quietly "$build/build.log" nice ninja -C "$build" -j4
quietly "$build/install.log" ninja -C "$build" install

mkdir -p "$tests"
"$repo/toolchains/musl/ossys-c++" -pthread -fexceptions -O2 -I"$dev/include" "$here/test/mt32.cpp" -L"$dev/lib" -lmt32emu -o "$tests/mt32.wasm"
rm -rf "$build"
mark_built mt32emu
echo "port: mt32emu (Munt $version) -> $(( $(stat -c %s "$dev/lib/libmt32emu.a") / 1024 )) KiB"
