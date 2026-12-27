#!/usr/bin/env bash
# gtkmm 3.24.11, the C++ binding of GTK 3 (gtkmm-3.0 and gdkmm-3.0), as static libraries over the GTK stack, and
# the bindings under it, which this recipe builds first, each a recipe of its own: libsigc++ 2 (../sigcxx), glibmm
# 2.4 (../glibmm), cairomm 1.0 (../cairomm), pangomm 1.4 (../pangomm) and atkmm 1.6 (../atkmm). For the C++
# programs on GTK 3 (Inkscape, components/ossys-graphics). Licence: LGPL-2.1-or-later (COPYING). The release's own
# generated sources (no maintainer mode); X11 only, as the GTK port is; no documentation, demos or tests. C++ with
# exceptions (WebAssembly's own, OSSYS_CXX_EXCEPTIONS=1): a program that links these is built with them too.
# .cache/ports/dev-threads; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
export OSSYS_CXX_EXCEPTIONS=1
for r in sigcxx glibmm cairomm pangomm atkmm; do "$(port "$r")/build.sh"; done
m_up_to_date gtkmm "$(port gtkmm)/no-defs-tool.py" gtk3 glibmm cairomm pangomm atkmm && [ -f "$dev/lib/libgtkmm-3.0.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/gtkmm/3.24/gtkmm-3.24.11.tar.xz 19e383c82d5dd89db275e00b82864e90414d4c3fb3d100b2f996bcc2338a4cc7)"
cd "$src"
# (Without the maintainer's program that writes the binding's definitions: ../gtkmm/no-defs-tool.py.)
python3 -I "$(port gtkmm)/no-defs-tool.py" tools/extra_defs_gen/meson.build
# (The demo's resources are compiled whether or not the demo is built, with a gdk-pixbuf tool that is not here.)
sed -i "\|^subdir('demos/gtk-demo')|d" meson.build
m_build -Dmaintainer-mode=false -Dbuild-documentation=false -Dbuild-demos=false -Dbuild-tests=false \
  -Dbuild-deprecated-api=true -Dbuild-atkmm-api=true -Dbuild-x11-api=true -Dwarnings=min
for l in gtkmm-3.0 gdkmm-3.0; do [ -f "$dev/lib/lib$l.a" ] || { echo "port: gtkmm: no lib$l.a" >&2; exit 1; }; done
mark_built gtkmm
echo "port: gtkmm 3.24.11 (threads) -> $(du -ck "$dev"/lib/lib{gtkmm,gdkmm}-3.0.a | tail -1 | cut -f1) KiB"
