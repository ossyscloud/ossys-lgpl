// GLib on OSSys (components/ossys-lgpl/ports/gtk3/NOTES.md, stage 1): the main loop with a timeout and a descriptor
// source, a GObject with properties and signals (handlers called through GObject's generic marshaller, so
// through OSSys's libffi, components/ossys-lgpl/ports/glib/ffi.c), closures, threads, GRegex, GIO's files, a key
// file, and g_spawn without and with a working directory (both by posix_spawn since gspawn-posix-spawn.patch). Linked with
// OSSYS_CC_FPCAST=1, as every GTK program is: it also calls functions through pointers of the wrong type,
// as GLib's users do. Built by components/ossys-lgpl/ports/glib/test/build.sh; run by run.ts beside it. Ends "PASS".
#include <gio/gio.h>
#include <glib-unix.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <sys/wait.h>
#include <unistd.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; g_print("FAIL %s:%d: ", __FILE__, __LINE__); g_print(__VA_ARGS__); g_print("\n"); } } while (0)

// ---- A GObject: a property and two signals, both declared without a C marshaller.
typedef struct { GObject parent; int count; } TestObj;
typedef struct { GObjectClass parent; } TestObjClass;
G_DEFINE_TYPE(TestObj, test_obj, G_TYPE_OBJECT)
enum { PROP_0, PROP_COUNT };
enum { POKE, CHANGED, N_SIGNALS };
static guint signals[N_SIGNALS];

static void test_obj_set_property(GObject *o, guint id, const GValue *v, GParamSpec *p) {
  if (id == PROP_COUNT) ((TestObj *)o)->count = g_value_get_int(v);
  else G_OBJECT_WARN_INVALID_PROPERTY_ID(o, id, p);
}
static void test_obj_get_property(GObject *o, guint id, GValue *v, GParamSpec *p) {
  if (id == PROP_COUNT) g_value_set_int(v, ((TestObj *)o)->count);
  else G_OBJECT_WARN_INVALID_PROPERTY_ID(o, id, p);
}
// (A class_init of one parameter, called as GClassInitFunc of two: what --fpcast-emu is for.)
static void test_obj_class_init(TestObjClass *k) {
  GObjectClass *oc = G_OBJECT_CLASS(k);
  oc->set_property = test_obj_set_property;
  oc->get_property = test_obj_get_property;
  g_object_class_install_property(oc, PROP_COUNT, g_param_spec_int("count", NULL, NULL, 0, 1000, 0, G_PARAM_READWRITE));
  // poke (gint, gdouble, gint64, const gchar *, gfloat) -> gboolean: the generic marshaller, through libffi.
  signals[POKE] = g_signal_new("poke", G_TYPE_FROM_CLASS(k), G_SIGNAL_RUN_LAST, 0, g_signal_accumulator_true_handled, NULL,
    NULL, G_TYPE_BOOLEAN, 5, G_TYPE_INT, G_TYPE_DOUBLE, G_TYPE_INT64, G_TYPE_STRING, G_TYPE_FLOAT);
  // changed (guint, gchar) -> void, also generic.
  signals[CHANGED] = g_signal_new("changed", G_TYPE_FROM_CLASS(k), G_SIGNAL_RUN_FIRST, 0, NULL, NULL, NULL, G_TYPE_NONE, 2,
    G_TYPE_UINT, G_TYPE_CHAR);
}
static void test_obj_init(TestObj *o) { o->count = 0; }

static GString *heard;
static gboolean on_poke(TestObj *o, gint i, gdouble d, gint64 big, const gchar *s, gfloat f, gpointer data) {
  g_string_append_printf(heard, "poke(%d,%.2f,%" G_GINT64_FORMAT ",%s,%.1f,%s);", i, d, big, s, f, (char *)data);
  o->count++;
  return i > 5; // handled: stops the emission
}
static gboolean on_poke_second(TestObj *o, gint i) { // (fewer parameters than the signal passes)
  g_string_append_printf(heard, "second(%d);", i);
  (void)o;
  return FALSE;
}
static void on_changed(TestObj *o, guint u, gchar c, gpointer data) {
  g_string_append_printf(heard, "changed(%u,%c,%d);", u, c, GPOINTER_TO_INT(data));
  (void)o;
}
static void on_notify(GObject *o, GParamSpec *p) { g_string_append_printf(heard, "notify(%s=%d);", p->name, ((TestObj *)o)->count); }

