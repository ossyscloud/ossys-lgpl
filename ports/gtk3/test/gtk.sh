# GTK 3 on the X server on the desktop (components/ossys-lgpl/ports/gtk3/NOTES.md, stage 2), run in bash inside OSSys by
# run.ts beside this file, which plays the page and the user meanwhile. "ok ..." and "FAIL ..." lines are
# checks; "@@ <step> ..." lines tell run.ts where things are, and it answers by making /tmp/go.<step>; the
# last line is "gtk.sh: finished".
export PATH=/bin:/usr/bin DISPLAY=:0 GDK_GL=disable GSETTINGS_BACKEND=memory HOME=/tmp
ok() { echo "ok $*"; }
fail() { echo "FAIL $*"; }
step() { echo "@@ $*"; local i; for i in $(seq 600); do [ -e "/tmp/go.$1" ] && return 0; sleep 0.1; done; fail "run.ts did not answer step $1"; }
said() { local i; for i in $(seq "${2:-100}"); do grep -q "$1" /tmp/gtk.out && return 0; sleep 0.2; done; return 1; }
where() { sed -n "s/^@ $1 \(.*\)$/\1/p" /tmp/gtk.out; }

rm -f /tmp/.X0-lock /tmp/.X11-unix/X0
t0=$(date +%s%N)
XSTART_SERVER_ARGS="-screen 1280x800 -idle 2" xstart /bin/gtkhello > /tmp/gtk.out 2> /tmp/gtk.err &
xs=$!
if said "^ready" 900; then
  ok "the GTK window was drawn ($(( ($(date +%s%N) - t0) / 1000000 )) ms from xstart; $(grep -h 'after' /tmp/gtk.out | tr '\n' ' '))"
else
  fail "the GTK window was not drawn"; echo "--- out"; cat /tmp/gtk.out; echo "--- err"; head -40 /tmp/gtk.err; cat /tmp/Xossys.0.log | head -20
  echo "gtk.sh: finished"; exit 1
fi
step 1 "entry $(where entry) button $(where button) file $(where file) label $(where label)"
said "^clicked 1 hello" && ok "typing into the entry and pressing the button reached the program" || fail "no click: $(cat /tmp/gtk.out | tail -5)"
step 2 "file $(where file)"
said "^shown File" && ok "pressing File opened its menu" || fail "the File menu did not open"
step 3 "menu"
said "^menu New" && ok "choosing New in the menu reached the program" || fail "New was not chosen: $(tail -3 /tmp/gtk.out)"
step 4 "help $(where help)"
said "^about closed" && ok "Help, About: the dialog took a key and closed" || fail "the About dialog did not close: $(tail -4 /tmp/gtk.out)"
step 5 "close"
said "^bye" && ok "the close tool closed the window (WM_DELETE_WINDOW)" || fail "the window did not close"
for i in $(seq 600); do kill -0 $xs 2> /dev/null || break; sleep 0.1; done
kill -0 $xs 2> /dev/null && fail "the server did not end when idle" || ok "the server ended once idle"
echo "--- the program"; head -30 /tmp/gtk.out
echo "--- what it said on its error output"; head -20 /tmp/gtk.err
echo "gtk.sh: finished"
