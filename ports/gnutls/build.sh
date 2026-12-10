#!/usr/bin/env bash
# GnuTLS 3.8.14, TLS for the GTK stack's programs (Claws Mail, which needs GnuTLS itself: its SSL code, its OAuth2
# requests and its stored-password encryption are written to GnuTLS's API, and libetpan is built over it too).
# A static library in .cache/ports/dev-threads, threads only as the GTK stack is (components/ossys-lgpl/ports/gtk3/NOTES.md).
# Unpatched (its crypto-auditing context, taken from __builtin_return_address, which WebAssembly has not, is
# given as the "orphaned" one; auditing is off in any case). Licence: LGPL-2.1-or-later (the library; COPYING.LESSERv2).
#
# Over Nettle (../nettle) and GMP (../gmp), libtasn1 (../libtasn1), and GnuTLS's own copy of libunistring
# (--with-included-unistring).
# Left out: p11-kit (PKCS #11 tokens), IDN, TPM, the compression of certificates (zlib, brotli, zstd), the
# OpenSSL compatibility layer, hardware acceleration (none for WebAssembly), the tools, tests, documentation and
# translations. The trust store is the system's CA bundle, /etc/ssl/certs/ca-certificates.crt (the curl recipe's,
# in the image). Nothing in the image: programs link it.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date gnutls gmp nettle libtasn1 && [ -f "$dev/lib/libgnutls.a" ] && exit 0

src="$(fetch https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.14.tar.xz 7e2d258071f5db9620aa7ff34259331d004f7beafa3eb18560cfaf60acfbf02a)"
cd "$src"
export PKG_CONFIG="$pkgconfig"
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --libdir="$dev/lib" --enable-static --disable-shared \
  --with-included-unistring --without-p11-kit --without-idn \
  --without-tpm --without-tpm2 --without-zlib --without-brotli --without-zstd --without-leancrypto \
  --disable-hardware-acceleration --disable-padlock --disable-openssl-compatibility --disable-tools --disable-doc \
  --disable-manpages --disable-tests --disable-full-test-suite --disable-nls --disable-guile --disable-libdane \
  --disable-cxx --disable-ktls --disable-afalg --disable-valgrind-tests \
  --with-default-trust-store-file=/etc/ssl/certs/ca-certificates.crt --with-system-priority-file=/etc/gnutls/config \
  GMP_CFLAGS="-I$dev/include" GMP_LIBS="-L$dev/lib -lgmp" CFLAGS="-O2 -pthread -DCRAU_AUTO_CONTEXT=-1L" LDFLAGS="-pthread"
quietly build.log nice make -j4 -C gl
quietly build-lib.log nice make -j4 -C lib
quietly install.log make -C lib install
quietly install-h.log make -C lib/includes install
rm -f "$dev/lib/libgnutls.la"
mark_built gnutls
echo "port: gnutls 3.8.14 (threads) -> $(( $(stat -c %s "$dev/lib/libgnutls.a") / 1024 )) KiB"
