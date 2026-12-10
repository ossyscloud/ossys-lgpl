#!/usr/bin/env bash
# libgsf 1.14.61, the GNOME Structured File library (OLE2 and zip containers, the XML of office documents), as a
# static library for GOffice and Gnumeric (and any other GTK-stack program that reads office files). Unpatched.
# Licence: LGPL-2.1 (COPYING). Threads only, as the GTK stack is (components/ossys-lgpl/ports/gtk3/NOTES.md): built with
# ossys-cc -pthread into .cache/ports/dev-threads against GLib, libxml2 and zlib there; the library alone (no
# gsf tools, thumbnailer or bindings), no bzip2 wrappers, no gdk-pixbuf, no translations; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date libgsf glib libxml2 && [ -f "$dev/lib/libgsf-1.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/libgsf/1.14/libgsf-1.14.61.tar.xz 59698b8fdf3db2dae03bb492826168dd9073ff762ccc11e980306aabe97087aa)"
cd "$src"
export PKG_CONFIG="$pkgconfig"
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --enable-static --disable-shared --disable-nls \
  --disable-introspection --disable-gtk-doc --without-gdk-pixbuf --without-bz2 --with-zlib="$dev" \
  CFLAGS="-O2 -pthread" LDFLAGS="-pthread"
quietly build.log nice make -j4 -C gsf
quietly install.log make -C gsf install
quietly install-pc.log make install-pkgconfigDATA
rm -f "$dev/lib/libgsf-1.la"
mark_built libgsf
echo "port: libgsf 1.14.61 (threads) -> $(( $(stat -c %s "$dev/lib/libgsf-1.a") / 1024 )) KiB"
