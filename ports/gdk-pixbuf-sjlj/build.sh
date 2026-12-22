#!/usr/bin/env bash
# gdk-pixbuf 2.42.12 compiled with -ossys-sjlj, for GTK programs built with that option, without Asyncify (gtk3/link.sh,
# GTK_SJLJ=1: Geany, Mousepad): its PNG loader (io-png.c) calls setjmp for libpng's errors, and a program with no
# Asyncify can have no object that calls the C library's setjmp (toolchains/ports/sjlj-libs says why). With the
# option a corrupt PNG is an error the program is told of, as with Asyncify, not the end of the program. The same
# tarball and configuration as components/ossys-lgpl/ports/gdk-pixbuf, unpacked into a directory of this recipe's
# own; only the library is built and kept, in .cache/ports/gdk-pixbuf-sjlj/lib (the headers are the ordinary
# flavour's, in dev-threads). A program puts that directory, cairo-sjlj's and dev-threads-sjlj's (libpng and
# FreeType) before dev-threads. Nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port sjlj-libs)/build.sh"
to="$ports/gdk-pixbuf-sjlj"
m_up_to_date gdk-pixbuf-sjlj gdk-pixbuf sjlj-libs && [ -f "$to/lib/libgdk_pixbuf-2.0.a" ] && exit 0

work="$ports/gdk-pixbuf-sjlj-src"
file="$ports/gdk-pixbuf-2.42.12.tar.xz"
[ -f "$file" ] || curl -fsSL -o "$file" https://download.gnome.org/sources/gdk-pixbuf/2.42/gdk-pixbuf-2.42.12.tar.xz
echo "b9505b3445b9a7e48ced34760c3bcb73e966df3ac94c95a148cb669ab748e3c7  $file" | sha256sum -c - >/dev/null
rm -rf "$work" && mkdir -p "$work" && tar -xf "$file" -C "$work" --strip-components=1
cd "$work"
# (As ../gdk-pixbuf's m_build, but only the library is built: the programs gdk-pixbuf builds of itself link GLib's
# spawning, which a program without Asyncify may not, and nothing is installed into dev-threads.)
OSSYS_CC_NOPOLL=1 quietly setup.log env -u CC -u AR -u RANLIB -u STRIP -u PKG_CONFIG "$meson" setup _ossys \
  --cross-file "$cross" --prefix="$to" --libdir=lib --buildtype=release -Doptimization=2 -Ddefault_library=static \
  -Dwrap_mode=nofallback -Dc_args="['-ossys-sjlj']" -Dc_link_args="-L$dev/lib -lpng16 -lz" \
  -Dpng=enabled -Djpeg=disabled -Dtiff=disabled -Dgif=disabled -Dothers=disabled -Dbuiltin_loaders=png \
  -Dgtk_doc=false -Ddocs=false -Dintrospection=disabled -Dman=false -Drelocatable=false -Dtests=false -Dinstalled_tests=false \
  -Dgio_sniffing=false
quietly build.log nice "$meson" compile -C _ossys -j 4 gdk_pixbuf-2.0
lib="$(find _ossys -name 'libgdk_pixbuf-2.0.a' | head -1)"
[ -f "$lib" ] || { echo "port: gdk-pixbuf-sjlj: no libgdk_pixbuf-2.0.a" >&2; exit 1; }
if "$WASI_SDK_PATH/bin/llvm-nm" -A "$lib" 2>/dev/null | grep -E ' U (_?setjmp|_?longjmp|sigsetjmp|siglongjmp)$'; then
  echo "port: gdk-pixbuf-sjlj: libgdk_pixbuf-2.0.a still calls the C library's setjmp or longjmp" >&2; exit 1
fi
rm -rf "$to" && mkdir -p "$to/lib"
install -m 644 "$lib" "$to/lib/libgdk_pixbuf-2.0.a"
mark_built gdk-pixbuf-sjlj
echo "port: gdk-pixbuf-sjlj -> $to/lib/libgdk_pixbuf-2.0.a ($(( $(stat -c %s "$to/lib/libgdk_pixbuf-2.0.a") / 1024 )) KiB)"
