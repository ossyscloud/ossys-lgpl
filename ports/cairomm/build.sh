#!/usr/bin/env bash
# cairomm 1.14.6, the C++ binding of cairo (cairomm-1.0, the ABI gtkmm 3 is written on; ../gtkmm runs this), as a
# static library over the cairo port and libsigc++ 2 (../sigcxx). Unpatched. Licence: LGPL-2.0-or-later (COPYING).
# No documentation, examples or tests (they need Boost's test library). C++ with exceptions (cairo's errors are
# thrown). .cache/ports/dev-threads; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
export OSSYS_CXX_EXCEPTIONS=1
m_up_to_date cairomm cairo sigcxx && [ -f "$dev/lib/libcairomm-1.0.a" ] && exit 0

src="$(fetch https://www.cairographics.org/releases/cairomm-1.14.6.tar.xz 7e0d5c7f29175d573a03ab5c45aef63f48dd91a5caf335a404cd763e4b7cea4a)"
cd "$src"
m_build -Dmaintainer-mode=false -Dbuild-documentation=false -Dbuild-examples=false -Dbuild-tests=false -Dwarnings=min
mark_built cairomm
echo "port: cairomm 1.14.6 (threads) -> $(( $(stat -c %s "$dev/lib/libcairomm-1.0.a") / 1024 )) KiB"
