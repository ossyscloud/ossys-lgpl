#!/usr/bin/env bash
# glibmm 2.66.9, the C++ binding of GLib, GObject and GIO (glibmm-2.4, giomm-2.4: the ABI gtkmm 3 is written on;
# ../gtkmm runs this), as static libraries over the GLib port and libsigc++ 2 (../sigcxx). Licence:
# LGPL-2.1-or-later (COPYING). The release's own generated sources are built (no maintainer mode, so no mm-common,
# m4 or Perl's XML modules); its tests, examples and the
# maintainers' program that writes a binding's definitions are not. C++ with exceptions (Glib::Error is thrown).
# .cache/ports/dev-threads; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
export OSSYS_CXX_EXCEPTIONS=1
m_up_to_date glibmm glib sigcxx && [ -f "$dev/lib/libgiomm-2.4.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/glibmm/2.66/glibmm-2.66.9.tar.xz 5a026e5602085307c7dcb72b71b07261c40f80914277bef5f8d7f2ecab739bec)"
cd "$src"
sed -i "/^subdir('tests')/d" meson.build
sed -i "/^subdir('extra_defs_gen')/d" tools/meson.build
m_build -Dmaintainer-mode=false -Dbuild-documentation=false -Dbuild-examples=false -Dbuild-deprecated-api=true -Dwarnings=min
for l in glibmm-2.4 giomm-2.4; do [ -f "$dev/lib/lib$l.a" ] || { echo "port: glibmm: no lib$l.a" >&2; exit 1; }; done
mark_built glibmm
echo "port: glibmm 2.66.9 (threads) -> $(du -ck "$dev"/lib/lib{glibmm,giomm}-2.4.a | tail -1 | cut -f1) KiB"
