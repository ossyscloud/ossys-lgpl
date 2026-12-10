#!/usr/bin/env bash
# cairo 1.18.4, the 2D graphics library GTK 3 draws with, as a static library. Unpatched. Licence:
# LGPL-2.1 or MPL-1.1, at the user's choice (COPYING). Surfaces: image, Xlib with Xrender (what GTK's X11
# backend draws on), PNG, and PDF, PostScript and SVG (with zlib: GTK's print code includes their
# headers); fonts by FreeType and fontconfig; cairo-gobject. No xcb surface, no tee, no LZO, no tests.
# Over pixman, the X client libraries and libpng, all threaded. .cache/ports/dev-threads; nothing in the
# image. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date cairo fontconfig glib pixman-threads libx11-threads libxrender-threads libxext-threads libpng-threads \
  && [ -f "$dev/lib/libcairo.a" ] && exit 0

src="$(fetch https://cairographics.org/releases/cairo-1.18.4.tar.xz 445ed8208a6e4823de1226a74ca319d3600e83f6369f99b14265006599c32ccb)"
cd "$src"
m_build -Dfontconfig=enabled -Dfreetype=enabled -Dpng=enabled -Dxlib=enabled -Dxcb=disabled -Dxlib-xcb=disabled -Dzlib=enabled \
  -Dtests=disabled -Dlzo=disabled -Dgtk2-utils=disabled -Dglib=enabled -Dspectre=disabled -Dsymbol-lookup=disabled \
  -Dquartz=disabled -Ddwrite=disabled -Dtee=disabled -Dgtk_doc=false
mark_built cairo
echo "port: cairo 1.18.4 (threads) -> $(( $(stat -c %s "$dev/lib/libcairo.a") / 1024 )) KiB"
