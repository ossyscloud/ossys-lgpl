#!/usr/bin/env bash
# Nettle 3.10.2, the low-level cryptographic library under GnuTLS (../gnutls), as static libraries (libnettle,
# libhogweed) for the GTK stack's programs (Claws Mail). Unpatched. Licence: LGPL-3.0-or-later or GPL-2.0-or-later
# (COPYING.LESSERv3, COPYINGv2). Threads only, as the GTK stack is (components/ossys-lgpl/ports/gtk3/NOTES.md): built with
# ossys-cc -pthread into .cache/ports/dev-threads, over GMP (../gmp; GnuTLS calls GMP functions that Nettle's
# mini-gmp lacks). No assembly (there is none for WebAssembly), no OpenSSL glue, no documentation, no tools;
# nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date nettle gmp && [ -f "$dev/lib/libhogweed.a" ] && exit 0

src="$(fetch https://ftp.gnu.org/gnu/nettle/nettle-3.10.2.tar.gz fe9ff51cb1f2abb5e65a6b8c10a92da0ab5ab6eaf26e7fc2b675c45f1fb519b5)"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --libdir="$dev/lib" --enable-static --disable-shared \
  --disable-assembler --disable-openssl --disable-documentation --disable-fat --disable-x86-aesni \
  --with-include-path="$dev/include" --with-lib-path="$dev/lib" CFLAGS="-O2 -pthread" LDFLAGS="-pthread"
grep -q '^#define WITH_HOGWEED 1' config.h || { echo "port: nettle: configured without hogweed (GMP not found)" >&2; exit 1; }
quietly build.log nice make -j4 libnettle.a libhogweed.a nettle.pc hogweed.pc
quietly install.log make install-headers install-static install-pkgconfig
mark_built nettle
echo "port: nettle 3.10.2 (threads) ->$(( ($(stat -c %s "$dev/lib/libnettle.a") + $(stat -c %s "$dev/lib/libhogweed.a")) / 1024 )) KiB"
