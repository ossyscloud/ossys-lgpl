#!/usr/bin/env bash
# calc 2.17.0.2 (Landon Curt Noll's C-style arbitrary-precision calculator), installed as /usr/bin/calc with its
# resource library (the .cal files and the key bindings), its help files and the custom library's in
# /usr/share/calc, where it looks for them. LGPL-2.1: a separate program, shipped with its licence and a note of
# the source in /usr/share/doc/calc, which carries the changes (this recipe, and the changed files against the
# release's as a patch); nothing of it is in OSSys's own code. Two changes, below: how builtins of no arguments are
# called, and fork.
#
# Its Makefile makes some headers by compiling small programs and running them (endian, len_bits, have_*, chk_c).
# Run on the build machine they would describe the build machine (64-bit long, glibc), so the answers for OSSys
# are written here: what those programs print when built with ossys-cc and run inside OSSys (checked on 5 Dec 2026
# with `pnpm ossys run`: wasm32, little-endian, 32-bit long, 64-bit off_t, dev_t and ino_t, musl without
# arc4random_buf). The Makefile is left to make the rest on the build machine with gcc: errsym.h and the help
# file errorcodes come from errcode, a table that prints the same anywhere (checked: identical inside OSSys).
# After the build the headers are compared with these answers, so a Makefile that wrote its own fails the recipe.
#
# The custom functions (calc -C) include fork and pfe (pipe, fork, exec), the only forks in calc; their
# fork() fails with ENOSYS (custom("fork") reports it), as fork is what -ossys-sjlj gives up, below.
#
# Line editing is calc's own (hist.c, with the bindings file: emacs keys, arrows, history, Ctrl-R), not libedit:
# libedit forks (vi mode's editor) and keeps a setjmp of its own, either of which needs Asyncify. calc uses setjmp
# and longjmp for its errors and for Ctrl-C (its SIGINT handler longjmps back to the prompt), and forks nowhere
# else (system() and the help pager's popen() are started by the kernel), so it is built with
# -ossys-sjlj: its jumps are WebAssembly exceptions, and there is no Asyncify to slow its arithmetic.
#
# calc at its prompt can be frozen at its wait for a suspended session: it is linked keeping its
# function names (calc-static), and packages/cli/src/freeze-build.ts makes the installed one with the wait-path list
# calc.freeze beside this file (Asyncify on those functions only: the line reader's, none of its arithmetic). The
# list is recorded again with packages/cli/src/freeze-list.ts on calc-static, as its header says.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
linked="$ports/v2.17.0.2/calc-static"
finish() { mkdir -p "$out/usr/bin"; node "$repo/packages/cli/src/freeze-build.ts" "$linked" "$(port calc)/calc.freeze" "$out/usr/bin/calc"; }
up_to_date calc && [ -x "$out/usr/bin/calc" ] && [ -f "$linked" ] && { finish; exit 0; }

url=https://github.com/lcn2/calc/archive/refs/tags/v2.17.0.2.tar.gz sha=12471c2c23ae6b8a010be7472ef58e877a94022bd2e8c172cb60bede98b6417f
src="$(fetch "$url" "$sha")"
cd "$src"
[ "$(grep -c 'fork()' custom/u_pfe.c)" = 2 ] || { echo "port: calc's custom/u_pfe.c changed" >&2; exit 1; }
# builtinfunc calls a builtin of no arguments taking values with a count and a list, as assoc() is defined, but
# the twelve others (cmdbuf, version, freeeuler...) are defined with no parameters: harmless where arguments are
# registers, a trap in WebAssembly (function signature mismatch). They are called with none, and assoc is defined
# so. (Every builtin is then called as it is defined: checked against the table, 5 Dec 2026.)
python3 -I - <<'PATCH'
s = open("func.c").read()
for old, new in (("""        if ((bp->b_minargs == 1) && (bp->b_maxargs == 1)) {
            result = (*bp->b_valfunc.valfunc_1)(vpp[0]);""", """        if ((bp->b_minargs == 0) && (bp->b_maxargs == 0)) { /* OSSys: as they are defined */
            result = (*bp->b_valfunc.valfunc_0)();
        } else if ((bp->b_minargs == 1) && (bp->b_maxargs == 1)) {
            result = (*bp->b_valfunc.valfunc_1)(vpp[0]);"""),
                 ("f_assoc(int UNUSED(count), VALUE **UNUSED(vals))", "f_assoc(void) /* OSSys: as it is called */"),
                 (".valfunc_cnt = f_assoc", ".valfunc_0 = f_assoc")):
    assert s.count(old) == 1, old
    s = s.replace(old, new)
open("func.c", "w").write(s)
PATCH
sed -i 's/= fork();/= (errno = ENOSYS, (pid_t)-1); \/\* OSSys: no fork in a program without Asyncify \*\//' custom/u_pfe.c

