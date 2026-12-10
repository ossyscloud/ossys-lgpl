// GTK 3 on the X server on the desktop (components/ossys-lgpl/ports/gtk3/NOTES.md). The GTK test program
// (/bin/posix/gtkhello, components/ossys-lgpl/ports/gtk3/test/hello.c) is a desktop window of its own: it is drawn, keys
// typed into its entry reach it, its button and its menu (an override-redirect popup with a pointer grab)
// work, and its close tool closes it; its print dialog prints through lpr. Needs the GTK stack built
// (components/ossys-lgpl/ports/gtk3/build-all.sh) and the image packed; skipped when the image has no gtkhello.
// Moved from tests/e2e/geany.spec.ts with the split.
import { expect, test, type Locator, type Page } from "@playwright/test";
import { boot, openTerminal, textOf, typeCommand, windows } from "@ossys/test-kit/e2e";

/** A command in the Terminal, which first takes the keyboard back (an X window that opens takes it). */
async function sh(page: Page, win: Locator, line: string, timeout = 30_000): Promise<string> {
  await win.locator(".titlebar .title").click();
  return typeCommand(page, textOf(win), line, timeout);
}

/** Drags a window by its title bar to a place on the desktop. */
async function moveTo(page: Page, win: Locator, x: number, y: number) {
  const title = (await win.locator(".titlebar .title").boundingBox())!;
  await page.mouse.move(title.x + 30, title.y + 10);
  await page.mouse.down();
  await page.mouse.move(x + 30, y + 10, { steps: 4 });
  await page.mouse.up();
}

/** The pixels of a region of a canvas. */
const pixels = (canvas: Locator, x: number, y: number, w: number, h: number) =>
  canvas.evaluate((c, r) => Array.from((c as HTMLCanvasElement).getContext("2d")!.getImageData(r.x, r.y, r.w, r.h).data), { x, y, w, h });

test("a GTK 3 window on the desktop: drawn, typed into, its button and its menu", async ({ page }) => {
  test.setTimeout(300_000);
  await page.setViewportSize({ width: 1400, height: 900 });
  await boot(page);
  const term = await openTerminal(page);
  // (X programs open at the desktop's top left unless they say otherwise: the Terminal goes out of their way.)
  await moveTo(page, term, 650, 350);
  test.skip(!(await sh(page, term, "test -x /bin/posix/gtkhello && echo yes || echo no")).includes("yes"), "no GTK in the image");
  const t0 = Date.now();
  await sh(page, term, "GDK_GL=disable GSETTINGS_BACKEND=memory /bin/posix/gtkhello >/tmp/gtk.out 2>/tmp/gtk.err &");
  const hello = windows(page).filter({ has: page.locator('.title:text-is("GTK hello")') });
  await expect(hello).toBeVisible({ timeout: 120_000 });
  await expect.poll(() => sh(page, term, "grep -c ^ready /tmp/gtk.out"), { timeout: 60_000 }).toBe("1\n");
  console.log(`GTK hello: shown ${Date.now() - t0} ms after the command; ${(await sh(page, term, "grep after /tmp/gtk.out | paste -sd ' '")).trim()}`);
  const where = async (name: string) => (await sh(page, term, `sed -n 's/^@ ${name} //p' /tmp/gtk.out`)).trim().split(" ").map(Number) as [number, number, number, number];
  const [ex, ey, , eh] = await where("entry"), [bx, by, bw, bh] = await where("button"), [fx, fy, fw, fh] = await where("file"), [lx, ly, lw, lh] = await where("label");
  const canvas = hello.locator("canvas");
  const box = (await canvas.boundingBox())!;
  const colours = await canvas.evaluate((c) => {
    const d = (c as HTMLCanvasElement).getContext("2d")!.getImageData(0, 0, (c as HTMLCanvasElement).width, (c as HTMLCanvasElement).height).data;
    const seen = new Set<number>();
    for (let i = 0; i < d.length; i += 4) seen.add((d[i]! << 16) | (d[i + 1]! << 8) | d[i + 2]!);
    return seen.size;
  });
  expect(colours).toBeGreaterThan(8);

  // Type into the entry, press the button: the program hears both, and the label is drawn anew.
  const label = await pixels(canvas, lx, ly, lw, lh);
  await page.mouse.click(box.x + ex + 10, box.y + ey + eh / 2);
  await page.keyboard.type("hello");
  await page.mouse.click(box.x + bx + bw / 2, box.y + by + bh / 2);
  await expect.poll(() => sh(page, term, "grep ^clicked /tmp/gtk.out"), { timeout: 30_000 }).toBe("clicked 1 hello\n");
  await expect.poll(async () => JSON.stringify(await pixels(canvas, lx, ly, lw, lh)) !== JSON.stringify(label), { timeout: 20_000 }).toBe(true);

  // The File menu: a popup on the desktop, holding the pointer; New in it reaches the program.
  await page.mouse.click(box.x + fx + fw / 2, box.y + fy + fh / 2);
  const popup = page.locator(".window.popup");
  await expect(popup).toHaveCount(1, { timeout: 30_000 });
  const menu = (await popup.locator("canvas").boundingBox())!;
  await page.waitForTimeout(500);
  await page.mouse.click(menu.x + 20, menu.y + 14);
  await expect(popup).toHaveCount(0, { timeout: 20_000 });
  await expect.poll(() => sh(page, term, "grep -c '^menu New' /tmp/gtk.out"), { timeout: 30_000 }).toBe("1\n");

  // Help, About: a modal dialog, a window of its own that has the keyboard; Return presses its OK.
  const [hx, hy, hw, hh] = await where("help");
  await page.mouse.click(box.x + hx + hw / 2, box.y + hy + hh / 2);
  await expect(popup).toHaveCount(1, { timeout: 30_000 });
  const helpMenu = (await popup.locator("canvas").boundingBox())!;
  await page.waitForTimeout(500);
  await page.mouse.click(helpMenu.x + 20, helpMenu.y + 14);
  const about = windows(page).filter({ has: page.locator('.title:text-is("About hello")') });
  await expect(about).toBeVisible({ timeout: 30_000 });
  await page.waitForTimeout(1000);
  await page.keyboard.press("Enter");
  await expect(about).toHaveCount(0, { timeout: 20_000 });
  await expect.poll(() => sh(page, term, "grep -c '^about closed' /tmp/gtk.out"), { timeout: 20_000 }).toBe("1\n");

  // The close tool asks the program to close.
  await hello.locator(".titlebar .close").click();
  await expect(hello).toHaveCount(0, { timeout: 20_000 });
  await expect.poll(() => sh(page, term, "grep -c ^bye /tmp/gtk.out"), { timeout: 20_000 }).toBe("1\n");
});

