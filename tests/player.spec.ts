// Player (mpv) on the desktop. Moved from the base's tests/e2e/sdl.spec.ts with the split.
import { expect, test } from "@playwright/test";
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
