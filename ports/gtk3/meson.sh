# Shared by the GTK stack's recipes (components/ossys-lgpl/ports/gtk3/build-all.sh lists them; NOTES.md beside this
# file is the plan). Source it after lib.sh. Everything is built with threads (ossys-cc -pthread) and
# installed as static libraries, headers and .pc files under .cache/ports/dev-threads; nothing of it goes
# in the image (the programs built on it stage what they ship).
#
# It provides meson (run from its pinned source tarball: the build environment has none), the cross file
# naming OSSys's compilers, and m_build, which configures, builds and installs a meson project.
gtk3="$(port gtk3)"
export OSSYS_CC_THREADS=1
dev="$ports/dev-threads" native="$ports/native"
mkdir -p "$dev/lib/pkgconfig" "$dev/include"

# meson, from its release tarball (its own meson.py runs it; nothing is installed into the build machine's Python).
meson_version=1.12.1
meson="$repo/.cache/meson/bin/meson"
if [ "$(cat "$repo/.cache/meson/version" 2>/dev/null)" != "$meson_version" ]; then
  msrc="$(fetch "https://github.com/mesonbuild/meson/releases/download/$meson_version/meson-$meson_version.tar.gz" \
    ab0a6ca09f8ef70c564c8241fb5a23957886a0b53fb58412b5e07eaf07dba743)"
  rm -rf "$repo/.cache/meson" && mkdir -p "$repo/.cache/meson/bin"
  mv "$msrc" "$repo/.cache/meson/src"
  printf '#!/bin/sh\nexec python3 "%s" "$@"\n' "$repo/.cache/meson/src/meson.py" > "$meson"
  chmod +x "$meson"
  echo "$meson_version" > "$repo/.cache/meson/version"
fi

# .pc files for the threaded zlib and libpng, whose recipes install none (meson finds zlib by pkg-config only).
pcdir="$ports/gtk3-pc"
mkdir -p "$pcdir"
cat > "$pcdir/zlib.pc" <<EOT
prefix=$dev
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: zlib
Description: zlib compression library (OSSys, threads)
Version: 1.4
Libs: -L\${libdir} -lz
Cflags: -I\${includedir}
EOT
cat > "$pcdir/libpng16.pc" <<EOT
prefix=$dev
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: libpng
Description: PNG library (OSSys, threads)
Version: 1.6.59
Requires.private: zlib
Libs: -L\${libdir} -lpng16
Cflags: -I\${includedir}
EOT
cp "$pcdir/libpng16.pc" "$pcdir/libpng.pc"

# pkg-config for OSSys's libraries: the build machine's own program, confined to the GTK stack's .pc files (never the build
# machine's), and always as for static linking (every library here is static: meson would otherwise leave out
# what a library's own libraries are, such as xcb under X11). The cross file names it; recipes that run
# configure scripts use it as PKG_CONFIG.
pkgconfig="$ports/gtk3-pkg-config"
cat > "$pkgconfig" <<EOT
#!/bin/sh
# Written by components/ossys-lgpl/ports/gtk3/meson.sh: pkg-config confined to OSSys's threaded libraries.
unset PKG_CONFIG_PATH PKG_CONFIG_SYSROOT_DIR
PKG_CONFIG_LIBDIR='$dev/lib/pkgconfig:$dev/share/pkgconfig:$pcdir' exec /usr/bin/pkg-config --static "\$@"
EOT
chmod +x "$pkgconfig"

# The compilers meson is given: ossys-cc and ossys-c++ with threads, less the archive groups meson asks GNU ld
# for (wasm-ld has none, and needs none: it finds symbols in archives whatever their order).
for t in cc:"$CC" c++:"$repo/toolchains/musl/ossys-c++"; do
  cat > "$ports/gtk3-${t%%:*}" <<EOT
