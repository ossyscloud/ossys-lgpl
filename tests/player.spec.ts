// Player (mpv) on the desktop. Moved from the base's tests/e2e/sdl.spec.ts with the split.
import { expect, test, type Locator, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
import { boot, item, openTerminal, sh, viewer } from "@ossys/test-kit/e2e";

// mpv (components/ossys-lgpl/ports/mpv), the player of /apps/!Player, which claims sound and video files: a video and a tone made by
// ffmpeg in a Terminal, double-clicked in the /home viewer. The video opens a window with its frames drawn by mpv's SDL
// output (testsrc's coloured bars). The tone, dragged from the viewer and dropped on that window (SDL_DROPFILE, which
// mpv's sdl output plays: our patch), replaces it there, the window made small for sound alone (Player's mpv.conf), and
// is heard: the page's audio plays its stream. (Chromium only: mpv itself is tested in Node, components/ossys-lgpl/tests/mpv.test.ts.)
test("a video double-clicked plays in Player (mpv); a sound dropped on it plays there, in a small window", async ({ page, browserName }) => {
  test.skip(browserName !== "chromium", "Chromium only");
  test.setTimeout(240_000);
  await boot(page);
  const term = await openTerminal(page);
  await sh(page, term, "ffmpeg -loglevel error -f lavfi -i testsrc=size=320x240:rate=25:duration=20 -c:v mpeg4 /home/clip.mp4");
  await sh(page, term, "ffmpeg -loglevel error -f lavfi -i sine=frequency=440:duration=20 -c:a libvorbis /home/tone.ogg");
  await term.locator(".close").click();
  await page.locator('#iconbar .icon[data-icon-name="Files"]').click();
  const player = (name: string) => page.locator('.window[data-kind="canvas"]').filter({ has: page.locator(".title", { hasText: `${name} - Player` }) });
  await item(viewer(page, "/home"), "clip.mp4").dblclick();
  const video = player("clip.mp4");
  await expect(video).toBeVisible({ timeout: 90_000 });
  // (Pixels of a strong colour: testsrc's bars, not the grey of a window not yet drawn or the black around the picture.)
  const coloured = () => video.locator("canvas").evaluate((c) => {
    const cv = c as HTMLCanvasElement;
    const d = cv.getContext("2d")!.getImageData(0, 0, cv.width, cv.height).data;
    let n = 0;
    for (let i = 0; i < d.length; i += 4) if (Math.max(d[i]!, d[i + 1]!, d[i + 2]!) - Math.min(d[i]!, d[i + 1]!, d[i + 2]!) > 100) n++;
    return n;
  });
  await expect.poll(coloured, { timeout: 60_000 }).toBeGreaterThan(10_000);
  // (Dropped on a part of the video's window the viewer does not cover.)
  const home = viewer(page, "/home");
  await home.locator(".titlebar .title").click();
  const hb = (await home.boundingBox())!, vb = (await video.locator("canvas").boundingBox())!;
  const spots = [[0.5, 0.5], [0.1, 0.1], [0.9, 0.1], [0.1, 0.9], [0.9, 0.9]].map(([fx, fy]) => [vb.x + vb.width * fx!, vb.y + vb.height * fy!] as const);
  const [dx, dy] = spots.find(([x, y]) => x < hb.x || x > hb.x + hb.width || y < hb.y || y > hb.y + hb.height)!;
  const from = (await item(home, "tone.ogg").boundingBox())!;
  await page.mouse.move(from.x + from.width / 2, from.y + 18);
  await page.mouse.down();
  await page.mouse.move(from.x + from.width / 2 + 15, from.y + 33, { steps: 3 });
  await page.mouse.move(dx, dy, { steps: 5 });
  await page.mouse.up();
  const tone = player("tone.ogg");
  await expect(tone).toBeVisible({ timeout: 60_000 });
  await expect(video).toHaveCount(0);
  await expect.poll(() => tone.locator("canvas").evaluate((c) => [(c as HTMLCanvasElement).width, (c as HTMLCanvasElement).height]), { timeout: 30_000 }).toEqual([480, 120]);
  const heard = () => page.evaluate(() => {
    const a = (window as unknown as { __ossysAudio: { state(): string; streams(): { peak: number }[]; finished(): { peak: number }[] } }).__ossysAudio;
    return a.state() === "running" ? Math.max(0, ...[...a.streams(), ...a.finished()].map((s) => s.peak)) : 0;
  });
  await expect.poll(heard, { timeout: 30_000 }).toBeGreaterThan(0.05);
});

// The browser's own video decoder in place of libavcodec's (WebCodecs; ADR 0158, ports/mpv/patches/webcodecs.patch), which
// mpv has when started with OSSYS_WEBCODECS=1, or auto (the desktop's, unless Configure's tick is off), and not with 0, which
// the runs by libavcodec say: tests/media/h264.mp4 (README.md there: 30 pictures, 3 s) played to
// numbered pictures by libavcodec, then by the browser's decoder, then by the browser's decoder made to fail after 14
// pictures, where libavcodec's takes over from the last key frame. Each time every picture is there once, and the ones
// looked at (as 8 by 8 means of their colours: before, at and after the failure, and the last) are libavcodec's own to
// within TOLERANCE of 255 in every mean. H.264 decodes to the same samples everywhere, and what differs is the conversion
// to RGB where a browser has made it: Chromium gives I420 pictures, which mpv converts as it does libavcodec's, and they
// come out the same to the bit (0 apart); Firefox gives BGRX ones here, 8 to 10 apart. Neighbouring pictures of the clip
// are 19 or more apart, so one shown twice or left out is seen. And played at its own speed the clip takes its 3 s.
const TOLERANCE = 12;
const LOOKED_AT = [5, 14, 15, 17, 30];
async function clip(page: Page, options: [string, string][] = []): Promise<Locator> {
  await page.addInitScript((more) => { localStorage.setItem("ossys-options", JSON.stringify([["network.mode", "Browser only"], ...more])); }, options);
  await page.context().route("**/player-clip/h264.mp4", (route) => route.fulfill({ body: readFileSync(new URL("media/h264.mp4", import.meta.url)), contentType: "application/octet-stream" }));
  await boot(page);
  const term = await openTerminal(page);
  // (with the browser's own fetch, through the Net module: the clip is too long to type)
  expect(await sh(page, term, `python -c "from ossys import net; open('/home/h264.mp4', 'wb').write(net.urlopen('${new URL(page.url()).origin}/player-clip/h264.mp4').read())" && echo ok`, 120_000)).toMatch(/k\n$/);
  return term;
}
async function pictures(page: Page, term: Locator, to: string, env: string): Promise<{ said: string; means: number[][] }> {
  const said = await sh(page, term, `${env} mpv --no-config --terminal --msg-level=all=no,ffmpeg=v --ao=null --vo=image --vo-image-format=png --vo-image-outdir=/tmp/${to} /home/h264.mp4 2>&1 | grep ossys:; echo pictures $(ls /tmp/${to} | wc -l)`, 120_000);
  const means: number[][] = [];
  for (const n of LOOKED_AT) means.push((await sh(page, term, `ffmpeg -loglevel error -i /tmp/${to}/${String(n).padStart(8, "0")}.png -vf scale=8:8 -f rawvideo -pix_fmt rgb24 - | od -An -v -tu1`, 60_000)).trim().split(/\s+/).map(Number));
  return { said, means };
}
const apart = (a: number[][], b: number[][]): number => Math.max(...a.flatMap((m, i) => m.map((v, j) => Math.abs(v - b[i]![j]!))));

test("mpv plays a clip by the browser's own decoder: every picture, the same as libavcodec's, in the clip's time", async ({ page }) => {
  test.setTimeout(300_000);
  const term = await clip(page);
  const ours = await pictures(page, term, "ours", "OSSYS_WEBCODECS=0");
  expect(ours.said).toMatch(/^pictures 30$/m);
  expect(ours.said).not.toContain("browser");
  expect(ours.means.every((m) => m.length === 192)).toBe(true);
  // (a neighbour is further off than the tolerance: the check below can tell pictures apart)
  expect(apart([ours.means[1]!], [ours.means[2]!])).toBeGreaterThan(TOLERANCE);
  const theirs = await pictures(page, term, "theirs", "OSSYS_WEBCODECS=1");
  expect(theirs.said).toContain("ossys: the browser decodes this stream (avc1.64000c, 320x240)");
  expect(theirs.said).not.toContain("failed");
  expect(theirs.said).toMatch(/^pictures 30$/m);
  expect(apart(theirs.means, ours.means)).toBeLessThanOrEqual(TOLERANCE);
  const took = Number(/took (\d+)/.exec(await sh(page, term, "s=${EPOCHREALTIME/./}; OSSYS_WEBCODECS=1 mpv --no-config --no-terminal --ao=null --vo=null /home/h264.mp4; e=${EPOCHREALTIME/./}; echo took $(( (e - s) / 1000 ))", 60_000))?.[1]);
  expect(took).toBeGreaterThanOrEqual(2900);
  expect(took).toBeLessThan(8000);
  // An exact seek decodes from the key frame before the place (there is one each second), and copies only what it shows, not
  // what it passes over: to 2.9 s, the last of ten pictures; and past them all, where the last is wanted after all.
  for (const to of ["2.9", "2.99"]) {
    const sought = await sh(page, term, `rm -rf /tmp/at; OSSYS_WEBCODECS=1 mpv --no-config --no-terminal --ao=null --hr-seek=yes --start=${to} --vo=image --vo-image-format=png --vo-image-outdir=/tmp/at --log-file=/tmp/l /home/h264.mp4; grep -o 'ossys: .* copied' /tmp/l; echo pictures $(ls /tmp/at | wc -l)`, 60_000);
    const [, given, copied] = /ossys: (\d+) pictures from the browser since the last seek, (\d+) copied/.exec(sought) ?? [];
    // (Past the end the last picture is copied when it is drawn, which may be after this was said.)
    expect(Number(given), sought).toBe(10);
    expect(to === "2.9" ? [1] : [0, 1], sought).toContain(Number(copied));
    expect(sought).toMatch(/^pictures 1$/m);
    const last = (await sh(page, term, "ffmpeg -loglevel error -i /tmp/at/00000001.png -vf scale=8:8 -f rawvideo -pix_fmt rgb24 - | od -An -v -tu1", 60_000)).trim().split(/\s+/).map(Number);
    expect(apart([last], [ours.means[4]!])).toBeLessThanOrEqual(TOLERANCE);
  }
});

test("when the browser's decoder fails in the middle of a clip, libavcodec's takes over: no picture twice, none left out", async ({ page }) => {
  test.setTimeout(300_000);
  const term = await clip(page);
  const ours = await pictures(page, term, "ours", "OSSYS_WEBCODECS=0");
  const fell = await pictures(page, term, "fell", "OSSYS_WEBCODECS=1 OSSYS_WEBCODECS_FAIL=14");
  expect(fell.said).toContain("ossys: the browser decodes this stream");
  expect(fell.said).toMatch(/the browser's decoder failed after \d+ pictures \(made to fail, for a test\): libavcodec decodes from here$/m);
  expect(fell.said).toMatch(/^pictures 30$/m);
  expect(apart(fell.means, ours.means)).toBeLessThanOrEqual(TOLERANCE);
});

// The same when the browser refuses the stream when asked, and when its decoder, after ten pictures, takes what it is sent and
// gives nothing more (the helper's script is given such a browser by this test): every picture, soon, and not a word on the terminal.
test("a stream the browser refuses, or a decoder that stalls, is libavcodec's without a word", async ({ page }) => {
  test.setTimeout(300_000);
  let mode = "refuses";
  await page.context().route("**/vdec-mode", (route) => route.fulfill({ body: mode }));
  await page.context().route(/personalities\/src\/vdec-worker\.ts/, async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, body: `${await response.text()}
      { const Real = VideoDecoder, asked = Real.isConfigSupported.bind(Real); let mode = "";
      self.VideoDecoder = class extends Real {
        static async isConfigSupported(c) { mode = await (await fetch("/vdec-mode")).text(); return mode === "refuses" ? { supported: false } : asked(c); }
        #given; #held = 0;
        constructor(init) { const given = { n: 0 }; super({ ...init, output: (f) => { given.n++; init.output(f); } }); this.#given = given; }
        decode(chunk) { if (mode === "stalls" && this.#given.n >= 10) this.#held++; else super.decode(chunk); }
        get decodeQueueSize() { return super.decodeQueueSize + this.#held; }
        flush() { return this.#held ? new Promise(() => {}) : super.flush(); }
      }; }` });
  });
  const term = await clip(page);
  const ours = await pictures(page, term, "ours", "OSSYS_WEBCODECS=0");
  for (mode of ["refuses", "stalls"]) {
    const theirs = await pictures(page, term, mode, "OSSYS_WEBCODECS=1");
    expect(theirs.said).toContain(mode === "refuses" ? "ossys: the browser will not decode avc1.64000c" : "libavcodec decodes from here");
    expect(theirs.said).toMatch(/^pictures 30$/m);
    expect(apart(theirs.means, ours.means)).toBeLessThanOrEqual(TOLERANCE);
    const quiet = await sh(page, term, "s=${EPOCHREALTIME/./}; OSSYS_WEBCODECS=1 mpv --no-config --ao=null --vo=null --untimed /home/h264.mp4 2>&1 | grep -ci 'ossys\\|browser\\|fail'; e=${EPOCHREALTIME/./}; echo took $(( (e - s) / 1000 ))", 60_000);
    expect(quiet).toMatch(/^0$/m);
    expect(Number(/took (\d+)/.exec(quiet)?.[1])).toBeLessThan(8000);
  }
});

