// fontconfig's cache for the image's fonts, made at build time (components/ossys-lgpl/ports/gtk3/runtime.sh): fc-cache.c,
// built for OSSys, is run on the whole stack in Node with the fonts where the image has them, and the cache
// files it writes are copied out, for the image's /usr/lib/fontconfig/cache.
//
//   node components/ossys-lgpl/ports/fontconfig/cache.ts <fc-cache.wasm> <out> <image-dir>=<host-dir>...
//
// Each <image-dir> (such as /usr/share/fonts/dejavu) is filled with the font files of <host-dir>.
import { mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { boot, install } from "../../../../packages/personalities/conformance/harness.ts";
import type { Stack } from "../../../../packages/personalities/test/stack.ts";

/** FsOpenFlags (packages/abi; not reachable from here by its package name). */
const FsOpenFlags = { read: 1, directory: 64 } as const;

const [program, out, ...dirs] = process.argv.slice(2);
if (!program || !out || dirs.length === 0) throw new Error("usage: cache.ts <fc-cache.wasm> <out> <image-dir>=<host-dir>...");

async function mkdirs(s: Stack, path: string): Promise<void> {
  const parts = path.split("/").filter(Boolean);
  for (let i = 1; i <= parts.length; i++) await s.root.createDirAtAsync(parts.slice(0, i).join("/"), 0o755);
}
async function readBack(s: Stack, path: string): Promise<Uint8Array> {
  const f = await s.root.openAtAsync(path, FsOpenFlags.read, 0);
  if (!f.ok) throw new Error(`fc-cache: no ${path} (${f.error})`);
  const chunks: Uint8Array[] = [];
  for (;;) { const r = await f.value.readAsync(1 << 20); if (!r.ok || r.value.length === 0) break; chunks.push(r.value); }
  await f.value.dropAsync();
  return Buffer.concat(chunks);
}

const s = await boot();
const conf = ["<?xml version=\"1.0\"?>", "<fontconfig>", "  <cachedir>/tmp/fc-cache</cachedir>"];
for (const pair of dirs) {
  const [at, from] = pair.split("=");
  if (!at || !from) throw new Error(`fc-cache: not <image-dir>=<host-dir>: ${pair}`);
  await mkdirs(s, at);
  for (const name of readdirSync(from).sort()) {
    if (statSync(join(from, name)).isFile()) await install(s, `${at.replace(/^\//, "")}/${name}`, readFileSync(join(from, name)), 0o644);
  }
  conf.push(`  <dir>${at}</dir>`);
}
conf.push("</fontconfig>", "");
await mkdirs(s, "tmp/fc-cache");
await install(s, "tmp/fonts.conf", new TextEncoder().encode(conf.join("\n")), 0o644);
await install(s, "bin/fc-cache", readFileSync(program));
const said = await s.run("/bin/fc-cache /tmp/fonts.conf", 120_000);
if (/Return code/.test(said) || !/fc-cache: [1-9]\d* fonts/.test(said)) throw new Error(`fc-cache failed:\n${said}`);
const dir = await s.root.openAtAsync("tmp/fc-cache", FsOpenFlags.read | FsOpenFlags.directory, 0);
if (!dir.ok) throw new Error(`fc-cache: no cache directory (${dir.error})`);
const entries = await dir.value.readDirAsync();
if (!entries.ok) throw new Error(`fc-cache: cannot list the cache (${entries.error})`);
mkdirSync(out, { recursive: true });
const written = entries.value.filter((e) => e.name.endsWith(".cache-9") || e.name === "CACHEDIR.TAG");
if (!written.some((e) => e.name.endsWith(".cache-9"))) throw new Error("fc-cache: no cache files written");
for (const e of written) writeFileSync(join(out, e.name), await readBack(s, `tmp/fc-cache/${e.name}`));
console.log(`${said.trim()}; ${written.map((e) => e.name).join(" ")}`);
process.exit(0);
