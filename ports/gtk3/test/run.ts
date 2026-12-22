// GTK 3 on the X server on the desktop (components/ossys-lgpl/ports/gtk3/NOTES.md, stage 2), inside OSSys on the whole
// stack in Node with the Wimp loaded: installs what the image carries of X (.cache/ports/x11/root) and of GTK
// (the fonts, fontconfig's configuration and the rest staged under .cache/ports/out by gtk3/runtime.sh), and
// /bin/gtkhello (test/hello.c), runs gtk.sh beside this file in bash, and meanwhile plays the page and the
// user: takes each present from every X window's pixel surface as the page would, reads the pixels back,
// types into the entry, presses the button, opens the menu and chooses from it, and closes the window.
// Needs the X recipes (toolchains/ports/xossys/build-all.sh) and the GTK stack (components/ossys-lgpl/ports/gtk3/build-all.sh)
// built first. In the build environment:
//
//   node components/ossys-lgpl/ports/gtk3/test/run.ts
//
// GTK_TIMEOUT (seconds, default 400) bounds the script; with GTK_VERBOSE set the console is shown as it comes.
import { existsSync, lstatSync, readdirSync, readFileSync, readlinkSync } from "node:fs";
import { bootStack, install, root, runProgram, SURFACE, SURFACE_STATE, surfaceOf, type DisplayCommand, type DisplayEvent, type RawInputKind, type Stack } from "@ossys/test-kit";

const here = new URL(".", import.meta.url);
const ports = new URL(".cache/ports/", root);

/** Creates each directory of a path relative to the root (ignoring those that exist). */
async function dirs(s: Stack, path: string): Promise<void> {
  let at = "";
  for (const part of path.split("/").filter(Boolean)) {
    at = at ? `${at}/${part}` : part;
    await s.root.createDirAtAsync(at, 0o755).catch(() => {});
  }
}

/** Copies a host directory into the stack at `to`, recursively, symbolic links as links. */
async function tree(s: Stack, from: string, to: string): Promise<void> {
  await dirs(s, to);
  for (const name of readdirSync(from)) {
    const p = `${from}/${name}`;
    const st = lstatSync(p);
    if (st.isSymbolicLink()) {
      const made = await s.root.symlinkAtAsync(readlinkSync(p), `${to}/${name}`);
      if (!made.ok) throw new Error(`symlink ${to}/${name}: ${made.error}`);
    } else if (st.isDirectory()) await tree(s, p, `${to}/${name}`);
    else if (st.isFile()) await install(s, `${to}/${name}`, readFileSync(p), st.mode & 0o111 ? 0o755 : 0o644);
  }
}

const s = await bootStack({}, {}, { mounts: "/=memfs /dev=devfs /proc=procfs" });
for (const dir of ["bin", "etc", "usr/bin"]) await dirs(s, dir);
await s.root.createDirAtAsync("tmp", 0o777).catch(() => {});
const etc = new URL("packages/image/root/etc/", root);
for (const f of readdirSync(etc)) if (lstatSync(new URL(f, etc)).isFile()) await install(s, `etc/${f}`, readFileSync(new URL(f, etc)), 0o644);
const out = new URL("out/bin/", ports);
const coreutils = readFileSync(new URL("coreutils", out));
for (const name of ["sleep", "mkdir", "cat", "rm", "head", "tail", "seq", "tr", "true", "echo", "env", "cut", "date", "pwd"]) await install(s, `bin/${name}`, coreutils);
for (const name of ["bash", "sh", "grep", "sed"]) await install(s, `bin/${name}`, readFileSync(new URL(name, out)));
await install(s, "bin/gtkhello", readFileSync(new URL(".cache/programs/posix/gtkhello.wasm", root)));
await tree(s, new URL("x11/root/usr", ports).pathname, "usr");
// What the GTK recipes stage for the image (fonts, fontconfig's configuration, schemas, icons).
for (const top of ["usr", "etc"]) if (existsSync(new URL(`out/${top}`, ports))) await tree(s, new URL(`out/${top}`, ports).pathname, top);
await install(s, "tmp/gtk.sh", readFileSync(new URL("gtk.sh", here)), 0o644);
const loaded = await s.kernel.load("wimp");
if (!loaded.ok) throw new Error(`could not load the Wimp: ${loaded.error}`);

