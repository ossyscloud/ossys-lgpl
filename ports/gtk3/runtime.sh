#!/usr/bin/env bash
# What a GTK 3 program reads at run time, staged under .cache/ports/out for the image (where the system's own
# locations are: no program needs an environment of its own to find them):
#
#   /usr/share/fonts/dejavu        DejaVu Sans and Sans Mono, regular and bold (DejaVu 2.37, pinned by
#                                  sdl2-libs; the Bitstream Vera licence, LICENSE beside them)
#   /usr/share/fonts/carlito,      the fonts that keep an Office document's layout: Carlito (Calibri's metrics) and
#     caladea, liberation          Caladea (Cambria's), Liberation Sans, Serif and Mono 2.1.5 (Arial's, Times New
#                                  Roman's and Courier New's), each regular, bold, italic and bold italic; SIL Open
#                                  Font Licence 1.1, beside them and in /usr/share/doc/fonts-<name> with a SOURCE note
#   /usr/share/fonts/noto          (the fonts-noto port's, staged by it: Noto Sans CJK SC and Noto Color Emoji; here only
#                                  named in fonts.conf and cached)
#   /etc/fonts/fonts.conf          fontconfig's configuration: those fonts, the generic names, the caches, and
#                                  the Office fonts' names for their stand-ins (Calibri is Carlito, Cambria
#                                  Caladea, Arial and Helvetica Liberation Sans, Times New Roman and Times
#                                  Liberation Serif, Courier New and Courier Liberation Mono)
#   /usr/lib/fontconfig/cache      fontconfig's cache of those fonts, made here (fontconfig/cache.ts: fontconfig
#                                  built for OSSys, run on the whole stack in Node), so no program scans them at
#                                  its start; the user's own fonts are cached under $HOME/.cache at run time
#   /usr/share/glib-2.0/schemas    GTK's GSettings schemas, compiled here by the build machine's glib-compile-schemas
#   /usr/share/icons/Adwaita       a trimmed Adwaita 3.38 (its full-colour 16 and 24 pixel PNGs for what GTK and
#                                  Geany ask for; CC-BY-SA-3.0, COPYING beside them), with hicolor's index for the
#                                  fallback; GTK carries its own symbolic icons in its resources
#   /etc/xdg/gtk-3.0/settings.ini  the theme, icons and font, and no animations
#   icon-theme.cache               Adwaita's, with the icons' pixels, by the build machine's gtk-update-icon-cache
#
# (components/ossys-lgpl/ports/gtk3/NOTES.md, "Fonts" and "Data")
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(dirname "$0")/meson.sh"
fc="$(port fontconfig)"
"$repo/toolchains/ports/fonts-noto/build.sh"
noto="$out/usr/share/fonts/noto"
want_from="$(cat "$gtk3/runtime.sh" "$ports/.gtk3.built" "$fc/fc-cache.c" "$fc/cache.ts" "$noto/coverage" | sha256sum | cut -d' ' -f1)"
[ "$(cat "$ports/.gtk3-runtime.built" 2>/dev/null)" = "$want_from" ] && exit 0

share="$out/usr/share"
office_fonts="carlito caladea liberation"
for f in $office_fonts; do rm -rf "$share/fonts/$f" "$share/doc/fonts-$f"; done
rm -rf "$share/fonts/dejavu" "$share/icons/Adwaita" "$share/icons/hicolor" "$share/glib-2.0/schemas" "$out/etc/fonts" "$out/etc/xdg/gtk-3.0" "$out/usr/lib/fontconfig"
mkdir -p "$share/fonts/dejavu" "$share/icons" "$share/glib-2.0/schemas" "$out/etc/fonts" "$out/etc/xdg/gtk-3.0" "$out/usr/lib/fontconfig/cache"

font="$ports/dejavu-fonts-ttf-2.37.tar.bz2"
[ -f "$font" ] || curl -fsSL -o "$font" https://github.com/dejavu-fonts/dejavu-fonts/releases/download/version_2_37/dejavu-fonts-ttf-2.37.tar.bz2
echo "fa9ca4d13871dd122f61258a80d01751d603b4d3ee14095d65453b4e846e17d7  $font" | sha256sum -c - >/dev/null
python3 -I - "$font" "$share/fonts/dejavu" <<'PY'
import sys, tarfile, os
t = tarfile.open(sys.argv[1])
want = {"DejaVuSans.ttf", "DejaVuSans-Bold.ttf", "DejaVuSansMono.ttf", "DejaVuSansMono-Bold.ttf", "LICENSE"}
for m in t.getmembers():
    if m.isfile() and os.path.basename(m.name) in want:
        open(os.path.join(sys.argv[2], os.path.basename(m.name)), "wb").write(t.extractfile(m).read())
