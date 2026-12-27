# Takes out of a C++ binding's meson.build (pangomm's, atkmm's, gtkmm's tools/extra_defs_gen or codegen/extradefs)
# the programs that write the binding's definitions: maintainers' tools, run on the machine that builds, which
# needs a library of glibmm's that is not built here. What else the file sets (the m4 files it installs) stays.
#   python3 -I no-defs-tool.py <meson.build>
import re, sys

path = sys.argv[1]
text = open(path).read()
start = text.index("glibmm_generate_extra_defs_dep = cpp_compiler.find_library(")
close = re.compile(r"^\)\n", re.M)
end = text.index("endif\n", start) + len("endif\n")
text = text[:start] + text[end:]
# (Each program it makes: gtkmm's has two, one for GDK's types and one for GTK's.)
while (exe := text.find("executable(")) >= 0:
    text = text[:exe] + text[close.search(text, exe).end():]
open(path, "w").write(text)
