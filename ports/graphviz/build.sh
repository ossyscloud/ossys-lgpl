#!/usr/bin/env bash
# Graphviz 16.1.2 (EPL-1.0), graph drawing: /usr/bin/dot, with neato, fdp, sfdp, circo, twopi, osage and patchwork
# as links to it (dot chooses its layout by the name it is run by, as on any system), gvpr, and the graph tools
# (gc, acyclic, tred, ccomps, sccmap, unflatten, nop, bcomps, gvcolor, gvpack, gvgen, dijkstra, gml2gv, gv2gml,
# graphml2gv, gxl2gv, gv2gxl, mm2gv). A separate program, shipped with its licence and a SOURCE note in
# /usr/share/doc/graphviz.
#
# Its plugins are compiled into dot (Graphviz's own static build, dot_static, which loads none: DEMAND_LOADING=0):
# the layouts (dot, neato and its kin), the core renderers (SVG, PostScript, xdot and json, the dot formats,
# imagemap, fig, pic, VML...) and Pango over cairo (png, pdf, ps, svg by cairo), with the fonts fontconfig finds
# (/etc/fonts: Times, Helvetica and Courier come out as Liberation, as in Office documents). Built here into this
# recipe's own directory: Expat (MIT, 2.9.0), which reads HTML-like labels and GraphML, and GTS (LGPL-2.0-or-later,
# 0.7.6), the triangulation for removing overlaps (sfdp's default; without it sfdp draws nothing). No Tcl or other
# language bindings, X, GTK, GD, rsvg, Ghostscript, Poppler, WebP, Smyrna, gvedit, gvmap, mingle or edgepaint.
#
# Built with -ossys-sjlj and no Asyncify: gvpr's errors return by longjmp, and nothing forks. C++ (overlap
# removal, gvpack) with exceptions (ossys-c++ -fexceptions). cairo, libpng and FreeType are the -ossys-sjlj flavours
# (../cairo-sjlj, ../sjlj-libs), and GLib's fork the one that fails with ENOSYS (../gnuplot/nofork.c), as for gnuplot.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port cairo-sjlj)/build.sh"
version=16.1.2
url="https://gitlab.com/api/v4/projects/4207231/packages/generic/graphviz-releases/$version/graphviz-$version.tar.xz"
sha=9780938f03659e2effbbfbbaec94940108e794199b73196fa339ca911890e8c9
expat_url=https://github.com/libexpat/libexpat/releases/download/R_2_9_0/expat-2.9.0.tar.xz
expat_sha=1e6371862cc31999b368c3b89b49994f0677e1bab5f1b2b85ae3741f5d803051
gts_url=https://downloads.sourceforge.net/project/gts/gts/0.7.6/gts-0.7.6.tar.gz
gts_sha=059c3e13e3e3b796d775ec9f96abdce8f2b3b5144df8514eda0cc12e13e8b81e
m_up_to_date graphviz cairo-sjlj pango sjlj-libs "$(port gnuplot)/nofork.c" && [ -x "$out/usr/bin/dot" ] && exit 0

build="$ports/graphviz-build"
rm -rf "$build" && mkdir -p "$build/pc"
export OSSYS_CC_SJLJ=1
sj="$ports/dev-threads-sjlj"
"$CC" -pthread -O2 -Wall -Werror -c "$(port gnuplot)/nofork.c" -o "$build/nofork.o"

# ---- Expat, static and threaded, for this program alone.
esrc="$(fetch "$expat_url" "$expat_sha")"
(cd "$esrc" && quietly configure.log ./configure "${host_args[@]}" --prefix="$build/expat" --enable-static --disable-shared \
  --without-docbook --without-examples --without-tests --without-xmlwf CFLAGS="-O2 -pthread" \
  && quietly build.log nice make -j4 && quietly install.log make install)
cp "$build/expat/lib/pkgconfig/expat.pc" "$build/pc/"

