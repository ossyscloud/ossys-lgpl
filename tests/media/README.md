# The clip for Player's test of the browser's decoder

`h264.mp4` (H.264 High with B-frames, 320 by 240, 3 s at 10 frames a second, a key frame each second, its colours named, no
sound) is the picture of FFmpeg's `testsrc`, for `tests/player.spec.ts`: the browser's own decoders (WebCodecs) take
H.264, VP8, VP9 and AV1, and the image's ffmpeg encodes none of them, so the clip is kept here and not made by the
test. Nothing in it was fetched or recorded. It was made in the dev container, from the checkout, by the image's own
ffmpeg from its generated source and the build machine's libx264 through the WebDog component's
`ports/webdog/test/bench/x264enc.c` (as that component's clips are), and put in its container by the image's ffmpeg
without decoding:

```sh
M=$PWD/components/ossys-lgpl/tests/media
f() { node packages/cli/src/main.ts run --mount "$M:/m" /usr/bin/ffmpeg -hide_banner -loglevel error -y "$@"; }
gcc -O1 -w components/webdog/ports/webdog/test/bench/x264enc.c -o "$M/x264enc" -l:libx264.so.164
f -f lavfi -i "testsrc=size=320x240:rate=10:duration=3" -pix_fmt yuv420p -f yuv4mpegpipe /m/t.y4m
"$M/x264enc" "$M/t.y4m" "$M/t.ivf" high fps 10 keyint 10 min-keyint 10 scenecut 0 bframes 2 qp 28 \
  colormatrix smpte170m colorprim smpte170m transfer smpte170m
f -i /m/t.ivf -c copy -movflags +faststart /m/h264.mp4
rm "$M/x264enc" "$M/t.y4m" "$M/t.ivf"
```

The stream names its colours (the last three settings), so that a browser that converts a picture to RGB itself, as
Firefox does here, and mpv, which converts the others, use the same matrix: for a stream that names none each guesses
for itself, and for a picture this small their guesses differ.

It is the tests' own, under the component's licence, as its other test files are. mpv's recipe also installs it as
`/usr/share/video-bench/clip.mp4`, what the command `video-bench` plays when it is given no clip.
