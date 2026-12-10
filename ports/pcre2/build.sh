#!/usr/bin/env bash
# PCRE2 10.47, the regular expression library (8-bit only), as a static library for GLib's GRegex.
# Unpatched. Licence: BSD-3-Clause with the PCRE2 exception (LICENCE.md). No JIT (it writes machine
# code), no pcre2grep, no pcre2test. Threads only, as GLib is: built with ossys-cc -pthread into
# .cache/ports/dev-threads; nothing in the image. (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date pcre2 && [ -f "$dev/lib/libpcre2-8.a" ] && exit 0

src="$(fetch https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.47/pcre2-10.47.tar.gz c08ae2388ef333e8403e670ad70c0a11f1eed021fd88308d7e02f596fcd9dc16)"
cd "$src"
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --enable-static --disable-shared --disable-jit \
  --enable-pcre2-8 --disable-pcre2-16 --disable-pcre2-32 --disable-pcre2grep-libz --disable-pcre2grep-libbz2 \
  --disable-pcre2test-libedit --disable-pcre2test-libreadline CFLAGS="-O2 -pthread"
quietly build.log nice make -j4
quietly install.log make install
rm -f "$dev"/bin/pcre2*
[ -f "$dev/lib/libpcre2-8.a" ] && [ -f "$dev/lib/pkgconfig/libpcre2-8.pc" ]
mark_built pcre2
echo "port: pcre2 10.47 (threads) -> $(( $(stat -c %s "$dev/lib/libpcre2-8.a") / 1024 )) KiB"
