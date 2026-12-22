#!/usr/bin/env bash
# GLib 2.88.4 (glib, gobject, gio, gmodule, gthread), the base of the GTK stack, as static libraries.
# Licence: LGPL-2.1-or-later (COPYING). A separate library, built here from its own sources and linked
# only into the GTK programs, which ship its licence.
#
# Threads only (gthread cannot be left out): built with ossys-cc -pthread into .cache/ports/dev-threads,
# over PCRE2 (the port), the threaded zlib and OSSys's own libffi for programs linked with
# OSSYS_CC_FPCAST=1 (ffi.c beside this file, over python-sci's ffi.h; NOTES.md in ../gtk3 says why), which
# this recipe builds and installs as libffi. Left out: translations, libmount, SELinux, extended
# attributes, sysprof, libelf, introspection, documentation, tests. GIO modules are not loaded (a static
# program has none): local files only, GSettings in memory. Nothing in the image.
#
# GModule is GLib's dl backend over the C library's dlopen: a program that loads nothing fails to
# load; Geany supplies its own dlopen over a table of plugins compiled in (../geany). One change of OSSys's own:
# gspawn-posix-spawn.patch (below).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
here="$(port glib)"
ffih="$(port python-sci)/ffi/ffi.h"
OSSYS_PORT_THREADS=1 "$(port zlib)/build.sh"
m_up_to_date glib pcre2 zlib-threads glib-native "$here/ffi.c" "$ffih" "$here/gspawn-posix-spawn.patch" && [ -f "$dev/lib/libglib-2.0.a" ] && exit 0

# OSSys's libffi (fpcast), as libffi for GLib's gobject.
mkdir -p "$ports/glib-ffi"
"$CC" -pthread -O2 -Wall -Werror -I"$(dirname "$ffih")" -c "$here/ffi.c" -o "$ports/glib-ffi/ffi.o"
rm -f "$dev/lib/libffi.a" && "$AR" rcs "$dev/lib/libffi.a" "$ports/glib-ffi/ffi.o"
install -m 644 "$ffih" "$dev/include/ffi.h"
cat > "$dev/lib/pkgconfig/libffi.pc" <<EOT
prefix=$dev
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: libffi
Description: OSSys's libffi for programs linked with OSSYS_CC_FPCAST=1 (components/ossys-lgpl/ports/glib/ffi.c)
Version: 3.4.0
Libs: -L\${libdir} -lffi
Cflags: -I\${includedir}
EOT

src="$(fetch https://download.gnome.org/sources/glib/2.88/glib-2.88.4.tar.xz 25fd169f3b2f91fe2391ad297883ce0fcf30c69fc789ffd1c9672d1332b1c5a8)"
# g_spawn is posix_spawn's (gspawn-posix-spawn.patch) with a working directory, descriptors to close or a child to
# reap automatically too, where GLib forks elsewhere: posix_spawn is the kernel's (no copy of the process is made),
# and a GTK program built without Asyncify (../gtk3/link.sh, GTK_SJLJ) cannot fork. Only a spawn with a child setup
# function (Gnumeric's solvers) still forks, and fails, saying so, in a program that cannot.
m_patch "$src" "$here/gspawn-posix-spawn.patch"
cd "$src"
m_build -Dtests=false -Dinstalled_tests=false -Dnls=disabled -Dlibmount=disabled -Dselinux=disabled -Dxattr=false \
  -Dman-pages=disabled -Ddocumentation=false -Dintrospection=disabled -Dsysprof=disabled -Dlibelf=disabled \
  -Dglib_debug=disabled -Dforce_posix_threads=true -Dfile_monitor_backend=inotify
for l in glib gobject gio gmodule gthread; do [ -f "$dev/lib/lib$l-2.0.a" ] || { echo "port: glib: no lib$l-2.0.a" >&2; exit 1; }; done
mark_built glib
echo "port: glib 2.88.4 (threads) -> $(du -ck "$dev"/lib/lib{glib,gobject,gio,gmodule,gthread}-2.0.a | tail -1 | cut -f1) KiB"
