// gnuplot's plot window and GTK's menus and cursors on the rootless X server of the desktop. Moved from the base's
// tests/e2e/x.spec.ts with the split.
import { expect, test, type Locator, type Page } from "@playwright/test";
import { boot, openTerminal, textOf, typeCommand, windows } from "@ossys/test-kit/e2e";

const sh = (page: Page, win: Locator, line: string) => typeCommand(page, textOf(win), line, 30_000);

/** Drags a window by its title bar. */
async function moveBy(page: Page, win: Locator, dx: number, dy: number) {
  const title = (await win.locator(".titlebar .title").boundingBox())!;
  await page.mouse.move(title.x + 30, title.y + 10);
  await page.mouse.down();
  await page.mouse.move(title.x + 30 + dx, title.y + 10 + dy, { steps: 4 });
  await page.mouse.up();
}

// gnuplot (components/ossys-lgpl/ports/gnuplot): its x11 terminal is gnuplot_x11, an X program gnuplot starts (by posix_spawn) and
// writes to, so a plot typed at its prompt in a Terminal is a desktop window of its own; quit closes it.
test("rootless X: plot sin(x) at gnuplot's prompt in a Terminal opens a window with the plot; Ctrl-C returns to the prompt; quit closes it", async ({ page }) => {
  test.setTimeout(240_000);
  await boot(page);
  const term = await openTerminal(page);
  test.skip(!(await sh(page, term, "test -x /usr/bin/gnuplot && echo yes || echo no")).includes("yes"), "no gnuplot in the image");
  await page.keyboard.type("gnuplot\n");
  await expect(textOf(term)).toHaveText(/gnuplot> $/, { timeout: 30_000 });
  // Ctrl-C ends a long loop and comes back to the prompt (a longjmp out of the handler), twice: SIGINT is not left blocked.
  for (const n of [1, 2]) {
    await page.keyboard.type("do for [i=1:1000000000] { a = i }\n");
    await page.waitForTimeout(500);
    await page.keyboard.press("Control+c");
    await expect.poll(async () => ((await textOf(term).textContent()) ?? "").split("gnuplot> ").length - 1, { timeout: 20_000 }).toBe(n + 1);
  }
  await expect(textOf(term)).toHaveText(/gnuplot> $/);
  await page.keyboard.type("plot sin(x)\n");
  const plot = windows(page).filter({ has: page.locator('.title:text-matches("^Gnuplot")') });
  await expect(plot).toBeVisible({ timeout: 90_000 });
  // (The curve and the axes: dark and coloured pixels on its white.)
  await expect.poll(() => plot.locator("canvas").evaluate((c) => {
    const el = c as HTMLCanvasElement, d = el.getContext("2d")!.getImageData(0, 0, el.width, el.height).data;
    let marks = 0;
    for (let i = 0; i < d.length; i += 4) if (d[i]! + d[i + 1]! + d[i + 2]! < 600) marks++;
    return marks;
  }), { timeout: 30_000 }).toBeGreaterThan(500);
  await term.locator(".titlebar .title").click();
  await page.keyboard.type("quit\n");
  await expect(plot).toHaveCount(0, { timeout: 20_000 });
  await expect(textOf(term)).toHaveText(/\$ $/, { timeout: 20_000 });
});

