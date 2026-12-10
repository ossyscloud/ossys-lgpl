#!/usr/bin/env bash
# GtkSourceView 4.8.4, GTK 3's source-code text widget (Mousepad's editor), as a static library in
# .cache/ports/dev-threads, and its run-time data shared by every GTK program in the image:
#
#   /usr/share/gtksourceview-4/language-specs   the syntax definitions (.lang) and their .rng
#   /usr/share/gtksourceview-4/styles           the colour schemes (.xml)
#
# (GtkSourceView looks for them under each of XDG_DATA_DIRS, /usr/share among them, so no program needs an
# environment of its own.) Unpatched. Licence: LGPL-2.1-or-later (COPYING), shipped beside the data as
# /usr/share/doc/gtksourceview/COPYING. No introspection, vapi, Glade catalogue, documentation or
# translations. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date gtksourceview gtk3 libxml2 fribidi && [ -f "$dev/lib/libgtksourceview-4.a" ] && [ -d "$out/usr/share/gtksourceview-4" ] && exit 0

src="$(fetch https://download.gnome.org/sources/gtksourceview/4.8/gtksourceview-4.8.4.tar.xz 7ec9d18fb283d1f84a3a3eff3b7a72b09a10c9c006597b3fbabbb5958420a87d)"
cd "$src"
# (Its meson.build asks for a shared library by name, which wasm-ld cannot make here: the library takes
# default_library, static, instead. Its test programs are not built.)
sed -i 's/^gtksource_lib = shared_library(/gtksource_lib = library(/' gtksourceview/meson.build
sed -i -e "/^subdir('tests')/d" -e "/^subdir('testsuite')/d" meson.build
m_build -Dgir=false -Dvapi=false -Dglade_catalog=false -Dinstall_tests=false -Dgtk_doc=false
rm -rf "$out/usr/share/gtksourceview-4" "$out/usr/share/doc/gtksourceview"
mkdir -p "$out/usr/share/doc/gtksourceview"
cp -a "$dev/share/gtksourceview-4" "$out/usr/share/"
install -m 644 COPYING "$out/usr/share/doc/gtksourceview/COPYING"
mark_built gtksourceview
echo "port: gtksourceview 4.8.4 (threads) -> $(( $(stat -c %s "$dev/lib/libgtksourceview-4.a") / 1024 )) KiB, data $(du -sk "$out/usr/share/gtksourceview-4" | cut -f1) KiB"
