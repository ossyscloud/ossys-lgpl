#!/usr/bin/env bash
# gspell 1.14.0, spell checking for GTK text views (a GtkTextView or GtkSourceView underlines misspelt words and
# offers suggestions on its menu), over Enchant (../enchant), as a static library for Mousepad's spell-checking
# plugin (../mousepad) and any other GTK program that uses it. Licence: LGPL-2.1-or-later (LICENSES/). Threads only,
# as the GTK stack is: .cache/ports/dev-threads; nothing in the image but what links it.
#
# Two changes. gspell names languages through ICU (gspell/gspell-icu.c: uloc_getDisplayName), whose data OSSys's
# ICU leaves out and which would bring ICU into every program that uses gspell: that file is replaced by names.c
# beside this one (OSSys's own: a table of languages' and regions' names in English), and ICU taken out of
# meson.build. And with no language in the locale (LANG unset, as on OSSys by default, or C), the language it falls
# back to is British English if there is a dictionary for it, then American (upstream: American).
# The library alone: no gspell-app, introspection, Vala bindings, documentation, tests or translations.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
here="$(port gspell)"
"$(port enchant)/build.sh"
m_up_to_date gspell gtk3 enchant "$here/names.c" && [ -f "$dev/lib/libgspell-1.a" ] && exit 0

src="$(fetch https://download.gnome.org/sources/gspell/1.14/gspell-1.14.0.tar.xz 64ea1d8e9edc1c25b45a920e80daf67559d1866ffcd7f8432fecfea6d0fe8897)"
cd "$src"
cp "$here/names.c" gspell/gspell-icu.c
python3 -I - "$src" <<'PY'
import sys
src = sys.argv[1]
def edit(path, old, new):
    p = f"{src}/{path}"
    s = open(p).read()
    if s.count(old) != 1:
        sys.exit(f"gspell: {path}: expected one {old!r}, found {s.count(old)}")
    open(p, "w").write(s.replace(old, new))
edit("meson.build", "gspell_private_deps = [\n  dependency('icu-uc'),\n]", "gspell_private_deps = []")
edit("meson.build", "subdir('po')\n", "")
edit("gspell/gspell-language.c", """	/* Try English */
	lang = gspell_language_lookup ("en_US");""", """	/* Try English: British first (OSSys) */
	lang = gspell_language_lookup ("en_GB");
	if (lang != NULL)
	{
		return lang;
	}

	lang = gspell_language_lookup ("en_US");""")
PY
m_build -Dgspell_app=false -Dgobject_introspection=false -Dvapi=false -Dgtk_doc=false -Dtests=false -Dinstall_tests=false
mark_built gspell
echo "port: gspell 1.14.0 (threads, no ICU) -> $(( $(stat -c %s "$dev/lib/libgspell-1.a") / 1024 )) KiB"
