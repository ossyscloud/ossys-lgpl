#!/usr/bin/env bash
# Pango 1.56.4, text layout for GTK, as static libraries (pango, pangoft2, pangocairo). Unpatched.
# Licence: LGPL-2.0-or-later (COPYING). Over HarfBuzz, fribidi, fontconfig, FreeType and cairo; no Xft,
# no libthai, no introspection. .cache/ports/dev-threads; nothing in the image. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date pango glib harfbuzz fribidi fontconfig cairo && [ -f "$dev/lib/libpango-1.0.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/pango/1.56/pango-1.56.4.tar.xz 17065e2fcc5f5a5bdbffc884c956bfc7c451a96e8c4fb2f8ad837c6413cb5a01)"
cd "$src"
# (Its -Werror=unused-but-set-variable takes in a warning newer clang gives in GLib's type macros, the
# parent class G_DEFINE_TYPE keeps: kept a warning.)
sed -i "s/'-Werror=unused-but-set-variable',/'-Wunused-but-set-variable',/" meson.build
m_build -Dintrospection=disabled -Dfontconfig=enabled -Dfreetype=enabled -Dcairo=enabled -Dxft=disabled -Dlibthai=disabled \
  -Dsysprof=disabled -Ddocumentation=false -Dgtk_doc=false -Dman-pages=false -Dbuild-testsuite=false -Dbuild-examples=false
mark_built pango
echo "port: pango 1.56.4 (threads) -> $(du -ck "$dev"/lib/libpango*.a | tail -1 | cut -f1) KiB"
