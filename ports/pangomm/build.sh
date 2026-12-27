#!/usr/bin/env bash
# pangomm 2.46.5, the C++ binding of Pango (pangomm-1.4, the ABI gtkmm 3 is written on; ../gtkmm runs this), as a
# static library over the Pango port, glibmm (../glibmm) and cairomm (../cairomm). Licence:
# LGPL-2.1-or-later (COPYING). The release's generated sources; no documentation. C++ with exceptions.
# .cache/ports/dev-threads; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
export OSSYS_CXX_EXCEPTIONS=1
m_up_to_date pangomm "$(port gtkmm)/no-defs-tool.py" pango glibmm cairomm && [ -f "$dev/lib/libpangomm-1.4.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/pangomm/2.46/pangomm-2.46.5.tar.xz 38ca0b050b065de4e3da0c182df657437757063bbf0c4b6c9567ddba019b1d68)"
cd "$src"
# (Without the maintainer's program that writes the binding's definitions: ../gtkmm/no-defs-tool.py.)
python3 -I "$(port gtkmm)/no-defs-tool.py" tools/extra_defs_gen/meson.build
m_build -Dmaintainer-mode=false -Dbuild-documentation=false -Dbuild-deprecated-api=true -Dwarnings=min
mark_built pangomm
echo "port: pangomm 2.46.5 (threads) -> $(( $(stat -c %s "$dev/lib/libpangomm-1.4.a") / 1024 )) KiB"
