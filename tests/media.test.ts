// FluidSynth (components/ossys-lgpl/ports/fluidsynth, with its General MIDI soundfont), run once on the whole stack in Node,
// with FFmpeg (the base's) to measure what it renders. Skipped if they are not built (pnpm ports). Moved from the base's
// packages/personalities/test/media.test.ts with the split.
import { existsSync } from "node:fs";
import { beforeAll, describe, expect, it } from "vitest";
import { bootStack, FakeAudio, FsOpenFlags, out, type Stack } from "@ossys/test-kit";

const ready = ["usr/bin/ffmpeg", "usr/bin/fluidsynth", "usr/share/soundfonts/default.sf2"].every((p) => existsSync(new URL(p, out)));

function files(): Record<string, URL> {
  const f: Record<string, URL> = {};
  for (const name of ["bash", "sh", "grep", "sed"]) f[`bin/${name}`] = new URL(`bin/${name}`, out);
  for (const name of ["cat", "rm", "mkdir", "od", "head", "tr", "wc", "sleep", "sort", "tail"]) f[`bin/${name}`] = new URL("bin/coreutils", out);
  // (ffprobe and ffplay are links to ffmpeg in the image: the program goes by the name it is run as.)
  for (const name of ["ffmpeg", "ffprobe", "ffplay"]) f[`usr/bin/${name}`] = new URL("usr/bin/ffmpeg", out);
  f["usr/bin/fluidsynth"] = new URL("usr/bin/fluidsynth", out);
  f["usr/share/soundfonts/default.sf2"] = new URL("usr/share/soundfonts/default.sf2", out);
  return f;
}

/** A MIDI file (format 0, 480 ticks a beat at 120 beats a minute): a C major chord on the piano for one beat, then rest. */
function tune(): Uint8Array {
  const events = [0x00, 0xc0, 0x00, 0x00, 0x90, 60, 100, 0x00, 0x90, 64, 100, 0x00, 0x90, 67, 100,
    0x83, 0x60, 0x80, 60, 0, 0x00, 0x80, 64, 0, 0x00, 0x80, 67, 0, 0x00, 0xff, 0x2f, 0x00];
  return new Uint8Array([0x4d, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 0, 0, 1, 0x01, 0xe0,
    0x4d, 0x54, 0x72, 0x6b, 0, 0, 0, events.length, ...events]);
}

let s: Stack;
const audio = new FakeAudio("running");

beforeAll(async () => {
  if (!ready) return;
  s = await bootStack(files(), {}, { mounts: "/=memfs /dev=devfs /proc=procfs", audio });
  const f = await s.root.openAtAsync("tmp/tune.mid", FsOpenFlags.write | FsOpenFlags.create | FsOpenFlags.truncate, 0o644);
  if (!f.ok) throw new Error(f.error);
  await f.value.writeAsync(tune());
  await f.value.dropAsync();
}, 180_000);

/** Runs a script with bash from the Supervisor and returns what it printed. */
async function bash(script: string, timeout = 120_000): Promise<string> {
  const f = await s.root.openAtAsync("tmp/script.sh", FsOpenFlags.write | FsOpenFlags.create | FsOpenFlags.truncate, 0o644);
  if (!f.ok) throw new Error(f.error);
  await f.value.writeAsync(new TextEncoder().encode(`export PATH=/usr/bin:/bin HOME=/tmp; cd /tmp\n${script}\n`));
  await f.value.dropAsync();
  return (await s.run("/bin/bash /tmp/script.sh", timeout)).replaceAll("\r\n", "\n");
}

/** The loudest sample a stream the stand-in for the page played, at the given rate (0: any), came to. */
function loudest(rate: number): number {
  let peak = 0;
  for (const g of [...audio.gone, ...audio.streams.values()]) if (!rate || g.ring.rate === rate) for (const v of g.played) peak = Math.max(peak, Math.abs(v));
  return peak;
}

describe.skipIf(!ready)("FFmpeg and FluidSynth", () => {
  it("fluidsynth renders a MIDI file through the soundfont to a file (not silent) and plays it on /dev/dsp", async () => {
    audio.run(1);
    const shown = await bash([
      "fluidsynth -ni -q -F tune.raw -r 44100 /usr/share/soundfonts/default.sf2 tune.mid && echo rendered",
      "ffmpeg -hide_banner -f s16le -ar 44100 -ac 2 -i tune.raw -af volumedetect -f null - 2>&1 | grep -o 'max_volume: -[0-9.]* dB'",
      // Played: FluidSynth's OSS driver on /dev/dsp, the Audio module's stream (its rate chosen apart from the file's).
      "fluidsynth -ni -q -a oss -r 22050 -o audio.realtime-prio=0 /usr/share/soundfonts/default.sf2 tune.mid && echo played",
    ].join("\n"));
    const lines = shown.trim().split("\n");
    expect(lines[0]).toBe("rendered");
    const db = Number(/max_volume: (-[\d.]+) dB/.exec(lines[1] ?? "")?.[1]);
    expect(db).toBeGreaterThan(-30);
    audio.stop();
    expect(lines[2]).toBe("played");
    expect(loudest(22050)).toBeGreaterThan(0.02);
  }, 180_000);
});
