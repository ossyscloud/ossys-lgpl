// Runs glibtest (GLib on OSSys: components/ossys-lgpl/ports/gtk3/NOTES.md, stage 1) inside OSSys on the whole stack in
// Node, with the tools its g_spawn calls run (echo, pwd, cat, ls, sh). Build it first (build.sh beside this file).
// In the build environment:
//
//   node components/ossys-lgpl/ports/glib/test/run.ts [part]
//
// The program checks itself and ends "PASS". Then the same program linked without OSSYS_CC_FPCAST is run
// on its GObject part, which is expected to trap (a class_init called through a pointer of another type).
import { readFileSync, statSync } from "node:fs";
import { bootStack, install, root, runProgram } from "@ossys/test-kit";

const built = new URL(".cache/programs/glib/", root);
const out = new URL(".cache/ports/out/bin/", root);
const part = process.argv[2] ?? "";

const s = await bootStack({}, {}, { mounts: "/=memfs /dev=devfs /proc=procfs" });
for (const dir of ["bin", "etc", "tmp"]) await s.root.createDirAtAsync(dir, 0o777);
const coreutils = readFileSync(new URL("coreutils", out));
for (const name of ["echo", "pwd", "cat", "ls"]) await install(s, `bin/${name}`, coreutils);
await install(s, "bin/sh", readFileSync(new URL("dash", out)));

const problems: string[] = [];
const wasm = new URL("glibtest.wasm", built);
const { result } = await runProgram(s, wasm, "glibtest", 120_000, part);
const text = result.output.replaceAll("\r\n", "\n").trimEnd();
if (result.exit !== 0 || !text.endsWith("PASS")) problems.push(`${result.status}, exit ${result.exit}`);
console.log(`${problems.length ? "FAIL" : "pass"} glibtest: ${statSync(wasm).size} bytes, ${result.ms} ms`);
console.log(text.split("\n").map((l) => `  | ${l}`).join("\n"));

if (!part) {
  const plain = new URL("glibtest-nofpcast.wasm", built);
  const r = (await runProgram(s, plain, "glibtest-nofpcast", 60_000, "gobject")).result;
  const trapped = r.exit !== 0 && /signature mismatch|indirect call|RuntimeError|trap/i.test(r.output);
  console.log(`${trapped ? "pass" : "FAIL"} without fpcast the GObject part traps: ${statSync(plain).size} bytes, exit ${r.exit}`);
  console.log(r.output.replaceAll("\r\n", "\n").trimEnd().split("\n").slice(-4).map((l) => `  | ${l}`).join("\n"));
  if (!trapped) problems.push("the program without fpcast did not trap");
}
process.exit(problems.length ? 1 : 0);
