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
  await expect.poll(() => tone.locator("canvas").evaluate((c) => [(c as HTMLCanvasElement).width, (c as HTMLCanvasElement).height])).toEqual([480, 120]);
  const heard = () => page.evaluate(() => {
    const a = (window as unknown as { __ossysAudio: { state(): string; streams(): { peak: number }[]; finished(): { peak: number }[] } }).__ossysAudio;
    return a.state() === "running" ? Math.max(0, ...[...a.streams(), ...a.finished()].map((s) => s.peak)) : 0;
  });
  await expect.poll(heard, { timeout: 30_000 }).toBeGreaterThan(0.05);
});

// The browser's own video decoder in place of libavcodec's (WebCodecs; ADR 0158, ports/mpv/patches/webcodecs.patch), which
// mpv has only when started with OSSYS_WEBCODECS=1: tests/media/h264.mp4 (README.md there: 30 pictures, 3 s) played to
// numbered pictures by libavcodec, then by the browser's decoder, then by the browser's decoder made to fail after 14
// pictures, where libavcodec's takes over from the last key frame. Each time every picture is there once, and the ones
// looked at (as 8 by 8 means of their colours: before, at and after the failure, and the last) are libavcodec's own to
// within TOLERANCE of 255 in every mean. H.264 decodes to the same samples everywhere, and what differs is the conversion
// to RGB where a browser has made it: Chromium gives I420 pictures, which mpv converts as it does libavcodec's, and they
// come out the same to the bit (0 apart); Firefox gives BGRX ones here, 8 to 10 apart. Neighbouring pictures of the clip
// are 19 or more apart, so one shown twice or left out is seen. And played at its own speed the clip takes its 3 s.
const TOLERANCE = 12;
const LOOKED_AT = [5, 14, 15, 17, 30];
async function clip(page: Page): Promise<Locator> {
  await page.addInitScript(() => { localStorage.setItem("ossys-options", JSON.stringify([["network.mode", "Browser only"]])); });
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
