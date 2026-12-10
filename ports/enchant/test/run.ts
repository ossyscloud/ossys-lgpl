// Spell checking and the Office fonts' stand-ins (toolchains/ports/{hunspell,enchant,dictionaries}, and the fonts of
// components/ossys-lgpl/ports/gtk3/runtime.sh), inside OSSys on the whole stack in Node: builds office.c beside this file
// against Enchant and fontconfig, installs what the image has of them (/usr/share/hunspell, /etc/fonts,
// /usr/share/fonts, /usr/lib/fontconfig) and runs it, as the user, HOME /home. (Linked as the GTK programs that use
// them are, with fpcast: components/ossys-lgpl/ports/gtk3/link.sh.) Build the recipes first. In the build environment:
//
//   node components/ossys-lgpl/ports/enchant/test/run.ts
import { execFileSync } from "node:child_process";
import { lstatSync, readdirSync, readFileSync } from "node:fs";
import { boot, install, root, type Stack } from "@ossys/test-kit";

const ports = new URL(".cache/ports/", root);
const wasm = new URL(".cache/programs/posix/officetest.wasm", root).pathname;
const pc = (...a: string[]) => execFileSync(new URL("gtk3-pkg-config", ports).pathname, ["--static", ...a]).toString().trim().split(/\s+/);
execFileSync(new URL("toolchains/musl/ossys-c++", root).pathname,
  ["-pthread", "-O2", "-x", "c", new URL("office.c", import.meta.url).pathname, "-x", "none", "-o", wasm,
    ...pc("--cflags", "--libs", "enchant-2", "fontconfig")], { stdio: "inherit", env: { ...process.env, OSSYS_CC_THREADS: "1", OSSYS_CC_FPCAST: "17" } });

async function tree(s: Stack, from: string, to: string): Promise<void> {
  let at = "";
  for (const part of to.split("/")) { at = at ? `${at}/${part}` : part; await s.root.createDirAtAsync(at, 0o755).catch(() => {}); }
  for (const name of readdirSync(from)) {
    const p = `${from}/${name}`;
    if (lstatSync(p).isDirectory()) await tree(s, p, `${to}/${name}`);
    else await install(s, `${to}/${name}`, readFileSync(p), 0o644);
  }
}
const s = await boot();
for (const dir of ["etc/fonts", "usr/share/fonts", "usr/lib/fontconfig", "usr/share/hunspell"]) await tree(s, new URL(`out/${dir}`, ports).pathname, dir);
await install(s, "bin/officetest", readFileSync(wasm));
const shown = (await s.run("/bin/env HOME=/home /bin/officetest", 120_000)).replaceAll("\r\n", "\n").trimEnd();
console.log(shown.split("\n").map((l) => `  | ${l}`).join("\n"));
const ok = /^ok /m.test(shown) && !/^FAIL|Return code/m.test(shown);
console.log(ok ? "spelling and fonts: ok" : "spelling and fonts: FAILED");
process.exit(ok ? 0 : 1);