PY

# The fonts metric-compatible with Office's, so that a document made with Calibri, Cambria, Arial, Times New Roman
# or Courier New keeps its lines and pages. (Carlito and Caladea: Debian's copies of their releases, as upstream's
# are tags of a repository; Liberation: its release 2.1.5. No Liberation Sans Narrow: its only release with it, 1.07,
# is FontForge sources.)
office_font() { # <name> <url> <sha256> <licence file> <font files...>
  local name="$1" url="$2" sum="$3" licence="$4"; shift 4
  local file="$ports/$(basename "$url")"
  [ -f "$file" ] || curl -fsSL -o "$file" "$url"
  echo "$sum  $file" | sha256sum -c - >/dev/null
  mkdir -p "$share/fonts/$name" "$share/doc/fonts-$name"
  python3 -I - "$file" "$share/fonts/$name" "$licence" "$@" <<'PY'
import sys, tarfile, os
t = tarfile.open(sys.argv[1]); to = sys.argv[2]; want = set(sys.argv[3:])
got = set()
for m in t.getmembers():
    b = os.path.basename(m.name)
    if m.isfile() and b in want and b not in got and "/sources/" not in m.name:
        open(os.path.join(to, b), "wb").write(t.extractfile(m).read()); got.add(b)
if got != want: sys.exit(f"fonts: missing from {sys.argv[1]}: {sorted(want - got)}")
PY
  cp "$share/fonts/$name/$licence" "$share/doc/fonts-$name/$licence"
  printf '%s, the TrueType files of\n  %s\n  (SHA-256 %s),\nunchanged, installed by OSSys'"'"'s components/ossys-lgpl/ports/gtk3/runtime.sh. Licence: SIL Open Font Licence 1.1 (%s).\n' \
    "$name" "$url" "$sum" "$licence" > "$share/doc/fonts-$name/SOURCE"
}
office_font carlito http://deb.debian.org/debian/pool/main/f/fonts-crosextra-carlito/fonts-crosextra-carlito_20230309.orig.tar.gz \
  72f4f92c4e71c82ba261230ae7aa2e7a3f5fa85a3e8e820288d7eeb1ae55f6dc OFL.txt \
  Carlito-Regular.ttf Carlito-Bold.ttf Carlito-Italic.ttf Carlito-BoldItalic.ttf
office_font caladea http://deb.debian.org/debian/pool/main/f/fonts-crosextra-caladea/fonts-crosextra-caladea_20200211.orig.tar.gz \
  2737242dbeb1e7fc728a9e3ef5509af3513666a826f4d40205c2e5ce3a7768ea OFL.txt \
  Caladea-Regular.ttf Caladea-Bold.ttf Caladea-Italic.ttf Caladea-BoldItalic.ttf
liberation=()
for f in Sans Serif Mono; do for v in Regular Bold Italic BoldItalic; do liberation+=("Liberation$f-$v.ttf"); done; done
office_font liberation https://github.com/liberationfonts/liberation-fonts/files/7261482/liberation-fonts-ttf-2.1.5.tar.gz \
  7191c669bf38899f73a2094ed00f7b800553364f90e2637010a69c0e268f25d0 LICENSE "${liberation[@]}"