static gdouble closure_cb(gdouble a, gint64 b, gfloat c, gpointer data) { return a + (gdouble)b + c + GPOINTER_TO_INT(data); }
static void closure_gone(gpointer data, GClosure *c) { (void)c; *(int *)data = 1; }

static int closure_freed;

static void test_gobject(void) {
  heard = g_string_new("");
  TestObj *o = g_object_new(test_obj_get_type(), "count", 3, NULL);
  CHECK(o->count == 3, "count %d", o->count);
  g_signal_connect(o, "poke", G_CALLBACK(on_poke), "first");
  g_signal_connect(o, "poke", G_CALLBACK(on_poke_second), NULL);
  g_signal_connect(o, "changed", G_CALLBACK(on_changed), GINT_TO_POINTER(42));
  g_signal_connect(o, "notify::count", G_CALLBACK(on_notify), NULL);
  gboolean handled = FALSE;
  g_signal_emit(o, signals[POKE], 0, 2, 1.5, G_GINT64_CONSTANT(1) << 40, "x", 2.5f, &handled);
  CHECK(!handled, "poke 2 handled");
  g_signal_emit(o, signals[POKE], 0, 7, -0.25, G_GINT64_CONSTANT(-5), "y", 0.5f, &handled);
  CHECK(handled, "poke 7 not handled");
  g_signal_emit(o, signals[CHANGED], 0, 4000000000u, 'q');
  // The array form (g_signal_emitv), as GTK's own emissions by name do.
  GValue args[3] = { G_VALUE_INIT, G_VALUE_INIT, G_VALUE_INIT };
  g_value_init(&args[0], test_obj_get_type()); g_value_set_object(&args[0], o);
  g_value_init(&args[1], G_TYPE_UINT); g_value_set_uint(&args[1], 9);
  g_value_init(&args[2], G_TYPE_CHAR); g_value_set_schar(&args[2], 'z');
  g_signal_emitv(args, signals[CHANGED], 0, NULL);
  for (int i = 0; i < 3; i++) g_value_unset(&args[i]);
  g_object_set(o, "count", 11, NULL);
  const char *want = "poke(2,1.50,1099511627776,x,2.5,first);second(2);poke(7,-0.25,-5,y,0.5,first);"
                     "changed(4000000000,q,42);changed(9,z,42);notify(count=11);";
  CHECK(strcmp(heard->str, want) == 0, "signals heard: %s", heard->str);
  // A closure with the generic marshaller, invoked directly: doubles, a 64-bit integer, a float.
  GClosure *c = g_cclosure_new(G_CALLBACK(closure_cb), GINT_TO_POINTER(100), NULL);
  g_closure_add_finalize_notifier(c, &closure_freed, closure_gone);
  g_closure_set_marshal(c, g_cclosure_marshal_generic);
  g_closure_ref(c); g_closure_sink(c);
  GValue ret = G_VALUE_INIT, in[3] = { G_VALUE_INIT, G_VALUE_INIT, G_VALUE_INIT };
  g_value_init(&ret, G_TYPE_DOUBLE);
  g_value_init(&in[0], G_TYPE_DOUBLE); g_value_set_double(&in[0], 0.5);
  g_value_init(&in[1], G_TYPE_INT64); g_value_set_int64(&in[1], 1000000);
  g_value_init(&in[2], G_TYPE_FLOAT); g_value_set_float(&in[2], 0.25f);
  g_closure_invoke(c, &ret, 3, in, NULL);
  CHECK(g_value_get_double(&ret) == 1000100.75, "closure gave %f", g_value_get_double(&ret));
  g_closure_unref(c);
  CHECK(closure_freed, "closure not finalised");
  g_object_unref(o);
  g_string_free(heard, TRUE);
}