test("GTK's print dialog prints through lpr: the browser's printer, the job a PDF handed to the page at once (Return in the dialog was the user's act)", async ({ page, browserName }) => {
  test.skip(browserName !== "chromium", "the page's part is the same in both browsers");
  test.setTimeout(300_000);
  // (The browser's own print dialog cannot be answered by a test: a hook stands in for it, seeing the frame's PDF.)
  await page.addInitScript(() => {
    const seen: string[] = [];
    (window as unknown as { __printed: string[] }).__printed = seen;
    (window as unknown as { __ossysPrint: (frame: HTMLIFrameElement, name: string) => void }).__ossysPrint = (frame, name) => {
      void fetch(frame.src).then((r) => r.arrayBuffer()).then((b) => seen.push(`${name} ${new TextDecoder().decode(b.slice(0, 5))}`));
    };
  });
  await page.setViewportSize({ width: 1400, height: 900 });
  await boot(page);
  const term = await openTerminal(page);
  await moveTo(page, term, 650, 350);
  test.skip(!(await sh(page, term, "test -x /bin/posix/gtkhello && echo yes || echo no")).includes("yes"), "no GTK in the image");
  await sh(page, term, "GDK_GL=disable GSETTINGS_BACKEND=memory /bin/posix/gtkhello --print >/tmp/gtk.out 2>/tmp/gtk.err &");
  const dialog = windows(page).filter({ has: page.locator('.title:text-is("Print")') });
  await expect(dialog).toBeVisible({ timeout: 120_000 });
  // The printer is the browser (lpstat -d), chosen; Return prints.
  await page.waitForTimeout(3000);
  await page.keyboard.press("Enter");
  await expect.poll(() => page.evaluate(() => (window as unknown as { __printed: string[] }).__printed), { timeout: 60_000 }).toEqual(["GTK hello.pdf %PDF-"]);
  await expect(page.locator(".window.ask-open")).toHaveCount(0);
  expect(await sh(page, term, "grep ^print /tmp/gtk.out")).toBe("print dialog\nprint applied\n");
});
