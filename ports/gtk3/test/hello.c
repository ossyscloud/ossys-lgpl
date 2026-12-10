// A GTK 3 program on the X server on the desktop (components/ossys-lgpl/ports/gtk3/NOTES.md, stage 2): a window with a
// menu bar (File: New, Quit; Help: About), a text entry, a button and a label. It says on its standard
// output where its widgets are (so a test can press them) and what the user did, and traces the menu's
// presses, showing and hiding (Help, About is a modal dialog, which reports the key that closes it). Built by
// components/ossys-lgpl/ports/gtk3/test/build.sh with fpcast (../link.sh), as every GTK program is; /bin/posix/gtkhello
// in the image. Run by test/run.ts (the whole stack in Node) and tests/e2e/geany.spec.ts (the browser).
// With --print it opens GTK's print dialog once drawn (File, Print... does too), the job "GTK hello", one page;
// "print <result>" says how it ended.
#include <gtk/gtk.h>
#include <stdio.h>
#include <string.h>

static GtkWidget *window, *entry, *button, *label, *file_item, *help_item, *bar, *linkbtn;
static int clicks;
static gint64 started;

static void say(const char *fmt, ...) G_GNUC_PRINTF(1, 2);
static void say(const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  vprintf(fmt, ap);
  va_end(ap);
  putchar('\n');
  fflush(stdout);
}

static void clicked(GtkButton *b) { // (fewer parameters than the signal passes)
  char text[96];
  clicks++;
  g_snprintf(text, sizeof text, "Pressed %d: %s", clicks, gtk_entry_get_text(GTK_ENTRY(entry)));
  gtk_label_set_text(GTK_LABEL(label), text);
  say("clicked %d %s", clicks, gtk_entry_get_text(GTK_ENTRY(entry)));
  (void)b;
}
static void activated(GtkEntry *e, gpointer data) { say("activate %s", gtk_entry_get_text(e)); (void)data; }
static void chosen(GtkMenuItem *item, gpointer name) { say("menu %s", (const char *)name); (void)item; }
static void quit(GtkMenuItem *item, gpointer data) { say("menu Quit"); gtk_widget_destroy(window); (void)item; (void)data; }
static gboolean about_key(GtkWidget *w, GdkEventKey *e) { say("about key %s", gdk_keyval_name(e->keyval)); (void)w; return FALSE; }
static void about(GtkMenuItem *item, gpointer data) {
  say("menu About");
  GtkWidget *d = gtk_message_dialog_new(GTK_WINDOW(window), GTK_DIALOG_MODAL, GTK_MESSAGE_INFO, GTK_BUTTONS_OK, "GTK %d.%d.%d on OSSys",
    gtk_get_major_version(), gtk_get_minor_version(), gtk_get_micro_version());
  gtk_window_set_title(GTK_WINDOW(d), "About hello");
  g_signal_connect(d, "key-press-event", G_CALLBACK(about_key), NULL);
  gtk_dialog_run(GTK_DIALOG(d));
  gtk_widget_destroy(d);
  say("about closed");
  (void)item; (void)data;
}
static void draw_page(GtkPrintOperation *op, GtkPrintContext *context, gint n, gpointer data) {
  cairo_t *cr = gtk_print_context_get_cairo_context(context);
  cairo_select_font_face(cr, "DejaVu Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL);
  cairo_set_font_size(cr, 24);
  cairo_move_to(cr, 72, 72);
  cairo_show_text(cr, "Printed from GTK hello");
  (void)op; (void)n; (void)data;
}
static gboolean print(gpointer data) {
  GtkPrintOperation *op = gtk_print_operation_new();
  gtk_print_operation_set_job_name(op, "GTK hello");
  gtk_print_operation_set_n_pages(op, 1);
  g_signal_connect(op, "draw-page", G_CALLBACK(draw_page), NULL);
  say("print dialog");
  GError *error = NULL;
  GtkPrintOperationResult r = gtk_print_operation_run(op, GTK_PRINT_OPERATION_ACTION_PRINT_DIALOG, GTK_WINDOW(window), &error);
  say("print %s", r == GTK_PRINT_OPERATION_RESULT_APPLY ? "applied" : r == GTK_PRINT_OPERATION_RESULT_CANCEL ? "cancelled"
    : r == GTK_PRINT_OPERATION_RESULT_ERROR ? (error ? error->message : "error") : "in progress");
  g_clear_error(&error);
  g_object_unref(op);
  (void)data;
  return G_SOURCE_REMOVE;
}
static void print_chosen(GtkMenuItem *item, gpointer data) { print(NULL); (void)item; (void)data; }
static gboolean print_at_start;
static void gone(GtkWidget *w) { say("bye"); gtk_main_quit(); (void)w; }
static void menu_shown(GtkWidget *menu, gpointer name) { say("shown %s", (const char *)name); (void)menu; }
static void menu_hidden(GtkWidget *menu, gpointer name) { say("hidden %s", (const char *)name); (void)menu; }
static void item_selected(GtkMenuItem *item, gpointer name) { say("selected %s", (const char *)name); (void)item; }
static gboolean grab_broken(GtkWidget *w, GdkEvent *e, gpointer name) { say("grab-broken %s", (const char *)name); (void)w; (void)e; return FALSE; }
static gboolean pressed(GtkWidget *w, GdkEventButton *e, gpointer name) { say("press %s %d at %.0f,%.0f", (const char *)name, e->button, e->x, e->y); (void)w; return FALSE; }

/** A widget's place in the window's contents, for the test to press: "@ name x y width height". */
static void place(const char *name, GtkWidget *w) {
  int x = 0, y = 0;
  GtkAllocation a;
  gtk_widget_get_allocation(w, &a);
  gtk_widget_translate_coordinates(w, window, 0, 0, &x, &y);
  say("@ %s %d %d %d %d", name, x, y, a.width, a.height);
}
static gboolean first_draw(GtkWidget *w, cairo_t *cr, gpointer data) {
  static gboolean done;
  if (!done) {
    done = TRUE;
    say("drawn after %" G_GINT64_FORMAT " ms", (g_get_monotonic_time() - started) / 1000);
    place("entry", entry);
    place("button", button);
    place("file", file_item);
    place("help", help_item);
    place("label", label);
    place("link", linkbtn);
    say("ready");
    if (print_at_start) g_idle_add(print, NULL);
  }
  (void)w; (void)cr; (void)data;
  return FALSE;
}

static GtkWidget *item(GtkWidget *menu, const char *text, GCallback cb, gpointer data) {
  GtkWidget *i = gtk_menu_item_new_with_mnemonic(text);
  g_signal_connect(i, "activate", cb, data);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), i);
  return i;
}