// ---- Threads: a pool, a thread of our own, an async queue, a mutex and a condition.
static GMutex lock;
static GCond done;
static int finished;
static gint64 total;
static void work(gpointer item, gpointer data) {
  gint64 n = GPOINTER_TO_INT(item), s = 0;
  for (gint64 i = 1; i <= n; i++) s += i;
  g_mutex_lock(&lock);
  total += s;
  finished++;
  g_cond_signal(&done);
  g_mutex_unlock(&lock);
  (void)data;
}
static gpointer summer(gpointer q) {
  int sum = 0;
  for (int v; (v = GPOINTER_TO_INT(g_async_queue_pop(q))) != -1;) sum += v;
  return GINT_TO_POINTER(sum);
}
static void test_threads(void) {
  GError *e = NULL;
  GThreadPool *pool = g_thread_pool_new(work, NULL, 4, FALSE, &e);
  CHECK(pool && !e, "thread pool: %s", e ? e->message : "?");
  for (int n = 1000; n <= 8000; n += 1000) g_thread_pool_push(pool, GINT_TO_POINTER(n), NULL);
  g_mutex_lock(&lock);
  gint64 until = g_get_monotonic_time() + 20 * G_TIME_SPAN_SECOND;
  while (finished < 8 && g_cond_wait_until(&done, &lock, until)) {}
  g_mutex_unlock(&lock);
  g_thread_pool_free(pool, FALSE, TRUE);
  gint64 want = 0;
  for (gint64 n = 1000; n <= 8000; n += 1000) want += n * (n + 1) / 2;
  CHECK(finished == 8 && total == want, "pool: %d done, total %" G_GINT64_FORMAT, finished, total);
  GAsyncQueue *q = g_async_queue_new();
  GThread *t = g_thread_new("summer", summer, q);
  for (int v = 1; v <= 4; v++) { g_async_queue_push(q, GINT_TO_POINTER(v)); g_usleep(2000); }
  g_async_queue_push(q, GINT_TO_POINTER(-1));
  CHECK(GPOINTER_TO_INT(g_thread_join(t)) == 10, "thread join");
  g_async_queue_unref(q);
}

// ---- The main loop: a timeout, a descriptor source fed by a thread, an idle.
static int ticks, idles;
static GString *piped;
static GMainLoop *loop;
static gboolean tick(gpointer data) { ticks++; (void)data; return ticks < 5; }
static gboolean idle_once(gpointer data) { idles++; (void)data; return G_SOURCE_REMOVE; }
static gboolean readable(gint fd, GIOCondition cond, gpointer data) {
  char buf[64];
  if (cond & G_IO_IN) {
    ssize_t n = read(fd, buf, sizeof buf);
    if (n > 0) { g_string_append_len(piped, buf, n); return G_SOURCE_CONTINUE; }
  }
  g_main_loop_quit(loop); // (the writer has closed its end)
  (void)data;
  return G_SOURCE_REMOVE;
}
static gpointer writer(gpointer data) {
  int fd = GPOINTER_TO_INT(data);
  for (int i = 0; i < 3; i++) { g_usleep(30000); char m[8]; int n = g_snprintf(m, sizeof m, "m%d;", i); (void)!write(fd, m, n); }
  g_usleep(150000); // (after the timeouts)
  close(fd);
  return NULL;
}
static void test_main_loop(void) {
  int fds[2];
  GError *e = NULL;
  CHECK(g_unix_open_pipe(fds, O_CLOEXEC, &e), "pipe: %s", e ? e->message : "?");
  piped = g_string_new("");
  loop = g_main_loop_new(NULL, FALSE);
  g_timeout_add(20, tick, NULL);
  g_idle_add(idle_once, NULL);
  g_unix_fd_add(fds[0], G_IO_IN | G_IO_HUP, readable, NULL);
  GThread *w = g_thread_new("writer", writer, GINT_TO_POINTER(fds[1]));
  gint64 t0 = g_get_monotonic_time();
  g_main_loop_run(loop);
  gint64 ms = (g_get_monotonic_time() - t0) / 1000;
  g_thread_join(w);
  close(fds[0]);
  CHECK(ticks == 5 && idles == 1 && strcmp(piped->str, "m0;m1;m2;") == 0, "loop: %d ticks, %d idles, read %s", ticks, idles, piped->str);
  CHECK(ms >= 150 && ms < 5000, "loop ran %" G_GINT64_FORMAT " ms", ms);
  g_main_loop_unref(loop);
  g_string_free(piped, TRUE);
}

