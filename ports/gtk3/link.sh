# Linking a GTK program (components/ossys-lgpl/ports/gtk3/NOTES.md, "Function pointer casts"). Source it after lib.sh.
#
# Every GTK program is linked with Binaryen's --fpcast-emu, with 17 parameters for the one type every function
# takes rather than the pass's default of 16: GTK has functions of 17 (Binaryen refuses: "max-func-params needs
# to be at least 17"). ossys-cc does that with OSSYS_CC_FPCAST=17 (GTK_FUNC_PARAMS sets another number), then
# Asyncify if the program names fork, setjmp or longjmp, then -O1, with its loop checks and memory section as
# ever.
#
# gtk_link <out.wasm> [-fexceptions] <ossys-c++ arguments...>
gtk_link() {
  local out="$1"; shift
  OSSYS_CC_FPCAST="${GTK_FUNC_PARAMS:-17}" nice "$repo/toolchains/musl/ossys-c++" -pthread -o "$out" "$@"
}