const problems: string[] = [];
// The libraries as a program without Asyncify links them (test/sjlj.c): a corrupt PNG is an error, and g_spawn needs no fork.
{
  const wasm = new URL(".cache/programs/posix/gtksjlj.wasm", root);
  const { result } = await runProgram(s, wasm, "gtksjlj", 60_000);
  const text = result.output.replaceAll("\r\n", "\n").trimEnd();
  const ok = result.exit === 0 && text.endsWith("PASS");
  console.log(`${ok ? "pass" : "FAIL"} without Asyncify (sjlj.c): exit ${result.exit}`);
  console.log(text.split("\n").map((l) => `  | ${l}`).join("\n"));
  if (!ok) problems.push("sjlj.c");
}
const hex = (v: number) => v.toString(16).padStart(6, "0");
const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));
type Open = Extract<DisplayCommand, { type: "window-open"; kind: "canvas" }>;

// ---- The page: every X window, and each present taken from its surface as the page would take it.
const surfaces = new Map<number, ReturnType<typeof surfaceOf>>();
const attached = new Map<number, number>();
const opened = () => s.host.displayed.filter((c): c is Open => c.type === "window-open" && c.kind === "canvas");
const closed = (id: number) => s.host.displayed.some((c) => c.type === "window-close" && c.id === id);
const page = setInterval(() => {
  for (const { id } of opened()) {
    const all = s.host.displayed.filter((c) => c.type === "surface-attach" && c.id === id);
    if (all.length !== (attached.get(id) ?? 0)) {
      attached.set(id, all.length);
      const last = all.at(-1);
      const made = last?.type === "surface-attach" ? surfaceOf(last.buffer) : null;
      surfaces.set(id, made);
      if (made) Atomics.store(made.header, SURFACE.STATE, SURFACE_STATE.ATTACHED | SURFACE_STATE.SHOWN);
    }
    const surface = surfaces.get(id);
    if (!surface) continue;
    const seq = Atomics.load(surface.header, SURFACE.SEQ);
    if (seq !== Atomics.load(surface.header, SURFACE.TAKEN)) {
      Atomics.store(surface.header, SURFACE.TAKEN, seq);
      Atomics.add(surface.header, SURFACE.FRAMES, 1);
      Atomics.notify(surface.header, SURFACE.TAKEN);
    }
  }
}, 16);

/** The pixel at x, y of what window `win` shows: 0xRRGGBB, or -1 outside it. */
function at(x: number, y: number, win: number): number {
  const surface = surfaces.get(win);
  if (!surface || x >= surface.width || y >= surface.height) return -1;
  const p = surface.pixels, i = (y * surface.width + x) * 4;
  return (p[i]! << 16) | (p[i + 1]! << 8) | p[i + 2]!;
}
/** How many distinct colours a rectangle of window `win` holds. */
function colours(win: number, x: number, y: number, w: number, h: number): number {
  const seen = new Set<number>();
  for (let j = y; j < y + h; j++) for (let i = x; i < x + w; i++) seen.add(at(i, j, win));
  return seen.size;
}
/** A digest of a rectangle of window `win`, to tell whether it changed. */
function digest(win: number, x: number, y: number, w: number, h: number): number {
  let d = 0;
  for (let j = y; j < y + h; j++) for (let i = x; i < x + w; i++) d = (Math.imul(d, 31) + at(i, j, win)) | 0;
  return d;
}

