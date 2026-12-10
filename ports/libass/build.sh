#!/usr/bin/env bash
# libass 0.17.5, the renderer of ASS/SSA subtitles, which mpv also draws its on-screen display and
# controller with, as a static library. Unpatched. Licence: ISC (COPYING). Over FreeType, FriBidi, HarfBuzz
# and fontconfig (the GTK stack's ports, which find the system's fonts in /usr/share/fonts through
# /etc/fonts/fonts.conf). No assembly, no libunibreak, no test programs. Threads only:
# .cache/ports/dev-threads, nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
for d in freetype fribidi harfbuzz fontconfig; do "$(port "$d")/build.sh"; done
m_up_to_date libass freetype fribidi harfbuzz fontconfig && [ -f "$dev/lib/libass.a" ] && exit 0

src="$(fetch https://github.com/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz 2dca25c0e0c837ddf00b52011b3f82cac1e4ddd3ad018227806b0c2288864acc)"
cd "$src"
m_build -Dfontconfig=enabled -Dasm=disabled -Dlibunibreak=disabled -Dtest=disabled -Dcompare=disabled -Dprofile=disabled \
  -Dfuzz=disabled -Dcheckasm=disabled -Ddirectwrite=disabled -Dcoretext=disabled
mark_built libass
echo "port: libass 0.17.5 (threads) -> $(( $(stat -c %s "$dev/lib/libass.a") / 1024 )) KiB"