// Keyboard grabs (note of 1 Dec 2026): a GTK menu (an override-redirect popup that grabs the
// keyboard and the pointer) is driven by keys although the popup never has the desktop's keyboard; Escape
// closes it. Skipped when the image has no gtkhello.
test("rootless X: a GTK menu holding the keyboard grab takes arrow keys, Return and Escape", async ({ page }) => {
  test.setTimeout(240_000);
  await page.setViewportSize({ width: 1400, height: 900 });
  await boot(page);
  const term = await openTerminal(page);
  const termAt = (await term.boundingBox())!;
  await moveBy(page, term, 650 - termAt.x, 350 - termAt.y);
  await term.locator(".titlebar .title").click();
  test.skip(!(await sh(page, term, "test -x /bin/posix/gtkhello && echo yes || echo no")).includes("yes"), "no GTK in the image");
  await sh(page, term, "GDK_GL=disable GSETTINGS_BACKEND=memory /bin/posix/gtkhello >/tmp/gtk.out 2>/tmp/gtk.err &");
  const hello = windows(page).filter({ has: page.locator('.title:text-is("GTK hello")') });
  await expect(hello).toBeVisible({ timeout: 120_000 });
  await term.locator(".titlebar .title").click();
  await expect.poll(() => sh(page, term, "grep -c ^ready /tmp/gtk.out"), { timeout: 60_000 }).toBe("1\n");
  const [fx, fy, fw, fh] = (await sh(page, term, "sed -n 's/^@ file //p' /tmp/gtk.out")).trim().split(" ").map(Number) as [number, number, number, number];
  const box = (await hello.locator("canvas").boundingBox())!;
  const popup = page.locator(".window.popup");
  // Opened by a click, chosen by keys: Down to New, Return.
  await page.mouse.click(box.x + fx + fw / 2, box.y + fy + fh / 2);
  await expect(popup).toHaveCount(1, { timeout: 30_000 });
  await page.waitForTimeout(500);
  await page.keyboard.press("ArrowDown");
  await page.waitForTimeout(300);
  await page.keyboard.press("Enter");
  await expect(popup).toHaveCount(0, { timeout: 20_000 });
  await term.locator(".titlebar .title").click();
  await expect.poll(() => sh(page, term, "grep -c '^menu New' /tmp/gtk.out"), { timeout: 20_000 }).toBe("1\n");
  // Opened again and left by Escape: nothing chosen.
  await page.mouse.click(box.x + fx + fw / 2, box.y + fy + fh / 2);
  await expect(popup).toHaveCount(1, { timeout: 30_000 });
  await page.waitForTimeout(500);
  await page.keyboard.press("Escape");
  await expect(popup).toHaveCount(0, { timeout: 5_000 });
  await term.locator(".titlebar .title").click();
  expect(await sh(page, term, "grep -c '^menu ' /tmp/gtk.out")).toBe("1\n");
  await hello.locator(".titlebar .close").click();
  await expect(hello).toHaveCount(0, { timeout: 20_000 });
});

// Cursors by name: the image has a small Xcursor theme, so GTK finds "pointer" (the hand over a
// link) and libXcursor names the cursor it loads for the server, which gives the page the desktop's pointer.
test("rootless X: GTK's named cursors reach the page: a hand over a link, an I-beam over an entry", async ({ page }) => {
  test.setTimeout(240_000);
  await page.setViewportSize({ width: 1400, height: 900 });
  await boot(page);
  const term = await openTerminal(page);
  const termAt = (await term.boundingBox())!;
  await moveBy(page, term, 650 - termAt.x, 350 - termAt.y);
  await term.locator(".titlebar .title").click();
  test.skip(!(await sh(page, term, "test -x /bin/posix/gtkhello && echo yes || echo no")).includes("yes"), "no GTK in the image");
  await sh(page, term, "GDK_GL=disable GSETTINGS_BACKEND=memory /bin/posix/gtkhello >/tmp/gtk.out 2>/tmp/gtk.err &");
  const hello = windows(page).filter({ has: page.locator('.title:text-is("GTK hello")') });
  await expect(hello).toBeVisible({ timeout: 120_000 });
  await term.locator(".titlebar .title").click();
  await expect.poll(() => sh(page, term, "grep -c ^ready /tmp/gtk.out"), { timeout: 60_000 }).toBe("1\n");
  const at = async (name: string) => (await sh(page, term, `sed -n 's/^@ ${name} //p' /tmp/gtk.out`)).trim().split(" ").map(Number) as [number, number, number, number];
  const canvas = hello.locator("canvas");
  const box = (await canvas.boundingBox())!;
  const cursor = () => canvas.evaluate((e) => (e as HTMLElement).style.cursor);
  const over = async (name: string) => {
    const [x, y, w, h] = await at(name);
    await page.mouse.move(box.x + x + w / 2 - 3, box.y + y + h / 2);
    await page.mouse.move(box.x + x + w / 2, box.y + y + h / 2);
  };
  await over("link");
  await expect.poll(cursor, { timeout: 10_000 }).toBe("pointer");
  await over("entry");
  await expect.poll(cursor, { timeout: 10_000 }).toBe("text");
  await over("label");
  await expect.poll(cursor, { timeout: 10_000 }).toBe("");
  await hello.locator(".titlebar .close").click();
  await expect(hello).toHaveCount(0, { timeout: 20_000 });
});

