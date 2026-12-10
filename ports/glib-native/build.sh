#!/usr/bin/env bash
# GLib's tools for the build machine, which the GTK stack's builds run: glib-compile-resources (GTK's
# and gdk-pixbuf's resources), glib-compile-schemas (GSettings schemas, compiled at build time),
# glib-mkenums and glib-genmarshal (Python scripts). Built with the build machine's gcc from the same
# pinned sources as the ports (GLib 2.88.4, PCRE2 10.47, zlib 1.4) and libffi 3.5.2, which the
# build machine may lack as a development package. Installed under .cache/ports/native, static; nothing of
# it goes in the image or into OSSys's programs. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
up_to_date glib-native && [ -x "$native/bin/glib-compile-resources" ] && exit 0
rm -rf "$native" && mkdir -p "$native"
export CC=gcc CXX=g++ AR=ar RANLIB=ranlib PKG_CONFIG=/usr/bin/pkg-config PKG_CONFIG_LIBDIR="$native/lib/pkgconfig"
unset OSSYS_CC_THREADS

src="$(fetch https://github.com/madler/zlib/releases/download/v1.4/zlib-1.4.tar.gz 02dd159783677a749c04adbdd02b55b8a2bcc7e054f51b76b549199a916ad584)"
(cd "$src" && CFLAGS="-O2 -fPIC" quietly configure.log ./configure --static --prefix="$native" && quietly build.log make -j4 && quietly install.log make install)

src="$(fetch https://github.com/libffi/libffi/releases/download/v3.5.2/libffi-3.5.2.tar.gz f3a3082a23b37c293a4fcd1053147b371f2ff91fa7ea1b2a52e335676bac82dc)"
(cd "$src" && quietly configure.log ./configure --prefix="$native" --libdir="$native/lib" --enable-static --disable-shared --disable-docs \
  CFLAGS="-O2 -fPIC" && quietly build.log make -j4 && quietly install.log make install)

src="$(fetch https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.47/pcre2-10.47.tar.gz c08ae2388ef333e8403e670ad70c0a11f1eed021fd88308d7e02f596fcd9dc16)"
(cd "$src" && quietly configure.log ./configure --prefix="$native" --enable-static --disable-shared CFLAGS="-O2 -fPIC" \
  && quietly build.log make -j4 && quietly install.log make install)

src="$(fetch https://download.gnome.org/sources/glib/2.88/glib-2.88.4.tar.xz 25fd169f3b2f91fe2391ad297883ce0fcf30c69fc789ffd1c9672d1332b1c5a8)"
cd "$src"
quietly setup.log "$meson" setup _native --prefix="$native" --libdir=lib --buildtype=release -Ddefault_library=static \
  -Dwrap_mode=nofallback -Dtests=false -Dnls=disabled -Dlibmount=disabled -Dselinux=disabled -Dxattr=false \
  -Dintrospection=disabled -Ddocumentation=false -Dman-pages=disabled -Dsysprof=disabled -Dlibelf=disabled -Dglib_debug=disabled
quietly build.log nice "$meson" compile -C _native -j 4
quietly install.log "$meson" install -C _native --no-rebuild
for t in glib-compile-resources glib-compile-schemas glib-mkenums glib-genmarshal; do
  [ -x "$native/bin/$t" ] || { echo "port: glib-native: no $t" >&2; exit 1; }
done
mark_built glib-native
echo "port: glib-native 2.88.4 -> $native/bin"