// ---- GRegex, a key file, GIO's files, and calls through pointers of the wrong type.
static void test_misc(void) {
  GError *e = NULL;
  GRegex *re = g_regex_new("(\\w+)@(\\w+)\\.com", G_REGEX_OPTIMIZE, 0, &e);
  CHECK(re, "regex: %s", e ? e->message : "?");
  gchar *r = g_regex_replace(re, "mail ann@example.com or bob@test.com", -1, 0, "\\2:\\1", 0, &e);
  CHECK(r && strcmp(r, "mail example:ann or test:bob") == 0, "replace: %s", r);
  g_free(r);
  GMatchInfo *mi;
  CHECK(g_regex_match(re, "x zed@q.com", 0, &mi) && g_match_info_get_match_count(mi) == 3, "match");
  gchar *who = g_match_info_fetch(mi, 1);
  CHECK(strcmp(who, "zed") == 0, "fetch %s", who);
  g_free(who); g_match_info_free(mi); g_regex_unref(re);

  GKeyFile *k = g_key_file_new();
  CHECK(g_key_file_load_from_data(k, "[build]\ncompile=clang -c \"%f\"\nlevel=3\n", -1, 0, &e), "key file");
  gchar *cmd = g_key_file_get_string(k, "build", "compile", NULL);
  CHECK(cmd && strcmp(cmd, "clang -c \"%f\"") == 0 && g_key_file_get_integer(k, "build", "level", NULL) == 3, "key file values");
  g_free(cmd); g_key_file_free(k);

  CHECK(g_file_set_contents("/tmp/glibtest.txt", "hello, gio\n", -1, &e), "set contents: %s", e ? e->message : "?");
  GFile *f = g_file_new_for_path("/tmp/glibtest.txt");
  char *data = NULL; gsize len = 0;
  CHECK(g_file_load_contents(f, NULL, &data, &len, NULL, &e) && len == 11 && memcmp(data, "hello, gio\n", 11) == 0, "load contents");
  g_free(data);
  GFileInfo *info = g_file_query_info(f, G_FILE_ATTRIBUTE_STANDARD_SIZE "," G_FILE_ATTRIBUTE_STANDARD_TYPE, 0, NULL, &e);
  CHECK(info && g_file_info_get_size(info) == 11 && g_file_info_get_file_type(info) == G_FILE_TYPE_REGULAR, "query info");
  g_clear_object(&info);
  GFile *dir = g_file_new_for_path("/tmp");
  GFileEnumerator *en = g_file_enumerate_children(dir, G_FILE_ATTRIBUTE_STANDARD_NAME, 0, NULL, &e);
  gboolean seen = FALSE;
  for (GFileInfo *i; en && (i = g_file_enumerator_next_file(en, NULL, NULL)); g_object_unref(i))
    if (strcmp(g_file_info_get_name(i), "glibtest.txt") == 0) seen = TRUE;
  CHECK(seen, "enumerate /tmp");
  g_clear_object(&en); g_object_unref(dir); g_object_unref(f);

  // (g_free takes one argument; GFunc passes two.)
  GList *l = NULL;
  for (int i = 0; i < 4; i++) l = g_list_prepend(l, g_strdup_printf("item %d", i));
  g_list_foreach(l, (GFunc)g_free, NULL);
  g_list_free(l);
  GPtrArray *a = g_ptr_array_new_with_free_func(g_free);
  g_ptr_array_add(a, g_strdup("b")); g_ptr_array_add(a, g_strdup("a"));
  g_ptr_array_sort(a, (GCompareFunc)g_strcmp0); // (compares the slots' addresses as strings: only that it runs)
  g_ptr_array_unref(a);
}

