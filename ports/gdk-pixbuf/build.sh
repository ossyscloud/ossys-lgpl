#!/usr/bin/env bash
# gdk-pixbuf 2.42.12, image loading for GTK, as a static library with its PNG loader built in (no loader
# modules, so no loaders.cache; no glycin, which later releases load through). Unpatched. Licence:
# LGPL-2.1-or-later (COPYING). No JPEG, TIFF, GIF or other loaders, no thumbnailer, no MIME sniffing by
# GIO. .cache/ports/dev-threads; nothing in the image. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date gdk-pixbuf glib libpng-threads && [ -f "$dev/lib/libgdk_pixbuf-2.0.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/gdk-pixbuf/2.42/gdk-pixbuf-2.42.12.tar.xz b9505b3445b9a7e48ced34760c3bcb73e966df3ac94c95a148cb669ab748e3c7)"
cd "$src"
# (A built-in loader's libraries are not passed on to the programs gdk-pixbuf builds of itself: given here.)
m_build -Dc_link_args="-L$dev/lib -lpng16 -lz" -Dpng=enabled -Djpeg=disabled -Dtiff=disabled -Dgif=disabled -Dothers=disabled -Dbuiltin_loaders=png \
  -Dgtk_doc=false -Ddocs=false -Dintrospection=disabled -Dman=false -Drelocatable=false -Dtests=false -Dinstalled_tests=false \
  -Dgio_sniffing=false
grep -q libpng "$dev/lib/pkgconfig/gdk-pixbuf-2.0.pc" || sed -i 's/^Requires.private: /Requires.private: libpng16, /' "$dev/lib/pkgconfig/gdk-pixbuf-2.0.pc"
mark_built gdk-pixbuf
echo "port: gdk-pixbuf 2.42.12 (threads) -> $(( $(stat -c %s "$dev/lib/libgdk_pixbuf-2.0.a") / 1024 )) KiB"
