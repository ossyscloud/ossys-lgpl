#!/usr/bin/env bash
# babl 0.1.128, the pixel format conversion library under GEGL and GIMP, as a static library with its extensions
# (the conversions it would load as modules from a directory) compiled in. Licence: LGPL-3.0-or-later (COPYING).
# .cache/ports/dev-threads; nothing in the image. Run by components/ossys-graphics' recipes `gegl` and `gimp`.
#
#   - babl's own meson build makes the library (with Little CMS, for the profiles of CMYK spaces); the extensions,
#     which it can only make as shared modules, are left out of it (the one line of meson.build that enters their
#     directory) and compiled here, each with its `init` renamed babl_ext_<name>_init, into the same archive;
#   - babl-extension.c is changed in place to call those from a table this recipe writes (ossys-extensions.c)
#     where it would have opened every module of BABL_PATH's directories: 25 lines, LGPL-3.0-or-later as babl;
#   - the extensions written for x86's SSE and AVX are left out (they register nothing on another processor), and
#     there is no introspection, no documentation and none of babl's tests or tools.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port lcms2)/build.sh"
m_up_to_date babl lcms2 && [ -f "$dev/lib/libbabl-0.1.a" ] && exit 0

version=0.1.128
src="$(fetch "https://download.gimp.org/pub/babl/0.1/babl-$version.tar.xz" e676507b421d414d49db8627415dc1eadbd787536baa7d6fe94a1f1971cbe73e)"
cd "$src"
extensions="u16 u32 cairo oklab CIE double fast-float half float formats gegl-fixups gggl-lies gggl-table-lies gggl-table gggl gimp-8bit grey HCY HSL HSV naive-CMYK simple two-table ycbcr"
# (meson.build: the extensions' directory is not entered, only named; no tests or tools; and no check of the
# library's symbols against the list for Windows, which reads a shared library.)
sed -i -e "s/^subdir('extensions')$/babl_extensions_build_dir = meson.current_build_dir()/" -e "/^subdir('tests')$/d" -e "/^subdir('tools')$/d" \
  -e "/^subdir('bin')$/d" -e "s/^if host_machine.system() != 'emscripten'$/if false/" meson.build
grep -q '^if false$' meson.build && grep -q '^babl_extensions_build_dir' meson.build || { echo "port: babl: meson.build is not as expected" >&2; exit 1; }
python3 - babl/babl-extension.c <<'EOT'
import sys
path = sys.argv[1]
text = open(path).read()
old = """void
babl_extension_load_dir_list (const char *dir_list,
                              const char **exclusion_patterns)
{
"""
new = """/* OSSys: the extensions are compiled into the library (ossys-extensions.c, written by OSSys's recipe, has the
 * table), so no directory is searched and no module opened: each one's init is called, as babl_extension_load
 * would have called it. */
extern const struct babl_ossys_extension { const char *name; int (*init) (void); } babl_ossys_extensions[];

void
babl_extension_load_dir_list (const char *dir_list,
                              const char **exclusion_patterns)
{
  const struct babl_ossys_extension *e;

  (void) dir_list;
  (void) exclusion_patterns;
  (void) babl_extension_load;
  for (e = babl_ossys_extensions; e->name; e++)
    {
      Babl *babl = extension_new (e->name, NULL, NULL);

      babl_set_extender (babl);
      if (e->init ())
        {
          babl_log ("the extension '%s' failed", e->name);
          load_failed (babl);
          continue;
        }
      babl_db_insert (db, babl);
      babl_set_extender (NULL);
    }
}

void
babl_extension_load_dir_list_unused (const char *dir_list,
                                     const char **exclusion_patterns);
void
babl_extension_load_dir_list_unused (const char *dir_list,
                                     const char **exclusion_patterns)
{
"""
if text.count(old) != 1: sys.exit("port: babl: babl-extension.c is not as expected")
open(path, "w").write(text.replace(old, new))
EOT
# (A module with no handle is not closed.)
grep -q 'dlclose (babl->extension.dl_handle)' babl/babl-extension.c || { echo "port: babl: babl-extension.c is not as expected" >&2; exit 1; }
sed -i 's/^\( *\)dlclose (babl->extension.dl_handle);/\1if (babl->extension.dl_handle) dlclose (babl->extension.dl_handle);/' babl/babl-extension.c
m_build -Denable-gir=false -Denable-vapi=false -Dwith-lcms=enabled -Dwith-docs=false -Dgi-docgen=disabled \
  -Denable-mmx=false -Denable-sse=false -Denable-sse2=false -Denable-sse4_1=false -Denable-avx2=false -Denable-f16c=false

# The extensions, and the table of them.
mkdir -p _ext
{
  echo "/* Written by OSSys's recipe for babl (components/ossys-lgpl/ports/babl/build.sh): the extensions compiled in. */"
  echo "#include <stddef.h>"
  for e in $extensions; do echo "extern int babl_ext_$(echo "$e" | tr - _)_init (void);"; done
  echo "const struct babl_ossys_extension { const char *name; int (*init) (void); } babl_ossys_extensions[] = {"
  for e in $extensions; do echo "  { \"$e\", babl_ext_$(echo "$e" | tr - _)_init },"; done
  echo "  { NULL, NULL }"
  echo "};"
} > _ext/ossys-extensions.c
cflags="$("$pkgconfig" --cflags lcms2)"
for e in $extensions; do
  # shellcheck disable=SC2086
  "$ports/gtk3-cc" -O2 -w -DHAVE_CONFIG_H -DBABL_SIMDFREE "-Dinit=babl_ext_$(echo "$e" | tr - _)_init" -I. -I_ossys -Ibabl -I_ossys/babl -Iextensions $cflags \
    -c "extensions/$e.c" -o "_ext/$e.o"
done
"$ports/gtk3-cc" -O2 -Wall -Werror -c _ext/ossys-extensions.c -o _ext/ossys-extensions.o
# (No two extensions may define the same global: the archive would then hold one of them unreachably.)
dup="$("$WASI_SDK_PATH/bin/llvm-nm" --defined-only --extern-only _ext/*.o | awk 'NF == 3 { print $3 }' | sort | uniq -d)"
[ -z "$dup" ] || { echo "port: babl: extensions define the same symbols: $dup" >&2; exit 1; }
"$AR" rs "$dev/lib/libbabl-0.1.a" _ext/*.o 2>/dev/null
mark_built babl
echo "port: babl $version (threads, $(echo "$extensions" | wc -w) extensions compiled in) -> $(( $(stat -c %s "$dev/lib/libbabl-0.1.a") / 1024 )) KiB"
