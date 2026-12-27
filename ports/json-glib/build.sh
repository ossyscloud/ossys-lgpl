#!/usr/bin/env bash
# JSON-GLib 1.10.8, the JSON reader and writer on GLib's types, as a static library for GEGL and GIMP
# (components/ossys-graphics, whose recipes run this). Unpatched. Licence: LGPL-2.1-or-later (LICENSES/).
# .cache/ports/dev-threads; nothing in the image. No introspection, documentation, tests or its two commands'
# installation (they are built and not kept).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date json-glib glib && [ -f "$dev/lib/libjson-glib-1.0.a" ] && exit 0

version=1.10.8
src="$(fetch "https://download.gnome.org/sources/json-glib/1.10/json-glib-$version.tar.xz" 55c5c141a564245b8f8fbe7698663c87a45a7333c2a2c56f06f811ab73b212dd)"
cd "$src"
m_build -Dintrospection=disabled -Ddocumentation=disabled -Dman=false -Dtests=false -Dnls=disabled -Dinstalled_tests=false -Dconformance=false
rm -f "$dev/bin/json-glib-format" "$dev/bin/json-glib-validate"
mark_built json-glib
echo "port: json-glib $version (threads) -> $(( $(stat -c %s "$dev/lib/libjson-glib-1.0.a") / 1024 )) KiB"
