# ossys-lgpl

The GTK stack and the other LGPL libraries and programs: a component of OSSys
It holds GLib, Pango, cairo, HarfBuzz,
fontconfig, FriBidi, ATK, gdk-pixbuf, libepoxy, PCRE2, GTK 3 and GTK 2
(gtk3/build-all.sh builds the stack), GtkSourceView, libgsf, Hunspell,
Enchant, gspell and the dictionaries, gnuplot, Graphviz, calc, mpv with
libplacebo and libass (/apps/!Player), FluidSynth, and GMP, Nettle, libtasn1
and GnuTLS. Some of these are under other permissive or weak-copyleft terms
(fontconfig and HarfBuzz MIT, pcre2 BSD, Graphviz EPL-1.0, gnuplot's own
licence): each program's licence is in the image beside it.

Licence: LGPL-2.1-or-later (each recipe's program's own). NOTICE says which
files are under which licence; OSSys's own files here (the recipes, the scripts, the applications and the tests) are under LGPL-2.1-or-later, as the component is.

Optional: an image built without it simply has none of its applications. It
builds on the base.

## How it is built

`pnpm ports`, in the base, runs the recipes `component.json` lists under
`ports`, in that order, after the base's own and those of the components this
one needs; a recipe not listed is run by another that needs it. Each recipe
sources the base's `toolchains/ports/lib.sh` (through `OSSYS_ROOT`) and names
another recipe, of this component or any other, as `port <name>`, found along
`OSSYS_PORTS_PATH`. What a recipe installs goes into the base's cache
(`.cache/ports`), as for the base's own.

The applications (`apps`, under `apps/` here, each at its place under /apps)
are packed into the image by the base's `pnpm image`, with what the recipes
stage for them.

`bundles` names the image's directories whose small files are fetched
together.

## Tests

Its own tests are in `tests/`: Vitest files (`*.test.ts`, the whole stack in
Node) and Playwright specs (`*.spec.ts`, the desktop in a browser). They import
the base's helpers only from `@ossys/test-kit` (the base's packages/test-kit),
so they are run from a base checkout, against the image as built there:

    pnpm components check ossys-lgpl            # its Vitest files, and its specs in Chromium
    pnpm components check ossys-lgpl --record   # the same; once they pass, `tested-with` in component.json

The base's `pnpm check` runs them when this component's files have changed,
and `pnpm check:full` always, in both browsers. The base's own tests do not
assume this component. The recipes' own tests (`ports/<name>/test/run.ts`) are
run by hand with node, as each says. `component.json`'s `tests` lists them all.

Here: `tests/gtk.spec.ts` (GTK's window, menus and print dialog), `tests/x.spec.ts` (gnuplot's plot window, GTK's menus and cursors under X), `tests/player.spec.ts` (Player); `tests/mpv.test.ts`, `tests/media.test.ts` (FluidSynth), `tests/tools.test.ts` (calc, gnuplot, Graphviz), `tests/checkpoint.test.ts` (gnuplot and calc frozen and thawed); `ports/glib/test/run.ts`, `ports/gtk3/test/run.ts`, `ports/enchant/test/run.ts`.

## Where it lives

Its repository is named in the base's `components.json`
(https://github.com/ossyscloud/ossys-lgpl), which pins the commit the base is
built with. In a checkout of the base it sits at `components/ossys-lgpl`, or
`pnpm components fetch` puts it in `.cache/components/ossys-lgpl`.