// Direct presentation (ADR 0159, ports/mpv/patches/webvideo-layer.patch): the clip played to its last picture, where the player
// stays, by libavcodec, then by the browser's decoder, whose pictures are then shown by the browser in a layer under the window:
// the same on the screen; the window's own canvas clear over the video, and what mpv draws (its clock, at the top left) in it.
// A screenshot, which wants the picture's pixels, has them. Iconised and restored, and resized, it is right again; a layer
// placed out of bounds is cut off at the window. Killed, the player leaves nothing of the layer. With a filter that
// draws on the pictures, and with no canvas to be had (the layer refused by the page), they are copied, and shown as ever.
test("the browser shows the pictures it decoded, under the player's window; whatever wants their pixels has them", async ({ page }) => {
  test.setTimeout(300_000);
  const term = await clip(page);
  const win = page.locator('.window[data-kind="canvas"]'), layer = win.locator("canvas.video-layer");
  /** What the screen shows of the video, as 8 by 8 means, less the clock's row. */
  const seen = async () => (await win.locator(".titlebar .title").click(), page.evaluate(async (png) => {
    const c = new OffscreenCanvas(8, 8), x = c.getContext("2d")!;
    x.imageSmoothingQuality = "high";
    x.drawImage(await createImageBitmap(new Blob([Uint8Array.from(atob(png), (c) => c.charCodeAt(0))])), 0, 0, 8, 8);
    return [...x.getImageData(0, 1, 8, 7).data].filter((_, i) => i % 4 !== 3);
  }, (await win.locator("canvas").first().screenshot()).toString("base64")));
  /** The canvas itself: whether it is clear in the middle, and how many pixels of the clock's corner are drawn. */
  const own = () => win.locator("canvas").first().evaluate((c) => {
    const x = (c as HTMLCanvasElement).getContext("2d")!, { width, height } = c as HTMLCanvasElement;
    return { alpha: x.getImageData(width / 2, height / 2, 1, 1).data[3], clock: [...x.getImageData(0, 0, 160, 40).data].filter((v, i) => i % 4 === 3 && v > 200).length };
  });
  // (The Terminal is put out of the player's way, and has the keyboard again first: the player's window takes it when it opens.)
  const at = (await term.locator(".titlebar .title").boundingBox())!;
  await page.mouse.move(at.x + 40, at.y + 5);
  await page.mouse.down();
  await page.mouse.move(at.x + 640, at.y + 300, { steps: 5 });
  await page.mouse.up();
  const run = async (line: string) => { await term.locator(".titlebar .title").click({ position: { x: 5, y: 5 } }); return sh(page, term, line, 60_000); };
  const shown = win.locator("canvas").first();
  /** Plays the clip to its last picture, and gives what the screen then shows. */
  const play = async (env: string, options = "") => {
    await run(`(sleep 1; ${env} mpv --no-terminal --ao=null --keep-open=yes --osd-level=3 --osc=no --screenshot-template=/tmp/shot --log-file=/tmp/mpv.log ${options} /home/h264.mp4) &`);
    await expect(win).toBeVisible({ timeout: 60_000 });
    let last: number[] = [];
    await expect.poll(async () => { const was = last; await page.waitForTimeout(700); last = await seen(); return was.length > 0 && apart([was], [last]) === 0; }, { timeout: 60_000 }).toBe(true);
    return last;
  };
  const kill = async () => { await run("pkill -9 mpv; sleep 0.3"); await expect(win).toHaveCount(0); await expect(page.locator("canvas.video-layer")).toHaveCount(0); };

  /** The player's own screenshot, asked for by its key. */
  const screenshot = async () => {
    await run("rm -f /tmp/shot.*");
    await shown.click();
    await page.keyboard.press("s");
    await expect.poll(() => run("ls /tmp/shot.*"), { timeout: 20_000 }).toMatch(/shot\.\w+\n/);
    return (await run("sleep 0.5; ffmpeg -loglevel error -i /tmp/shot.* -vf scale=8:8 -f rawvideo -pix_fmt rgb24 - | od -An -v -tu1")).trim().split(/\s+/).map(Number);
  };

  const ours = await play("OSSYS_WEBCODECS=0"), asked = await screenshot();
  expect(asked.length).toBe(192);
  expect(await layer.count()).toBe(0);
  expect((await own()).alpha).toBe(255);
  await kill();

  const theirs = await play("OSSYS_WEBCODECS=1");
  await expect(layer).toBeVisible();
  expect(apart([theirs], [ours])).toBeLessThanOrEqual(TOLERANCE);
  const { alpha, clock } = await own();
  expect(alpha).toBe(0);
  expect(clock).toBeGreaterThan(50);
  const [a, b] = [(await shown.boundingBox())!, (await layer.boundingBox())!];
  expect([b.x - a.x, b.y - a.y, b.width - a.width, b.height - a.height].every((d) => Math.abs(d) < 1.5)).toBe(true);
  expect(apart([await screenshot()], [asked])).toBeLessThanOrEqual(TOLERANCE);
  // A picture of the window, as Angus may be shown one (ADR 0190), has the video in it, though a worker drew that, and the clock over it.
  const pictured = await win.locator(".content").evaluate(async (content, module) => {
    const { take } = await import(module) as { take(c: Element): { canvas: OffscreenCanvas } }, c = new OffscreenCanvas(8, 8), x = c.getContext("2d")!;
    x.imageSmoothingQuality = "high";
    x.drawImage(take(content).canvas, 0, 0, 8, 8);
    return [...x.getImageData(0, 1, 8, 7).data].filter((_, i) => i % 4 !== 3);
  }, "/src/window-picture.ts");
  expect(apart([pictured], [theirs])).toBeLessThanOrEqual(TOLERANCE);
  // Iconised and restored while it stands: the picture is there again. Made half as wide: it follows, in its own shape.
  await win.locator(".titlebar .iconise").click();
  await expect(win).toBeHidden();
  await page.locator("#windows .iconised").dblclick();
  await expect(layer).toBeVisible();
  await expect.poll(async () => apart([await seen()], [theirs])).toBeLessThanOrEqual(1);
  const grip = (await win.locator(".resize").boundingBox())!;
  await page.mouse.move(grip.x + 5, grip.y + 5);
  await page.mouse.down();
  await page.mouse.move(grip.x + 5 - a.width / 2, grip.y + 5, { steps: 5 });
  await page.mouse.up();
  await expect.poll(async () => { const [w, l] = [(await shown.boundingBox())!, (await layer.boundingBox())!]; return w.width < a.width * 0.7 && Math.abs(l.width - w.width) < 1.5 && Math.abs(l.height - w.width * 0.75) < 1.5 && Math.abs(l.y + l.height / 2 - w.y - w.height / 2) < 1.5; }).toBe(true);
  // A layer placed outside the window's content and far larger: cut off at the window's canvas, and nothing to scroll to.
  expect(await page.evaluate(async (module) => {
    const { VideoLayers } = await import(module) as { VideoLayers: new (canvas: HTMLCanvasElement, video: unknown) => { frame(token: number, hidden: boolean): void; dispose(): void } };
    const buffer = new SharedArrayBuffer(4096), canvas = document.querySelector<HTMLCanvasElement>('.window[data-kind="canvas"] canvas')!, content = canvas.parentElement!;
    // (A layer's words, packages/abi/src/video-layer.ts: used, its surface, x, y, width, height, shown, ready.)
    new Int32Array(buffer).set([9, 5, -5000, -5000, 1_000_000, 1_000_000, 1, 1], 528);
    const layers = new VideoLayers(canvas, { buffer, port: new MessageChannel().port1 });
    layers.frame(5, false);
    const box = content.querySelector(".video-layers:last-child")!, r = box.getBoundingClientRect(), c = canvas.getBoundingClientRect(), big = box.firstElementChild!.getBoundingClientRect();
    const told = { big: big.width > 500_000 && big.x < c.x, cut: getComputedStyle(box).overflow === "clip" && [r.x - c.x, r.y - c.y, r.width - c.width, r.height - c.height].every((d) => Math.abs(d) < 1), scrolls: content.scrollWidth > content.clientWidth || content.scrollHeight > content.clientHeight };
    layers.dispose();
    return { ...told, left: content.querySelectorAll(".video-layers").length };
  }, "/src/video-layer.ts")).toEqual({ big: true, cut: true, scrolls: false, left: 1 });
  await kill();

  // (hflip reads them: the picture is turned round, so what is right of the middle is what was left of it.)
  const turned = await play("OSSYS_WEBCODECS=1", "--vf=hflip");
  await expect(layer).toBeHidden();
  const back = ours.map((_, i) => turned[(Math.floor(i / 24) * 8 + 7 - (Math.floor(i / 3) % 8)) * 3 + (i % 3)]!);
  expect(apart([back], [ours])).toBeLessThanOrEqual(TOLERANCE * 2);
  await kill();

  await page.evaluate(() => { HTMLCanvasElement.prototype.transferControlToOffscreen = () => { throw new Error("refused, for a test"); }; });
  const refused = await play("OSSYS_WEBCODECS=1");
  expect((await own()).alpha).toBe(255);
  expect(apart([refused], [ours])).toBeLessThanOrEqual(TOLERANCE);
  expect(await run("grep -c 'browser decodes' /tmp/mpv.log")).toMatch(/^1$/m);
  await kill();
});

