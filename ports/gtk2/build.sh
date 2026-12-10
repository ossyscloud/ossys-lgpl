#!/usr/bin/env bash
# GTK 2.24.33 (the last GTK 2 release), as static libraries (gtk-x11-2.0, gdk-x11-2.0) for X11 only, for programs not
# yet moved to GTK 3 (HexChat: ../hexchat). Licence: LGPL-2.0-or-later (COPYING). A separate library, built here from
# its own sources, unpatched, linked only into the programs that use it, which ship its licence. It sits on the GTK
# stack's own GLib, Pango, cairo, ATK and gdk-pixbuf (components/ossys-lgpl/ports/gtk3/NOTES.md), threaded, into
# .cache/ports/dev-threads beside GTK 3 (its headers in include/gtk-2.0, its .pc files gtk+-2.0 and gdk-2.0);
# nothing in the image.
#
# Only gdk and gtk are built (no demos, tests, gail, theme engines or print backends: --disable-modules, so a static
# GTK loads nothing; input methods built in; no CUPS or PAPI). No MIT-SHM (OSSys shares no memory between processes),
# no Xinerama. Nothing is regenerated (--disable-rebuilds: the built-in icon cache comes made in the release).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
m_up_to_date gtk2 glib pango cairo atk gdk-pixbuf fribidi libx11-threads libxext-threads libxrender-threads \
  libxi-threads libxrandr-threads libxcursor-threads libxfixes-threads && [ -f "$dev/lib/libgtk-x11-2.0.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/gtk+/2.24/gtk+-2.24.33.tar.xz ac2ac757f5942d318a311a54b0c80b5ef295f299c2a73c632f6bfb1ff49cc6da)"
cd "$src"
log="$ports/gtk2-build"
rm -rf "$log" && mkdir -p "$log"
# (Configure's checks link small programs: without the loop pass. Newer compilers reject some of GTK 2's old C as
# errors by default; those stay warnings, as GTK 2 was written for them.)
OSSYS_CC_NOPOLL=1 quietly "$log/configure.log" env PKG_CONFIG="$pkgconfig" ./configure "${host_args[@]}" --prefix="$dev" \
  --enable-static --disable-shared --with-gdktarget=x11 --with-x --disable-modules --with-included-immodules=yes \
  --disable-cups --disable-papi --disable-introspection --disable-gtk-doc --disable-man --disable-rebuilds \
  --disable-shm --disable-xinerama --disable-glibtest --disable-visibility --with-xinput=yes \
  CFLAGS="-O2 -pthread -Wno-error=incompatible-pointer-types -Wno-error=int-conversion -Wno-error=implicit-function-declaration -Wno-error=incompatible-function-pointer-types" \
  LDFLAGS="-pthread"
quietly "$log/gdk.log" nice make -j4 -C gdk
quietly "$log/gtk.log" nice make -j4 -C gtk libgtk-x11-2.0.la
quietly "$log/install.log" make -C gdk install-libLTLIBRARIES install-gdkincludeHEADERS install-exec-local
quietly "$log/install-x11.log" make -C gdk/x11 install-libgdkincludeHEADERS
quietly "$log/install-gtk.log" make -C gtk install-libLTLIBRARIES install-gtkincludeHEADERS
quietly "$log/install-pc.log" make install-pkgconfigDATA
cp gtk+-x11-2.0.pc "$dev/lib/pkgconfig/gtk+-2.0.pc"
cp gdk-x11-2.0.pc "$dev/lib/pkgconfig/gdk-2.0.pc"
# (Not built: gail and the unix print dialogs' .pc files. The .la files name libraries by path; static linking goes
# by the .pc files.)
rm -f "$dev/lib/pkgconfig/gail.pc" "$dev/lib/pkgconfig/gtk+-unix-print-2.0.pc" \
  "$dev/lib/libgtk-x11-2.0.la" "$dev/lib/libgdk-x11-2.0.la"
for l in gtk-x11-2.0 gdk-x11-2.0; do [ -f "$dev/lib/lib$l.a" ] || { echo "port: gtk2: no lib$l.a" >&2; exit 1; }; done
"$pkgconfig" --exists gtk+-2.0 || { echo "port: gtk2: no gtk+-2.0.pc" >&2; exit 1; }
mark_built gtk2
echo "port: gtk2 2.24.33 (threads, X11) -> $(du -ck "$dev"/lib/lib{gtk,gdk}-x11-2.0.a | tail -1 | cut -f1) KiB"
