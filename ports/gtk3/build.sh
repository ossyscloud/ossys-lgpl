#!/usr/bin/env bash
# GTK 3.24.52, as static libraries (gtk-3, gdk-3, gailutil-3) for X11 only: no Wayland, Broadway,
# Windows or macOS backends, the print backends file (Print to File) and lpr compiled in (a static GTK has
# no modules to load: static-print-backends.patch builds none, print-backends.patch compiles those two into
# the library and has GTK find them by name; its lpr backend hands lpr a PDF, titled, and names the printer
# after the browser, from `lpstat -d`: the page prints it), input methods built in, no colord, no cloud providers, no tracker, no
# introspection, no demos, examples or tests. Its file chooser dialogs are the system's own chooser where they can be
# (file-chooser.patch and gtkfilechooserossys.c, which is compiled into libgtk-3.a with the base's C bindings,
# packages/c/ossys.c: ADR 0164). Licence: LGPL-2.1-or-later (COPYING). A separate library,
# built here from its own sources, linked only into GTK programs, which ship its licence.
#
# GTK's X11 backend requires at-spi2-atk's bridge, which needs D-Bus: this recipe writes a stand-in
# (a header whose atk_bridge_adaptor_init does nothing, and a .pc naming no library), so GTK is built
# unpatched for it. Its GSettings schemas are installed under .cache/ports/dev-threads/share and compiled
# by the program that ships them. .cache/ports/dev-threads; nothing in the image.
# (components/ossys-lgpl/ports/gtk3/NOTES.md)
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(dirname "$0")/meson.sh"
m_up_to_date gtk3 glib pango cairo atk gdk-pixbuf libepoxy fribidi libx11-threads libxi-threads libxrandr-threads \
  libxcursor-threads libxfixes-threads "$gtk3/static-print-backends.patch" "$gtk3/print-backends.patch" \
  "$gtk3/file-chooser.patch" "$gtk3/gtkfilechooserossys.c" "$gtk3/gtkfilechooserossys.h" && [ -f "$dev/lib/libgtk-3.a" ] && exit 0

# The stand-in for at-spi2-atk's bridge.
mkdir -p "$dev/include/at-spi2-atk/2.0"
cat > "$dev/include/at-spi2-atk/2.0/atk-bridge.h" <<'EOT'
/* A stand-in for at-spi2-atk's atk-bridge.h, written by components/ossys-lgpl/ports/gtk3/build.sh: OSSys has no
 * at-spi (it needs D-Bus), so the bridge GTK starts is nothing. */
#ifndef OSSYS_ATK_BRIDGE_H
#define OSSYS_ATK_BRIDGE_H
static inline int atk_bridge_adaptor_init (int *argc, char **argv[]) { (void) argc; (void) argv; return 0; }
static inline void atk_bridge_adaptor_cleanup (void) {}
#endif
EOT
cat > "$dev/lib/pkgconfig/atk-bridge-2.0.pc" <<EOT
prefix=$dev
includedir=\${prefix}/include
Name: atk-bridge-2.0
Description: A stand-in for at-spi2-atk's bridge (OSSys has no at-spi): components/ossys-lgpl/ports/gtk3/build.sh
Version: 2.38.0
Cflags: -I\${includedir}/at-spi2-atk/2.0
EOT

src="$(fetch https://download.gnome.org/sources/gtk/3.24/gtk-3.24.52.tar.xz 80931fa472a77b9a164f6740e3c0b444fac6770054632d35a7ff9d679e5e7b9f)"
m_patch "$src" "$gtk3/static-print-backends.patch" "$gtk3/print-backends.patch" "$gtk3/file-chooser.patch"
# (The bindings are not among what this is built from: they change with every interface, a method built against an older
# version of the same major goes on working, and every GTK program is linked again when this is.)
mkdir -p "$src/gtk/ossys"
cp "$gtk3/gtkfilechooserossys.c" "$gtk3/gtkfilechooserossys.h" "$src/gtk/"
cp -r "$repo/packages/c/include" "$repo/packages/c/ossys.c" "$src/gtk/ossys/"
cd "$src"
# (GTK also runs the build machine's gdbus-codegen, for its portal interfaces' code.)
printf "[binaries]\ngdbus-codegen = '%s'\n" "$native/bin/gdbus-codegen" > "$ports/gtk3-tools.ini"
m_build --cross-file "$ports/gtk3-tools.ini" -Dx11_backend=true -Dwayland_backend=false -Dbroadway_backend=false -Dwin32_backend=false -Dquartz_backend=false \
  -Dxinerama=no -Dcloudproviders=false -Dprofiler=false -Dtracker3=false -Dprint_backends=file,lpr -Dcolord=no \
  -Dgtk_doc=false -Dman=false -Dintrospection=false -Ddemos=false -Dexamples=false -Dtests=false -Dinstalled_tests=false \
  -Dbuiltin_immodules=all
for l in gtk-3 gdk-3; do [ -f "$dev/lib/lib$l.a" ] || { echo "port: gtk3: no lib$l.a" >&2; exit 1; }; done
mark_built gtk3
echo "port: gtk3 3.24.52 (threads, X11) -> $(du -ck "$dev"/lib/lib{gtk,gdk}-3.a | tail -1 | cut -f1) KiB"