# ---- GTS, static and threaded, for this program alone: the triangulation that sfdp's default overlap removal (prism),
# and neato's and fdp's when asked for, need. Compiled here file by file (its 2006 build system knows no WebAssembly);
# its predicates_init.h is made by its own predicates_init.c built with the build machine's compiler (IEEE doubles
# alike on both, the x86's rounded as SSE does, no x87).
gsrc="$(fetch "$gts_url" "$gts_sha")"
printf '#define HAVE_STDLIB_H 1\n#define HAVE_STRING_H 1\n#define HAVE_UNISTD_H 1\n#define GTS_INTERFACE_AGE 1\n#define GTS_BINARY_AGE 1\n' > "$gsrc/config.h"
(cd "$gsrc/src" && gcc -O2 -I.. predicates_init.c -o predicates_init -lm && ./predicates_init > predicates_init.h)
gobjs=()
for f in $(sed -n '/^libgts_la_SOURCES/,/^$/p' "$gsrc/src/Makefile.am" | grep -o '[a-z0-9_]*\.c'); do
  "$CC" -pthread -O2 -I"$gsrc" -I"$gsrc/src" $("$pkgconfig" --cflags glib-2.0) -DG_LOG_DOMAIN='"Gts"' -c "$gsrc/src/$f" -o "$build/gts-${f%.c}.o" \
    >>"$build/gts.log" 2>&1 || { tail -30 "$build/gts.log" >&2; exit 1; }
  gobjs+=("$build/gts-${f%.c}.o")
done
mkdir -p "$build/gts/lib" "$build/gts/include"
"$AR" rcs "$build/gts/lib/libgts.a" "${gobjs[@]}"
install -m 644 -t "$build/gts/include" "$gsrc/src/gts.h" "$gsrc/src/gtsconfig.h"
cat > "$build/pc/gts.pc" <<EOT
Name: GTS (OSSys, static, threads)
Description: GNU Triangulated Surface library
Version: 0.7.6
Requires: glib-2.0
Libs: -L$build/gts/lib -lgts -lm
Cflags: -I$build/gts/include
EOT
pc="$build/pkg-config"
cat > "$pc" <<EOT
#!/bin/sh
unset PKG_CONFIG_PATH PKG_CONFIG_SYSROOT_DIR
PKG_CONFIG_LIBDIR='$build/pc:$dev/lib/pkgconfig:$dev/share/pkgconfig:$pcdir' exec /usr/bin/pkg-config --static "\$@"
EOT
chmod +x "$pc"

# ---- Graphviz.
src="$(fetch "$url" "$sha")"
cd "$src"
# (Its own Expat's directory first: dev-threads has had another Expat, older, since 27 Dec 2026, which the linker
# otherwise finds before the one the headers here are of.)
ld="-pthread -L$build/expat/lib -L$ports/cairo-sjlj/lib -L$sj/lib -L$dev/lib $build/nofork.o -Wl,--strip-all"
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --enable-static --disable-shared --disable-ltdl \
  CC="$CC -pthread" CXX="$repo/toolchains/musl/ossys-c++ -pthread -fexceptions" CFLAGS="-O2" CXXFLAGS="-O2" \
  CPPFLAGS="-I$dev/include" LDFLAGS="$ld" PKG_CONFIG="$pc" \
  --with-pangocairo --with-expat --without-x --without-gdk --without-gdk-pixbuf --without-gtk --without-gtkgl --without-gtkglext \
  --with-gts --without-rsvg --without-poppler --without-ghostscript --without-lasi --without-webp --without-libgd \
  --without-qt --without-glut --without-devil --without-ann --without-glade --without-smyrna --without-freetype2 \
  --disable-swig --disable-sharp --disable-go --disable-guile --disable-java --disable-lua --disable-perl --disable-php \
  --disable-python --disable-python3 --disable-r --disable-ruby --disable-tcl --disable-man-pdfs
