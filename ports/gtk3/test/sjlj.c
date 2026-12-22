// A GTK program's libraries linked as Geany and Mousepad are, without Asyncify (../link.sh, GTK_SJLJ=1), checked
// where that could go wrong (run by run.ts beside this file, before the X session):
//   - a corrupt PNG is an error the program is told of, by gdk-pixbuf and by cairo (libpng's longjmp, on
//     WebAssembly's exceptions), and the program goes on; a good one is read;
//   - g_spawn with a working directory, and a child reaped automatically, work with no fork (posix_spawn).
// Prints one line a check and "PASS" at the end.
#include <cairo.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <glib.h>
#include <stdio.h>
#include <string.h>

static int failed = 0;
#define CHECK(c, ...) do { if (!(c)) { failed = 1; printf("FAIL "); } else printf("ok "); printf(__VA_ARGS__); printf("\n"); } while (0)

int main(void) {
  GError *e = NULL;
  // A good PNG, written by cairo, and a copy with a byte of its image data changed (its CRC then fails: libpng's error).
  cairo_surface_t *made = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 4, 4);
  cairo_surface_write_to_png(made, "/tmp/good.png");
  cairo_surface_destroy(made);
  gchar *bytes = NULL; gsize size = 0;
  g_file_get_contents("/tmp/good.png", &bytes, &size, NULL);
  gchar *idat = NULL;
  for (gsize i = 0; bytes && !idat && i + 4 <= size; i++) if (memcmp(bytes + i, "IDAT", 4) == 0) idat = bytes + i;
  CHECK(idat && idat + 8 < bytes + size, "cairo wrote a PNG of %u bytes", (unsigned) size);
  if (idat) idat[6] ^= 0x55;
  g_file_set_contents("/tmp/bad.png", bytes, size, NULL);
  g_free(bytes);

  GdkPixbuf *p = gdk_pixbuf_new_from_file("/tmp/good.png", &e);
  CHECK(p && gdk_pixbuf_get_width(p) == 4, "gdk-pixbuf reads a good PNG%s%s", e ? ": " : "", e ? e->message : "");
  g_clear_object(&p); g_clear_error(&e);
  p = gdk_pixbuf_new_from_file("/tmp/bad.png", &e);
  CHECK(!p && e, "gdk-pixbuf: a corrupt PNG is an error: %s", e ? e->message : "(none)");
  g_clear_object(&p); g_clear_error(&e);

  cairo_surface_t *s = cairo_image_surface_create_from_png("/tmp/good.png");
  CHECK(cairo_surface_status(s) == CAIRO_STATUS_SUCCESS && cairo_image_surface_get_width(s) == 4, "cairo reads a good PNG");
  cairo_surface_destroy(s);
  s = cairo_image_surface_create_from_png("/tmp/bad.png");
  CHECK(cairo_surface_status(s) != CAIRO_STATUS_SUCCESS, "cairo: a corrupt PNG is an error: %s", cairo_status_to_string(cairo_surface_status(s)));
  cairo_surface_destroy(s);

  gchar *out = NULL; gint status = -1;
  gchar *pwd[] = { "pwd", NULL };
  CHECK(g_spawn_sync("/tmp", pwd, NULL, G_SPAWN_SEARCH_PATH, NULL, NULL, &out, NULL, &status, &e) && out && strcmp(out, "/tmp\n") == 0,
    "g_spawn in a working directory: %s", e ? e->message : out ? g_strchomp(out) : "?");
  g_free(out); g_clear_error(&e);
  GPid pid = 0;
  gchar *echo[] = { "echo", "reaped", NULL };
  CHECK(g_spawn_async("/tmp", echo, NULL, G_SPAWN_SEARCH_PATH, NULL, NULL, &pid, &e) && pid > 0, "g_spawn_async, reaped by GLib: %s",
    e ? e->message : "started");
  g_clear_error(&e);
  for (int i = 0; i < 50; i++) g_main_context_iteration(NULL, FALSE), g_usleep(10000);

  printf("%s\n", failed ? "FAILED" : "PASS");
  return failed;
}