cat > "$out/etc/fonts/fonts.conf" <<'EOT'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<!-- fontconfig on OSSys (components/ossys-lgpl/ports/gtk3/runtime.sh): the fonts in the image, and the user's own in
     ~/.local/share/fonts. The image's are cached in /usr/lib/fontconfig/cache, made when the image was built;
     the user's are cached under ~/.cache at run time (the first cache directory that can be written).
     (Not <dir prefix="xdg">fonts</dir>: that adds every directory of XDG_DATA_DIRS too, so /usr/share/fonts
     and the X server's bitmap fonts under it, some sixty files read at the first start of each session.) -->
<fontconfig>
  <dir>/usr/share/fonts/dejavu</dir>
  <dir>/usr/share/fonts/carlito</dir>
  <dir>/usr/share/fonts/caladea</dir>
  <dir>/usr/share/fonts/liberation</dir>
  <dir>/usr/share/fonts/noto</dir>
  <dir>~/.local/share/fonts</dir>
  <cachedir>/usr/lib/fontconfig/cache</cachedir>
  <cachedir prefix="xdg">fontconfig</cachedir>
  <alias><family>sans-serif</family><prefer><family>DejaVu Sans</family></prefer></alias>
  <alias><family>Sans</family><prefer><family>DejaVu Sans</family></prefer></alias>
  <alias><family>serif</family><prefer><family>DejaVu Sans</family></prefer></alias>
  <alias><family>Serif</family><prefer><family>DejaVu Sans</family></prefer></alias>
  <alias><family>monospace</family><prefer><family>DejaVu Sans Mono</family></prefer></alias>
  <alias><family>Monospace</family><prefer><family>DejaVu Sans Mono</family></prefer></alias>
  <!-- Noto Sans CJK SC and Noto Color Emoji (the fonts-noto port) come after the Latin families for every generic
       name, so a character DejaVu lacks falls to them and nothing else does; emoji has the colour font first. The
       cache knows each one's characters, so a file is opened only when a glyph from it is drawn. -->
  <alias><family>sans-serif</family><default><family>Noto Sans CJK SC</family><family>Noto Color Emoji</family></default></alias>
  <alias><family>serif</family><default><family>Noto Sans CJK SC</family><family>Noto Color Emoji</family></default></alias>
  <alias><family>monospace</family><default><family>Noto Sans CJK SC</family><family>Noto Color Emoji</family></default></alias>
  <alias><family>emoji</family><prefer><family>Noto Color Emoji</family></prefer></alias>
  <match target="pattern">
    <test name="lang" compare="contains"><string>und-zsye</string></test>
    <edit name="family" mode="prepend" binding="same"><string>Noto Color Emoji</string></edit>
  </match>
  <!-- Office's fonts, which are not here, by the fonts made to the same metrics. -->
  <alias binding="same"><family>Calibri</family><accept><family>Carlito</family></accept></alias>
  <alias binding="same"><family>Cambria</family><accept><family>Caladea</family></accept></alias>
  <alias binding="same"><family>Arial</family><accept><family>Liberation Sans</family></accept></alias>
  <alias binding="same"><family>Helvetica</family><accept><family>Liberation Sans</family></accept></alias>
  <alias binding="same"><family>Times New Roman</family><accept><family>Liberation Serif</family></accept></alias>
  <alias binding="same"><family>Times</family><accept><family>Liberation Serif</family></accept></alias>
  <alias binding="same"><family>Courier New</family><accept><family>Liberation Mono</family></accept></alias>
  <alias binding="same"><family>Courier</family><accept><family>Liberation Mono</family></accept></alias>
  <match target="font">
    <edit name="antialias" mode="assign"><bool>true</bool></edit>
    <edit name="hinting" mode="assign"><bool>true</bool></edit>
    <edit name="hintstyle" mode="assign"><const>hintslight</const></edit>
    <edit name="rgba" mode="assign"><const>none</const></edit>
  </match>
</fontconfig>
EOT

# fontconfig's cache of the fonts above, in its format for wasm32 ("le32d8"): fontconfig built for OSSys makes it,
# on the whole stack in Node, with the fonts where the image has them. (SOURCE_DATE_EPOCH=0 in fc-cache.c: the
# image gives every directory the time 0, and fontconfig takes a cache whose recorded time differs as stale.)
"$repo/toolchains/musl/ossys-cc" -pthread -O2 -o "$ports/fc-cache.wasm" "$fc/fc-cache.c" $($pkgconfig --static --cflags --libs fontconfig)
node "$fc/cache.ts" "$ports/fc-cache.wasm" "$out/usr/lib/fontconfig/cache" "/usr/share/fonts/dejavu=$share/fonts/dejavu" \
  $(for f in $office_fonts; do printf '/usr/share/fonts/%s=%s ' "$f" "$share/fonts/$f"; done) "/usr/share/fonts/noto=$noto"

cp "$dev"/share/glib-2.0/schemas/*.gschema.xml "$share/glib-2.0/schemas/"
"$native/bin/glib-compile-schemas" --strict "$share/glib-2.0/schemas"
rm -f "$share/glib-2.0/schemas"/*.gschema.xml

# Adwaita: the icons by name, at 16 and 24 pixels, from its legacy (full-colour) set and its places and types.
src="$(fetch https://download.gnome.org/sources/adwaita-icon-theme/3.38/adwaita-icon-theme-3.38.0.tar.xz 6683a1aaf2430ccd9ea638dd4bfe1002bc92b412050c3dba20e480f979faaf97)"
names='application-exit dialog-* document-* edit-* folder* format-indent-* go-* help-* list-* media-playback-* media-floppy preferences-system* system-run system-search text-x-* view-* window-* zoom-* emblem-symbolic-link image-missing user-home drive-harddisk'
dirs=()
for size in 16x16 24x24; do
  for d in legacy places mimetypes devices; do
    [ -d "$src/Adwaita/$size/$d" ] || continue
    for n in $names; do
      for f in "$src/Adwaita/$size/$d"/$n.png; do
        [ -f "$f" ] || continue
        install -D -m 644 "$f" "$share/icons/Adwaita/$size/$d/$(basename "$f")"
      done
    done
    [ -d "$share/icons/Adwaita/$size/$d" ] && dirs+=("$size/$d")
  done
done
install -m 644 "$src/COPYING" "$src/COPYING_CCBYSA3" "$share/icons/Adwaita/"
{
  printf '[Icon Theme]\nName=Adwaita\nComment=Adwaita 3.38, trimmed for OSSys (components/ossys-lgpl/ports/gtk3/runtime.sh)\nInherits=hicolor\nExample=folder\n'
  printf 'Directories=%s\n' "$(IFS=,; echo "${dirs[*]}")"
  for d in "${dirs[@]}"; do
    s="${d%%x*}"
    ctx=Actions; case "$d" in */places) ctx=Places ;; */mimetypes) ctx=MimeTypes ;; */devices) ctx=Devices ;; esac
    printf '\n[%s]\nContext=%s\nSize=%s\nType=Fixed\n' "$d" "$ctx" "$s"
  done
} > "$share/icons/Adwaita/index.theme"
# hicolor, the theme every other falls back to: no icons of its own here, but its index, whose directories GTK looks
# in under every icon directory a program adds (Geany's own icons are hicolor's, in its share/icons).
mkdir -p "$share/icons/hicolor"
{
  hdirs=()
  for size in 16 22 24 32 48; do for ctx in actions apps devices mimetypes places status; do hdirs+=("${size}x${size}/$ctx"); done; done
  for ctx in actions apps devices mimetypes places status; do hdirs+=("scalable/$ctx"); done
  printf '[Icon Theme]\nName=Hicolor\nComment=Fallback icon theme\nHidden=true\nDirectories=%s\n' "$(IFS=,; echo "${hdirs[*]}")"
  for d in "${hdirs[@]}"; do
    ctx="${d#*/}"; ctx="$(echo "${ctx:0:1}" | tr a-z A-Z)${ctx:1}"
    if [ "${d%%/*}" = scalable ]; then printf '\n[%s]\nContext=%s\nSize=16\nMinSize=8\nMaxSize=512\nType=Scalable\n' "$d" "$ctx"
    else printf '\n[%s]\nContext=%s\nSize=%s\nType=Threshold\n' "$d" "$ctx" "${d%%x*}"; fi
  done
} > "$share/icons/hicolor/index.theme"
# Adwaita's cache, with the icons' pixels in it: GTK then finds an icon and draws it from the one file, where each
# PNG would be a fetch of its own at a program's first start of a session (Geany's toolbar and menus: some twenty).
# The image's times are all 0, so the cache is never older than its directory. hicolor here has no icons.
gtk-update-icon-cache -q -f -t --include-image-data "$share/icons/Adwaita"

cat > "$out/etc/xdg/gtk-3.0/settings.ini" <<'EOT'
[Settings]
gtk-theme-name=Adwaita
gtk-icon-theme-name=Adwaita
gtk-font-name=DejaVu Sans 10
gtk-enable-animations=false
gtk-dialogs-use-header=false
gtk-xft-antialias=1
gtk-xft-hinting=1
gtk-xft-hintstyle=hintslight
gtk-xft-rgba=none
EOT
echo "$want_from" > "$ports/.gtk3-runtime.built"
echo "port: gtk3 runtime -> fonts $(du -sk "$share/fonts/dejavu" | cut -f1) KiB, Office's stand-ins $(du -skc $(for f in $office_fonts; do echo "$share/fonts/$f"; done) | tail -1 | cut -f1) KiB (cache $(ls "$out/usr/lib/fontconfig/cache" | paste -sd' ')), icons $(du -sk "$share/icons" | cut -f1) KiB, schemas $(du -sk "$share/glib-2.0/schemas" | cut -f1) KiB"
