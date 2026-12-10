#!/usr/bin/env bash
# Builds glibtest.c (beside this file) into .cache/programs/glib against the GTK stack's GLib
# (components/ossys-lgpl/ports/glib), linked as every GTK program is: with threads and OSSYS_CC_FPCAST=1. Also a copy
# without OSSYS_CC_FPCAST, which run.ts runs to show what the emulation is for. Run run.ts afterwards.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
here="$(port glib)/test"
dir="$repo/.cache/programs/glib"
mkdir -p "$dir"
pc() { "$pkgconfig" --static "$@"; }
flags=($(pc --cflags gio-unix-2.0) -O2 -Wall -Werror -Wno-unused-but-set-global)
libs=($(pc --libs gio-unix-2.0))
if [ ! -f "$dir/glibtest.wasm" ] || [ "$here/glibtest.c" -nt "$dir/glibtest.wasm" ] || [ "$dev/lib/libgio-2.0.a" -nt "$dir/glibtest.wasm" ]; then
  OSSYS_CC_FPCAST=1 nice "$CC" -pthread "${flags[@]}" -Wl,--strip-all -o "$dir/glibtest.wasm" "$here/glibtest.c" "${libs[@]}"
  nice "$CC" -pthread "${flags[@]}" -Wl,--strip-all -o "$dir/glibtest-nofpcast.wasm" "$here/glibtest.c" "${libs[@]}"
  echo "built glib/glibtest ($(( $(stat -c %s "$dir/glibtest.wasm") / 1024 )) KiB; without fpcast $(( $(stat -c %s "$dir/glibtest-nofpcast.wasm") / 1024 )) KiB)"
fi
