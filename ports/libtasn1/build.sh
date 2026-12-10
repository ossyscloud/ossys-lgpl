#!/usr/bin/env bash
# libtasn1 4.21.0, ASN.1 DER for GnuTLS (../gnutls), as a static library. Unpatched. Licence: LGPL-2.1-or-later (the
# library; COPYING.LESSERv2). Threads only, as the GTK stack is (components/ossys-lgpl/ports/gtk3/NOTES.md): built with ossys-cc
# -pthread into .cache/ports/dev-threads; the library alone (no tools, documentation or tests); nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date libtasn1 && [ -f "$dev/lib/libtasn1.a" ] && exit 0

src="$(fetch https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.21.0.tar.gz 1d8a444a223cc5464240777346e125de51d8e6abf0b8bac742ac84609167dc87)"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --libdir="$dev/lib" --enable-static --disable-shared \
  --disable-doc --disable-valgrind-tests --disable-gcc-warnings CFLAGS="-O2 -pthread" LDFLAGS="-pthread"
quietly build.log nice make -j4 -C lib
quietly install.log make -C lib install
rm -f "$dev/lib/libtasn1.la"
mark_built libtasn1
echo "port: libtasn1 4.21.0 (threads) -> $(( $(stat -c %s "$dev/lib/libtasn1.a") / 1024 )) KiB"
