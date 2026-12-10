#!/usr/bin/env bash
# Hunspell 1.7.2, the spell checker LibreOffice and Firefox use, as a static library for Enchant (../enchant), through
# which the GTK programs check spelling. Unpatched. Licence: MPL-1.1, GPL-2.0-or-later or LGPL-2.1-or-later, at the
# user's choice (COPYING, COPYING.LESSER, COPYING.MPL; license.hunspell, license.myspell). C++ (ossys-c++ -pthread,
# no exceptions: it throws none); threads only, as the GTK stack is: .cache/ports/dev-threads. The library alone
# (no hunspell command, no tools, no translations); nothing in the image but what links it. The dictionaries are
# ../dictionaries.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date hunspell && [ -f "$dev/lib/libhunspell-1.7.a" ] && exit 0

src="$(fetch https://github.com/hunspell/hunspell/releases/download/v1.7.2/hunspell-1.7.2.tar.gz 11ddfa39afe28c28539fe65fc4f1592d410c1e9b6dd7d8a91ca25d85e9ec65b8)"
cd "$src"
grep -Eq '\btry *\{|\bthrow\b' src/hunspell/*.cxx && { echo "port: hunspell: the library has a try block now; build it with -fexceptions" >&2; exit 1; }
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --enable-static --disable-shared --disable-nls \
  --without-ui --without-readline CXX="$repo/toolchains/musl/ossys-c++" CFLAGS="-O2 -pthread" CXXFLAGS="-O2 -pthread" \
  LDFLAGS="-pthread"
quietly build.log nice make -j4 -C src/hunspell
quietly install.log make -C src/hunspell install
quietly install-pc.log make install-pkgconfDATA
rm -f "$dev"/lib/libhunspell-*.la
mark_built hunspell
echo "port: hunspell 1.7.2 (threads) -> $(( $(stat -c %s "$dev/lib/libhunspell-1.7.a") / 1024 )) KiB"
