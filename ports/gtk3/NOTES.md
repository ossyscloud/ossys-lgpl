# GTK 3 and Geany on OSSys

The GTK 3 stack, built for OSSys's X server (Xossys, rootless: every X top-level a desktop window), and
Geany with its plugins on it. Each library is a port of its own (`toolchains/ports/<name>/build.sh`);
`components/ossys-lgpl/ports/gtk3/build-all.sh` runs them in order. This file is the plan and the record.

## Versions (pinned, SHA-256 in each recipe)

| What | Version | Licence | Build |
|---|---|---|---|
| meson (build machine) | 1.12.1 | Apache-2.0 | run from its source tarball, `.cache/meson` |
| zlib, libffi, PCRE2, GLib (build machine) | 1.4, 3.5.2, 10.47, 2.88.4 | | `gtk3/native.sh` into `.cache/ports/native`: only GLib's tools |
| PCRE2 | 10.47 | BSD-3-Clause | autotools, no JIT |
| libffi | OSSys's own (`glib/ffi.c`) | LGPL-2.1-or-later (ours) | see "Calls through libffi" |
| GLib (glib, gobject, gio, gmodule, gthread) | 2.88.4 | LGPL-2.1-or-later | meson |
| fribidi | 1.0.16 | LGPL-2.1-or-later | meson |
| HarfBuzz | 15.2.0 | MIT ("Old MIT") | meson, C++ without exceptions |
| FreeType, libpng, zlib, libxml2 | have (threaded flavours) | | |
| fontconfig | 2.16.0 | MIT-style | meson, libxml2 as its XML parser (no expat) |
| pixman | 0.46.4 (have) | MIT | needs a threaded flavour |
| cairo | 1.18.4 | LGPL-2.1 or MPL-1.1 | meson: image, xlib (Xrender), FreeType, fontconfig, PNG, GObject |
| Pango | 1.56.4 | LGPL-2.0-or-later | meson: pangoft2, pangocairo; no Xft, no libthai |
| ATK | 2.38.0 | LGPL-2.0-or-later | meson (the last stand-alone ATK; no at-spi) |
| gdk-pixbuf | 2.42.12 | LGPL-2.1-or-later | meson: PNG built in, no loader modules, no glycin |
| libepoxy | 1.5.10 | MIT | meson: GLX dispatch only, no EGL; no libGL at run time |
| GTK | 3.24.52 | LGPL-2.1-or-later | meson: X11 backend only |
| Adwaita icons | 3.38.0 (trimmed) | CC-BY-SA-3.0 / LGPL-3 | the last release with PNG and `.symbolic.png` icons for GTK 3 |
| DejaVu fonts | 2.37 (Sans, Sans Mono) | Bitstream Vera licence | already pinned by `sdl2-libs` |
| Carlito, Caladea, Liberation | 20230309, 20200211, 2.1.5 | OFL-1.1 | Office's fonts' metrics (Calibri, Cambria, Arial, Times New Roman, Courier New) |
| Hunspell, Enchant, gspell | 1.7.2, 2.8.2, 1.14.0 | MPL/GPL/LGPL, LGPL-2.1+, LGPL-2.1+ | spell checking; Enchant's Hunspell provider compiled in, gspell without ICU |
| Geany, geany-plugins | 2.1, 2.1 | GPL-2.0-or-later | autotools |

## Order

    build machine:  meson; zlib, libffi, PCRE2 -> GLib's tools (glib-compile-resources, -schemas, mkenums, genmarshal)
    threaded (.cache/ports/dev-threads):
      zlib, libpng, FreeType, libxml2            (have: OSSYS_PORT_THREADS=1)
      Xau, xcb, X11, Xext, Xrender, Xfixes, Xi, Xrandr, Xcursor; pixman   (need threaded flavours: see below)
      PCRE2 -> libffi (ours) -> GLib -> fribidi -> HarfBuzz -> fontconfig -> cairo -> Pango -> ATK
      -> gdk-pixbuf -> libepoxy -> (atk-bridge stand-in) -> GTK -> Geany (+ plugins)

## Decisions

