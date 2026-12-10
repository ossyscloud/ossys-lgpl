#!/usr/bin/env bash
# gnuplot 6.0.6 (its own licence, Copyright: free to use and to distribute, changes as patches), the plotting
# program: /usr/bin/gnuplot, its X11 driver /usr/libexec/gnuplot/6.0/gnuplot_x11, and its help, PostScript
# prologues, colour maps and demos in /usr/share/gnuplot/6.0. A separate program, shipped with its licence and
# a SOURCE note in /usr/share/doc/gnuplot.
#
# Terminals: the cairo ones (pngcairo, pdfcairo, epscairo, cairolatex: Pango over cairo, the GTK stack's
# libraries, threaded), the core ones (svg, dumb, postscript, canvas, latex...) and x11: `plot sin(x)` with
# DISPLAY set (the default environment has :0) draws in a window of its own through Xossys, as any X program,
# the X service starting on the connection. gnuplot_x11 is the outboard driver, an Xlib program gnuplot
# starts and writes to over a pipe; it reads the mouse and keys back over another. No Qt, wxWidgets, Lua
# (tikz), libgd (png, gif, jpeg: pngcairo is the PNG terminal), libcerf or plugins (dlopen).
#
# The prompt is gnuplot's own line editor (history, editing keys, completion of file names): libedit's could not
# be linked, as libedit forks (its vi mode runs an editor) and a program built with -ossys-sjlj cannot.
#
# Built with -ossys-sjlj, so with no Asyncify: gnuplot's errors and Ctrl-C return to the prompt by longjmp. Our
# changes are a patch (ossys.patch), as gnuplot's licence asks of a changed version, shipped in its doc directory
# with its version marked "patchlevel 6 (OSSys 1)": gnuplot started gnuplot_x11 by fork and exec, which is
# posix_spawn with the same pipes now (the kernel's); and it used sigsetjmp (which -ossys-sjlj does not
# lower) for its return to the prompt, plain setjmp now, with SIGINT and SIGFPE unblocked before the longjmp,
# which leaves their handler's mask as it was, as siglongjmp would have restored it. It still runs shell commands
# (`system`, `!`, `<` and `|` files) by popen and system, which are posix_spawn too. cairo, and its libpng and
# FreeType, are the -ossys-sjlj flavours (../cairo-sjlj, ../sjlj-libs). GLib names fork (its process spawning
# comes in with Pango's GIO, though gnuplot never spawns through it), so a fork that fails with ENOSYS is linked
# in place of the C library's (nofork.c).
#
# Its help file is made with the build machine's compiler (doc2gih), for the terminals built.
#
# gnuplot at its prompt and gnuplot_x11 with its window can be frozen at their waits for a suspended session:
# each is linked keeping its function names (src/gnuplot, with OSSYS_CC_DEBUG=1 since its
# fpcast link runs Binaryen; src/gnuplot_x11), and packages/cli/src/freeze-build.ts makes the installed ones with
# the wait-path lists beside this file (gnuplot.freeze, gnuplot_x11.freeze; ossys-cc gives no list to a program with
# threads or -ossys-sjlj). A list is recorded again with packages/cli/src/freeze-list.ts, as its header says.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port cairo-sjlj)/build.sh"
version=6.0.6
url="https://downloads.sourceforge.net/project/gnuplot/gnuplot/$version/gnuplot-$version.tar.gz"
sha=9d39d8499c9533550144092375aac45ba8bf0c18c9cee50897fe411b6d93004e
linked="$ports/gnuplot-$version/src"
finish() {
  mkdir -p "$out/usr/bin" "$out/usr/libexec/gnuplot/6.0"
  node "$repo/packages/cli/src/freeze-build.ts" "$linked/gnuplot" "$(port gnuplot)/gnuplot.freeze" "$out/usr/bin/gnuplot"
  node "$repo/packages/cli/src/freeze-build.ts" "$linked/gnuplot_x11" "$(port gnuplot)/gnuplot_x11.freeze" "$out/usr/libexec/gnuplot/6.0/gnuplot_x11"
}
m_up_to_date gnuplot cairo-sjlj pango libx11-threads sjlj-libs "$(port gnuplot)/nofork.c" "$(port gnuplot)/ossys.patch" && [ -x "$out/usr/bin/gnuplot" ] \
  && [ -f "$linked/gnuplot" ] && [ -f "$linked/gnuplot_x11" ] && { finish; exit 0; }

src="$(fetch "$url" "$sha")"
cd "$src"
m_patch "$src" "$(port gnuplot)/ossys.patch"

export OSSYS_CC_SJLJ=1
sj="$ports/dev-threads-sjlj"
# (The X11 headers and libraries are the threaded flavours, in dev-threads with the rest.)
quietly configure.log ./configure "${host_args[@]}" --prefix=/usr --libexecdir=/usr/libexec \
  CC="$CC -pthread" CFLAGS="-O2" CPPFLAGS="-I$dev/include" LDFLAGS="-pthread -L$ports/cairo-sjlj/lib -L$sj/lib -L$dev/lib" \
  PKG_CONFIG="$pkgconfig" ac_cv_func_sigsetjmp=no \
  --with-x --x-includes="$dev/include" --x-libraries="$dev/lib" --with-cairo --with-readline=builtin \
  --without-qt --disable-wxwidgets --without-lua --without-libcerf --without-gd --without-caca --disable-plugins \
  --disable-x11-external --without-latex --without-tutorial