# The answers for OSSys (header name, then its lines between the guard).
answers=()
answer() {
  local name="$1" guard="$2"; shift 2
  answers+=("$name")
  { printf '/*\n * DO NOT EDIT -- the answer for OSSys (components/ossys-lgpl/ports/calc/build.sh)\n */\n\n\n'
    printf '#if !defined(%s)\n#define %s\n\n\n' "$guard" "$guard"
    printf '%s\n' "$@"
    printf '\n\n#endif /* !%s */\n' "$guard"; } > "$name"
}
answer endian_calc.h ENDIAN_CALC_H \
  '#undef CALC_LITTLE_ENDIAN' '#define CALC_LITTLE_ENDIAN 1234' '#undef CALC_BIG_ENDIAN' '#define CALC_BIG_ENDIAN 4321' \
  '#undef CALC_PDP_ENDIAN' '#define CALC_PDP_ENDIAN 3412 /* calc does NOT (yet?) support pdp Endian */' '' \
  '#define CALC_BYTE_ORDER    CALC_LITTLE_ENDIAN /* CALC_BYTE_ORDER computed to be Little Endian */'
answer len_bits.h CALC_LEN_BITS_H \
  '#undef LONG_BITS' '#define LONG_BITS 32		/* bit length of a long */' '' \
  '#undef OFF_T_LEN' '#define OFF_T_LEN 8		/* byte length of an off_t */' \
  '#undef OFF_T_BITS' '#define OFF_T_BITS 64		/* bit length of an off_t */' '' \
  '#undef OFF_T_MAX' '#define OFF_T_MAX 9223372036854775807LL		/* maximum off_t */' '' \
  '#undef OFF_T_MIN' '/* we set OFF_T_MIN to one more than the minimum off_t to make it easier to negate */' \
  '#define OFF_T_MIN (-OFF_T_MAX)		/* one more than the minimum off_t */' '' \
  '#define SWAP_HALF_IN_OFF_T(dest, src)		(*(dest) = *(src))' '' \
  '#undef DEV_T_LEN' '#define DEV_T_LEN 8		/* byte length of an dev_t */' \
  '#undef DEV_T_BITS' '#define DEV_T_BITS 64		/* bit length of an dev_t */' '' \
  '#define SWAP_HALF_IN_DEV_T(dest, src)		(*(dest) = *(src))' '' \
  '#undef INO_T_LEN' '#define INO_T_LEN 8		/* byte length of an ino_t */' \
  '#undef INO_T_BITS' '#define INO_T_BITS 64		/* bit length of an ino_t */' '' \
  '#define SWAP_HALF_IN_INO_T(dest, src)		(*(dest) = *(src))'
answer have_arc4random.h HAVE_ARC4RANDOM '/* do we have or want arc4random? */' '#undef HAVE_ARC4RANDOM /* no */'
answer have_ban_pragma.h CALC_HAVE_BAN_PRAGMA_H '#define HAVE_PRAGMA_GCC_POSION /* yes */'
answer have_environ.h CALC_HAVE_ENVIRON_H '#define HAVE_ENVIRON /* yes */'
answer have_getpgid.h CALC_HAVE_GETPGID_H '#define HAVE_GETPGID /* yes */'
answer have_getsid.h CALC_HAVE_GETSID_H '#define HAVE_GETSID /* yes */'
answer have_rusage.h CALC_HAVE_RUSAGE_H '#define HAVE_GETRUSAGE /* yes */'
answer have_strlcat.h CALC_HAVE_STRLCAT_H '#define HAVE_STRLCAT /* yes */'
answer have_strlcpy.h CALC_HAVE_STRLCPY_H '#define HAVE_STRLCPY /* yes */'
answer have_unused.h CALC_HAVE_UNUSED_H '#undef UNUSED' '#define UNUSED(x) UNUSED_ ## x __attribute__((unused))'
answer have_urandom.h CALC_HAVE_URANDOM_H '#define HAVE_URANDOM  /* yes */'
answer status.chk_c.h CALC_STATUS_CHK_C_H \
  '#define CHK_C /* C compiler and select include files appear to meet calc requirements */'
# chk_c checks the compiler that builds calc (it passes inside OSSys); its program is made for the Makefile's
# hsrc rule, which would otherwise build and run it here.
printf '#!/bin/sh\nexit 0\n' > chk_c && chmod +x chk_c
# All of one time, so that make sees none older than another.
touch -d "@$(date +%s)" "${answers[@]}" chk_c
mkdir -p answers && cp "${answers[@]}" answers/