// ---- The user.
// (Positions are whole pixels: the Wimp takes integers.)
const act = async (win: number, kind: RawInputKind, more: Partial<Extract<DisplayEvent, { type: "input" }>> = {}) => {
  s.host.user({ type: "input", id: win, kind, x: 0, y: 0, button: 0, buttons: 0, clicks: 0, code: "", key: "", location: 0, mods: 0, repeat: false, dx: 0, dy: 0, time: 0, text: "", ...more });
  await pause(40);
};
const move = (win: number, x: number, y: number, buttons = 0) => act(win, "pointer-move", { x, y, buttons });
const press = async (win: number, x: number, y: number, button = 1) => {
  await move(win, x, y);
  await act(win, "pointer-down", { x, y, button, buttons: 1 << (button - 1), clicks: 1 });
  await act(win, "pointer-up", { x, y, button });
};
async function type(win: number, text: string): Promise<void> {
  for (const ch of text) {
    const code = /[a-z]/.test(ch) ? `Key${ch.toUpperCase()}` : ch === " " ? "Space" : `Digit${ch}`;
    await act(win, "key-down", { code, key: ch });
    await act(win, "key-up", { code, key: ch });
  }
}

/** Waits for a script's "@@ <step> ..." line, gives its words to `then`, and lets the script go on. */
async function step(n: number, then: (words: string[]) => Promise<void>): Promise<void> {
  const line = new RegExp(`^@@ ${n} (.*)$`, "m");
  for (let i = 0; i < 4000; i++) {
    const m = line.exec(s.host.output().replaceAll("\r\n", "\n"));
    if (m) {
      await then(m[1]!.trim().split(/\s+/));
      await install(s, `tmp/go.${n}`, new Uint8Array(0), 0o644);
      return;
    }
    await pause(100);
  }
  problems.push(`the script did not reach step ${n}`);
}

let shown = 0;
const verbose = process.env.GTK_VERBOSE ? setInterval(() => {
  const all = s.host.output();
  if (all.length > shown) process.stdout.write(all.slice(shown).replaceAll("\r\n", "\n"));
  shown = all.length;
}, 500) : undefined;
const t = performance.now();
const timeout = Number(process.env.GTK_TIMEOUT ?? 400) * 1000;
const named = (title: string) => opened().filter((c) => c.title === title && !closed(c.id)).at(-1);