grep -q '^#define X11 1\|^#define X11$' config.h || { echo "port: gnuplot: configured without X11" >&2; exit 1; }
! grep -q '^#define HAVE_SIGSETJMP' config.h || { echo "port: gnuplot: sigsetjmp, which -ossys-sjlj does not lower" >&2; exit 1; }
# (fork for GLib, which -ossys-sjlj cannot have: nofork.c.)
"$CC" -pthread -O2 -Wall -Werror -c "$(port gnuplot)/nofork.c" -o nofork.o
ld="-pthread -L$ports/cairo-sjlj/lib -L$sj/lib -L$dev/lib $src/nofork.o"
quietly build-x11.log nice make -j4 -C src gnuplot_x11 LDFLAGS="$ld"
# (gnuplot is linked as GTK programs are, with fpcast for 17 parameters: GObject, under Pango, calls functions
# through pointers of other types, ../gtk3/link.sh. gnuplot_x11, Xlib alone, needs none.)
OSSYS_CC_DEBUG=1 OSSYS_CC_FPCAST=17 quietly build.log nice make -j4 -C src LDFLAGS="$ld"
# (The help file, by the build machine's compiler: the terminals' sections are those config.h says were built.)
quietly doc.log make -C docs gnuplot.gih CC=gcc CFLAGS=-O2 CPPFLAGS= LDFLAGS= LIBS=

rm -rf stage && mkdir stage
quietly install.log make -C src install DESTDIR="$src/stage"
quietly install-share.log make -C share install DESTDIR="$src/stage"
quietly install-term.log make -C term install-jsDATA install-postscriptDATA DESTDIR="$src/stage"
finish
data="$out/usr/share/gnuplot"
rm -rf "$data" && mkdir -p "$data"
cp -r stage/usr/share/gnuplot/6.0 "$data/"
rm -rf "$data/6.0/qt" "$data/6.0/lua"
install -m 644 docs/gnuplot.gih "$data/6.0/gnuplot.gih"
# The demos, as `load "/usr/share/gnuplot/6.0/demo/all.dem"` (from that directory) runs them; less the build files.
mkdir -p "$data/6.0/demo"
cp -r demo/. "$data/6.0/demo/"
rm -rf "$data/6.0/demo"/{Makefile*,plugin,html}

doc="$out/usr/share/doc/gnuplot"
rm -rf "$doc" && mkdir -p "$doc/ossys"
install -m 644 -t "$doc" Copyright
install -m 644 -t "$doc/ossys" "$(port gnuplot)/build.sh" "$(port gnuplot)/nofork.c" "$(port gnuplot)/ossys.patch"
cat > "$doc/SOURCE" <<EOT
gnuplot $version, as built for OSSys: /usr/bin/gnuplot and /usr/libexec/gnuplot/6.0/gnuplot_x11, with its help,
PostScript prologues, colour maps and demos in /usr/share/gnuplot/6.0.

gnuplot is free software under its own licence (Copyright, here), which allows a changed version to be
distributed as the released source with a patch: OSSys's changes are ossys/ossys.patch (applied to the release,
which is otherwise unchanged; this version calls itself "patchlevel 6 (OSSys 1)"). It is built by
ossys/build.sh (OSSys's components/ossys-lgpl/ports/gnuplot/build.sh, copied here) with the configuration written there.
After linking, OSSys's packages/cli/src/freeze-build.ts rewrote both programs with the wait-path lists
gnuplot.freeze and gnuplot_x11.freeze beside the recipe (Binaryen's Asyncify on the functions listed, which
changes how the program can be paused, not what it does). Those, and OSSys's other build scripts, are in
/usr/share/doc/ossys-source/ossys-ports.tar.xz.
The primary contact for the support of this modified version is the OSSys project, which distributes it:
https://github.com/ossyscloud (not gnuplot's authors). For gnuplot itself: http://www.gnuplot.info.

  gnuplot's release:  $url
                      SHA-256 $sha

Compiled by OSSys's ossys-cc (clang for WebAssembly) with -pthread -ossys-sjlj, and linked with, unmodified:
cairo, Pango, HarfBuzz, fribidi, fontconfig, FreeType, libpng, zlib, pixman, GLib, libxml2, PCRE2, libffi
(their licences: LGPL-2.1 or MPL-1.1, LGPL-2.1, MIT, LGPL-2.1, MIT, FTL, libpng, zlib, MIT, LGPL-2.1, MIT, BSD,
MIT), libX11, libxcb, libXau, libXext and libXrender (MIT).
EOT
mark_built gnuplot
echo "port: gnuplot $version -> $out/usr/bin/gnuplot ($(( $(stat -c %s "$out/usr/bin/gnuplot") / 1024 )) KiB), gnuplot_x11 $(( $(stat -c %s "$out/usr/libexec/gnuplot/6.0/gnuplot_x11") / 1024 )) KiB, data $(du -sk "$data" | cut -f1) KiB"
