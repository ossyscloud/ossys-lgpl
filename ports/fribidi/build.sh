#!/usr/bin/env bash
# GNU FriBidi 1.0.16, the Unicode bidirectional algorithm, as a static library for Pango and GTK.
# Unpatched. Licence: LGPL-2.1-or-later (COPYING). Threads only, as the GTK stack is: built with
# ossys-cc -pthread into .cache/ports/dev-threads; no fribidi program, nothing in the image.
# (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date fribidi && [ -f "$dev/lib/libfribidi.a" ] && exit 0

src="$(fetch https://github.com/fribidi/fribidi/releases/download/v1.0.16/fribidi-1.0.16.tar.xz 1b1cde5b235d40479e91be2f0e88a309e3214c8ab470ec8a2744d82a5a9ea05c)"
cd "$src"
m_build -Ddocs=false -Dbin=false -Dtests=false
mark_built fribidi
echo "port: fribidi 1.0.16 (threads) -> $(( $(stat -c %s "$dev/lib/libfribidi.a") / 1024 )) KiB"
