// gnuplot and calc at their prompts, each in a pseudo-terminal (python's pty.spawn), frozen in one whole stack in Node
// and thawed in another, freshly booted, where they carry on (given a wait-path list after the link).
// Moved from the base's packages/personalities/test/checkpoint.test.ts with the split; the test is the
// test kit's.
import { existsSync } from "node:fs";
import { describe } from "vitest";
import { out } from "@ossys/test-kit";
import { carriesOnAtTerminal } from "@ossys/test-kit/checkpoint";

if (!existsSync(new URL("bin/bash", out))) throw new Error("The ports are not built. Run: pnpm image");

describe("plain programs that stay open, with a wait-path list", () => {
  // (gnuplot at its prompt: threads, -ossys-sjlj and fpcast, its list given after the link.)
  carriesOnAtTerminal("gnuplot", "/usr/bin/gnuplot", /gnuplot> /, "print 6*7\r", /42/);
  // (calc at its prompt, -ossys-sjlj: a variable and the last value kept. awk's and Ghostscript's lists, switched
  // off, were shown here with their line count, and a definition and the operand stack, kept.)
  carriesOnAtTerminal("calc", "/usr/bin/calc", /; /, ". + x\r", /\b42\b/, ["x = 40\r2\r", /\t2\b/]);
});
