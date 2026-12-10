#!/usr/bin/env bash
# cairo 1.18.4 compiled with -ossys-sjlj, for programs built with that option that draw with cairo (gnuplot,
# Graphviz): cairo calls setjmp itself (its scan converters and its PNG reader and writer), and a program with no
# Asyncify can have no object that calls the C library's setjmp (toolchains/ports/sjlj-libs says why). The same
# tarball and configuration as components/ossys-lgpl/ports/cairo (threads), unpacked into a directory of this recipe's own;
# only the library is kept, in .cache/ports/cairo-sjlj/lib (the headers are the ordinary flavour's, in
# dev-threads). A program puts that directory, then dev-threads-sjlj's (libpng and FreeType), before dev-threads.
# Nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port sjlj-libs)/build.sh"
to="$ports/cairo-sjlj"
m_up_to_date cairo-sjlj cairo sjlj-libs && [ -f "$to/lib/libcairo.a" ] && exit 0

work="$ports/cairo-sjlj-src"
file="$ports/cairo-1.18.4.tar.xz"
[ -f "$file" ] || curl -fsSL -o "$file" https://cairographics.org/releases/cairo-1.18.4.tar.xz
echo "445ed8208a6e4823de1226a74ca319d3600e83f6369f99b14265006599c32ccb  $file" | sha256sum -c - >/dev/null
rm -rf "$work" && mkdir -p "$work" && tar -xf "$file" -C "$work" --strip-components=1
cd "$work"
# (As m_build, but built only: nothing is installed into dev-threads. libpng's headers are the same in both flavours.)
OSSYS_CC_NOPOLL=1 quietly setup.log env -u CC -u AR -u RANLIB -u STRIP -u PKG_CONFIG "$meson" setup _ossys \
  --cross-file "$cross" --prefix="$to" --libdir=lib --buildtype=release -Doptimization=2 -Ddefault_library=static \
  -Dwrap_mode=nofallback -Dc_args="['-ossys-sjlj']" \
  -Dfontconfig=enabled -Dfreetype=enabled -Dpng=enabled -Dxlib=enabled -Dxcb=disabled -Dxlib-xcb=disabled -Dzlib=enabled \
  -Dtests=disabled -Dlzo=disabled -Dgtk2-utils=disabled -Dglib=enabled -Dspectre=disabled -Dsymbol-lookup=disabled \
  -Dquartz=disabled -Ddwrite=disabled -Dtee=disabled -Dgtk_doc=false
quietly build.log nice "$meson" compile -C _ossys -j 4 cairo
if "$WASI_SDK_PATH/bin/llvm-nm" -A _ossys/src/libcairo.a 2>/dev/null | grep -E ' U (_?setjmp|_?longjmp|sigsetjmp|siglongjmp)$'; then
  echo "port: cairo-sjlj: libcairo.a still calls the C library's setjmp or longjmp" >&2; exit 1
fi
rm -rf "$to" && mkdir -p "$to/lib"
install -m 644 _ossys/src/libcairo.a "$to/lib/libcairo.a"
mark_built cairo-sjlj
echo "port: cairo-sjlj -> $to/lib/libcairo.a ($(( $(stat -c %s "$to/lib/libcairo.a") / 1024 )) KiB)"
