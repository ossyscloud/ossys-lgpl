#!/usr/bin/env bash
# GMP 6.3.0, arbitrary-precision arithmetic, as a static library for Nettle's public-key half (libhogweed) and so
# GnuTLS (../nettle, ../gnutls). Unpatched. Licence: LGPL-3.0-or-later or GPL-2.0-or-later (COPYING.LESSERv3,
# COPYINGv2). Threads only, as the GTK stack is (components/ossys-lgpl/ports/gtk3/NOTES.md): built with ossys-cc -pthread into
# .cache/ports/dev-threads. Generic C (--disable-assembly: there is no WebAssembly assembly), no C++ class
# library; nothing in the image. (Nettle's own mini-gmp lacks functions GnuTLS 3.8 calls: mpz_inits, mpz_clears.)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date gmp && [ -f "$dev/lib/libgmp.a" ] && exit 0

src="$(fetch https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898)"
cd "$src"
# (GMP's configure knows no wasm32 host: the generic C "none" CPU with a 32-bit ABI.)
quietly configure.log ./configure --host=none-unknown-linux-musl --build="$(gcc -dumpmachine)" --prefix="$dev" \
  --libdir="$dev/lib" --enable-static --disable-shared --disable-assembly --disable-cxx ABI=standard \
  CFLAGS="-O2 -pthread" LDFLAGS="-pthread"
quietly build.log nice make -j4
quietly install.log make install-libLTLIBRARIES install-nodist_includeexecHEADERS
rm -f "$dev/lib/libgmp.la"
mark_built gmp
echo "port: gmp 6.3.0 (threads, generic C) -> $(( $(stat -c %s "$dev/lib/libgmp.a") / 1024 )) KiB"
