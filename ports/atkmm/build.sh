#!/usr/bin/env bash
# atkmm 2.28.5, the C++ binding of ATK (atkmm-1.6, the ABI gtkmm 3 is written on; ../gtkmm runs this), as a static
# library over the ATK port and glibmm (../glibmm). Licence: LGPL-2.1-or-later (COPYING). The release's
# generated sources; no documentation. C++ with exceptions. .cache/ports/dev-threads; nothing in the image.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
export OSSYS_CXX_EXCEPTIONS=1
m_up_to_date atkmm "$(port gtkmm)/no-defs-tool.py" atk glibmm && [ -f "$dev/lib/libatkmm-1.6.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/atkmm/2.28/atkmm-2.28.5.tar.xz ae449192a582a2582a95e0602b15d792bbd639e836339b81ef916aa87540ac5c)"
cd "$src"
# (Without the maintainer's program that writes the binding's definitions: ../gtkmm/no-defs-tool.py.)
python3 -I "$(port gtkmm)/no-defs-tool.py" codegen/extradefs/meson.build
m_build -Dmaintainer-mode=false -Dbuild-documentation=false -Dbuild-deprecated-api=true -Dwarnings=min
mark_built atkmm
echo "port: atkmm 2.28.5 (threads) -> $(( $(stat -c %s "$dev/lib/libatkmm-1.6.a") / 1024 )) KiB"
