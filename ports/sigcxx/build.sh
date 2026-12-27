#!/usr/bin/env bash
# libsigc++ 2.12.1, the typesafe callbacks (signals and slots) the C++ bindings of the GTK stack are written on
# (glibmm 2.4, gtkmm 3: ../gtkmm, which runs this), as a static library. Unpatched. Licence: LGPL-2.1-or-later
# (COPYING). C++ with exceptions (WebAssembly's own, OSSYS_CXX_EXCEPTIONS=1), as every program that links it is.
# No documentation, examples or tests. .cache/ports/dev-threads; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
export OSSYS_CXX_EXCEPTIONS=1
m_up_to_date sigcxx libcxx-threads && [ -f "$dev/lib/libsigc-2.0.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/libsigc++/2.12/libsigc++-2.12.1.tar.xz a9dbee323351d109b7aee074a9cb89ca3e7bcf8ad8edef1851f4cf359bd50843)"
cd "$src"
m_build -Dmaintainer-mode=false -Dbuild-documentation=false -Dbuild-examples=false -Dbuild-tests=false -Dvalidation=false \
  -Dbenchmark=false -Dbuild-deprecated-api=true
mark_built sigcxx
echo "port: libsigc++ 2.12.1 (threads) -> $(( $(stat -c %s "$dev/lib/libsigc-2.0.a") / 1024 )) KiB"
