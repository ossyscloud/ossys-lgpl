// Makes fontconfig's cache for the image's fonts at build time (components/ossys-lgpl/ports/gtk3/runtime.sh, by
// cache.ts on the whole stack in Node), so that no GTK program scans the fonts at its start.
//
//   fc-cache <fonts.conf>
//
// The cache is in fontconfig's own format for the machine that reads it (wasm32: "le32d8"), so it is made
// by fontconfig built for OSSys, not by the build machine's. It is written to the first <cachedir> of the
// configuration. SOURCE_DATE_EPOCH=0 makes the directory's recorded time 0, which is what the image gives
// every directory (HTTPFS: mtime 0), so the cache is valid there whatever time the build made it at.
#include <fontconfig/fontconfig.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
  if (argc != 2) { fprintf(stderr, "usage: fc-cache <fonts.conf>\n"); return 2; }
  setenv("FONTCONFIG_FILE", argv[1], 1);
  setenv("SOURCE_DATE_EPOCH", "0", 1);
  FcConfig *config = FcInitLoadConfigAndFonts();
  if (!config) { fprintf(stderr, "fc-cache: no configuration\n"); return 1; }
  FcFontSet *fonts = FcConfigGetFonts(config, FcSetSystem);
  int n = fonts ? fonts->nfont : 0;
  printf("fc-cache: %d fonts\n", n);
  FcConfigDestroy(config);
  FcFini();
  return n > 0 ? 0 : 1;
}
