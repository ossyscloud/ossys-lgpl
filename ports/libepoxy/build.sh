#!/usr/bin/env bash
# libepoxy 1.5.10, the OpenGL function pointer manager GTK 3 requires to build, as a static library.
# Unpatched. Licence: MIT (COPYING). Its GLX dispatch only (GTK's X11 code includes epoxy/glx.h), no EGL.
# There is no libGL on OSSys: epoxy's dlopen of it fails, epoxy_has_glx says no, and GTK reports GL as
# unsupported (Xossys has no GLX either). .cache/ports/dev-threads; nothing in the image.
# (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date libepoxy libx11-threads && [ -f "$dev/lib/libepoxy.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/libepoxy/1.5/libepoxy-1.5.10.tar.xz 072cda4b59dd098bba8c2363a6247299db1fa89411dc221c8b81b8ee8192e623)"
cd "$src"
m_build -Ddocs=false -Dglx=yes -Degl=no -Dx11=true -Dtests=false
mark_built libepoxy
echo "port: libepoxy 1.5.10 (threads) -> $(( $(stat -c %s "$dev/lib/libepoxy.a") / 1024 )) KiB"