// Configure's tick (`video.browser-decoder`, System; ADR 0159), on as shipped, with nothing set here: Player started
// from the Filer decodes by the browser and shows its pictures directly, with nothing said to it; `ossys-webcodecs=no` in the
// user's mpv.conf keeps it off. Unticked in Configure, programs started after that decode with FFmpeg.
test("the browser's video decoder is the Player's unless Configure's tick, or its own setting, says not", async ({ page }) => {
  test.setTimeout(240_000);
  let term = await clip(page);
  const said = async (env = "") => (await sh(page, term, `${env} mpv --no-terminal --ao=null --vo=null --frames=1 --log-file=/tmp/t.log /home/h264.mp4; grep -c 'browser decodes' /tmp/t.log`, 60_000)).trim();
  expect(await said()).toBe("1");
  expect(await said("OSSYS_WEBCODECS=0")).toBe("0");
  await sh(page, term, "mkdir -p ~/.config/mpv; echo ossys-webcodecs=no > ~/.config/mpv/mpv.conf");
  expect(await said()).toBe("0");
  await sh(page, term, "rm ~/.config/mpv/mpv.conf");
  await page.locator('#iconbar .icon[data-icon-name="Files"]').click();
  await item(viewer(page, "/home"), "h264.mp4").dblclick();
  const player = page.locator('.window[data-kind="canvas"]').filter({ has: page.locator(".title", { hasText: "h264.mp4 - Player" }) });
  await expect(player.locator("canvas.video-layer")).toBeVisible({ timeout: 60_000 });
  await player.locator(".close").click();
  await expect(player).toHaveCount(0);

  await term.locator(".titlebar .title").click();
  await sh(page, term, "/apps/!Configure/!Run System >/dev/null 2>&1 &");
  const system = page.locator('.window[data-kind="form"]').filter({ has: page.locator(".title", { hasText: "System configuration" }) });
  await expect(system).toBeVisible({ timeout: 60_000 });
  await system.getByText("Decode video with the browser's decoder").click();
  await system.locator('button[data-name="set"]').click();
  // (A Terminal already open keeps the environment it was started with: a new one.)
  const open = page.locator(".window .close");
  await expect.poll(async () => { if (await open.count() > 0) await open.first().click({ timeout: 2000 }).catch(() => {}); return open.count(); }, { timeout: 30_000 }).toBe(0);
  term = await openTerminal(page);
  expect(await said()).toBe("0");
});