const user = async () => {
  let win = -1;
  await step(1, async (w) => {
    const hello = named("GTK hello");
    if (!hello) { problems.push(`no desktop window for the GTK window (${opened().map((c) => c.title).join(", ")})`); return; }
    win = hello.id;
    for (let i = 0; i < 50 && !surfaces.get(win); i++) await pause(100);
    const [ex, ey, ew, eh] = w.slice(1, 5).map(Number) as [number, number, number, number];
    const [bx, by, bw, bh] = w.slice(6, 10).map(Number) as [number, number, number, number];
    const [lx, ly, lw, lh] = w.slice(16, 20).map(Number) as [number, number, number, number];
    console.log(`  window ${hello.width}x${hello.height}; entry ${ex},${ey} ${ew}x${eh}; button ${bx},${by} ${bw}x${bh}`);
    const n = colours(win, 0, 0, hello.width, hello.height);
    if (n < 8) problems.push(`the window shows ${n} colours: not drawn`);
    console.log(`  colours in the window: ${n}; the button's middle ${hex(at(bx + 4, by + bh / 2, win))}`);
    const label = digest(win, lx, ly, lw, lh);
    await act(win, "focus-in");
    await press(win, ex + 10, ey + Math.round(eh / 2));
    await pause(300);
    await type(win, "hello");
    await pause(300);

    await press(win, bx + Math.round(bw / 2), by + Math.round(bh / 2));
    for (let i = 0; i < 50 && digest(win, lx, ly, lw, lh) === label; i++) await pause(100);
    if (digest(win, lx, ly, lw, lh) === label) problems.push("the label's pixels did not change when the button was pressed");
  });
  await step(2, async (w) => {
    const [fx, fy, fw, fh] = w.slice(1, 5).map(Number) as [number, number, number, number];
    await press(win, fx + Math.round(fw / 2), fy + Math.round(fh / 2));
  });
  await step(3, async () => {
    let popup: Open | undefined;
    for (let i = 0; i < 50 && !(popup = opened().find((c) => c.popup && !closed(c.id))); i++) await pause(100);
    if (!popup) { problems.push("the menu has no popup window on the desktop"); return; }
    for (let i = 0; i < 50 && !surfaces.get(popup.id); i++) await pause(100);
    const grab = s.host.displayed.filter((c) => c.type === "pointer-grab").at(-1);
    console.log(`  menu popup ${popup.width}x${popup.height} at ${popup.x},${popup.y}; colours ${colours(popup.id, 0, 0, popup.width, popup.height)}; grab ${grab?.type === "pointer-grab" ? `${grab.on ? "on" : "off"} ${grab.id}` : "none"}`);
    if (colours(popup.id, 0, 0, popup.width, popup.height) < 4) problems.push("the menu's popup is not drawn");
    // New is the first item: a little below the top of the menu.
    await press(popup.id, 20, 14);
    for (let i = 0; i < 50 && !closed(popup.id); i++) await pause(100);
    if (!closed(popup.id)) problems.push("the menu's popup did not close after choosing");
  });
  await step(4, async (w) => {
    // Help, then About: a modal dialog, transient for the window; it has the keyboard (the page gives a new
    // window the keyboard and says so), and Return presses its OK.
    const [hx, hy, hw, hh] = w.slice(1, 5).map(Number) as [number, number, number, number];
    await press(win, hx + Math.round(hw / 2), hy + Math.round(hh / 2));
    let popup: Open | undefined;
    for (let i = 0; i < 50 && !(popup = opened().find((c) => c.popup && !closed(c.id))); i++) await pause(100);
    if (!popup) { problems.push("the Help menu has no popup"); return; }
    await pause(300);
    await press(popup.id, 20, 14);
    let dialog: Open | undefined;
    for (let i = 0; i < 100 && !(dialog = named("About hello")); i++) await pause(100);
    if (!dialog) { problems.push(`no About window (${opened().map((c) => c.title).join(", ")})`); return; }
    for (let i = 0; i < 50 && !surfaces.get(dialog.id); i++) await pause(100);
    console.log(`  About: ${dialog.width}x${dialog.height} at ${dialog.x},${dialog.y}, transient for ${dialog.transient ?? "none"}`);
    await act(win, "focus-out");
    await act(dialog.id, "focus-in");
    await pause(500);
    await act(dialog.id, "key-down", { code: "Enter", key: "Enter" });
    await act(dialog.id, "key-up", { code: "Enter", key: "Enter" });
  });
  await step(5, async () => {
    s.host.user({ type: "window-close-request", id: win });
  });
};

const run = s.run("/bin/bash /tmp/gtk.sh", timeout);
const acting = user();
const raw = await run.catch((e: Error) => `the run failed: ${e.message}`);
await acting;
clearInterval(page);
clearInterval(verbose);
const text = raw.replaceAll("\r\n", "\n").trimEnd();
if (!/^gtk\.sh: finished/m.test(text)) problems.push("gtk.sh did not finish");
console.log(text);
console.log(`[whole run ${Math.round(performance.now() - t)} ms]`);
const oks = (text.match(/^ok /gm) ?? []).length;
const fails = (text.match(/^FAIL /gm) ?? []).length + problems.length;
for (const p of problems) console.log(`FAIL ${p}`);
console.log(`${oks} ok, ${fails} failed`);
const passed = fails === 0 && oks > 0;
console.log(passed ? "PASS" : "FAIL");
process.exit(passed ? 0 : 1);
