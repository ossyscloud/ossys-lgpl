#!/usr/bin/env bash
# mpv 0.42.0, the media player: /usr/bin/mpv. Built with -Dgpl=false, so it is LGPL-2.1-or-later as a whole
# (mpv's own LGPL build, FFmpeg's LGPL build, libplacebo and FriBidi LGPL, the rest MIT, ISC, BSD or
# FreeType's licence): a separate program, shipped with its licences, our patches and a note of its source in
# /usr/share/doc/mpv; nothing of it is in OSSys's own code. What the LGPL build leaves out is nothing used
# here (X11, DVD, CD and DVB input, the OSS output).
#
# Video: mpv's `gpu` output on OpenGL ES 3.0 (toolchains/ports/gles, WebGL 2: scaling and colour conversion
# by the GPU), through a GPU context of ours, `--gpu-context=sdl` (patches/sdl-gl-context.patch: SDL makes the
# window and the ES context and gives the input as for vo=sdl; mpv's `plain-gl`, its GL renderer with no window
# system of its own); where there is no WebGL 2 /etc/mpv/mpv.conf falls back to the `sdl` output (vo_sdl: SDL's
# software renderer onto a pixel surface). Both have SDL's raw input, so the mouse drives the on-screen
# controller. On a dense screen the `gpu` output's window is a high-density one (SDL_WINDOW_ALLOW_HIGHDPI, unless
# SDL_VIDEO_HIGHDPI_DISABLED=1): it keeps its size on the desktop, and the video, the OSD and subtitles are drawn
# at the screen's pixels (the pointer made pixels, display-hidpi-scale said); the `sdl` output stays one pixel
# to each of the desktop's (as dense, it would draw and copy four times the pixels on the processor). Audio: mpv's `sdl` output, on SDL's dsp driver (/dev/dsp). No Vulkan, and no `gpu-next` (it needs
# libplacebo's OpenGL, which is not built: measured 1 Dec 2026, it cost more than `gpu`). Decoding, demuxing and filters are FFmpeg's
# (toolchains/ports/ffmpeg: its LGPL build's own codecs, libvorbis), its static libraries installed for
# this recipe into .cache/ports/mpv-ffmpeg from the FFmpeg recipe's tree (/usr/bin/ffmpeg is not touched).
# Over libplacebo (required by mpv, no GPU API), libass with FreeType, FriBidi, HarfBuzz and fontconfig
# (subtitles and the OSD, with the system's fonts), Lua 5.2 (the OSC, stats, console and the other
# built-in scripts), zlib. Left out: JavaScript, libarchive, libcurl (http(s) is FFmpeg's, without TLS),
# Blu-ray, uchardet, rubberband, zimg, LittleCMS, libjpeg (screenshots are PNG, by FFmpeg), libavdevice.
#
# Threads (-pthread). setjmp and longjmp (Lua's errors, libpng's in FreeType) are WebAssembly exceptions
# (ossys-cc -ossys-sjlj, with Lua and FreeType from .cache/ports/dev-threads-sjlj), so there is no Asyncify:
# mpv's one fork, which starts subprocesses (the `run` and `subprocess` commands, ytdl), is replaced by
# posix_spawnp (patches/subprocess-spawn.patch), and the link would be refused if a fork were left.
#
# The browser's own video decoder (WebCodecs; ADR 0158), used unless Configure's tick is off: patches/webcodecs.patch has vd_lavc
# give its packets to the base's toolchains/ports/common/vdec_lavc.c (BSD-3-Clause, compiled in here), which sends
# them to the browser's decoder through ossys/vdec.h when the player was started with OSSYS_WEBCODECS=1, or with
# --ossys-webcodecs=yes in an mpv.conf (it then starts itself again with the variable set), or with Configure's tick
# (OSSYS_WEBCODECS=auto, which --ossys-webcodecs=no turns off). FFmpeg is not changed. Pictures the browser decoded are
# shown by it, under the window, where the renderer would only scale them (patches/webvideo-layer.patch; ADR 0159).
source "${OSSYS_ROOT:?the base checkout: pnpm ports sets it}/toolchains/ports/lib.sh"
source "$(port gtk3)/meson.sh"
here="$(port mpv)"
version=0.42.0
for d in gles ffmpeg lua libass libplacebo; do "$(port "$d")/build.sh"; done
# (OSSys's defaults, /etc/mpv/mpv.conf: put in place whether or not mpv is built again.)
install -D -m 644 "$here/mpv.conf" "$out/etc/mpv/mpv.conf"
# (video-bench: a clip played by FFmpeg's decoder and the browser's, copied and shown directly, and what each costs.)
install -D -m 755 "$here/bench/video-bench" "$out/usr/bin/video-bench"
install -D -m 644 "$here/bench/bench.lua" "$out/usr/share/video-bench/bench.lua"
install -D -m 644 "$here/../../tests/media/h264.mp4" "$out/usr/share/video-bench/clip.mp4"
vdec="$repo/toolchains/ports/common"
m_up_to_date mpv ffmpeg lua libass libplacebo sjlj-libs sdl2 gles "$here"/patches/*.patch "$vdec/vdec_lavc.c" "$vdec/vdec_lavc.h" "$repo/packages/c/include/ossys/vdec.h" && [ -x "$out/usr/bin/mpv" ] && exit 0

# --- FFmpeg's libraries, from the FFmpeg recipe's tree (built by it, installed here). ---
ff="$ports/ffmpeg-9.1" ffstage="$ports/mpv-ffmpeg"
[ -f "$ff/libavcodec/libavcodec.a" ] || { echo "port: mpv needs FFmpeg's tree built ($ff: toolchains/ports/ffmpeg/build.sh)" >&2; exit 1; }
rm -rf "$ffstage"
quietly "$ports/mpv-ffmpeg.log" make -C "$ff" DESTDIR="$ffstage" install-libs install-headers
sed -i -E "s#^(prefix|libdir|includedir)=/usr(/|\$)#\1=$ffstage/usr\2#" "$ffstage"/usr/lib/pkgconfig/*.pc

# --- The compilers and pkg-config mpv is configured with. ---
sjdev="$ports/dev-threads-sjlj"
pkgc="$ports/mpv-pkg-config"
cat > "$pkgc" <<EOT
#!/bin/sh
# Written by components/ossys-lgpl/ports/mpv/build.sh: pkg-config confined to OSSys's threaded libraries, FFmpeg's and Lua's included.
unset PKG_CONFIG_PATH PKG_CONFIG_SYSROOT_DIR
PKG_CONFIG_LIBDIR='$ffstage/usr/lib/pkgconfig:$sjdev/lib/pkgconfig:$dev/lib/pkgconfig:$dev/share/pkgconfig:$pcdir' exec /usr/bin/pkg-config --static "\$@"
EOT
chmod +x "$pkgc"
# (meson links libraries by their whole paths: FreeType and libpng are taken from the -ossys-sjlj flavours'
# directory, sjlj-libs having installed no .pc files of its own.)
for t in cc:"$CC" c++:"$repo/toolchains/musl/ossys-c++"; do
  cat > "$ports/mpv-${t%%:*}" <<EOT
#!/bin/sh
# Written by components/ossys-lgpl/ports/mpv/build.sh.
for a; do shift; case "\$a" in
  -Wl,--start-group|-Wl,--end-group) ;;
  '$dev/lib/libfreetype.a'|'$dev/lib/libpng16.a') set -- "\$@" '$sjdev/lib/'"\${a##*/}" ;;
  *) set -- "\$@" "\$a" ;;
