# Linking a GTK program (components/ossys-lgpl/ports/gtk3/NOTES.md, "Function pointer casts"). Source it after lib.sh.
#
# Every GTK program is linked with Binaryen's --fpcast-emu, with 17 parameters for the one type every function
# takes rather than the pass's default of 16: GTK has functions of 17 (Binaryen refuses: "max-func-params needs
# to be at least 17"). ossys-cc does that with OSSYS_CC_FPCAST=17 (GTK_FUNC_PARAMS sets another number), then
# Asyncify if the program names fork, setjmp or longjmp, then -O1, with its loop checks and memory section as
# ever.
#
# GTK_SJLJ=1 links it with -ossys-sjlj instead, without Asyncify (NOTES.md, "Asyncify"; Geany and Mousepad since
# 22 Dec 2026): setjmp and longjmp on WebAssembly's exceptions, so libpng's errors are errors the program is told of,
# with the flavours of the libraries that call them first (gdk-pixbuf-sjlj, cairo-sjlj, and sjlj-libs' libpng and
# FreeType; the program's recipe builds them, and compiles any object of its own that calls setjmp with the option),
# and gnuplot's nofork.c for the fork GLib still names (its spawning is posix_spawn's: ../glib's
# gspawn-posix-spawn.patch). The program is half the size and starts sooner; one that is to be frozen at a suspend is
# given its wait-path list after the link (packages/cli/src/freeze-build.ts), so link it without -Wl,--strip-all.
#
# gtk_link <out.wasm> [-fexceptions] <ossys-c++ arguments...>
gtk_link() {
  local out="$1"; shift
  local sjlj=()
  if [ -n "${GTK_SJLJ:-}" ]; then
    mkdir -p "$ports/gtk-sjlj"
    "$CC" -pthread -O2 -Wall -Werror -c "$(port gnuplot)/nofork.c" -o "$ports/gtk-sjlj/nofork.o"
    sjlj=(-ossys-sjlj -L"$ports/gdk-pixbuf-sjlj/lib" -L"$ports/cairo-sjlj/lib" -L"$ports/dev-threads-sjlj/lib" "$ports/gtk-sjlj/nofork.o")
  fi
  OSSYS_CC_FPCAST="${GTK_FUNC_PARAMS:-17}" nice "$repo/toolchains/musl/ossys-c++" -pthread ${sjlj[@]+"${sjlj[@]}"} -o "$out" "$@"
}
