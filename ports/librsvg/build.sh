#!/usr/bin/env bash
# librsvg 2.40.21, the SVG renderer on cairo (the last release written in C), with its gdk-pixbuf loader, as a
# static library for the programs that draw SVG pictures: Inkscape and GIMP (components/ossys-graphics, whose
# recipes run this), whose icons are SVG files. Licence: LGPL-2.0-or-later (COPYING.LIB). .cache/ports/dev-threads;
# nothing in the image.
#
#   - Its CSS parser is libcroco 0.6.13 (LGPL-2.1-only, as its files say), the last GNOME release, compiled into
#     the same archive with every global of it renamed (cr_... to rsvg_cr_..., by a header written here from the
#     symbols a first compilation defines): Inkscape carries a fork of libcroco under the same names, whose
#     structures differ, and the two are linked into one program.
#   - Both are compiled directly (their Makefile.am's lists of sources), with a config.h of a few lines each; one
#     change to librsvg, for libxml2 2.15 (the type of a structured error handler's argument).
#   - The loader (gdk-pixbuf-loader/io-svg.c) is in the archive with its two entry points renamed
#     rsvg_pixbuf_fill_vtable and rsvg_pixbuf_fill_info: gdk-pixbuf here opens no module, so a program that wants
#     SVG pictures names them in the table its static dlopen serves (components/ossys-gtk-apps/ports/geany/staticdl.c;
#     components/ossys-graphics/ports/inkscape/loaders.c is such a table) and gives gdk-pixbuf a loaders.cache.
#   - No rsvg-convert, no introspection, no Vala bindings, no documents.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date librsvg glib cairo pango gdk-pixbuf && [ -f "$dev/lib/librsvg-2.a" ] && exit 0

version=2.40.21 croco_version=0.6.13
croco="$(fetch "https://download.gnome.org/sources/libcroco/0.6/libcroco-$croco_version.tar.xz" 767ec234ae7aa684695b3a735548224888132e063f92db585759b422570621d4)"
rsvg="$(fetch "https://download.gnome.org/sources/librsvg/2.40/librsvg-$version.tar.xz" f7628905f1cada84e87e2b14883ed57d8094dca3281d5bcb24ece4279e9a92ba)"
work="$rsvg/_ossys"
mkdir -p "$work/obj" "$work/include" "$work/croco"
ln -s "$croco/src" "$work/include/libcroco"
cc="$ports/gtk3-cc"

# libcroco, renamed: compiled once to learn its globals, then again with the header that renames them.
printf '#define VERSION "%s"\n#define HAVE_STRING_H 1\n#define HAVE_STDLIB_H 1\n' "$croco_version" > "$work/croco/config.h"
cflags="$("$pkgconfig" --cflags glib-2.0 libxml-2.0)"
: > "$work/croco-rename.h"
for pass in learn rename; do
  for f in "$croco"/src/cr-*.c; do
    # shellcheck disable=SC2086
    "$cc" -O2 -w -DHAVE_CONFIG_H '-DG_LOG_DOMAIN="libcroco"' -include "$work/croco-rename.h" -I"$work/croco" -I"$croco/src" $cflags -c "$f" -o "$work/obj/$(basename "$f" .c).o"
  done
  [ "$pass" = rename ] || {
    echo "/* Written by OSSys's recipe for librsvg (components/ossys-lgpl/ports/librsvg): libcroco's globals, renamed. */"
    "$WASI_SDK_PATH/bin/llvm-nm" --defined-only --extern-only "$work"/obj/cr-*.o | awk 'NF == 3 { print $3 }' | sort -u | sed 's/^\(.*\)$/#define \1 rsvg_\1/'
  } > "$work/croco-rename.h"
done
[ "$(grep -c '^#define cr_' "$work/croco-rename.h")" -gt 300 ] || { echo "port: librsvg: libcroco's globals are not as expected" >&2; exit 1; }
# (Nothing of libcroco may keep its own name: a global the list does not have would meet Inkscape's.)
left="$("$WASI_SDK_PATH/bin/llvm-nm" --defined-only --extern-only "$work"/obj/cr-*.o | awk 'NF == 3 && $3 !~ /^rsvg_/ { print $3 }' | sort -u)"
[ -z "$left" ] || { echo "port: librsvg: libcroco globals not renamed: $left" >&2; exit 1; }

# librsvg and its loader.
printf '#define VERSION "%s"\n#define HAVE_PANGOFT2 1\n#define HAVE_STRTOK_R 1\n#define HAVE_LC_MESSAGES 1\n' "$version" > "$work/config.h"
sed -i 's/^rsvg_xml_noerror (void \*data, xmlErrorPtr error)/rsvg_xml_noerror (void *data, const xmlError *error)/' "$rsvg/rsvg-css.c"
grep -q '^rsvg_xml_noerror (void \*data, const xmlError \*error)' "$rsvg/rsvg-css.c" || { echo "port: librsvg: rsvg-css.c is not as expected" >&2; exit 1; }
cflags="$("$pkgconfig" --cflags gdk-pixbuf-2.0 pangocairo pangoft2 libxml-2.0 gio-2.0)"
for f in librsvg-features rsvg-css rsvg-defs rsvg-image rsvg-io rsvg-paint-server rsvg-path rsvg-base-file-util rsvg-filter rsvg-marker \
  rsvg-mask rsvg-shapes rsvg-structure rsvg-styles rsvg-text rsvg-cond rsvg-base librsvg-enum-types rsvg-cairo-draw rsvg-cairo-render \
  rsvg-cairo-clip rsvg rsvg-gobject rsvg-file-util rsvg-size-callback rsvg-xml gdk-pixbuf-loader/io-svg; do
  # shellcheck disable=SC2086
  (cd "$rsvg" && "$cc" -O2 -w -DHAVE_CONFIG_H -DRSVG_COMPILATION '-DG_LOG_DOMAIN="librsvg"' -DGDK_PIXBUF_ENABLE_BACKEND '-DSRCDIR=""' \
    -Dfill_vtable=rsvg_pixbuf_fill_vtable -Dfill_info=rsvg_pixbuf_fill_info \
    -include "$work/croco-rename.h" -include libxml/parser.h -include libxml/parserInternals.h -include libxml/xmlIO.h \
    -I"$work" -I"$work/include" -I. $cflags -c "$f.c" -o "$work/obj/$(basename "$f").o")
done
rm -f "$dev/lib/librsvg-2.a"
"$AR" rcs "$dev/lib/librsvg-2.a" "$work"/obj/*.o
mkdir -p "$dev/include/librsvg-2.0/librsvg"
install -m 644 -t "$dev/include/librsvg-2.0/librsvg" "$rsvg/rsvg.h" "$rsvg/rsvg-cairo.h" "$rsvg/librsvg-features.h" "$rsvg/librsvg-enum-types.h"
cat > "$dev/lib/pkgconfig/librsvg-2.0.pc" <<EOT
prefix=$dev
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: librsvg
Description: library that renders svg files (OSSys, threads; components/ossys-lgpl/ports/librsvg)
Version: $version
Requires: glib-2.0 gio-2.0 gdk-pixbuf-2.0 cairo
Requires.private: pangocairo pangoft2 libxml-2.0
Libs: -L\${libdir} -lrsvg-2
Libs.private: -lm
Cflags: -I\${includedir}/librsvg-2.0
EOT
mark_built librsvg
echo "port: librsvg $version, with libcroco $croco_version (threads) -> $(( $(stat -c %s "$dev/lib/librsvg-2.a") / 1024 )) KiB"
