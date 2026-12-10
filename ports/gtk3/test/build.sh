#!/usr/bin/env bash
# Builds hello.c (beside this file) against the GTK stack (components/ossys-lgpl/ports/gtk3/build-all.sh) into
# .cache/programs/posix/gtkhello.wasm, which is /bin/posix/gtkhello in the image (tests/e2e/geany.spec.ts) and
# /bin/gtkhello in run.ts's stack. Linked as every GTK program is: with threads and fpcast (../link.sh).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(dirname "$0")/../meson.sh"
source "$(dirname "$0")/../link.sh"
here="$gtk3/test"
dir="$repo/.cache/programs/posix"
mkdir -p "$dir"
pc() { "$pkgconfig" --static "$@"; }
if [ ! -f "$dir/gtkhello.wasm" ] || [ "$here/hello.c" -nt "$dir/gtkhello.wasm" ] || [ "$dev/lib/libgtk-3.a" -nt "$dir/gtkhello.wasm" ]; then
  t0=$(date +%s)
  # (HarfBuzz is C++: the C++ compiler links, for its runtime; with fpcast, by gtk_link.)
  nice "$CC" -pthread -O2 -Wall -Werror $(pc --cflags gtk+-3.0) -c "$here/hello.c" -o "$dir/gtkhello.o"
  gtk_link "$dir/gtkhello.wasm" -Wl,--strip-all "$dir/gtkhello.o" $(pc --libs gtk+-3.0)
  rm -f "$dir/gtkhello.o"
  echo "built posix/gtkhello ($(( $(stat -c %s "$dir/gtkhello.wasm") / 1024 )) KiB, linked in $(( $(date +%s) - t0 )) s)"
fi
