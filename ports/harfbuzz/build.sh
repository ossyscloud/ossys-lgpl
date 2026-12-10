#!/usr/bin/env bash
# HarfBuzz 15.2.0, the text shaper, as a static library for Pango. Unpatched. Licence: the "Old MIT"
# licence (COPYING). C++, built by ossys-c++ without exceptions or the C++ library (as HarfBuzz builds
# itself), over FreeType (the port) and GLib (its Unicode functions). No ICU, no cairo, no subsetter,
# raster, vector or GPU libraries, no utilities. Threads only, as the GTK stack is: .cache/ports/dev-threads,
# nothing in the image. (FreeType is built without HarfBuzz, so there is no loop between them.)
# (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port freetype)/build.sh"
m_up_to_date harfbuzz freetype glib && [ -f "$dev/lib/libharfbuzz.a" ] && exit 0

src="$(fetch https://github.com/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz e2ec49090744383cdbe7df808c1cedaafba06a97be8dc4211fe546ba585f12cb)"
cd "$src"
m_build -Dglib=enabled -Dgobject=disabled -Dcairo=disabled -Dchafa=disabled -Dpng=disabled -Dzlib=disabled -Dicu=disabled \
  -Dfreetype=enabled -Draster=disabled -Dvector=disabled -Dgpu=disabled -Dgpu_demo=disabled -Dsubset=disabled \
  -Dtests=disabled -Dintrospection=disabled -Ddocs=disabled -Dutilities=disabled -Dbenchmark=disabled
mark_built harfbuzz
echo "port: harfbuzz 15.2.0 (threads) -> $(( $(stat -c %s "$dev/lib/libharfbuzz.a") / 1024 )) KiB"