export OSSYS_CC_SJLJ=1
mk=(target=Linux BLD_TYPE=calc-static-only CC="$CC" LCC=gcc AR="$AR" RANLIB="$RANLIB" DEBUG="-O2"
  CC_SHARE= LD_SHARE= USE_READLINE= READLINE_LIB= READLINE_EXTRAS= READLINE_INCLUDE= CALCPAGER=less Q= V=@)
quietly build.log make -j1 "${mk[@]}" calc-static
for h in "${answers[@]}"; do cmp -s "$h" "answers/$h" || { echo "port: calc's Makefile remade $h" >&2; exit 1; }; done
quietly cal.log make -C cal "${mk[@]}" all
quietly help.log make -C help "${mk[@]}" all
quietly custom.log make -C custom "${mk[@]}" all

finish
quietly install.log make -C cal "${mk[@]}" T="$out" install
quietly install-help.log make -C help "${mk[@]}" T="$out" install
# The custom functions' resource files and help (calc -C), as custom/Makefile's install puts them, without its
# library and headers.
for f in argv.cal halflen.cal pzasusb8.cal pmodm127.cal register.cal pfe.cal; do install -D -m 444 "custom/$f" "$out/usr/share/calc/custom/$f"; done
for f in argv devnull help sysinfo pzasusb8 pmodm127 register pfe; do install -D -m 444 "custom/$f" "$out/usr/share/calc/custhelp/$f"; done
doc="$out/usr/share/doc/calc"
musl="$(cut -d' ' -f1 "$repo/.cache/sysroot/.built-from")"
rm -rf "$doc" && mkdir -p "$doc/ossys" "$doc/libraries"
install -m 644 COPYING COPYING-LGPL "$doc/"
tar -xzOf "$repo/.cache/toolchains/musl-$musl.tar.gz" "musl-$musl/COPYRIGHT" > "$doc/libraries/musl.COPYRIGHT"
install -m 644 "$(port calc)/build.sh" "$(port calc)/calc.freeze" "$doc/ossys/"
# The two changed files against the release's, as a patch (patch -p1 in the release's directory).
orig="$(mktemp)"
for f in func.c custom/u_pfe.c; do
  tar -xzOf "$ports/$(basename "$url")" "calc-2.17.0.2/$f" > "$orig"
  diff -u --label "a/$f" --label "b/$f" "$orig" "$f" || [ $? = 1 ]
done > "$doc/ossys/changes.diff"
rm -f "$orig"
[ "$(grep -c '^+++ ' "$doc/ossys/changes.diff")" = 2 ]
cat > "$doc/SOURCE" <<EOT
calc 2.17.0.2, by David I. Bell, Landon Curt Noll and others (http://www.isthe.com/chongo/tech/comp/calc/), as built
for OSSys: /usr/bin/calc, with its resource library, help files and custom functions' files in /usr/share/calc.

calc is free software under the GNU Lesser General Public License, version 2.1 (COPYING-LGPL, here; COPYING says
which files are under other terms). OSSys's changes to it are under the same licence.

  The release:  $url
                SHA-256 $sha

OSSys changed two of the release's files; ossys/changes.diff holds both changes (patch -p1 in the release's
directory applies it), and ossys/build.sh (OSSys's components/ossys-lgpl/ports/calc/build.sh, copied here) makes them, with
the reasons:
- func.c: a builtin function of no arguments is called with none, as it is defined (the release called the twelve
  such builtins with a count and a list, which WebAssembly refuses), and f_assoc is defined with none, as it is
  then called.
- custom/u_pfe.c: fork() is replaced by a failure with ENOSYS (the custom functions fork and pfe, calc -C), as a
  program built without Asyncify cannot fork.
The recipe also writes the headers that describe the machine (endian_calc.h, len_bits.h, have_*.h, status.chk_c.h:
their text is in the recipe), rather than let the Makefile work them out by running programs on the build machine,
and builds calc with its own line editor (no readline).

Compiled for WebAssembly by OSSys's ossys-cc (clang and wasm-ld of wasi-sdk 34.0; -ossys-sjlj, so its setjmp and
longjmp are WebAssembly exceptions; then a Binaryen pass that checks for signals in its loops), and statically
linked with musl $musl (the C library, with OSSys's port to wasm32; MIT: libraries/musl.COPYRIGHT), OSSys's setjmp
runtime (BSD-3-Clause) and compiler-rt's builtins from LLVM (Apache-2.0 WITH LLVM-exception). The installed program is then
made by OSSys's packages/cli/src/freeze-build.ts with the list ossys/calc.freeze (Binaryen's Asyncify on the listed
functions only, so that calc can be frozen at its prompt for a suspended session).
EOT
mark_built calc
echo "port: calc 2.17.0.2: $(( $(stat -c %s "$out/usr/bin/calc") / 1024 )) KiB"
