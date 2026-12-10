#!/usr/bin/env bash
# The GTK 3 stack and the tests' programs on it, in order (gtk3/NOTES.md); Geany and the other GTK programs are
# ossys-gtk-apps', built after this. Each library is a port of its own, threads only, installed under
# .cache/ports/dev-threads; the programs stage what they ship. The X client libraries, zlib, libpng and pixman
# are the base's recipes in their threaded flavours (OSSYS_PORT_THREADS=1); FreeType and libxml2 the base's too.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
"$(port glib-native)/build.sh"
for r in zlib libpng; do OSSYS_PORT_THREADS=1 "$(port "$r")/build.sh"; done
for r in xorgproto xtrans xcb-proto libxau libxcb libx11 libxext libxrender libxfixes libxi libxrandr libxcursor pixman; do
  OSSYS_PORT_THREADS=1 "$(port "$r")/build.sh"
done
for r in freetype libxml2 pcre2 glib fribidi harfbuzz fontconfig cairo pango atk gdk-pixbuf libepoxy gtk3; do "$(port "$r")/build.sh"; done
"$(port gtk3)/runtime.sh"
"$(port glib)/test/build.sh"
"$(port gtk3)/test/build.sh"
