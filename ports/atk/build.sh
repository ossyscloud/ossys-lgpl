#!/usr/bin/env bash
# ATK 2.38.0, the accessibility interfaces GTK 3 implements, as a static library. Unpatched. Licence:
# LGPL-2.0-or-later (COPYING). The last stand-alone release (ATK later moved into at-spi2-core, with
# D-Bus); there is no at-spi bridge on OSSys, so nothing reads what it exposes. .cache/ports/dev-threads;
# nothing in the image. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date atk glib && [ -f "$dev/lib/libatk-1.0.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/atk/2.38/atk-2.38.0.tar.xz ac4de2a4ef4bd5665052952fe169657e65e895c5057dffb3c2a810f6191a0c36)"
cd "$src"
m_build -Ddocs=false -Dintrospection=false
mark_built atk
echo "port: atk 2.38.0 (threads) -> $(( $(stat -c %s "$dev/lib/libatk-1.0.a") / 1024 )) KiB"