esac; done
exec ${t#*:} -pthread -ossys-sjlj -Wno-unused-command-line-argument -L'$dev/lib' "\$@"
EOT
  chmod +x "$ports/mpv-${t%%:*}"
done
mcross="$ports/mpv-cross.ini"
sed -e "s|^c = .*|c = '$ports/mpv-cc'|" -e "s|^cpp = .*|cpp = '$ports/mpv-c++'|" -e "s|^pkg-config = .*|pkg-config = '$pkgc'|" "$cross" > "$mcross"

# --- mpv. ---
src="$(fetch https://github.com/mpv-player/mpv/archive/v$version/mpv-$version.tar.gz bcfebbfa2b65a6d88dc97ea18117831072373e38b5785a2afb874ed4df5070dd)"
m_patch "$src" "$here"/patches/*.patch
cp "$vdec/vdec_lavc.c" "$vdec/vdec_lavc.h" "$src/video/decode/"
cd "$src"
OSSYS_CC_NOPOLL=1 quietly setup.log env -u CC -u AR -u RANLIB -u STRIP -u PKG_CONFIG "$meson" setup _ossys \
  --cross-file "$mcross" --prefix=/usr --buildtype=release -Doptimization=2 -Dwrap_mode=nofallback \
  -Dc_args="['-I$repo/packages/c/include']" \
  -Dc_link_args="['-lc++', '-lc++abi', '-Wl,-u,eglGetDisplay', '-lGLESv2', '-lEGL', '-Wl,--strip-all']" \
  -Dgpl=false -Dcplayer=true -Dlibmpv=false -Dbuild-date=false -Dtests=false -Dfuzzers=false -Dmanpage-build=disabled \
  -Dlua=lua5.2 -Djavascript=disabled -Dsdl2-video=enabled -Dsdl2-audio=enabled -Dsdl2-gamepad=disabled \
  -Dzlib=enabled -Diconv=enabled -Dlibavdevice=disabled -Dcplugins=disabled \
  -Djpeg=disabled -Dlibarchive=disabled -Dlibcurl=disabled -Dlibbluray=disabled -Ddvdnav=disabled -Dcdda=disabled \
  -Ddvbin=disabled -Ddvda=disabled -Duchardet=disabled -Drubberband=disabled -Dzimg=disabled -Dlcms2=disabled \
  -Dvapoursynth=disabled -Dsubrandr=disabled -Dx11-clipboard=disabled \
  -Dalsa=disabled -Djack=disabled -Dpipewire=disabled -Dpulse=disabled -Dsndio=disabled -Doss-audio=disabled \
  -Dopenal=disabled -Dgl=enabled -Dplain-gl=enabled -Degl=disabled -Dvulkan=disabled -Dx11=disabled \
  -Dwayland=disabled -Ddrm=disabled -Dgbm=disabled -Dcaca=disabled -Dsixel=disabled -Dvaapi=disabled \
  -Dvdpau=disabled -Dcuda-hwaccel=disabled -Dcuda-interop=disabled -Dshaderc=disabled -Dspirv-cross=disabled \
  -Dxv=disabled -Ddmabuf-wayland=disabled
grep -q "HAVE_GL_SDL 1" _ossys/config.h || { echo "port: mpv: no SDL GL context (see $src/setup.log)" >&2; exit 1; }
quietly build.log nice "$meson" compile -C _ossys -j "$(nproc)"
bin="_ossys/mpv"
# (It imports fork, for posix_spawn's fallback, which fails without Asyncify: what it needs is the kernel's.)
grep -q -a asyncify_start_unwind "$bin" && { echo "port: mpv: the program has Asyncify" >&2; exit 1; }
install -D -m 755 "$bin" "$out/usr/bin/mpv"

# --- Its licences and a note of its source. ---
doc="$out/usr/share/doc/mpv"
rm -rf "$doc" && mkdir -p "$doc/ossys"
install -m 644 -t "$doc" LICENSE.LGPL Copyright
install -m 644 -t "$doc/ossys" "$here"/patches/*.patch "$vdec/vdec_lavc.c" "$vdec/vdec_lavc.h"
install -m 644 "$ff/COPYING.LGPLv2.1" "$doc/LICENSE.FFmpeg"
install -m 644 "$ports/libplacebo-v7.387.0/LICENSE" "$doc/LICENSE.libplacebo"
install -m 644 "$ports/libass-0.17.5/COPYING" "$doc/LICENSE.libass"
sed -n '/^\* Copyright (C) 1994-2015 Lua.org/,/^\*\//p' "$ports/lua-5.2.4/src/lua.h" > "$doc/LICENSE.Lua"
cat > "$doc/SOURCE" <<EOT
mpv $version: https://github.com/mpv-player/mpv/archive/v$version/mpv-$version.tar.gz
(sha256 bcfebbfa2b65a6d88dc97ea18117831072373e38b5785a2afb874ed4df5070dd), with five changes of OSSys's,
ossys/subprocess-spawn.patch (subprocesses started by posix_spawnp, as there is no fork),
ossys/sdl-drop-files.patch (files dropped on the sdl output's window are played),
ossys/sdl-gl-context.patch (an OpenGL ES context made by SDL for the gpu output, --gpu-context=sdl),
ossys/webcodecs.patch (the browser's own video decoder where asked for, --ossys-webcodecs=yes, through
ossys/vdec_lavc.c and .h, OSSys's own files under BSD-3-Clause, compiled in) and
ossys/webvideo-layer.patch (that decoder's pictures shown by the browser under the window; the two files it
adds, ossys_layer.c and .h, are OSSys's own, BSD-3-Clause), built by
components/ossys-lgpl/ports/mpv/build.sh in OSSys's repository, configured with -Dgpl=false: the whole is
LGPL-2.1-or-later (LICENSE.LGPL, Copyright).
Linked with, unmodified:
  FFmpeg 9.1, its LGPL build (LICENSE.FFmpeg; /usr/share/doc/ffmpeg says how it was configured)
  libplacebo 7.387.0 (LGPL-2.1-or-later, LICENSE.libplacebo), its Vulkan stubs left out
  libass 0.17.5 (ISC, LICENSE.libass)
  Lua 5.2.4 (MIT, LICENSE.Lua)
  FreeType 2.15.0, FriBidi 1.0.16 (LGPL-2.1-or-later), HarfBuzz 15.2.0 (MIT), fontconfig 2.16.0 (MIT),
  libxml2, libpng, zlib, liblzma, libvorbis and libogg, and SDL 2.32.10 (zlib licence) with OSSys's
  video driver, and OSSys's OpenGL ES and EGL libraries (BSD-3-Clause, over Khronos's headers): each as its
  own recipe in toolchains/ports builds it.
EOT
mark_built mpv
echo "port: mpv $version -> $out/usr/bin/mpv ($(( $(stat -c %s "$bin") / 1024 )) KiB; gzip $(( $(gzip -9c "$bin" | wc -c) / 1024 )) KiB)"
