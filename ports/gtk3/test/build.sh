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
# sjlj.c, linked as Geany and Mousepad are, without Asyncify (../link.sh, GTK_SJLJ=1): a corrupt PNG an error, not the
# program's end, and g_spawn with no fork. .cache/programs/posix/gtksjlj.wasm, run by run.ts before the X session.
"$(port gdk-pixbuf-sjlj)/build.sh"
"$(port cairo-sjlj)/build.sh"
if [ ! -f "$dir/gtksjlj.wasm" ] || [ "$here/sjlj.c" -nt "$dir/gtksjlj.wasm" ] || [ "$dev/lib/libgtk-3.a" -nt "$dir/gtksjlj.wasm" ] \
  || [ "$ports/gdk-pixbuf-sjlj/lib/libgdk_pixbuf-2.0.a" -nt "$dir/gtksjlj.wasm" ] || [ "$dev/lib/libglib-2.0.a" -nt "$dir/gtksjlj.wasm" ]; then
  nice "$CC" -pthread -O2 -Wall -Werror -ossys-sjlj $(pc --cflags gtk+-3.0) -c "$here/sjlj.c" -o "$dir/gtksjlj.o"
  GTK_SJLJ=1 gtk_link "$dir/gtksjlj.wasm" -Wl,--strip-all "$dir/gtksjlj.o" $(pc --libs gtk+-3.0)
  rm -f "$dir/gtksjlj.o"
  echo "built posix/gtksjlj ($(( $(stat -c %s "$dir/gtksjlj.wasm") / 1024 )) KiB)"
fi
