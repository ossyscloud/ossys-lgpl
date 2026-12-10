#!/usr/bin/env bash
# libplacebo 7.387.0, the video rendering library mpv requires (it uses it for its colour and format
# tables even where nothing is drawn by a GPU), as a static library. Unpatched. Licence: LGPL-2.1-or-later
# (LICENSE). No GPU API: no Vulkan, OpenGL or Direct3D, no shader compilers, no LittleCMS, libdovi,
# xxHash or libunwind, no demos. Threads only: .cache/ports/dev-threads, nothing in the image.
#
# Its release tarball has no git submodules; of them it needs only Jinja and MarkupSafe (Python, run on
# the build machine to make its shader templates), which are fetched from their own release tarballs
# (BSD-3-Clause) and put where the submodules would be. Its Vulkan stubs are left out (below). C++ (convert.cc) by ossys-c++, without exceptions;
# libc++ has std::from_chars for floating point, so fast_float is not needed.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date libplacebo && [ -f "$dev/lib/libplacebo.a" ] && exit 0

src="$(fetch https://code.videolan.org/videolan/libplacebo/-/archive/v7.387.0/libplacebo-v7.387.0.tar.gz 3bf5d72786682c194387c33d563872f6bfe202a9816f9dde6535a31a9b2e0d74)"
jinja="$(fetch https://files.pythonhosted.org/packages/source/j/jinja2/jinja2-3.1.6.tar.gz 0137fb05990d35f1275a587e9aee6d56da821fc83491a0fb838183be43f66d6d)"
markupsafe="$(fetch https://files.pythonhosted.org/packages/source/m/markupsafe/markupsafe-3.0.3.tar.gz 722695808f4b6457b320fdc131280796bdceb04ab50fe1795cd540799ebe1698)"
rm -rf "$src/3rdparty/jinja" "$src/3rdparty/markupsafe"
mv "$jinja" "$src/3rdparty/jinja"
mv "$markupsafe" "$src/3rdparty/markupsafe"
cd "$src"
# Without Vulkan it compiles stubs of its Vulkan functions, which include the Vulkan headers (another
# submodule); nothing here calls them, so they are left out rather than fetching the headers.
grep -q "sources += 'vulkan/stubs.c'" src/vulkan/meson.build
sed -i "s|sources += 'vulkan/stubs.c'|# (left out by OSSys's recipe)|" src/vulkan/meson.build
m_build -Dvulkan=disabled -Dvk-proc-addr=disabled -Dopengl=disabled -Dgl-proc-addr=disabled -Dd3d11=disabled \
  -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled -Dlibdovi=disabled -Ddemos=false -Dtests=false -Dbench=false \
  -Dfuzz=false -Dunwind=disabled -Dxxhash=disabled
mark_built libplacebo
echo "port: libplacebo 7.387.0 (threads) -> $(( $(stat -c %s "$dev/lib/libplacebo.a") / 1024 )) KiB"
