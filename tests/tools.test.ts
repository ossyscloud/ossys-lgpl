// ossys-lgpl's tools at the terminal (calc, gnuplot, Graphviz), each run once on the whole stack in Node. Moved from the
// base's packages/personalities/test/tools.test.ts with the split. Skipped if they are not built (pnpm ports).
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { beforeAll, describe, expect, it } from "vitest";
import { bootStack, FsOpenFlags, out, programs, type Stack } from "@ossys/test-kit";

const ready = ["usr/bin/less", "usr/bin/diff", "usr/bin/file", "usr/bin/top", "usr/bin/killall", "bin/xz", "bin/bzip2", "usr/bin/zip", "usr/bin/rsync", "usr/bin/wget"]
  .every((p) => existsSync(new URL(p, out)));

const BIN = ["bzip2", "bunzip2", "bzcat", "xz", "unxz", "xzcat"];
const USR_BIN = ["less", "lessecho", "diff", "cmp", "diff3", "sdiff", "patch", "clear", "tput", "tset", "which", "file", "tree", "column",
  "pgrep", "pkill", "pidof", "top", "watch", "killall", "pstree", "zip", "unzip", "zipinfo", "rsync", "wget"];
// calc, with the files of /usr/share/calc the test uses (its key bindings, a resource file, a help page).
const CALC = ["usr/bin/calc", "usr/share/calc/bindings", "usr/share/calc/pi.cal", "usr/share/calc/help/sqrt"];
const built = (p: string) => existsSync(new URL(p, out));
const mt32 = new URL("mt32emu/mt32.wasm", programs);
// gnuplot and Graphviz, with what they read: gnuplot's help and prologues, gvpr's library, and the fonts with fontconfig's
// configuration and cache (components/ossys-lgpl/ports/gtk3/runtime.sh), which Pango reads.
const PLOT = ["usr/bin/gnuplot", "usr/bin/dot", "usr/bin/neato", "usr/bin/circo", "usr/bin/sfdp", "usr/bin/gvpr", "usr/bin/gc", "usr/bin/tred"];
const plotTools = PLOT.every(built);
function under(dir: string): string[] {
  if (!existsSync(new URL(dir, out))) return [];
  return (readdirSync(new URL(dir, out), { recursive: true, withFileTypes: true }) as import("node:fs").Dirent[])
    .filter((e) => e.isFile()).map((e) => `${e.parentPath}/${e.name}`.slice(new URL(dir, out).pathname.length - dir.length));
}
// (Not Noto's two big fonts, 27 MB that nothing here draws with: fonts.conf names their directory and fontconfig skips it
// when it is absent.)
const plotData = () => plotTools ? ["usr/share/gnuplot/6.0/", "etc/fonts/", "usr/share/fonts/", "usr/lib/fontconfig/"].flatMap(under).filter((p) => !/\.(otf|ttf)$/.test(p) || !p.includes("/noto/")) : [];

function files(): Record<string, URL> {
  const f: Record<string, URL> = {};
  for (const name of ["bash", "sh", "grep", "sed", "awk", "tar", "gzip"]) f[`bin/${name}`] = new URL(`bin/${name}`, out);
  for (const name of readFileSync(new URL("coreutils.names", out), "utf8").split("\n").filter(Boolean)) f[`bin/${name}`] = new URL("bin/coreutils", out);
  for (const name of [...BIN, "ps"]) f[`bin/${name}`] = new URL(`bin/${name}`, out);
  for (const name of USR_BIN) f[`usr/bin/${name}`] = new URL(`usr/bin/${name}`, out);
  f["usr/share/misc/magic.mgc"] = new URL("usr/share/misc/magic.mgc", out);
  for (const p of [...CALC, ...PLOT, ...plotData()]) if (existsSync(new URL(p, out))) f[p] = new URL(p, out);
  return f;
}

let s: Stack;

beforeAll(async () => {
  if (!ready) return;
  s = await bootStack(files(), {}, { mounts: "/=memfs /dev=devfs /proc=procfs" });
}, 120_000);

/** Runs a script with bash from the Supervisor and returns what it printed. */
async function bash(script: string, on: Stack = s, timeout = 60_000): Promise<string> {
  const f = await on.root.openAtAsync("tmp/script.sh", FsOpenFlags.write | FsOpenFlags.create | FsOpenFlags.truncate, 0o644);
  if (!f.ok) throw new Error(f.error);
  await f.value.writeAsync(new TextEncoder().encode(`cd /tmp\n${script}\n`));
  await f.value.dropAsync();
  return on.run("/bin/bash /tmp/script.sh", timeout);
}