// On a screen with two pixels to each of the desktop's, the X server works at density 2: an X window's canvas holds twice
// the pixels of its size on the desktop each way, GTK draws at scale 2 (the server's XSETTINGS), so the places gtkhello
// gives (GTK's, the desktop's pixels) are where its widgets are on the page, and a click there opens the menu.
test.describe("on a dense screen", () => {
  test.use({ deviceScaleFactor: 2 });
  test("rootless X at density 2: a GTK window's canvas has twice the pixels, and a click lands on its menu", async ({ page }) => {
    test.setTimeout(240_000);
    await page.setViewportSize({ width: 1400, height: 900 });
    await boot(page);
    const term = await openTerminal(page);
    const termAt = (await term.boundingBox())!;
    await moveBy(page, term, 650 - termAt.x, 350 - termAt.y);
    await term.locator(".titlebar .title").click();
    test.skip(!(await sh(page, term, "test -x /bin/posix/gtkhello && echo yes || echo no")).includes("yes"), "no GTK in the image");
    await sh(page, term, "GDK_GL=disable GSETTINGS_BACKEND=memory /bin/posix/gtkhello >/tmp/gtk.out 2>/tmp/gtk.err &");
    const hello = windows(page).filter({ has: page.locator('.title:text-is("GTK hello")') });
    await expect(hello).toBeVisible({ timeout: 120_000 });
    await term.locator(".titlebar .title").click();
    await expect.poll(() => sh(page, term, "grep -c ^ready /tmp/gtk.out"), { timeout: 60_000 }).toBe("1\n");
    const [w, h, cw, ch] = await hello.locator("canvas").evaluate((c) => [(c as HTMLCanvasElement).width, (c as HTMLCanvasElement).height, c.clientWidth, c.clientHeight]);
    expect(Math.abs(w! - 2 * cw!)).toBeLessThanOrEqual(2);
    expect(Math.abs(h! - 2 * ch!)).toBeLessThanOrEqual(2);
    const [fx, fy, fw, fh] = (await sh(page, term, "sed -n 's/^@ file //p' /tmp/gtk.out")).trim().split(" ").map(Number) as [number, number, number, number];
    const box = (await hello.locator("canvas").boundingBox())!;
    await page.mouse.click(box.x + fx + fw / 2, box.y + fy + fh / 2);
    await expect(page.locator(".window.popup")).toHaveCount(1, { timeout: 30_000 });
    // (The menu is put below its item: X's root coordinates made the desktop's.)
    const menu = (await page.locator(".window.popup canvas").boundingBox())!;
    expect(Math.abs(menu.x - (box.x + fx))).toBeLessThanOrEqual(12);
    expect(Math.abs(menu.y - (box.y + fy + fh))).toBeLessThanOrEqual(12);
    await page.keyboard.press("Escape");
    await expect(page.locator(".window.popup")).toHaveCount(0, { timeout: 5_000 });
    await hello.locator(".titlebar .close").click();
    await expect(hello).toHaveCount(0, { timeout: 20_000 });
  });
});