#!/bin/sh
# Written by components/ossys-lgpl/ports/gtk3/meson.sh.
for a; do shift; case "\$a" in -Wl,--start-group|-Wl,--end-group) ;; *) set -- "\$@" "\$a" ;; esac; done
exec ${t#*:} -pthread "\$@"
EOT
  chmod +x "$ports/gtk3-${t%%:*}"
done

# The cross file: OSSys as meson's host machine. The build machine's GLib tools (gtk3/native.sh) are named
# here, so that meson's gnome module uses them rather than looking for the host's.
cross="$ports/gtk3-cross.ini"
cat > "$cross" <<EOT
# Written by components/ossys-lgpl/ports/gtk3/meson.sh.
[binaries]
c = '$ports/gtk3-cc'
cpp = '$ports/gtk3-c++'
ar = '$AR'
ranlib = '$RANLIB'
strip = 'true'
pkg-config = '$pkgconfig'
glib-compile-resources = '$native/bin/glib-compile-resources'
glib-compile-schemas = '$native/bin/glib-compile-schemas'
glib-mkenums = '$native/bin/glib-mkenums'
glib-genmarshal = '$native/bin/glib-genmarshal'

[properties]
needs_exe_wrapper = true
# (GLib's checks that would run a program.)
growing_stack = false
have_c99_vsnprintf = true
have_c99_snprintf = true
have_unix98_printf = true
have_strlcpy = true
va_val_copy = true

[host_machine]
system = 'linux'
kernel = 'linux'
cpu_family = 'wasm32'
cpu = 'wasm32'
endian = 'little'
EOT

# m_build <meson options...>: configures, builds and installs the meson project in the current directory
# into dev-threads, static, at -O2. (Configure's checks link many small programs: without the loop pass.)
# (lib.sh's CC, AR and PKG_CONFIG are for autotools; meson takes the host's tools from the cross file and
# would take the environment's for the build machine.)
m_build() {
  rm -rf _ossys
  OSSYS_CC_NOPOLL=1 quietly setup.log env -u CC -u AR -u RANLIB -u STRIP -u PKG_CONFIG "$meson" setup _ossys \
    --cross-file "$cross" --prefix="$dev" --libdir=lib --buildtype=release -Doptimization=2 -Ddefault_library=static \
    -Dwrap_mode=nofallback "$@"
  quietly build.log nice "$meson" compile -C _ossys -j 4
  # (Through a scratch directory: a project configured with paths outside the prefix, such as fontconfig's
  # /etc, would otherwise install into the build machine's own. Only what is under the prefix is kept.)
  rm -rf _ossys/.stage
  quietly install.log "$meson" install -C _ossys --no-rebuild --destdir "$PWD/_ossys/.stage"
  cp -a "_ossys/.stage$dev/." "$dev/"
}

# m_patch <dir> <patch...>: applies patch files (unified diffs, -p1) to an unpacked source, by git apply
# (no fuzz), kept from treating the repository it sits in as its own.
m_patch() {
  local dir="$1"; shift
  local p
  for p in "$@"; do (cd "$dir" && GIT_CEILING_DIRECTORIES="$(dirname "$dir")" git apply -p1 "$p"); done
}

# m_up_to_date <name> <dep...>: up_to_date with this file, the threaded C library and the stamps of the
# ports named (so a port is rebuilt when one it links was) as inputs; an argument with a slash in it is a
# file (a patch, a source of ours). Each port named must have been built.
m_up_to_date() {
  local name="$1"; shift
  local d files=("$gtk3/meson.sh" "$repo/.cache/sysroot-threads/.built-from")
  for d in "$@"; do
    case "$d" in */*) files+=("$d") ;; *) files+=("$ports/.$d.built") ;; esac
  done
  for d in "${files[@]}"; do
    [ -f "$d" ] || { echo "port: $name needs $(basename "$d" .built | sed 's/^\.//') built first (components/ossys-lgpl/ports/gtk3/build-all.sh)" >&2; exit 1; }
  done
  up_to_date "$name" "${files[@]}"
}
