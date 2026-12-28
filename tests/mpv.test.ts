// mpv (components/ossys-lgpl/ports/mpv), the player of /apps/!Player, on the whole stack in Node: a tone made by FFmpeg played
// through mpv's SDL audio output to the stand-in for the page, to the end, in three formats; a small video decoded
// frame by frame; and a Lua script (Lua's errors are WebAssembly exceptions: -ossys-sjlj). Skipped if not built (pnpm ports).
import { existsSync } from "node:fs";
import { beforeAll, describe, expect, it } from "vitest";
import { bootStack, FakeAudio, FsOpenFlags, out, type Stack } from "@ossys/test-kit";

const ready = ["usr/bin/ffmpeg", "usr/bin/mpv"].every((p) => existsSync(new URL(p, out)));

function files(): Record<string, URL> {
  const f: Record<string, URL> = {};
  for (const name of ["bash", "sh", "grep"]) f[`bin/${name}`] = new URL(`bin/${name}`, out);
  for (const name of ["cat", "ls", "wc", "head", "tail", "od"]) f[`bin/${name}`] = new URL("bin/coreutils", out);
  f["usr/bin/ffmpeg"] = new URL("usr/bin/ffmpeg", out);
  f["usr/bin/mpv"] = new URL("usr/bin/mpv", out);
  f["etc/player.conf"] = new URL("../apps/!Player/mpv.conf", import.meta.url);
  f["tmp/h264.mp4"] = new URL("media/h264.mp4", import.meta.url);
  return f;
}

let s: Stack;
const audio = new FakeAudio("running");

beforeAll(async () => {
  if (!ready) return;
  s = await bootStack(files(), {}, { mounts: "/=memfs /dev=devfs /proc=procfs", audio });
}, 180_000);

async function bash(script: string, timeout = 180_000): Promise<string> {
  const f = await s.root.openAtAsync("tmp/script.sh", FsOpenFlags.write | FsOpenFlags.create | FsOpenFlags.truncate, 0o644);
  if (!f.ok) throw new Error(f.error);
  await f.value.writeAsync(new TextEncoder().encode(`export PATH=/usr/bin:/bin HOME=/tmp; cd /tmp\n${script}\n`));
  await f.value.dropAsync();
  return (await s.run("/bin/bash /tmp/script.sh", timeout)).replaceAll("\r\n", "\n");
}

/** The loudest sample streams the stand-in for the page played came to. */
function loudest(): number {
  let peak = 0;
  for (const g of [...audio.gone, ...audio.streams.values()]) for (const v of g.played) peak = Math.max(peak, Math.abs(v));
  return peak;
}

const mpv = "mpv --no-config --no-terminal";

describe.skipIf(!ready)("mpv", () => {
  it("plays a tone (Ogg Vorbis, AAC in M4A, FLAC, Opus) through SDL's audio to the end, and runs a Lua script", async () => {
    audio.run(1);
    const shown = await bash([
      "ffmpeg -hide_banner -loglevel error -f lavfi -i sine=frequency=440:duration=0.5 -c:a libvorbis tone.ogg",
      "ffmpeg -hide_banner -loglevel error -i tone.ogg tone.m4a",
      "ffmpeg -hide_banner -loglevel error -i tone.ogg tone.flac",
      "ffmpeg -hide_banner -loglevel error -i tone.ogg -c:a opus -strict -2 -ar 48000 tone.opus",
      `for f in tone.ogg tone.m4a tone.flac tone.opus; do ${mpv} --vo=null --ao=sdl $f; echo "$f $?"; done`,
      "cat > t.lua <<'EOF'\nlocal ok, err = pcall(error, 'raised')\nprint(_VERSION, ok, err)\nmp.register_event('file-loaded', function() print('duration', math.floor(mp.get_property_number('duration') * 10 + 0.5)); mp.command('quit 7') end)\nEOF",
      `${mpv} --terminal --msg-level=all=no,t=info --vo=null --ao=null --script=t.lua tone.flac; echo "lua $?"`,
    ].join("\n"));
    audio.stop();
    // (Fontconfig says it has no configuration here: the image has /etc/fonts, this stack does not.)
    for (const f of ["tone.ogg", "tone.m4a", "tone.flac", "tone.opus"]) expect(shown).toMatch(new RegExp(`^${f} 0$`, "m"));
    expect(shown).toContain("Lua 5.2 false raised");
    expect(shown).toContain("duration 5");
    expect(shown).toContain("lua 7");
    expect(loudest()).toBeGreaterThan(0.1);
  }, 240_000);

  it("decodes a small video (MPEG-4 Part 2 in MP4) frame by frame; Player's profile for sound alone; the GPU output's fallback", async () => {
    const shown = await bash([
      "ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc=size=96x64:rate=10:duration=1 -c:v mpeg4 clip.mp4",
      `${mpv} --ao=null --vo=image --vo-image-format=png --vo-image-outdir=frames --frames=4 clip.mp4; echo "status $?"`,
      "ls frames | wc -l",
      "head -c 24 frames/00000001.png | tail -c 8 | od -An -tu1",
      // (!Player's mpv.conf: its auto profile gives sound alone a small window, and a video none of it.)
      "cat > g.lua <<'EOF'\nmp.register_event('file-loaded', function() print('geometry ' .. mp.get_property('options/geometry')); mp.command('quit') end)\nEOF",
      `for f in clip.mp4 tone.ogg; do ${mpv} --include=/etc/player.conf --terminal --msg-level=all=no,g=info --vo=null --ao=null --script=g.lua $f; echo; done`,
      // (The GPU output where there is no WebGL 2, as here: the next output of the list is taken.)
      "cat > v.lua <<'EOF'\nmp.register_event('playback-restart', function() print('vo ' .. mp.get_property('current-vo')); mp.command('quit') end)\nEOF",
      `${mpv} --terminal --msg-level=all=no,v=info --vo=gpu,null --gpu-context=sdl --ao=null --script=v.lua clip.mp4; echo "gpu $?"`,
      // (The browser's own decoder asked for where there is none, as here: the player starts itself again with
      // OSSYS_WEBCODECS=1, is told there is no such thing, and libavcodec decodes as ever. ADR 0158.)
      `${mpv} --terminal --msg-level=all=no,ffmpeg=v --ossys-webcodecs=yes --ao=null --vo=image --vo-image-outdir=h --frames=30 h264.mp4 2>&1 | grep -c "ossys:"; echo "asked $(ls h | wc -l)"`,
    ].join("\n"));
    expect(shown).toMatch(/^0\nasked 30$/m);
    expect(shown).toMatch(/\[v\] vo null$/m);
    expect(shown).toContain("gpu 0");
    expect(shown.match(/geometry.*$/gm)!.map((l) => l.trim())).toEqual(["geometry", "geometry 480x120"]);
    expect(shown).toContain("status 0");
    expect(shown).toMatch(/^4$/m);
    // (A PNG's IHDR: width and height, big-endian.)
    expect(shown).toMatch(/0\s+0\s+0\s+96\s+0\s+0\s+0\s+64/);
  }, 180_000);
});