grep -q '^#define HAVE_EXPAT 1' config.h || { echo "port: graphviz: configured without expat" >&2; exit 1; }
grep -q '^#define HAVE_GTS 1' config.h || { echo "port: graphviz: configured without GTS" >&2; exit 1; }
grep -q 'pangocairo: *Yes' configure.log || { echo "port: graphviz: configured without Pango and cairo" >&2; exit 1; }
quietly build.log nice make -j4
# (dot and gvpack again, linked as GTK programs are, with fpcast for 17 parameters: GObject, under Pango, calls functions
# through pointers of other types (../gtk3/link.sh), and GTS is on GLib. The other tools have neither, and need none.)
rm -f cmd/dot/dot_static cmd/tools/gvpack
OSSYS_CC_FPCAST=17 quietly build-dot.log nice make -C cmd/dot dot_static
OSSYS_CC_FPCAST=17 quietly build-gvpack.log nice make -C cmd/tools gvpack
rm -rf stage && mkdir stage
quietly install.log make install DESTDIR="$src/stage"

mkdir -p "$out/usr/bin"
install -m 755 stage/usr/bin/dot_static "$out/usr/bin/dot"
for l in neato fdp sfdp circo twopi osage patchwork; do ln -sf dot "$out/usr/bin/$l"; done
tools="gvpr gc acyclic tred ccomps sccmap unflatten nop bcomps gvcolor gvpack gvgen dijkstra gml2gv gv2gml graphml2gv gxl2gv gv2gxl mm2gv"
for t in $tools; do
  if [ -L "stage/usr/bin/$t" ]; then ln -sf "$(readlink "stage/usr/bin/$t")" "$out/usr/bin/$t"
  else install -m 755 "stage/usr/bin/$t" "$out/usr/bin/$t"; fi
done
# gvpr's library of programs, where it looks (GVPRPATH's default).
data="$out/usr/share/graphviz"
rm -rf "$data" && mkdir -p "$data"
cp -r stage/usr/share/graphviz/gvpr "$data/"

doc="$out/usr/share/doc/graphviz"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/expat" "$doc/gts"
install -m 644 -t "$doc" COPYING
install -m 644 "$esrc/COPYING" "$doc/expat/COPYING"
install -m 644 "$gsrc/COPYING" "$doc/gts/COPYING"
install -m 644 -t "$doc/ossys" "$(port graphviz)/build.sh" "$(port gnuplot)/nofork.c"
cat > "$doc/SOURCE" <<EOT
Graphviz $version, as built for OSSys: /usr/bin/dot (with neato, fdp, sfdp, circo, twopi, osage and patchwork as
links to it), gvpr and the graph tools in /usr/bin, gvpr's library in /usr/share/graphviz/gvpr. Unchanged.

Graphviz is free software under the Eclipse Public License 1.0 (COPYING, here). Its source:

  Graphviz's release:  $url
                       SHA-256 $sha

Built by ossys/build.sh (OSSys's components/ossys-lgpl/ports/graphviz/build.sh, copied here) with the configuration written
there, compiled by OSSys's ossys-cc and ossys-c++ (clang for WebAssembly) with -pthread -ossys-sjlj; dot is
Graphviz's own dot_static, with its plugins built in. ossys/nofork.c (OSSys's own) is linked in place of the C
library's fork.

Linked with, unmodified: Expat 2.9.0 (MIT: expat/COPYING here; $expat_url), GTS 0.7.6
(LGPL-2.0-or-later: gts/COPYING here; $gts_url; its library compiled file by file, as
ossys/build.sh says), cairo, Pango, HarfBuzz,
fribidi, fontconfig, FreeType, libpng, zlib, pixman, GLib, libxml2, PCRE2, libffi, libX11, libxcb, libXau,
libXext and libXrender (LGPL-2.1 or MPL-1.1, LGPL-2.1, MIT, LGPL-2.1, MIT, FTL, libpng, zlib, MIT, LGPL-2.1,
MIT, BSD, MIT, MIT).
EOT
mark_built graphviz
sizes=""; for f in dot gvpr gc gvpack; do sizes="$sizes $f $(( $(stat -c %s "$out/usr/bin/$f") / 1024 ))"; done
echo "port: graphviz $version -> $out/usr/bin (KiB:$sizes; all $(cd "$out/usr/bin" && du -ckL dot $tools | tail -1 | cut -f1))"