// ---- g_spawn: with no working directory and with one (both posix_spawn, gspawn-posix-spawn.patch; GLib forked for the
// second before), and a child watch.
static int watched_status = -1;
static void child_gone(GPid pid, gint status, gpointer data) { watched_status = status; g_spawn_close_pid(pid); g_main_loop_quit(data); }
static void test_spawn(void) {
  GError *e = NULL;
  gchar *out = NULL; gint status = -1;
  gchar *argv1[] = { "echo", "spawned", NULL };
  CHECK(g_spawn_sync(NULL, argv1, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_LEAVE_DESCRIPTORS_OPEN, NULL, NULL, &out, NULL, &status, &e),
    "spawn (posix_spawn): %s", e ? e->message : "?");
  CHECK(out && strcmp(out, "spawned\n") == 0 && g_spawn_check_wait_status(status, NULL), "spawn output %s", out);
  g_free(out); g_clear_error(&e);
  gchar *argv2[] = { "pwd", NULL };
  CHECK(g_spawn_sync("/tmp", argv2, NULL, G_SPAWN_SEARCH_PATH, NULL, NULL, &out, NULL, &status, &e),
    "spawn (working directory): %s", e ? e->message : "?");
  CHECK(out && strcmp(out, "/tmp\n") == 0, "pwd output %s", out);
  g_free(out); g_clear_error(&e);
  GPid pid;
  gchar *argv3[] = { "sh", "-c", "exit 3", NULL };
  CHECK(g_spawn_async("/tmp", argv3, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_DO_NOT_REAP_CHILD, NULL, NULL, &pid, &e),
    "spawn async: %s", e ? e->message : "?");
  GMainLoop *l = g_main_loop_new(NULL, FALSE);
  g_child_watch_add(pid, child_gone, l);
  g_main_loop_run(l);
  g_main_loop_unref(l);
  CHECK(WIFEXITED(watched_status) && WEXITSTATUS(watched_status) == 3, "child watch status %d", watched_status);
  // As GTK's lpr back end spawns lpr: the job on a pipe to the child's standard input, descriptors not left open. The
  // child must see the end of its input when this end is closed (no copy of the write end left in it), and must not
  // be given a descriptor of this process's that is not close-on-exec (40 here).
  int spare[2];
  CHECK(pipe(spare) == 0 && dup2(spare[1], 40) == 40, "a descriptor to leak");
  gint in = -1, outfd = -1;
  gchar *argv4[] = { "sh", "-c", "cat; ls /proc/self/fd >&2", NULL };
  gint errfd = -1;
  CHECK(g_spawn_async_with_pipes(NULL, argv4, NULL, G_SPAWN_SEARCH_PATH | G_SPAWN_DO_NOT_REAP_CHILD, NULL, NULL, &pid, &in, &outfd, &errfd, &e),
    "spawn with pipes: %s", e ? e->message : "?");
  g_clear_error(&e);
  CHECK(write(in, "job\n", 4) == 4 && close(in) == 0, "the job written");
  char got[256] = { 0 }, fds[256] = { 0 };
  ssize_t n, at = 0;
  while (at < (ssize_t) sizeof got - 1 && (n = read(outfd, got + at, sizeof got - 1 - at)) > 0) at += n;
  for (at = 0; at < (ssize_t) sizeof fds - 1 && (n = read(errfd, fds + at, sizeof fds - 1 - at)) > 0; ) at += n;
  status = -1;
  CHECK(waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0, "the child saw the end of its input and ended: status %d", status);
  CHECK(strcmp(got, "job\n") == 0, "the job came through: %s", got);
  gboolean leaked = FALSE;
  for (gchar **l = g_strsplit_set(fds, "\n ", -1), **p = l; *p; p++) leaked |= strcmp(*p, "40") == 0 || atoi(*p) == spare[1] || atoi(*p) == spare[0];
  CHECK(!leaked && fds[0] == '0', "no descriptor of this process leaked into the child: %s", g_strdelimit(fds, "\n", ' '));
  close(outfd); close(errfd); close(40); close(spare[0]); close(spare[1]);
}

int main(int argc, char **argv) {
  const char *part = argc > 1 ? argv[1] : "";
  gint64 t0 = g_get_monotonic_time();
#define PART(name, fn) if (!*part || strcmp(part, name) == 0) { gint64 t = g_get_monotonic_time(); fn(); g_print("%s: %" G_GINT64_FORMAT " ms\n", name, (g_get_monotonic_time() - t) / 1000); }
  PART("gobject", test_gobject);
  PART("threads", test_threads);
  PART("loop", test_main_loop);
  PART("misc", test_misc);
  PART("spawn", test_spawn);
  g_print("all: %" G_GINT64_FORMAT " ms\n", (g_get_monotonic_time() - t0) / 1000);
  g_print(failures ? "FAILED (%d)\n" : "PASS\n", failures);
  return failures ? 1 : 0;
}
