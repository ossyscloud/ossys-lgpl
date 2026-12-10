#!/usr/bin/env bash
# Enchant 2.8.2, the spell-checking library GTK programs use (AbiWord, Geany's spellcheck plugin, Claws Mail, and
# gspell for Mousepad), over Hunspell (../hunspell) alone, as a static library. Licence: LGPL-2.1-or-later
# (COPYING.LIB). Threads only, as the GTK stack is: .cache/ports/dev-threads; nothing in the image but what links it.
#
# Enchant loads its providers as modules (g_module_open of each file in its provider directory), which a static
# program cannot do (components/ossys-lgpl/ports/gtk3/NOTES.md, "Static, plugins compiled in"). Here its Hunspell provider
# (providers/enchant_hunspell.cpp, unchanged) is compiled into the library, its entry point renamed
# ossys_enchant_hunspell_init, and the broker (lib/broker.c, the C that valac made from broker.vala, which is in the
# release) registers it when it is made, after looking in the provider directory as before (an empty directory, so
# nothing else is ever loaded). A provider so registered has no module: the two places that name the module's file
# and the one that closes it are made to allow for that. No other provider (Aspell, Nuspell, Voikko, ...), no
# enchant-2 or enchant-lsmod-2 commands, no manual.
#
# Where it looks (as upstream): dictionaries in <each of XDG_DATA_DIRS>/hunspell (/usr/share/hunspell: the image's,
# ../dictionaries) and ~/.config/enchant/hunspell; the user's own word lists in ~/.config/enchant/<language>.dic.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
"$(port hunspell)/build.sh"
m_up_to_date enchant glib hunspell && [ -f "$dev/lib/libenchant-2.a" ] && exit 0

src="$(fetch https://github.com/rrthomas/enchant/releases/download/v2.8.2/enchant-2.8.2.tar.gz 8f19535adb5577b83b00e02f330fe9b9eb40dd21f19e2899636fc4d3a7696375)"
cd "$src"
python3 -I - "$src" <<'PY'
import sys
src = sys.argv[1]
def edit(path, old, new, count=1):
    p = f"{src}/{path}"
    s = open(p).read()
    if s.count(old) != count:
        sys.exit(f"enchant: {path}: expected {count} of {old!r}, found {s.count(old)}")
    open(p, "w").write(s.replace(old, new))
# The Hunspell provider compiled in, registered by the broker when it is made.
edit("lib/broker.c", "static void enchant_broker_load_providers (EnchantBroker* self);\n",
"""static void enchant_broker_load_providers (EnchantBroker* self);
/* OSSys: the Hunspell provider is compiled into the library (components/ossys-lgpl/ports/enchant/build.sh). */
EnchantProvider *ossys_enchant_hunspell_init (void);
static void
ossys_enchant_builtin (EnchantBroker* self)
{
	EnchantProvider *provider = ossys_enchant_hunspell_init ();
	if (provider == NULL)
		return;
	provider->owner = self;
	self->provider_list = g_slist_append (self->provider_list, provider);
}
static const gchar *
ossys_module_name (GModule *module)
{
	return module != NULL ? g_module_name (module) : "enchant_hunspell.so";
}
""")
edit("lib/broker.c", "\tenchant_broker_load_providers (self);\n", "\tenchant_broker_load_providers (self);\n\tossys_enchant_builtin (self);\n")
edit("lib/broker.c", "g_module_name (", "ossys_module_name (", count=3)
edit("lib/broker.c", "return module != NULL ? ossys_module_name (module)", "return module != NULL ? g_module_name (module)")
edit("lib/dict.c", "_tmp6_ = g_module_name (_tmp5_);", "_tmp6_ = _tmp5_ != NULL ? g_module_name (_tmp5_) : \"enchant_hunspell.so\";")
edit("lib/provider.c", "\tg_module_close (_tmp3_);\n", "\tif (_tmp3_ != NULL)\n\t\tg_module_close (_tmp3_);\n")
PY
# (valac is not wanted: the C it made is in the release, and is newer than the Vala.)
touch lib/*.c lib/libenchant_2_la_vala.stamp
export PKG_CONFIG="$pkgconfig"
quietly configure.log ./configure "${host_args[@]}" --prefix="$dev" --enable-static --disable-shared --disable-relocatable \
  --without-hunspell --without-nuspell --without-aspell --without-hspell --without-voikko --without-applespell \
  --without-zemberek VALAC=false CXX="$repo/toolchains/musl/ossys-c++" CFLAGS="-O2 -pthread" CXXFLAGS="-O2 -pthread" \
  LDFLAGS="-pthread"
quietly build.log nice make -j4 -C libgnu
quietly build-lib.log nice make -j4 -C lib libenchant-2.la VALAC=false
# The provider, with its entry point renamed, into the library's archive.
"$repo/toolchains/musl/ossys-c++" -pthread -O2 -I. -Ilib -Ilibgnu $($pkgconfig --cflags glib-2.0 gmodule-2.0 hunspell) \
  -D_ENCHANT_BUILD=1 -Dinit_enchant_provider=ossys_enchant_hunspell_init -c providers/enchant_hunspell.cpp -o lib/ossys_hunspell.o
"$AR" rs lib/.libs/libenchant-2.a lib/ossys_hunspell.o 2>/dev/null
quietly install.log make -C lib install-libLTLIBRARIES install-libenchant_includeHEADERS
rm -f "$dev/lib/libenchant-2.la"
# (Its .pc, with what the provider needs.)
sed -e "s|@prefix@|$dev|; s|@exec_prefix@|\${prefix}|; s|@libdir@|\${exec_prefix}/lib|; s|@includedir@|\${prefix}/include|" \
  -e "s|@VERSION@|2.8.2|; s|@ENCHANT_MAJOR_VERSION@|2|g" \
  -e "s|^Requires.private: .*|Requires.private: glib-2.0 gmodule-no-export-2.0 gobject-2.0 gio-2.0 hunspell|" enchant.pc.in > "$dev/lib/pkgconfig/enchant-2.pc"
mark_built enchant
echo "port: enchant 2.8.2 (threads, hunspell built in) -> $(( $(stat -c %s "$dev/lib/libenchant-2.a") / 1024 )) KiB"