describe.skipIf(!ready)("the everyday tools", () => {
  it.skipIf(!built("usr/bin/calc"))("calc computes, runs a #! script, reads a resource file, finds its help, and edits and interrupts at its prompt", async () => {
    expect(await bash([
      "calc 2^200; calc 'round(sqrt(2,1e-50)*10^50)'; printf '#!/usr/bin/calc -q -f\\nprint fact(20) / 7!;\\n' > s.cal; chmod +x s.cal; ./s.cal",
      "calc -q 'read pi; print round(qpi(1e-20), 15)'; CALCPAGER=cat calc -q 'help sqrt' | grep -m1 -A1 NAME",
    ].join("\n"))).toBe("\t1606938044258990275541962092341162602522202993782792835301376\n"
      + "\t141421356237309504880168872420969807856967187537695\n482718652416000\nqpi(epsilon) defined\npiforever() defined\n3.141592653589793\nNAME\n    sqrt - evaluate exactly or approximate a square root\n");
    // At the prompt, on the console (a terminal): calc's own line editor, its history, and Ctrl-C ending a loop.
    const { host } = s;
    const wait = async (test: () => boolean, what: string) => {
      const until = Date.now() + 20_000;
      while (!test()) {
        if (Date.now() > until) throw new Error(`${what}; console shows:\n${host.output().slice(-400)}`);
        await new Promise((r) => setTimeout(r, 5));
      }
    };
    const at = host.output().length;
    host.type("/usr/bin/calc\r");
    await wait(() => host.output().endsWith("; "), "no prompt");
    host.type("6*8\x011\r"); // Ctrl-A: to the start of the line, so 16*8.
    await wait(() => /\t128\n; $/.test(host.output()), "no answer");
    host.type("\x10+1\r"); // Ctrl-P: the line before, again.
    await wait(() => /\t129\n; $/.test(host.output()), "no answer from the history");
    host.type("for (i = 0; ; i++) ;\r");
    await new Promise((r) => setTimeout(r, 500));
    host.type("\x03");
    await wait(() => /Abort level 1[^]*; $/.test(host.output().slice(at)), "Ctrl-C did not end the loop");
    host.type("quit\r");
    await wait(() => host.output().endsWith("*"), "calc did not quit");
  }, 60_000);

  it.skipIf(!plotTools)("gnuplot plots to PNG, SVG and the terminal and comes back to its prompt after an error; Graphviz lays out clusters and labels as SVG and PNG", async () => {
    const got = await bash([
      "printf '%s\\n' 'set term pngcairo size 400,300' \"set output 'p.png'\" \"set title 'Waves'\" 'plot sin(x), cos(x) with points'"
        + " 'set term svg size 400,300' \"set output 'p.svg'\" 'replot' > p.gp",
      "gnuplot p.gp && file p.png | cut -d, -f1-2; grep -c '<svg' p.svg; grep -o '>Waves<' p.svg",
      "gnuplot -e \"set term pdfcairo; set output 'p.pdf'; plot x\" && head -c 5 p.pdf; echo; gnuplot -e 'set term dumb size 30,10; plot x**2 notitle' | wc -l",
      // (An error returns to the prompt: a longjmp, with -ossys-sjlj.)
      "printf 'print 1+\\nprint 2*3\\n' | gnuplot 2>&1 | grep -v '^ *\\^* *$' | sed 's/ *$//'",
      "printf '%s\\n' 'digraph G {' ' subgraph cluster_a { label=\"Cluster A\"; a -> b }' ' subgraph cluster_b { label=\"Cluster B\"; c -> d }'"
        + " ' b -> c [label=\"across\"]; a [label=<<b>bold</b> start>]; d -> a' '}' > g.dot",
      "dot -Tsvg g.dot > g.svg && grep -c 'class=\"cluster\"' g.svg; grep -o -e 'Cluster [AB]' -e '>across<' -e '>bold<' g.svg",
      "dot -Tpng -o g.png g.dot && file g.png | cut -d, -f1; dot -Tpdf g.dot | head -c 5; echo; neato -Tsvg g.dot | grep -c 'class=\"node\"'; circo -Tplain g.dot | head -1 | cut -d' ' -f1",
      // (sfdp removes overlaps by default with GTS's triangulation.)
      "sfdp -Tplain g.dot | grep -c '^node'",
      "gvpr 'BEG_G { printf(\"%d nodes, %d edges\\n\", nNodes($G), nEdges($G)) }' g.dot; gc -e g.dot | tr -s ' '; tred g.dot 2>/dev/null | grep -c -- '->'",
    ].join("\n"), s, 120_000);
    expect(got).toBe("p.png: PNG image data, 400 x 300\n1\n>Waves<\n%PDF-\n10\ngnuplot> print 1+\n         line 0: invalid expression\n6\n"
      + "2\nCluster A\nCluster B\n>bold<\n>across<\ng.png: PNG image data\n%PDF-\n4\ngraph\n4\n4 nodes, 4 edges\n 4 G (g.dot)\n4\n");
  }, 180_000);
  // (The library DOSBox Staging's MT-32 device is: built with its test by ports/mt32emu, nothing of it in the image.)
  it.skipIf(!existsSync(mt32))("libmt32emu links and runs: a context, a ROM it does not know refused, the synthesiser refused without ROMs", async () => {
    const f = await s.root.openAtAsync("bin/mt32test", FsOpenFlags.write | FsOpenFlags.create | FsOpenFlags.truncate, 0o755);
    if (!f.ok) throw new Error(f.error);
    await f.value.writeAsync(readFileSync(mt32));
    await f.value.dropAsync();
    expect(await s.run("/bin/mt32test", 60_000)).toBe("mt32emu: 2.8.6, junk ROM -1, open without ROMs -4\n");
  }, 60_000);
});
