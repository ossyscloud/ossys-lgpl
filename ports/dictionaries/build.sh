#!/usr/bin/env bash
# The spelling dictionaries, for Hunspell through Enchant (../hunspell, ../enchant): British (en_GB, the "-ise"
# spellings) and American English (en_US), from SCOWL's Hunspell dictionaries, release 2020.12.07
# (wordlist.sourceforge.net; the en_US one is also Hunspell's and LibreOffice's). Staged as
# /usr/share/hunspell/<language>.aff and .dic, where Enchant's Hunspell provider looks (each of XDG_DATA_DIRS'
# hunspell), with their README (which holds their copyright and licence: SCOWL's, MIT-like, and the public-domain
# and permissive terms of the lists it is made from) and a SOURCE note in /usr/share/doc/hunspell-en.
#
# Another language is a pair of files dropped in: <language>.aff and <language>.dic (LibreOffice's dictionaries, or
# any Hunspell one, named by its tag: de_DE, fr_FR, ...), either here in the image's /usr/share/hunspell (a recipe
# like this one) or by the user in ~/.config/enchant/hunspell. Programs list it with the others at their next start.
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
up_to_date dictionaries && [ -f "$out/usr/share/hunspell/en_GB.dic" ] && exit 0

version=2020.12.07
gb="$ports/hunspell-en_GB-ise-$version.zip" us="$ports/hunspell-en_US-$version.zip"
[ -f "$gb" ] || curl -fsSL -o "$gb" "https://downloads.sourceforge.net/project/wordlist/speller/$version/hunspell-en_GB-ise-$version.zip"
[ -f "$us" ] || curl -fsSL -o "$us" "https://downloads.sourceforge.net/project/wordlist/speller/$version/hunspell-en_US-$version.zip"
printf '%s  %s\n' 2ced4b2ec9d188c3b540dbb75b5143f65b990daf17437758726ff1fab5f01ad3 "$gb" \
  616348ad645a716d91c8a6645065e710f15e9dda3ffef60cdf7ec8a4e27975af "$us" | sha256sum -c - >/dev/null
dicts="$out/usr/share/hunspell" doc="$out/usr/share/doc/hunspell-en"
rm -rf "$dicts" "$doc" && mkdir -p "$dicts" "$doc"
python3 -I - "$gb" "$us" "$dicts" "$doc" <<'PY'
import sys, zipfile, os
gb, us, dicts, doc = sys.argv[1:]
for z, name, tag in ((gb, "en_GB-ise", "en_GB"), (us, "en_US", "en_US")):
    f = zipfile.ZipFile(z)
    for ext in ("aff", "dic"):
        open(os.path.join(dicts, f"{tag}.{ext}"), "wb").write(f.read(f"{name}.{ext}"))
    open(os.path.join(doc, f"README_{name}.txt"), "wb").write(f.read(f"README_{name}.txt"))
PY
cat > "$doc/SOURCE" <<EOT
English spelling dictionaries for Hunspell, from SCOWL (http://wordlist.sourceforge.net), release $version:
  https://downloads.sourceforge.net/project/wordlist/speller/$version/hunspell-en_GB-ise-$version.zip
    (SHA-256 2ced4b2ec9d188c3b540dbb75b5143f65b990daf17437758726ff1fab5f01ad3), installed as en_GB
  https://downloads.sourceforge.net/project/wordlist/speller/$version/hunspell-en_US-$version.zip
    (SHA-256 616348ad645a716d91c8a6645065e710f15e9dda3ffef60cdf7ec8a4e27975af), installed as en_US
Unchanged but for their names, by OSSys's components/ossys-lgpl/ports/dictionaries/build.sh. Their copyright and licence
are at the end of each README here.
EOT
mark_built dictionaries
echo "port: dictionaries en_GB, en_US -> $(du -sk "$dicts" | cut -f1) KiB"
