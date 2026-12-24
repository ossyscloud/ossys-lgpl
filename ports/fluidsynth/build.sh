#!/usr/bin/env bash
# FluidSynth 2.6.3, the SoundFont synthesiser: the library (threads only, as SDL is: static, with its
# header and fluidsynth.pc, in .cache/ports/dev-threads, for OpenTTD's music) and the program
# /usr/bin/fluidsynth, with a General MIDI soundfont at /usr/share/soundfonts/default.sf2 (FluidSynth's
# own default path, compiled in). Unpatched.
#
# Licences: FluidSynth is LGPL-2.1-or-later (LICENSE); gcem, the header-only library its build makes
# its tables with, Apache-2.0. The soundfont is TimGM6mb 1.3 by Tim Brechbill (GPL-2.0, as Debian
# packages it, timgm6mb-soundfont): 5.7 MiB, the smallest complete General MIDI set with a
# licence that lets it be shipped (GeneralUser GS is 30 MiB, FluidR3_GM 141 MiB). Each is a separate
# work shipped as it is, with its licence in /usr/share/doc/fluidsynth and /usr/share/doc/timgm6mb;
# nothing of it is in OSSys's own code.
#
# Built by FluidSynth's CMake and ninja (the build machine's) as a cross build, with osal=cpp11 (C++
# threads, no glib), C++ exceptions (its reverbs and DLS loader throw) and threads. Sound goes out by
# its OSS driver on /dev/dsp (the Audio module), and to files by its file driver: raw 16-bit
# samples (`fluidsynth -F out.raw`), there being no libsndfile (no WAV header; ffmpeg can add one).
# Left out: every other audio and MIDI driver (ALSA, JACK, PulseAudio, PipeWire, SDL3, ...), libsndfile,
# readline, LADSPA, OpenMP, the network shell (it listens: nothing connects in) and the Signalsmith
# reverb and limiter. A program links -lfluidsynth with ossys-c++ -pthread -fexceptions.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
here="$(port fluidsynth)"
version=2.6.3
dev="$ports/dev-threads"
export OSSYS_CC_THREADS=1 OSSYS_CXX_EXCEPTIONS=1
OSSYS_PORT_THREADS=1 "$(port libcxx)/build.sh"
up_to_date fluidsynth "$repo/.cache/sysroot-threads/.built-from" && [ -f "$dev/lib/libfluidsynth.a" ] && [ -x "$out/usr/bin/fluidsynth" ] \
  && [ -f "$out/usr/share/soundfonts/default.sf2" ] && exit 0
command -v cmake >/dev/null && command -v ninja >/dev/null || { echo "port: fluidsynth: needs cmake and ninja (scripts/setup-dev.sh installs them)" >&2; exit 1; }

file="$ports/fluidsynth-$version.tar.gz"
[ -f "$file" ] || curl -fsSL -o "$file" "https://github.com/FluidSynth/fluidsynth/archive/refs/tags/v$version.tar.gz"
echo "c51ebe04c8a445f4a7dd5a86e09a27b5c5af547756574edc52fc61c88ebe8427  $file" | sha256sum -c - >/dev/null
src="$ports/fluidsynth-$version"
rm -rf "$src" && mkdir -p "$src" && tar -xzf "$file" -C "$src" --strip-components=1
# (wasm-ld has no --as-needed, which it adds for every system but a few.)
sed -i 's/Darwin|iOS|tvOS|OS2|Emscripten|SunOS/Darwin|iOS|tvOS|OS2|Emscripten|SunOS|Linux/' "$src/CMakeLists.txt"
grep -q 'SunOS|Linux' "$src/CMakeLists.txt" || { echo "port: fluidsynth: CMakeLists.txt has changed" >&2; exit 1; }
# gcem, at the revision FluidSynth's cmake_admin/FindGCEM.cmake names (it would fetch it itself).
gcem="$ports/gcem-012ae73c6d0a2cb09ffe86475f5c6fba3926e200.zip"
[ -f "$gcem" ] || curl -fsSL -o "$gcem" https://github.com/kthohr/gcem/archive/012ae73c6d0a2cb09ffe86475f5c6fba3926e200.zip
echo "28159274c54e9640354852e172d10d88eb159f4e7f2fea42edbcd20105ed3526  $gcem" | sha256sum -c - >/dev/null
python3 -I -c "
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
for m in z.infolist():
    name = m.filename.split('/', 1)[1] if '/' in m.filename else ''
    if name and not m.is_dir() and '..' not in name.split('/'):
        m.filename = name; z.extract(m, sys.argv[2])" "$gcem" "$src/gcem"
[ -f "$src/gcem/include/gcem.hpp" ] || { echo "port: fluidsynth: gcem did not unpack" >&2; exit 1; }

build="$src/build"
mkdir -p "$build"
cat > "$build/ossys.cmake" <<EOF
# Written by components/ossys-lgpl/ports/fluidsynth/build.sh: OSSys as CMake's target.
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
off=()
for o in alsa jack pulseaudio pipewire sdl3 portaudio dbus systemd libsndfile readline ladspa midishare openmp network ipv6 signalsmith \
  coverage profiling ubsan; do off+=(-Denable-"$o"=OFF); done