int main(int argc, char **argv) {
  started = g_get_monotonic_time();
  gtk_init(&argc, &argv);
  print_at_start = argc > 1 && !strcmp(argv[1], "--print");
  say("gtk_init after %" G_GINT64_FORMAT " ms", (g_get_monotonic_time() - started) / 1000);
  window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(window), "GTK hello");
  gtk_window_set_default_size(GTK_WINDOW(window), 360, 200);
  g_signal_connect(window, "destroy", G_CALLBACK(gone), NULL);
  GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
  gtk_container_add(GTK_CONTAINER(window), box);

  bar = gtk_menu_bar_new();
  GtkWidget *file = gtk_menu_new(), *help = gtk_menu_new();
  item(file, "_New", G_CALLBACK(chosen), "New");
  item(file, "_Print...", G_CALLBACK(print_chosen), NULL);
  item(file, "_Quit", G_CALLBACK(quit), NULL);
  item(help, "_About", G_CALLBACK(about), NULL);
  g_signal_connect(file, "show", G_CALLBACK(menu_shown), "File");
  g_signal_connect(file, "hide", G_CALLBACK(menu_hidden), "File");
  g_signal_connect(file, "grab-broken-event", G_CALLBACK(grab_broken), "File");
  file_item = gtk_menu_item_new_with_mnemonic("_File");
  gtk_menu_item_set_submenu(GTK_MENU_ITEM(file_item), file);
  g_signal_connect(file_item, "select", G_CALLBACK(item_selected), "File");
  g_signal_connect(file_item, "button-press-event", G_CALLBACK(pressed), "File");
  help_item = gtk_menu_item_new_with_mnemonic("_Help");
  gtk_menu_item_set_submenu(GTK_MENU_ITEM(help_item), help);
  gtk_menu_shell_append(GTK_MENU_SHELL(bar), file_item);
  gtk_menu_shell_append(GTK_MENU_SHELL(bar), help_item);
  gtk_box_pack_start(GTK_BOX(box), bar, FALSE, FALSE, 0);
  g_signal_connect(bar, "button-press-event", G_CALLBACK(pressed), "bar");

  entry = gtk_entry_new();
  gtk_entry_set_placeholder_text(GTK_ENTRY(entry), "Type here");
  g_signal_connect(entry, "activate", G_CALLBACK(activated), NULL);
  gtk_box_pack_start(GTK_BOX(box), entry, FALSE, FALSE, 0);
  button = gtk_button_new_with_label("Press me");
  g_signal_connect(button, "clicked", G_CALLBACK(clicked), NULL);
  gtk_box_pack_start(GTK_BOX(box), button, FALSE, FALSE, 0);
  linkbtn = gtk_link_button_new_with_label("http://localhost/", "A link");
  gtk_box_pack_start(GTK_BOX(box), linkbtn, FALSE, FALSE, 0);
  label = gtk_label_new("Not pressed yet");
  gtk_box_pack_start(GTK_BOX(box), label, TRUE, TRUE, 0);
  gtk_container_set_border_width(GTK_CONTAINER(box), 0);
  g_signal_connect_after(window, "draw", G_CALLBACK(first_draw), NULL);
  gtk_widget_show_all(window);
  gtk_main();
  return 0;
}
