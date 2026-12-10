#!/usr/bin/env bash
# fontconfig 2.16.0, which finds fonts for Pango (and so GTK), as a static library. Unpatched.
# Licence: MIT-style (COPYING). Over FreeType and libxml2 (the ports; no expat). No tools, no cache built
# at install, no translations, no documentation. Threads only, as the GTK stack is: .cache/ports/dev-threads.
# Nothing in the image: a program that uses it ships a fonts.conf of its own (FONTCONFIG_FILE), naming the
# fonts it ships; the cache, whose format is the machine's, is made at run time under $HOME/.cache.
# (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port freetype)/build.sh"
"$(port libxml2)/build.sh"
m_up_to_date fontconfig freetype libxml2 && [ -f "$dev/lib/libfontconfig.a" ] && exit 0

src="$(fetch https://www.freedesktop.org/software/fontconfig/release/fontconfig-2.16.0.tar.xz 6a33dc555cc9ba8b10caf7695878ef134eeb36d0af366041f639b1da9b6ed220)"
cd "$src"
m_build -Ddoc=disabled -Dnls=disabled -Dtests=disabled -Dtools=disabled -Dcache-build=disabled -Dxml-backend=libxml2 \
  -Diconv=disabled --sysconfdir=/etc --localstatedir=/var
mark_built fontconfig
echo "port: fontconfig 2.16.0 (threads) -> $(( $(stat -c %s "$dev/lib/libfontconfig.a") / 1024 )) KiB"