**Threads.** GLib needs threads (gthread is not optional: GTask's pool, the worker context for child
watches and Unix signals), so the whole stack is the threaded flavour (`ossys-cc -pthread`,
`.cache/ports/dev-threads`). WebAssembly cannot link an object compiled without atomics into a program
with shared memory, so every library a GTK program links must be built with `-pthread`, including the X
client libraries, which are unthreaded now (`.cache/ports/dev`). They need an `OSSYS_PORT_THREADS=1`
flavour, as zlib and libpng have: the change is to `xorgproto/x11.sh` and `x11-clients/xbuild.sh`
(the prefix, the pkg-config directory, the stamp's name) and to the recipes of the nine libraries GTK
links, plus pixman. libX11 stays `--disable-xthreads` (GDK 3 never calls `XInitThreads`).

**Function pointer casts.** GLib, GObject, GTK and Geany call functions through pointers of the wrong
type all the time: every `G_DEFINE_TYPE` class_init of one parameter is called as a `GClassInitFunc` of
two, signal handlers declared with fewer parameters than the signal passes, `g_list_foreach (l,
(GFunc) g_free, NULL)`. WebAssembly traps on each. The projects that built GLib for WebAssembly with
Emscripten either patch GLib's macros and call sites (a large patch set that must follow every release)
or link with Emscripten's `EMULATE_FUNCTION_POINTER_CASTS`, which is Binaryen's `--fpcast-emu`, the
pass behind our `OSSYS_CC_FPCAST=1`. We link every GTK program with `OSSYS_CC_FPCAST=1` and patch
nothing for it. What it does: every function in the table gets a thunk taking 16 64-bit integers and
returning one, and every indirect call converts its arguments to that and back. Its cost here is
measured in "Results" (size, and the start of a GTK program with and without it).

**Calls through libffi.** GObject's generic marshaller (`g_cclosure_marshal_generic`, used for every
signal declared without a C marshaller, which is most of GTK's and Geany's own) calls handlers through
libffi. OSSys's libffi for ctypes (`python-sci/ffi`) has the personality make the call from JavaScript
(`ossys.ffi_call`); that works for any signature, but leaves a JavaScript frame on the stack, which
Asyncify cannot unwind: a `fork` (g_spawn's fallback) or `longjmp` in a signal handler would be refused.
It also cannot work in a program linked with `--fpcast-emu`, whose table holds only the thunks. So GLib
gets a libffi of its own, `components/ossys-lgpl/ports/glib/ffi.c`, over the same header: under `--fpcast-emu` any
function can be called through one pointer type (16 `uint64_t` in, one out: an `i32` is widened
unsigned, an `f32` or `f64` passed by its bits, as the pass does), so `ffi_call` is plain C, with no
JavaScript and nothing from the personality. It is for programs linked with `OSSYS_CC_FPCAST=1` only
(it traps in any other: the pointer type does not match) and has no closures (GLib does not use them).
python-sci's libffi is unchanged and does not work outside python-sci's way of linking; this one does
not work without fpcast. Neither needed a change to the personality.

**Static, plugins compiled in.** Dynamic linking is ruled out three ways: `dlopen` is
refused while other threads run, and GLib starts threads (its worker, GTask's pool) before Geany's
plugin manager loads a plugin; a program linked against shared libraries at build time is not
supported, so GTK itself could not be shared; and `--fpcast-emu` rewrites one module's table, not a
table shared by several modules. So every library is static, GIO modules, GTK input methods and print
backends are not built as modules (built in, or left out), gdk-pixbuf's PNG loader is built in, and
Geany's plugins are compiled into the program: each plugin's objects are compiled with its entry points
renamed (`-Dgeany_load_module=geany_load_module_<plugin>`, and so on), and the program carries a small
table, generated by the recipe, of plugin names and their symbols, and its own `dlopen`, `dlsym`,
`dlerror` and `dlclose` over that table (taking the place of the C library's, which fail in a static
program). GModule's `dl` backend then works unchanged: `g_module_open ("<plugindir>/addons.so")` finds
"addons" in the table, `g_module_symbol` the renamed function. The plugin directory holds an empty
`.so` file per plugin, so that Geany's scan finds them, and Geany needs no patch for its loader.
`dlopen (NULL)` (GtkBuilder looks up handlers in the program) finds nothing; Geany connects its
handlers through its own table (`signallist.i`) and needs none.

**Asyncify.** A GTK program names `fork` (g_spawn's fallback) and `setjmp` (libpng's errors), so
`ossys-cc` instruments it with Asyncify. Kept at first, for correctness; measured in "Results".
GLib used `posix_spawn` (done by the kernel) only with no working directory, no closing of
descriptors and no automatic reaping: Geany's Build commands set a working directory, so they forked.
Since 22 Dec 2026 (ADR 0099) `glib/gspawn-posix-spawn.patch` has every spawn without a child setup
function go through `posix_spawn` (the working directory a `chdir` file action, the descriptors left
open closed by close actions, a child to be reaped automatically reaped by a child watch), and Geany
and Mousepad are linked with `GTK_SJLJ=1` (`link.sh`): `-ossys-sjlj`, no Asyncify, the libraries that
call setjmp in their sjlj flavours (`gdk-pixbuf-sjlj`, `cairo-sjlj`, `sjlj-libs`), so libpng's errors
are still errors the program is told of (`test/sjlj.c`), and Asyncify only on the functions at their
waits (`geany.freeze`, `mousepad.freeze`), so a suspended session freezes them there.

**No GL.** GTK 3 needs libepoxy to build; on X it uses GL only for GtkGLArea and to draw GL contexts.
libepoxy is built with its GLX dispatch (GTK's X11 code includes `epoxy/glx.h`) and finds no libGL at
run time (`dlopen` fails, `epoxy_has_glx` says no, GTK reports GL unsupported). Xossys has no GLX either.
`!Run` sets `GDK_GL=disable` so that nothing is tried.

**ATK without at-spi.** GTK 3.24's X11 backend requires `atk-bridge-2.0` (at-spi2-atk, which needs
D-Bus). It is given a stand-in: a header whose `atk_bridge_adaptor_init` does nothing and a `.pc` with no
library, written by the GTK recipe. GTK is unpatched; accessibility to screen readers is absent.

**Fonts.** GTK 3 on X draws text with Pango over cairo, FreeType and fontconfig (no Xft, no core
fonts). fontconfig is built with libxml2 (already a port), and reads a `fonts.conf` of ours naming the
fonts beside it (`<dir prefix="relative">`); its cache of the image's fonts is made at build time
by fontconfig built for OSSys (`fontconfig/cache.ts`), in `/usr/lib/fontconfig/cache`; only the user's own
fonts (`~/.local/share/fonts`) are cached at run time, under `$HOME/.cache/fontconfig`.
DejaVu Sans and DejaVu Sans Mono (regular and bold) are shipped, and the fonts made to Office's fonts' metrics,
so that a document keeps its lines and pages: Carlito, Caladea and Liberation Sans, Serif and Mono, which
`fonts.conf` gives for Calibri, Cambria, Arial and Helvetica, Times New Roman and Times, Courier New and Courier.

**Spelling.** Enchant 2 (`components/ossys-lgpl/ports/enchant`) with Hunspell (`../hunspell`) compiled into it, its
provider registered by the broker itself (a static program loads no modules), and the dictionaries in
`/usr/share/hunspell` (`../dictionaries`: SCOWL's en_GB and en_US). AbiWord, Geany's spellcheck plugin and
Claws Mail use Enchant; Mousepad's spell-checking plugin uses gspell (`../gspell`), whose language names are a
table of ours rather than ICU's. With LANG unset each takes British English.

**File dialogs.** A `GtkFileChooserDialog` that is to appear is OSSys's own file chooser (the base's ADR 0164; what it
does is in the base's `docs/ref/ports.md`, "GTK's file dialogs", and at the head of `gtkfilechooserossys.c`). The hooks
are `file-chooser.patch`: the dialog's `show` and `hide`, its delegate methods (`gtkfilechooserutils.c`: what is set is noted,
what is asked is answered from the user's choice), `gtk_dialog_run` (a dialog left visible is asked for again) and
`gtk_window_present_with_time` (there is no mapped window to bring forward). The dialog's visible flag and its grab are
as GTK's would be, so a modal one still blocks the program's windows. The program is told nothing has changed;
two ports changed all the same: Geany's tick for hidden files is marked `gtk-file-chooser-has`, and Mousepad lists every
encoding at once. `OSSYS_GTK_CHOOSER=gtk` brings GTK's dialogs back.

**Data.** GSettings schemas (GTK's file chooser asks for its own, and aborts without them) are compiled
at build time by the build machine's `glib-compile-schemas`; the backend is the built-in memory one
(`GSETTINGS_BACKEND=memory`: settings last as long as the program). No D-Bus, no GVfs (local files only),
no shared-mime-info database at first (GIO guesses no types, GTK's file chooser shows generic icons),
no translations (`nls` off everywhere). Icons: a trimmed Adwaita 3.38 (16 and 24 pixels and the
symbolic PNGs GTK's widgets use) and hicolor's `index.theme`; GTK's own resources carry its fallback
icons and the Adwaita theme's CSS.

**Build machine.** meson is not in the build environment: it is run from its pinned source tarball
(`.cache/meson/bin/meson` runs `meson.py`), and could be added to `scripts/setup-dev.sh` (`meson` 1.4 or later;
the Debian package or `pip install meson==1.12.1`). The cross file (`.cache/ports/gtk3-cross.ini`, written
by `gtk3/meson.sh`) names `ossys-cc` and `ossys-c++` with `-pthread`, the build machine's GLib tools,
and the build machine's own pkg-config confined to `dev-threads` (plus the `.pc` files the zlib and libpng
recipes do not install, written under `.cache/ports/gtk3-pc`). meson's configure checks link many
small programs: they are linked with `OSSYS_CC_NOPOLL=1`.

## What changed from the plan in the building

- **fpcast's parameter count.** GTK has a function of 17 parameters, and Binaryen's `--fpcast-emu` defaults
  to 16 ("max-func-params needs to be at least 17"). GTK programs are linked by `gtk3/link.sh` (`gtk_link`):
  ossys-c++ `-pthread` with `OSSYS_CC_FPCAST=17` (since 1 Dec 2026 a number above 1 is the pass's
  `max-func-params`; until then link.sh ran the passes itself, in ossys-cc's order, with the same result:
  fpcast, Asyncify if the program names fork, setjmp or longjmp, `-O1`, then the memory section).
  `GTK_FUNC_PARAMS` sets another number. glibtest stays at 16 (`OSSYS_CC_FPCAST=1`). libffi's call passes 16
  and the pass pads to 17.
- **meson** passes `-Wl,--start-group` for static archives, which wasm-ld does not know: the compilers the
  cross file names are wrappers (`.cache/ports/gtk3-cc`, `-c++`) that drop the group markers and add
  `-pthread`. Archive order does not matter to wasm-ld. pkg-config is a wrapper too, confined to
  dev-threads and always `--static` (meson otherwise leaves out a static library's own libraries, xcb under
  X11). Installs go through a scratch `--destdir` (fontconfig's `/etc`).
- Per-library fixes, in the recipes: Pango's `-Werror=unused-but-set-variable` takes in a newer clang warning
  on GLib's type macros (made a warning); gdk-pixbuf does not pass its built-in loader's libpng to the
  programs it builds of itself (given by `c_link_args`, and added to its `.pc`); GTK runs the build
  machine's gdbus-codegen (a second cross file names it); GTK's print backends are modules (patched out
  for a static GTK; `print-backends.patch` compiles the file and lpr backends into the library instead, found by
  name, the lpr one handing `lpr` a PDF titled with the job and naming its printer after the browser by
  `lpstat -d`: printing goes to the browser's own print, through the page).
- Geany: Scintilla takes `Sci::Position` (ptrdiff_t) to be `int` wherever it is 32 bits, and here it is
  `long`: a test of sizes becomes a test of types, and `RunStyles` is made for `ptrdiff_t` as well
  (`geany/scintilla-position.patch`); some Lexilla lexers name `atoi` without `<cstdlib>` (`-include
  cstdlib`); no desktop entry (msgfmt makes it).
- **The page** (`packages/desktop/src/live-canvas.ts`): a window that has the keyboard before its program asks
  for raw input (a new X window: the page gives it the keyboard as it opens) now hears `focus-in` when raw input
  is turned on. Before, Xossys never learnt that a new dialog had the keyboard, X's focus stayed on the
  window behind it (blocked by the dialog's modal grab), and the dialog took neither keys nor clicks.

## Results

**Stage 1, GLib** (`node components/ossys-lgpl/ports/glib/test/run.ts`, the whole stack in Node): PASS in 1.3 s. Signals
through the generic marshaller (int, double, int64, string, float, char, uint; boolean results, an
accumulator, `g_signal_emitv`), a closure invoked with doubles and int64, a thread pool, an async queue,
`g_thread_new`/`join`, the main loop with a timeout, an idle and a descriptor fed by a thread, GRegex, a key
file, GIO's files and enumerator, `g_list_foreach (l, (GFunc) g_free, NULL)`, and g_spawn by posix_spawn and
by fork (a working directory), with a child watch. The same program without fpcast traps ("function
signature mismatch") in its first GObject call.

**Stage 2, a GTK window** (`node components/ossys-lgpl/ports/gtk3/test/run.ts`, 7 ok; `tests/e2e/geany.spec.ts`, the
first test, in Chromium): drawn, typing into the entry, the button, the File menu as an override-redirect
popup holding the pointer, choosing New in it, Help ▸ About as a modal dialog that takes Return, and the
close tool (WM_DELETE_WINDOW). `gtk_init` takes 0.3 to 0.9 s and the first drawing 0.6 to 1.5 s in Node on a
loaded machine. In Chromium the window is up 2.5 s after the command (6.7 s on the first start of a
session, which compiles the program).

**Stage 3, Geany** (`tests/e2e/geany.spec.ts`, Chromium): started by a double-click on `!Geany` in
Apps ▸ Programming, its window is drawn 4.6 s after the double-click (first start of the session); typing
into the new document; File ▸ Save As through GTK's file chooser writes the file bash reads; File ▸ Open of a
C file shows it coloured by Scintilla's C lexer, with `main` in the symbol list; Build ▸ Compile (F8) runs
`clang -Wall -c "hello.c"` in its directory ("Compilation finished successfully") and the object is there.

**Stage 4, plugins** (same spec): two plugins named in `geany.conf` are loaded at start (Line Operations,
TreeBrowser), the Plugin Manager lists every plugin (each opened through the program's own dlopen; none
fails), and ticking Addons loads it. 36 plugins are compiled in: Geany's classbuilder, export, filebrowser,
htmlchars, saveactions and splitwindow, and geany-plugins' addons, autoclose, automark, codenav, commander,
defineformat, geanyctags, geanydoc, geanyextrasel, geanyinsertnum, geanymacro, geanyminiscript,
geanynumberedbookmarks, geanyprj, geanyvc, keyrecord, latex, lineoperations, lipsum, overview,
pairtaghighlighter, pohelper, pretty-printer, projectorganizer, sendmail, shiftcolumn, tableconvert,
treebrowser, vimode and xmlsnippets. Not one symbol of theirs collided once renamed. (9 Dec 2026:
geanymacro and geanynumberedbookmarks were taken out again, for their licence, GPL version 2 only, which
cannot be combined in one program with the plugins under version 3 or later; spellcheck had come in, so
35 are compiled in now.)

**Sizes.** gtkhello: 13.2 MB with neither pass, 13.75 MB with fpcast (+4%), 27.3 MB with fpcast and
Asyncify (7.2 MB gzipped): Asyncify doubles a GTK program. No difference in start-up could be told apart in
Node. Geany: 38.7 MB (Asyncify, fpcast, the 36 plugins). Its data is 4.2 MB (tags 2.3 MB, the Glade file
0.6 MB, filetype definitions 0.5 MB). The shared runtime is fonts 2.1 MB, icons 0.9 MB and schemas 12 KB.
Built: GLib 5.8 MB of static libraries, GTK 12.4 MB, HarfBuzz 3.1 MB, cairo 1.6 MB (nothing of them in the
image but what programs link).

**Asyncify** was kept at first: GLib's g_spawn forked for anything with a working directory or without
`G_SPAWN_LEAVE_DESCRIPTORS_OPEN` (Geany's Build), and libpng's errors longjmp. Without it the program
halves. Since 22 Dec 2026 Geany and Mousepad have none (above, "Asyncify"): Geany 20.0 MB (42.2 MB with
it; 6.8 MB served, 10.6), Mousepad 16.9 MB (35.9 MB; 5.9 served, 9.1), and a window drawn 0.3 to 0.5 s sooner on a first start
(`docs/perf-baseline.md`, "GTK starts, 22 Dec 2026"). AbiWord, Gnumeric, Claws Mail and HexChat keep
Asyncify until their recipes are changed the same way (each needs its own objects that call setjmp
compiled with `-ossys-sjlj`, and its own wait-path list).

**Build times** (4 jobs, a loaded machine): GLib about 3 min, GTK 31 min, the rest of the stack about 10 min,
Geany with its plugins about 8 min (each plugin is compiled twice).

## Left out

VTE (Geany's terminal tab: libvte is not ported; Build ▸ Execute uses `xterm -e`, which the image has),
translations, the at-spi bridge, D-Bus, GVfs, shared-mime-info (GIO guesses no content types), GL.
geany-plugins left out for what they need: debugger and scope (VTE), geanylua (Lua), geanypg (GPGME),
git-changebar and workbench (libgit2), geanygendoc (ctpl), geniuspaste and updatechecker (libsoup), markdown
and webhelper (WebKitGTK), lsp (json-glib and jsonrpc-glib).