quietly "$build/configure.log" cmake -S "$src" -B "$build" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$build/ossys.cmake" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$dev" -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF -DCMAKE_SKIP_RPATH=ON \
  -Dosal=cpp11 -Denable-threads=ON -Denable-oss=ON -Denable-aufile=ON -Denable-native-dls=ON -DDEFAULT_SOUNDFONT=/usr/share/soundfonts/default.sf2 \
  -DCMAKE_C_FLAGS="-pthread" -DCMAKE_CXX_FLAGS="-pthread -fexceptions" -DCMAKE_EXE_LINKER_FLAGS="-pthread -fexceptions -Wl,--strip-all" "${off[@]}"
grep -q '^#define OSS_SUPPORT 1' "$build/config.h" || { echo "port: fluidsynth: configure left out OSS (see $build/configure.log)" >&2; exit 1; }
quietly "$build/build.log" nice ninja -C "$build" -j"$(nproc)"
quietly "$build/install.log" ninja -C "$build" install
# (Static: what the library itself needs, for a program linking it.)
sed -i 's|^Libs:.*|Libs: -L${libdir} -lfluidsynth -lm|' "$dev/lib/pkgconfig/fluidsynth.pc"
prog="$build/src/fluidsynth"
grep -q -a -e "$(printf '\005ossys\004fork')" -e "$(printf '\005ossys\006setjmp')" "$prog" && echo "port: fluidsynth: the program has Asyncify (it imports fork or setjmp)"
install -D -m 755 "$prog" "$out/usr/bin/fluidsynth"
install -D -m 644 "$src/LICENSE" "$out/usr/share/doc/fluidsynth/LICENSE"
install -D -m 644 "$src/gcem/LICENSE" "$out/usr/share/doc/fluidsynth/gcem-LICENSE"

# --- The soundfont: TimGM6mb, from Debian's source package (its upstream tarball, unchanged). ---
sf="$ports/timgm6mb-soundfont_1.3.orig.tar.gz" sfdeb="$ports/timgm6mb-soundfont_1.3-5.debian.tar.xz"
[ -f "$sf" ] || curl -fsSL -o "$sf" https://snapshot.debian.org/archive/debian/20150728T222424Z/pool/main/t/timgm6mb-soundfont/timgm6mb-soundfont_1.3.orig.tar.gz
[ -f "$sfdeb" ] || curl -fsSL -o "$sfdeb" https://snapshot.debian.org/archive/debian/20210313T024404Z/pool/main/t/timgm6mb-soundfont/timgm6mb-soundfont_1.3-5.debian.tar.xz
echo "af8f3a00e416dfb262bcaa904a1c84df04a51b72bbc1313aed012bc754bdf99b  $sf" | sha256sum -c - >/dev/null
echo "993893c5b6265a3f7972a38d055d450d08873d097a2a2c41b010bd1858cc068c  $sfdeb" | sha256sum -c - >/dev/null
gpl="$ports/gpl-2.0.txt"
[ -f "$gpl" ] || curl -fsSL -o "$gpl" https://www.gnu.org/licenses/old-licenses/gpl-2.0.txt
echo "edaef632cbb643e4e7a221717a6c441a4c1a7c918e6e4d56debc3d8739b233f6  $gpl" | sha256sum -c - >/dev/null
sfsrc="$ports/timgm6mb" && rm -rf "$sfsrc" && mkdir -p "$sfsrc"
tar -xzf "$sf" -C "$sfsrc" --strip-components=1
tar -xJf "$sfdeb" -C "$sfsrc" debian/copyright
install -D -m 644 "$sfsrc/TimGM6mb.sf2" "$out/usr/share/soundfonts/default.sf2"
install -D -m 644 "$sfsrc/debian/copyright" "$out/usr/share/doc/timgm6mb/copyright"
install -D -m 644 "$gpl" "$out/usr/share/doc/timgm6mb/GPL-2"
cat > "$out/usr/share/doc/timgm6mb/README" <<EOF
/usr/share/soundfonts/default.sf2 is TimGM6mb 1.3, a General MIDI soundfont by Tim Brechbill,
unchanged, from Debian's source package timgm6mb-soundfont 1.3 (timgm6mb-soundfont_1.3.orig.tar.gz,
sha256 af8f3a00e416dfb262bcaa904a1c84df04a51b72bbc1313aed012bc754bdf99b). Licence: the GNU General
Public License version 2 (GPL-2, beside this file); copyright is Debian's statement of it.
EOF
mark_built fluidsynth
echo "port: fluidsynth $version (threads) -> /usr/bin/fluidsynth $(( $(stat -c %s "$prog") / 1024 )) KiB, libfluidsynth.a $(( $(stat -c %s "$dev/lib/libfluidsynth.a") / 1024 )) KiB; soundfont $(( $(stat -c %s "$sfsrc/TimGM6mb.sf2") / 1024 )) KiB"
