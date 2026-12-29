/* gtkfilechooserossys.c: GTK's file chooser dialogs shown as OSSys's own chooser.
 *
 * Copyright (c) 2026, Nick Brown. Part of OSSys's changes to GTK, under GTK's licence: the GNU Lesser General
 * Public License, version 2.1 or (at your option) any later version.
 *
 * A GtkFileChooserDialog that is to appear (as itself, or for a GtkFileChooserNative or a GtkFileChooserButton, which
 * have one) is not mapped: the desktop is asked for the file instead (the Wimp's ask-file, OSSys's ADR 0164), and the
 * dialog's getters then answer with what the user chose, and its response is the button pressed. To the program the
 * dialog is visible, modal if it was to be, and gone when it hides it, as ever.
 *
 * What the dialog has beside the file goes with the request: its types (GtkFileFilter), and the ticks, combo boxes,
 * radio buttons and plain lists among its extra widgets and choices, which become the chooser's questions, and are set
 * to what the user left them at before the response, so that the program's own handlers run and its own code reads them
 * where it always did. Further buttons with a response of their own go too. A dialog with anything that cannot go (a
 * preview, a field to type in, a widget of the program's own making, Help) gets a button "More options...", which shows
 * GTK's dialog whole, so nothing is lost.
 *
 * GTK's own dialog appears as before where there is no desktop, where the request is refused, for the action
 * CREATE_FOLDER, for a dialog with no button that accepts, and with OSSYS_GTK_CHOOSER=gtk in the environment.
 */
#include "config.h"

/* (GtkTable, GtkAlignment and the action area: programs still have them.) */
#define GDK_DISABLE_DEPRECATION_WARNINGS

#include <fnmatch.h>
#include <string.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <ossys/abi.h>

#include "gtk.h"
#include "gtkintl.h"
#include "gtkwidgetprivate.h"
#include "gtkfilechooserossys.h"

/* How often the answer is looked for while the chooser is up, and how often (in looks) that the request still stands:
 * a program frozen and thawed with it open has lost it. */
#define LOOK_MS 100
#define STANDS_EVERY 20
/* The chooser's limits (ask-file). */
#define MOST_FILTERS 512
#define MOST_QUESTIONS 16
#define MOST_OPTIONS 1024
#define MOST_BUTTONS 4

/* A question of the dialog's own: the widget, and for each option what choosing it means (a GtkTreePath, or a radio button). */
typedef struct
{
  GtkWidget *widget;
  char *label, *value;
  GPtrArray *options, *means;
} Question;

typedef struct
{
  GtkFileChooserDialog *dialog;
  /* What the program asked for, and then what was chosen. */
  GFile *folder;
  char *name;
  GSList *files;
  gboolean answered;    /* `files` is the user's answer: the getters give it */
  /* The request that is open. */
  ossys_handle choice;
  guint32 id;
  guint timer, looks;
  GPtrArray *questions, *filters;
  GArray *buttons;      /* the further buttons' response ids */
  int accept, cancel;
  gboolean replace;     /* the chooser asked before giving a file that is there */
  gboolean stands;      /* the system's chooser stands for the dialog: it is visible, but not mapped */
  gboolean own;         /* GTK's own is wanted this time ("More options...") */
  gboolean answering, running;
  guint again;
  GSList *before;       /* the program's dialogs that were up when it was last answered (to compare with only) */
} System;

static ossys_handle wimp;
/* The directory last chosen from, where a dialog that names none begins. */
static GFile *last_folder;

/* ---- One dialog's state ------------------------------------------------------------------------------ */

static void
question_free (gpointer data)
{
  Question *q = data;

  g_object_unref (q->widget);
  g_free (q->label);
  g_free (q->value);
  g_ptr_array_unref (q->options);
  g_ptr_array_unref (q->means);
  g_free (q);
}

static void
request_end (System *s)
{
  if (s->timer)
    g_source_remove (s->timer);
  s->timer = 0;
  if (s->choice)
    ossys_drop (s->choice);
  s->choice = 0;
}

static void
system_free (gpointer data)
{
  System *s = data;

  request_end (s);
  if (s->again)
    g_source_remove (s->again);
  g_clear_object (&s->folder);
  g_free (s->name);
  g_slist_free_full (s->files, g_object_unref);
  g_slist_free (s->before);
  g_ptr_array_unref (s->questions);
  g_ptr_array_unref (s->filters);
  g_array_unref (s->buttons);
  g_free (s);
}

static System *
system_of (gpointer object, gboolean make)
{
  static GQuark quark;
  System *s;

  if (!GTK_IS_FILE_CHOOSER_DIALOG (object))
    return NULL;
  if (!quark)
    quark = g_quark_from_static_string ("gtk-file-chooser-ossys");
  s = g_object_get_qdata (object, quark);
  if (!s && make)
    {
      s = g_new0 (System, 1);
      s->dialog = object;
      s->questions = g_ptr_array_new_with_free_func (question_free);
      s->filters = g_ptr_array_new_with_free_func (g_object_unref);
      s->buttons = g_array_new (FALSE, FALSE, sizeof (int));
      g_object_set_qdata_full (object, quark, s, system_free);
    }
  return s;
}

/* ---- What the program sets and asks ------------------------------------------------------------------ */

void
_gtk_file_chooser_ossys_note_folder (GtkFileChooser *chooser, GFile *folder)
{
  System *s = system_of (chooser, TRUE);

  if (!s)
    return;
  g_set_object (&s->folder, folder);
  s->answered = FALSE;
}

void
_gtk_file_chooser_ossys_note_file (GtkFileChooser *chooser, GFile *file)
{
  System *s = system_of (chooser, TRUE);
  GFile *parent;

  if (!s || !file)
    return;
  s->answered = FALSE;
  if (gtk_file_chooser_get_action (chooser) == GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER)
    {
      g_set_object (&s->folder, file);
      return;
    }
  parent = g_file_get_parent (file);
  if (parent)
    g_set_object (&s->folder, parent);
  g_clear_object (&parent);
  g_free (s->name);
  s->name = g_file_get_basename (file);
}

/* (TRUE: it was a change to the name of the file just chosen to save as, which GTK's own widget need not hear of.) */
gboolean
_gtk_file_chooser_ossys_note_name (GtkFileChooser *chooser, const char *name)
{
  System *s = system_of (chooser, TRUE);
  GFile *parent;

  if (!s)
    return FALSE;
  if (s->name != name)
    {
      g_free (s->name);
      s->name = g_strdup (name);
    }
  if (!s->answered || !s->files || !name || !*name)
    return FALSE;
  parent = g_file_get_parent (s->files->data);
  if (parent)
    {
      GFile *renamed = g_file_get_child_for_display_name (parent, name, NULL);

      if (renamed)
        {
          g_object_unref (s->files->data);
          s->files->data = renamed;
        }
      g_object_unref (parent);
    }
  return TRUE;
}

gboolean
_gtk_file_chooser_ossys_files (GtkFileChooser *chooser, GSList **out)
{
  System *s = system_of (chooser, FALSE);

  if (!s || !s->answered)
    return FALSE;
  *out = g_slist_copy_deep (s->files, (GCopyFunc) g_object_ref, NULL);
  return TRUE;
}

gboolean
_gtk_file_chooser_ossys_folder (GtkFileChooser *chooser, GFile **out)
{
  System *s = system_of (chooser, FALSE);

  /* (While the chooser is up, and after it, the folder is the one asked for, or the one chosen from.) */
  if (!s || !(s->answered || s->stands) || !s->folder)
    return FALSE;
  *out = g_object_ref (s->folder);
  return TRUE;
}

gboolean
_gtk_file_chooser_ossys_name (GtkFileChooser *chooser, char **out)
{
  System *s = system_of (chooser, FALSE);

  if (!s || !(s->answered || s->stands) || !s->name)
    return FALSE;
  *out = g_strdup (s->name);
  return TRUE;
}

/* ---- The dialog's types ------------------------------------------------------------------------------- */

/* Extensions tried on a filter that is a function of the program's: which of them it takes is what it is. (LibreOffice's are.) */
static const char known[] =
  "odt ott odm oth ods ots odp otp odg otg odf odb odc odi fodt fods fodp fodg sxw stw sxc stc sxi sti sxd std sxm sxg "
  "doc docx docm dot dotx dotm xls xlsx xlsm xlsb xlt xltx xltm xlw ppt pptx pptm pps ppsx pot potx potm vsd vsdx vsdm vdx pub "
  "rtf txt csv tsv tab dif slk dbf wk1 wks wk3 wk4 123 wb2 wq1 wq2 wps wpd wri lwp hwp hwpx abw zabw cwk key numbers pages pdb "
  "html htm xhtml xht xml mml md json tex epub fb2 pdf ps eps mathml uot uos uop log "
  "svg svgz png jpg jpeg jpe jfif gif bmp dib tif tiff webp ico xpm xbm pbm pgm ppm pcx pcd psd ras tga wmf emf wmz emz met pct pict "
  "dxf cdr cmx cgm fh fh1 fh2 fh3 fh4 fh5 fh6 fh7 fh8 fh9 fh10 fh11 p65 pm6 pmd qxd qxp zmf wpg xcf ora avif heic heif jxl jp2 exr hdr "
  "wav mp3 ogg oga ogv opus flac aac aif aiff au m4a m4v mid midi wma avi mkv mov mp4 mpeg mpg webm wmv flv "
  "zip gz bz2 xz tar tgz 7z jar oxt sql mdb accdb p12 pfx cer crt pem asc sig gpg otf ttf ttc dic aff bas xba xlb sdt sdi "
  "c h cc cpp hpp py js ts css sh java rb pl lua ini conf cfg patch diff ui glade gnumeric gsheet sc mps lp";

static void
add_pattern (GPtrArray *patterns, const char *lead, const char *rest)
{
  char *pattern = g_strconcat (lead, rest, NULL);
  guint i;

  for (i = 0; i < patterns->len; i++)
    if (g_ascii_strcasecmp (g_ptr_array_index (patterns, i), pattern) == 0)
      break;
  if (i < patterns->len || strlen (pattern) > 128 || patterns->len >= 512)
    g_free (pattern);
  else
    g_ptr_array_add (patterns, pattern);
}

/* A MIME type as names: a picture's by gdk-pixbuf's formats, text by the chooser's own idea of it. FALSE: not known. */
static gboolean
add_mime (GPtrArray *patterns, const char *mime)
{
  GSList *formats, *l;
  gboolean found = FALSE;

  if (g_str_equal (mime, "text/plain") || g_str_equal (mime, "text/*"))
    {
      add_pattern (patterns, "text/plain", "");
      return TRUE;
    }
  /* (An empty file: the chooser takes one to be text.) */
  if (g_str_equal (mime, "application/x-zerosize") || g_str_equal (mime, "inode/x-empty"))
    return TRUE;
  formats = gdk_pixbuf_get_formats ();
  for (l = formats; l; l = l->next)
    {
      char **types = gdk_pixbuf_format_get_mime_types (l->data), **t;
      char **extensions = gdk_pixbuf_format_get_extensions (l->data), **e;

      for (t = types; *t; t++)
        if (fnmatch (mime, *t, 0) == 0)
          break;
      if (*t)
        for (e = extensions; *e; e++, found = TRUE)
          add_pattern (patterns, "*.", *e);
      g_strfreev (types);
      g_strfreev (extensions);
    }
  g_slist_free (formats);
  return found;
}

static gboolean
takes (GtkFileFilter *filter, const char *extension)
{
  char *name = g_strconcat ("x.", extension, NULL), *path = g_strconcat ("/home/", name, NULL), *uri = g_strconcat ("file://", path, NULL);
  GtkFileFilterInfo info = { GTK_FILE_FILTER_FILENAME | GTK_FILE_FILTER_URI | GTK_FILE_FILTER_DISPLAY_NAME | GTK_FILE_FILTER_MIME_TYPE, path, uri, name, "application/octet-stream" };
  gboolean taken = gtk_file_filter_filter (filter, &info);

  g_free (name);
  g_free (path);
  g_free (uri);
  return taken;
}

/* A type's patterns (none: every file, also where they cannot be told: a file is never hidden that the program would take).
 * `names`: a type that has names is those alone, whatever MIME types unknown here it has too, as every file is offered beside it. */
static GPtrArray *
patterns_of (GtkFileFilter *filter, gboolean names)
{
  GPtrArray *patterns = g_ptr_array_new_with_free_func (g_free);
  GVariant *variant = g_variant_ref_sink (gtk_file_filter_to_gvariant (filter));
  GVariantIter *rules;
  const char *name, *rule;
  guint32 type;
  gboolean every = FALSE, unknown = FALSE;

  g_variant_get (variant, "(&sa(us))", &name, &rules);
  while (g_variant_iter_next (rules, "(u&s)", &type, &rule))
    {
      if (type == 0 ? g_str_equal (rule, "*") || g_str_equal (rule, "*.*") : g_str_equal (rule, "*/*") || g_str_equal (rule, "application/octet-stream"))
        every = TRUE;
      else if (type == 0)
        add_pattern (patterns, rule, "");
      else if (!add_mime (patterns, rule))
        unknown = TRUE;
    }
  if (unknown && !(names && patterns->len))
    every = TRUE;
  if (!every && patterns->len == 0 && !takes (filter, "ossys-none"))
    {
      /* A function: the extensions its name gives ("Text (*.txt)"), then those known. */
      char **words = g_strsplit_set (gtk_file_filter_get_name (filter) ? gtk_file_filter_get_name (filter) : "", " ,;()*.", -1), **w;
      char **more = g_strsplit (known, " ", -1);

      for (w = words; *w; w++)
        if (**w && takes (filter, *w))
          add_pattern (patterns, "*.", *w);
      for (w = more; *w; w++)
        if (takes (filter, *w))
          add_pattern (patterns, "*.", *w);
      g_strfreev (words);
      g_strfreev (more);
    }
  if (every)
    g_ptr_array_set_size (patterns, 0);
  g_variant_iter_free (rules);
  g_variant_unref (variant);
  return patterns;
}

/* ---- The dialog's own widgets, as questions ------------------------------------------------------------- */

typedef struct
{
  System *s;
  GHashTable *named;    /* a widget to the text of the label that is its mnemonic's */
  char *label;          /* the last label met and not yet used */
  gboolean lost;        /* something is there that no question can stand for */
  gboolean preview;     /* the dialog has a preview, which only GTK's own can show */
  gboolean all;         /* "All files" is among the types, though the dialog has no such type */
} Walk;

/* The first label within a widget: a button's, an expander's. */
static const char *
text_within (GtkWidget *widget)
{
  const char *text = NULL;

  if (GTK_IS_LABEL (widget))
    return gtk_label_get_text (GTK_LABEL (widget));
  if (GTK_IS_CONTAINER (widget))
    {
      GList *children = gtk_container_get_children (GTK_CONTAINER (widget)), *l;

      for (l = children; l && !text; l = l->next)
        text = text_within (l->data);
      g_list_free (children);
    }
  return text;
}

/* A label as the chooser is to show it: without the colon a form's has at its end. */
static char *
as_label (const char *text)
{
  char *label = g_strstrip (g_strdup (text ? text : ""));
  gsize n = strlen (label);

  if (n > 0 && label[n - 1] == ':')
    label[n - 1] = 0;
  return label;
}

static Question *
question_new (Walk *walk, GtkWidget *widget, const char *own)
{
  Question *q = g_new0 (Question, 1);
  const char *named = g_hash_table_lookup (walk->named, widget);

  q->widget = g_object_ref (widget);
  q->label = as_label (own && *own ? own : named ? named : walk->label);
  q->options = g_ptr_array_new_with_free_func (g_free);
  q->means = g_ptr_array_new ();
  g_clear_pointer (&walk->label, g_free);
  return q;
}

/* A tick that would do nothing here: whether to show the preview there is not, or all files where a type is that. (By its
 * words, for want of anything else to tell it by: LibreOffice's, Inkscape's and GIMP's.) */
static gboolean
tick_has_no_use (Walk *walk, const char *text)
{
  char *folded = g_utf8_casefold (text ? text : "", -1);
  gboolean none = (walk->preview && (g_str_equal (folded, "preview") || g_str_has_suffix (folded, " preview")))
    || (walk->all && g_str_equal (folded, "show all files"));

  g_free (folded);
  return none;
}

/* A label that ends with what is chosen, in brackets, without it, as the pull-down shows that ("Select File Type (By Extension)"). */
static void
label_without_value (Question *q)
{
  gsize n = strlen (q->label);
  char *open = g_strrstr (q->label, " (");

  if (open && open != q->label && q->label[n - 1] == ')' && q->label + n - open > 3 && q->value && strncmp (q->value, open + 2, q->label + n - open - 3) == 0)
    *open = 0;
}

/* An option of a question; two of one name are told apart, as the answer is the words alone. */
static void
option_add (Question *q, char *text, gpointer means)
{
  guint i, same = 1;

  g_strstrip (g_strdelimit (text, "\n\r\t", ' '));
  /* (The chooser cuts a longer one, and would then not be understood.) */
  if (g_utf8_strlen (text, -1) > 70)
    *g_utf8_offset_to_pointer (text, 70) = 0;
  for (i = 0; i < q->options->len; i++)
    if (g_str_equal (g_ptr_array_index (q->options, i), text))
      same++;
  if (same > 1)
    {
      char *numbered = g_strdup_printf ("%s (%u)", text, same);

      g_free (text);
      text = numbered;
    }
  g_ptr_array_add (q->options, text);
  g_ptr_array_add (q->means, means);
}

/* The text the cells of a row show, once their attributes are its. */
static char *
cells_text (GList *cells, gboolean *sensitive)
{
  GString *text = g_string_new (NULL);
  GList *l;

  for (l = cells; l; l = l->next)
    {
      char *part = NULL;
      gboolean visible, on;

      if (!GTK_IS_CELL_RENDERER_TEXT (l->data))
        continue;
      g_object_get (l->data, "text", &part, "visible", &visible, "sensitive", &on, NULL);
      if (visible && part && *part)
        {
          if (text->len)
            g_string_append (text, "  ");
          g_string_append (text, part);
        }
      if (!on)
        *sensitive = FALSE;
      g_free (part);
    }
  return g_string_free (text, FALSE);
}

typedef struct
{
  Question *q;
  GtkWidget *widget;
  GtkTreePath *active;
} Rows;

static gboolean
row_add (GtkTreeModel *model, GtkTreePath *path, GtkTreeIter *iter, gpointer data)
{
  Rows *rows = data;
  gboolean sensitive = TRUE;
  char *text;

  if (gtk_tree_model_iter_has_child (model, iter))
    return FALSE;
  if (GTK_IS_COMBO_BOX (rows->widget))
    {
      GList *cells = gtk_cell_layout_get_cells (GTK_CELL_LAYOUT (rows->widget));

      gtk_cell_area_apply_attributes (gtk_cell_layout_get_area (GTK_CELL_LAYOUT (rows->widget)), model, iter, FALSE, FALSE);
      text = cells_text (cells, &sensitive);
      g_list_free (cells);
    }
  else
    {
      GString *all = g_string_new (NULL);
      GList *columns = gtk_tree_view_get_columns (GTK_TREE_VIEW (rows->widget)), *l;

      for (l = columns; l; l = l->next)
        {
          GList *cells = gtk_cell_layout_get_cells (GTK_CELL_LAYOUT (l->data));

          gtk_tree_view_column_cell_set_cell_data (l->data, model, iter, FALSE, FALSE);
          text = cells_text (cells, &sensitive);
          if (*text && all->len)
            g_string_append (all, "  ");
          g_string_append (all, text);
          g_free (text);
          g_list_free (cells);
        }
      g_list_free (columns);
      text = g_string_free (all, FALSE);
    }
  /* (A row that says nothing is a separator; one that is greyed cannot be chosen, unless it is what is chosen now.) */
  if (!*text || (!sensitive && !(rows->active && gtk_tree_path_compare (rows->active, path) == 0)))
    {
      g_free (text);
      return FALSE;
    }
  option_add (rows->q, text, gtk_tree_path_copy (path));
  if (rows->active && gtk_tree_path_compare (rows->active, path) == 0)
    {
      g_free (rows->q->value);
      rows->q->value = g_strdup (g_ptr_array_index (rows->q->options, rows->q->options->len - 1));
    }
  return rows->q->options->len > MOST_OPTIONS;
}

/* A combo box, or a flat list of which one row is chosen. */
static Question *
question_of_rows (Walk *walk, GtkWidget *widget, GtkTreeModel *model, GtkTreePath *active)
{
  Question *q = question_new (walk, widget, NULL);
  Rows rows = { q, widget, active };

  g_ptr_array_set_free_func (q->means, (GDestroyNotify) gtk_tree_path_free);
  q->value = g_strdup ("");
  gtk_tree_model_foreach (model, row_add, &rows);
  label_without_value (q);
  return q;
}

static int
by_place (gconstpointer a, gconstpointer b)
{
  GtkWidget *x = (gpointer) a, *y = (gpointer) b;
  GtkContainer *parent = GTK_CONTAINER (gtk_widget_get_parent (x));
  int xt = 0, yt = 0, xl = 0, yl = 0;

  if (GTK_IS_GRID (parent))
    {
      gtk_container_child_get (parent, x, "top-attach", &xt, "left-attach", &xl, NULL);
      gtk_container_child_get (parent, y, "top-attach", &yt, "left-attach", &yl, NULL);
    }
  else
    {
      guint t, l;

      gtk_container_child_get (parent, x, "top-attach", &t, "left-attach", &l, NULL);
      xt = t, xl = l;
      gtk_container_child_get (parent, y, "top-attach", &t, "left-attach", &l, NULL);
      yt = t, yl = l;
    }
  return xt != yt ? xt - yt : xl - yl;
}

static void
labels_named (GtkWidget *widget, gpointer data)
{
  Walk *walk = data;

  if (GTK_IS_LABEL (widget) && gtk_label_get_mnemonic_widget (GTK_LABEL (widget)))
    g_hash_table_insert (walk->named, gtk_label_get_mnemonic_widget (GTK_LABEL (widget)), (gpointer) gtk_label_get_text (GTK_LABEL (widget)));
  else if (GTK_IS_CONTAINER (widget))
    gtk_container_foreach (GTK_CONTAINER (widget), labels_named, walk);
}

static void
questions_of (Walk *walk, GtkWidget *widget)
{
  Question *q = NULL;

  /* (What the program does not show, or greys, is not asked: it is read as it stands.) */
  if (!gtk_widget_get_visible (widget) || walk->lost)
    return;
  if (GTK_IS_LABEL (widget))
    {
      if (!gtk_label_get_mnemonic_widget (GTK_LABEL (widget)))
        {
          g_free (walk->label);
          walk->label = g_strdup (gtk_label_get_text (GTK_LABEL (widget)));
        }
      return;
    }
  if (GTK_IS_SEPARATOR (widget) || GTK_IS_IMAGE (widget) || !gtk_widget_get_sensitive (widget))
    return;
  /* (Marked by a program's port: what the chooser has already, as a tick for hidden files.) */
  if (g_object_get_data (G_OBJECT (widget), "gtk-file-chooser-has"))
    return;
  if (GTK_IS_RADIO_BUTTON (widget))
    {
      /* A group is one question, asked at the first of it to be met. */
      GSList *group = g_slist_reverse (g_slist_copy (gtk_radio_button_get_group (GTK_RADIO_BUTTON (widget)))), *l;
      guint i;

      for (i = 0; i < walk->s->questions->len; i++)
        if (g_slist_find (group, ((Question *) g_ptr_array_index (walk->s->questions, i))->widget))
          {
            g_slist_free (group);
            return;
          }
      q = question_new (walk, widget, NULL);
      for (l = group; l; l = l->next)
        {
          if (!gtk_widget_get_visible (l->data) || !gtk_widget_get_sensitive (l->data))
            continue;
          option_add (q, g_strdup (text_within (l->data) ? text_within (l->data) : ""), l->data);
          if (gtk_toggle_button_get_active (l->data))
            q->value = g_strdup (g_ptr_array_index (q->options, q->options->len - 1));
        }
      if (!q->value)
        q->value = g_strdup ("");
      g_slist_free (group);
    }
  else if (GTK_IS_CHECK_BUTTON (widget))
    {
      if (tick_has_no_use (walk, text_within (widget)))
        return;
      q = question_new (walk, widget, text_within (widget));
      q->value = g_strdup (gtk_toggle_button_get_active (GTK_TOGGLE_BUTTON (widget)) ? "on" : "off");
    }
  else if (GTK_IS_COMBO_BOX (widget))
    {
      GtkTreeModel *model = gtk_combo_box_get_model (GTK_COMBO_BOX (widget));
      GtkTreePath *active = NULL;
      GtkTreeIter iter;

      if (!model || gtk_combo_box_get_has_entry (GTK_COMBO_BOX (widget)))
        {
          walk->lost = TRUE;
          return;
        }
      if (gtk_combo_box_get_active_iter (GTK_COMBO_BOX (widget), &iter))
        active = gtk_tree_model_get_path (model, &iter);
      q = question_of_rows (walk, widget, model, active);
      g_clear_pointer (&active, gtk_tree_path_free);
    }
  else if (GTK_IS_TREE_VIEW (widget))
    {
      GtkTreeView *view = GTK_TREE_VIEW (widget);
      GtkTreeSelection *selection = gtk_tree_view_get_selection (view);
      GtkTreeModel *model = gtk_tree_view_get_model (view);
      GtkTreePath *active = NULL;
      GtkTreeIter iter;

      if (!model || !(gtk_tree_model_get_flags (model) & GTK_TREE_MODEL_LIST_ONLY || GTK_IS_TREE_STORE (model))
          || gtk_tree_selection_get_mode (selection) == GTK_SELECTION_MULTIPLE || gtk_tree_selection_get_mode (selection) == GTK_SELECTION_NONE)
        {
          walk->lost = TRUE;
          return;
        }
      if (gtk_tree_selection_get_selected (selection, NULL, &iter))
        active = gtk_tree_model_get_path (model, &iter);
      q = question_of_rows (walk, widget, model, active);
      g_clear_pointer (&active, gtk_tree_path_free);
    }
  else if (GTK_IS_EXPANDER (widget))
    {
      GtkWidget *child = gtk_bin_get_child (GTK_BIN (widget));

      g_clear_pointer (&walk->label, g_free);
      /* (Its text, not gtk_expander_get_label's, which has the mnemonic's underscore.) */
      if (gtk_expander_get_label_widget (GTK_EXPANDER (widget)))
        walk->label = g_strdup (text_within (gtk_expander_get_label_widget (GTK_EXPANDER (widget))));
      if (child)
        questions_of (walk, child);
      return;
    }
  else if (GTK_IS_BOX (widget) || GTK_IS_GRID (widget) || GTK_IS_FRAME (widget) || GTK_IS_EVENT_BOX (widget) || GTK_IS_SCROLLED_WINDOW (widget)
           || GTK_IS_VIEWPORT (widget) || GTK_IS_REVEALER (widget)
           || GTK_IS_TABLE (widget) || GTK_IS_ALIGNMENT (widget))
    {
      GList *children = gtk_container_get_children (GTK_CONTAINER (widget)), *l;

      if (GTK_IS_FRAME (widget) && gtk_frame_get_label (GTK_FRAME (widget)))
        {
          g_free (walk->label);
          walk->label = g_strdup (gtk_frame_get_label (GTK_FRAME (widget)));
        }
      if (GTK_IS_GRID (widget) || GTK_IS_TABLE (widget))
        children = g_list_sort (children, by_place);
      for (l = children; l; l = l->next)
        questions_of (walk, l->data);
      g_list_free (children);
      return;
    }
  else
    {
      walk->lost = TRUE;
      return;
    }
  if (q->options->len > MOST_OPTIONS || walk->s->questions->len >= MOST_QUESTIONS)
    {
      walk->lost = TRUE;
      question_free (q);
      return;
    }
  /* (A list of nothing, or of one thing chosen already, is no question.) */
  if (!GTK_IS_CHECK_BUTTON (widget) || GTK_IS_RADIO_BUTTON (widget))
    if (q->options->len == 0 || (q->options->len == 1 && *q->value))
      {
        question_free (q);
        return;
      }
  g_ptr_array_add (walk->s->questions, q);
}

/* Puts a widget at what the user left its question at, so that the program's handlers run as if it had been done there. */
static void
question_answered (Question *q, const char *value)
{
  guint i;

  if (g_strcmp0 (q->value, value) == 0)
    return;
  if (q->options->len == 0)
    {
      gtk_toggle_button_set_active (GTK_TOGGLE_BUTTON (q->widget), g_str_equal (value, "on"));
      return;
    }
  for (i = 0; i < q->options->len; i++)
    if (g_str_equal (g_ptr_array_index (q->options, i), value))
      break;
  if (i == q->options->len)
    return;
  if (GTK_IS_COMBO_BOX (q->widget))
    {
      GtkTreeModel *model = gtk_combo_box_get_model (GTK_COMBO_BOX (q->widget));
      GtkTreeIter iter;

      if (model && gtk_tree_model_get_iter (model, &iter, g_ptr_array_index (q->means, i)))
        gtk_combo_box_set_active_iter (GTK_COMBO_BOX (q->widget), &iter);
    }
  else if (GTK_IS_TREE_VIEW (q->widget))
    gtk_tree_view_set_cursor (GTK_TREE_VIEW (q->widget), g_ptr_array_index (q->means, i), NULL, FALSE);
  else
    gtk_toggle_button_set_active (g_ptr_array_index (q->means, i), TRUE);
}

/* ---- Asking --------------------------------------------------------------------------------------------- */

static gboolean look (gpointer data);

/* The dialog's buttons: which accepts, which cancels, and those that are neither. */
static void
buttons_of (Walk *walk, GtkContainer *area, GPtrArray *labels)
{
  static const int accepts[] = { GTK_RESPONSE_ACCEPT, GTK_RESPONSE_OK, GTK_RESPONSE_YES, GTK_RESPONSE_APPLY };
  System *s = walk->s;
  GtkDialog *dialog = GTK_DIALOG (s->dialog);
  GList *children = gtk_container_get_children (area), *l;
  guint i;

  for (i = 0; i < G_N_ELEMENTS (accepts) && !s->accept; i++)
    if (gtk_dialog_get_widget_for_response (dialog, accepts[i]))
      s->accept = accepts[i];
  for (l = children; l; l = l->next)
    {
      GtkWidget *button = l->data;
      int response = gtk_dialog_get_response_for_widget (dialog, button);

      if (!gtk_widget_get_visible (button) || response == s->accept)
        continue;
      if (response == GTK_RESPONSE_CANCEL || response == GTK_RESPONSE_CLOSE || response == GTK_RESPONSE_REJECT || response == GTK_RESPONSE_NO || response == GTK_RESPONSE_DELETE_EVENT)
        s->cancel = response;
      else if (!GTK_IS_BUTTON (button) || response == GTK_RESPONSE_NONE || response == GTK_RESPONSE_HELP || s->buttons->len >= MOST_BUTTONS)
        walk->lost = TRUE;
      else
        {
          g_array_append_val (s->buttons, response);
          g_ptr_array_add (labels, as_label (text_within (button)));
        }
    }
  g_list_free (children);
}

/* Whether the program has a handler of its own for a file that is there: on the dialog, or on the native dialog or the
 * button the dialog is for, whose own connexion to it is not one. */
static gboolean
confirms_itself (gpointer dialog)
{
  guint id = g_signal_lookup ("confirm-overwrite", GTK_TYPE_FILE_CHOOSER);
  gpointer receiver = g_object_get_data (dialog, "gtk-file-chooser-receiver");
  gulong forwards = receiver ? g_signal_handler_find (dialog, G_SIGNAL_MATCH_ID | G_SIGNAL_MATCH_DATA, id, 0, NULL, NULL, receiver) : 0;
  gboolean has;

  if (forwards)
    g_signal_handler_block (dialog, forwards);
  has = g_signal_has_handler_pending (dialog, id, 0, FALSE);
  if (forwards)
    g_signal_handler_unblock (dialog, forwards);
  return has || (receiver && confirms_itself (receiver));
}

/* Whether the system's chooser can stand for the dialog at all, as far as is known before it is asked. */
static gboolean
may_ask (System *s)
{
  if (gtk_file_chooser_get_action (GTK_FILE_CHOOSER (s->dialog)) == GTK_FILE_CHOOSER_ACTION_CREATE_FOLDER
      || g_strcmp0 (g_getenv ("OSSYS_GTK_CHOOSER"), "gtk") == 0)
    return FALSE;
  if (!wimp && ossys_lookup (OSSYS_DESKTOP_WIMP, &wimp) != 0)
    wimp = 0;
  return wimp != 0;
}

/* Asks the system for what the dialog is to ask. FALSE: it cannot, and GTK's own dialog is to be shown. */
static gboolean
ask (System *s)
{
  GtkFileChooser *chooser = GTK_FILE_CHOOSER (s->dialog);
  GtkWidget *content = gtk_dialog_get_content_area (GTK_DIALOG (s->dialog)), *area, *extra, *preview;
  GtkFileChooserAction action = gtk_file_chooser_get_action (chooser);
  GPtrArray *labels, *patterns;
  GSList *filters, *l;
  GtkFileFilter *current;
  Walk walk = { s, NULL, NULL, FALSE, FALSE, FALSE };
  gboolean unlisted;
  ossys_desktop_file_filter_t *types;
  ossys_desktop_file_question_t *questions;
  ossys_desktop_file_ask_t request;
  GList *children, *c;
  gboolean several, hidden, confirm, own_confirm, header;
  char *folder;
  const char *title;
  int made;
  guint i;

  s->accept = 0;
  s->cancel = GTK_RESPONSE_DELETE_EVENT;
  g_array_set_size (s->buttons, 0);
  g_ptr_array_set_size (s->questions, 0);
  g_ptr_array_set_size (s->filters, 0);
  labels = g_ptr_array_new_with_free_func (g_free);
  area = gtk_dialog_get_action_area (GTK_DIALOG (s->dialog));
  buttons_of (&walk, GTK_CONTAINER (area), labels);
  g_object_get (s->dialog, "use-header-bar", &header, "select-multiple", &several, "show-hidden", &hidden,
                "do-overwrite-confirmation", &confirm, "extra-widget", &extra, "preview-widget", &preview, NULL);
  if (header && gtk_dialog_get_header_bar (GTK_DIALOG (s->dialog)))
    buttons_of (&walk, GTK_CONTAINER (gtk_dialog_get_header_bar (GTK_DIALOG (s->dialog))), labels);
  if (!s->accept)
    {
      g_ptr_array_unref (labels);
      g_clear_object (&extra);
      g_clear_object (&preview);
      return FALSE;
    }

  /* Its types. One in force that is not among those the dialog offers (GIMP sets one so, with no name, for all it can open)
   * is offered with every file beside it, or as that if it is that. */
  current = gtk_file_chooser_get_filter (chooser);
  filters = gtk_file_chooser_list_filters (chooser);
  unlisted = current && !g_slist_find (filters, current);
  if (unlisted)
    filters = g_slist_append (filters, current);
  for (l = filters; l && s->filters->len < MOST_FILTERS - 1; l = l->next)
    g_ptr_array_add (s->filters, g_object_ref (l->data));
  g_slist_free (filters);

  types = g_new0 (ossys_desktop_file_filter_t, s->filters->len + 1);
  patterns = g_ptr_array_new_with_free_func ((GDestroyNotify) g_ptr_array_unref);
  memset (&request, 0, sizeof request);
  for (i = 0; i < s->filters->len; i++)
    {
      GtkFileFilter *f = g_ptr_array_index (s->filters, i);
      GPtrArray *p = patterns_of (f, unlisted && f == current);

      g_ptr_array_add (patterns, p);
      types[i].name = gtk_file_filter_get_name (f) ? gtk_file_filter_get_name (f) : p->len ? _("Known types") : _("All files");
      types[i].patterns.items = (const char **) p->pdata;
      types[i].patterns.len = p->len;
      if (f == current)
        {
          request.filter = i;
          walk.all = unlisted && p->len > 0;
        }
    }
  request.filters.items = types;
  request.filters.len = s->filters->len;
  /* (Of no filter of the dialog's: an answer with it leaves the dialog's as it was.) */
  if (walk.all)
    types[request.filters.len++].name = _("All files");

  /* The widgets beside the file: the extra one (the program's choices are in it too), and any packed into the dialog. */
  walk.named = g_hash_table_new (NULL, NULL);
  walk.preview = preview != NULL;
  walk.lost |= walk.preview;
  if (extra)
    {
      gboolean lost = walk.lost;

      /* (As many questions as can be asked, whether or not something else is lost.) */
      walk.lost = FALSE;
      labels_named (extra, &walk);
      questions_of (&walk, extra);
      walk.lost |= lost;
    }
  children = gtk_container_get_children (GTK_CONTAINER (content));
  for (c = children; c; c = c->next)
    if (!GTK_IS_FILE_CHOOSER (c->data) && c->data != area && !gtk_widget_is_ancestor (area, c->data))
      {
        labels_named (c->data, &walk);
        questions_of (&walk, c->data);
      }
  g_list_free (children);
  g_clear_pointer (&walk.label, g_free);
  g_hash_table_unref (walk.named);
  g_clear_object (&extra);
  g_clear_object (&preview);

  questions = g_new0 (ossys_desktop_file_question_t, s->questions->len + 1);
  for (i = 0; i < s->questions->len; i++)
    {
      Question *q = g_ptr_array_index (s->questions, i);

      questions[i].label = q->label;
      questions[i].value = q->value;
      questions[i].options.items = (const char **) q->options->pdata;
      questions[i].options.len = q->options->len;
    }

  /* (A program with a handler of its own for a file that is there answers for itself: confirmed(), below.) */
  own_confirm = confirms_itself (s->dialog);
  s->replace = confirm && !own_confirm;
  folder = s->folder ? g_file_get_path (s->folder) : last_folder ? g_file_get_path (last_folder) : NULL;
  title = gtk_window_get_title (GTK_WINDOW (s->dialog));
  request.title = title ? title : "";
  request.start = folder ? folder : "";
  request.kind = action == GTK_FILE_CHOOSER_ACTION_SAVE ? OSSYS_DESKTOP_FILE_ASK_KIND_SAVE
    : action == GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER ? OSSYS_DESKTOP_FILE_ASK_KIND_DIRECTORY
    : several ? OSSYS_DESKTOP_FILE_ASK_KIND_OPEN_SEVERAL : OSSYS_DESKTOP_FILE_ASK_KIND_OPEN;
  request.name = action == GTK_FILE_CHOOSER_ACTION_SAVE && s->name && !strchr (s->name, '/') ? s->name : "";
  request.questions.items = questions;
  request.questions.len = s->questions->len;
  request.buttons.items = (const char **) labels->pdata;
  request.buttons.len = labels->len;
  request.more = walk.lost ? _("More options...") : "";
  request.replace = s->replace;
  request.hidden = hidden;
  made = ossys_desktop_wimp_ask_file (wimp, request, &s->choice, NULL);
  if (made == 0 && ossys_desktop_file_choice_id (s->choice, &s->id) != 0)
    {
      ossys_drop (s->choice);
      made = -1;
    }
  if (made != 0)
    s->choice = 0;
  ossys_release ();
  g_free (folder);
  g_free (types);
  g_free (questions);
  g_ptr_array_unref (patterns);
  g_ptr_array_unref (labels);
  if (made != 0)
    return FALSE;
  s->looks = 0;
  s->timer = gdk_threads_add_timeout (LOOK_MS, look, s);
  return TRUE;
}

/* ---- The answer ------------------------------------------------------------------------------------------ */

/* GTK's own dialog in place of the system's, whole. */
static void
show_own (System *s)
{
  GtkWidget *widget = GTK_WIDGET (s->dialog);

  s->stands = FALSE;
  s->own = TRUE;
  if (gtk_window_get_modal (GTK_WINDOW (widget)))
    gtk_grab_remove (widget);
  _gtk_widget_set_visible_flag (widget, FALSE);
  gtk_widget_show (widget);
}

/* A dialog that stands and has no request open is asked for, or is GTK's own. */
static void
ask_or_show (System *s)
{
  if (s->again)
    g_source_remove (s->again);
  s->again = 0;
  s->answered = FALSE;
  if (!ask (s))
    show_own (s);
}

static gboolean
ask_now (gpointer data)
{
  System *s = data;

  s->again = 0;
  if (s->stands && !s->choice)
    ask_or_show (s);
  return G_SOURCE_REMOVE;
}

/* Whether the file to be saved as may be, where the chooser has not asked: the program has a handler that says, or
 * changed the name after it was chosen. */
static gboolean
confirmed (System *s, const char *chosen)
{
  GtkFileChooser *chooser = GTK_FILE_CHOOSER (s->dialog);
  char *path = s->files ? g_file_get_path (s->files->data) : NULL;
  gboolean good = TRUE;

  if (gtk_file_chooser_get_action (chooser) == GTK_FILE_CHOOSER_ACTION_SAVE && gtk_file_chooser_get_do_overwrite_confirmation (chooser)
      && path && !(s->replace && g_strcmp0 (path, chosen) == 0) && g_file_test (path, G_FILE_TEST_EXISTS))
    {
      GtkFileChooserConfirmation says = GTK_FILE_CHOOSER_CONFIRMATION_CONFIRM;

      g_signal_emit_by_name (s->dialog, "confirm-overwrite", &says);
      if (says == GTK_FILE_CHOOSER_CONFIRMATION_SELECT_AGAIN)
        good = FALSE;
      else if (says == GTK_FILE_CHOOSER_CONFIRMATION_CONFIRM)
        {
          char *name = g_path_get_basename (path);
          GtkWidget *box = gtk_message_dialog_new (gtk_window_get_transient_for (GTK_WINDOW (s->dialog)), GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION, GTK_BUTTONS_NONE,
                                                   _("A file named “%s” already exists.  Do you want to replace it?"), name);

          gtk_dialog_add_buttons (GTK_DIALOG (box), _("_Cancel"), GTK_RESPONSE_CANCEL, _("_Replace"), GTK_RESPONSE_ACCEPT, NULL);
          good = gtk_dialog_run (GTK_DIALOG (box)) == GTK_RESPONSE_ACCEPT;
          gtk_widget_destroy (box);
          g_free (name);
        }
    }
  g_free (path);
  return good;
}

/* The program's other dialogs that are up. */
static GSList *
dialogs_up (System *s)
{
  GList *all = gtk_window_list_toplevels (), *l;
  GSList *up = NULL;

  for (l = all; l; l = l->next)
    if (GTK_IS_DIALOG (l->data) && l->data != s->dialog && !GTK_IS_FILE_CHOOSER (l->data) && gtk_widget_get_mapped (l->data))
      up = g_slist_prepend (up, l->data);
  g_list_free (all);
  return up;
}

/* Whether one is up that was not when the dialog was answered: what the program says of it (GIMP's of an export that failed,
 * which is not modal). */
static gboolean
says_something (System *s)
{
  GSList *up = dialogs_up (s), *l;
  gboolean new = FALSE;

  for (l = up; l && !new; l = l->next)
    new = !g_slist_find (s->before, l->data);
  g_slist_free (up);
  return new;
}

/* After a response a dialog stays up until the program hides it; one still up (a save that failed, say) is asked for again,
 * once nothing else of the program's is before the user. */
static gboolean
ask_again (gpointer data)
{
  System *s = data;
  GtkWidget *grab = gtk_grab_get_current ();

  if (!s->stands || s->choice || s->running)
    {
      s->again = 0;
      return G_SOURCE_REMOVE;
    }
  if ((grab && grab != GTK_WIDGET (s->dialog)) || !gtk_widget_get_sensitive (GTK_WIDGET (s->dialog)) || says_something (s))
    return G_SOURCE_CONTINUE;
  return ask_now (s);
}

static void
respond (System *s, int response)
{
  GtkFileChooserDialog *dialog = s->dialog;

  s->answering = TRUE;
  g_slist_free (s->before);
  s->before = dialogs_up (s);
  gtk_dialog_response (GTK_DIALOG (dialog), response);
  /* (The caller holds the dialog, so `s` is still there.) */
  s->answering = FALSE;
  if (s->stands && !s->running && !s->choice && !s->again)
    s->again = gdk_threads_add_timeout (300, ask_again, s);
}

/* What the user chose, taken in, and the program told. */
static void
answered (System *s, int count, const char *text)
{
  GtkFileChooserDialog *dialog = g_object_ref (s->dialog);
  ossys_desktop_file_answer_t got;
  char **paths = count > 0 ? g_strsplit (text, "\n", -1) : NULL;
  char **values = NULL;
  int button = 0, response;
  guint filter = 0, i;
  gboolean hidden = FALSE, know = FALSE;

  if (s->choice && ossys_desktop_file_choice_answer (s->choice, &got, NULL) == 0)
    {
      know = TRUE;
      button = got.button;
      filter = got.filter;
      hidden = got.hidden;
      values = g_new0 (char *, got.values.len + 1);
      for (i = 0; i < got.values.len; i++)
        values[i] = g_strdup (got.values.items[i]);
    }
  ossys_release ();
  request_end (s);

  if (count <= 0 || !paths || !*paths)
    {
      if (button == -1)
        show_own (s);
      else
        respond (s, s->cancel);
    }
  else
    {
      GSList *files = NULL;
      GPtrArray *questions = g_ptr_array_ref (s->questions);

      for (i = 0; paths[i]; i++)
        if (*paths[i])
          files = g_slist_append (files, g_file_new_for_path (paths[i]));
      g_slist_free_full (s->files, g_object_unref);
      s->files = files;
      g_clear_object (&s->folder);
      s->folder = gtk_file_chooser_get_action (GTK_FILE_CHOOSER (dialog)) == GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER ? g_object_ref (files->data) : g_file_get_parent (files->data);
      if (!s->folder)
        s->folder = g_file_new_for_path ("/");
      g_set_object (&last_folder, s->folder);
      g_free (s->name);
      s->name = g_file_get_basename (files->data);
      s->answered = TRUE;

      /* In the order a user would have done it: the hidden files, the type, the file, the questions. The program's
       * handlers may change the name as they run (a type's extension put on it). */
      if (know)
        gtk_file_chooser_set_show_hidden (GTK_FILE_CHOOSER (dialog), hidden);
      if (know && filter < s->filters->len && gtk_file_chooser_get_filter (GTK_FILE_CHOOSER (dialog)) != g_ptr_array_index (s->filters, filter))
        gtk_file_chooser_set_filter (GTK_FILE_CHOOSER (dialog), g_ptr_array_index (s->filters, filter));
      g_signal_emit_by_name (dialog, "current-folder-changed");
      g_signal_emit_by_name (dialog, "selection-changed");
      for (i = 0; know && values[i] && i < questions->len; i++)
        question_answered (g_ptr_array_index (questions, i), values[i]);
      g_ptr_array_unref (questions);

      response = button > 0 && button <= (int) s->buttons->len ? g_array_index (s->buttons, int, button - 1) : s->accept;
      if (!s->stands)
        ;               /* (A handler hid it.) */
      else if (confirmed (s, paths[0]))
        respond (s, response);
      else
        ask_or_show (s);
    }
  g_strfreev (paths);
  g_strfreev (values);
  g_object_unref (dialog);
}

static gboolean
look (gpointer data)
{
  System *s = data;
  ossys_desktop_event_t e;

  while (ossys_desktop_wimp_poll (wimp, 0, &e, NULL) == 0 && e.kind != OSSYS_DESKTOP_EVENT_KIND_NONE)
    if (e.kind == OSSYS_DESKTOP_EVENT_KIND_FILE_CHOSEN && e.target == s->id)
      {
        char *text = g_strdup (e.text);
        int count = e.index;

        s->timer = 0;
        answered (s, count, text);
        g_free (text);
        return G_SOURCE_REMOVE;
      }
  if (++s->looks % STANDS_EVERY == 0)
    {
      guint32 id = 0;

      if (ossys_desktop_file_choice_id (s->choice, &id) != 0 || id != s->id)
        {
          s->timer = 0;
          answered (s, 0, NULL);
          ossys_release ();
          return G_SOURCE_REMOVE;
        }
    }
  ossys_release ();
  return G_SOURCE_CONTINUE;
}

/* ---- GTK's hooks ----------------------------------------------------------------------------------------- */

gboolean
_gtk_file_chooser_ossys_show (GtkWidget *widget)
{
  System *s = system_of (widget, TRUE);

  if (!s || s->own || !may_ask (s))
    return FALSE;
  s->answered = FALSE;
  s->stands = TRUE;
  /* (Asked for once the program is back in its main loop: some, as AbiWord, show a dialog and then put their widgets in it.) */
  if (!s->again)
    s->again = gdk_threads_add_idle (ask_now, s);
  _gtk_widget_set_visible_flag (widget, TRUE);
  /* (Some programs ask for the window of a dialog they have shown.) */
  gtk_widget_realize (widget);
  if (gtk_window_get_modal (GTK_WINDOW (widget)))
    gtk_grab_add (widget);
  return TRUE;
}

gboolean
_gtk_file_chooser_ossys_hide (GtkWidget *widget)
{
  System *s = system_of (widget, FALSE);
  gboolean open;

  if (!s)
    return FALSE;
  s->own = FALSE;
  if (!s->stands)
    return FALSE;
  open = s->choice != 0 || s->again != 0;
  request_end (s);
  if (s->again)
    g_source_remove (s->again);
  s->again = 0;
  s->stands = FALSE;
  _gtk_widget_set_visible_flag (widget, FALSE);
  if (gtk_window_get_modal (GTK_WINDOW (widget)))
    gtk_grab_remove (widget);
  /* (gtk_dialog_run() ends when its dialog goes, as it does for one unmapped.) */
  if (open && s->running)
    gtk_dialog_response (GTK_DIALOG (widget), GTK_RESPONSE_NONE);
  return TRUE;
}

gboolean
_gtk_file_chooser_ossys_present (GtkWindow *window)
{
  System *s = system_of (window, FALSE);

  if (!s || !s->stands)
    return FALSE;
  if (s->choice)
    {
      /* A second request while one is open is refused, and brings the open one forward. */
      ossys_desktop_file_ask_t request;
      ossys_handle other = 0;

      memset (&request, 0, sizeof request);
      request.title = request.start = request.name = request.more = "";
      if (ossys_desktop_wimp_ask_file (wimp, request, &other, NULL) == 0)
        ossys_drop (other);
      ossys_release ();
    }
  else if (!s->answering && (!s->again || gtk_widget_get_sensitive (GTK_WIDGET (window))))
    {
      /* (Wanted now, whatever was being waited for.) */
      if (s->again)
        g_source_remove (s->again);
      s->again = gdk_threads_add_idle (ask_now, s);
    }
  return TRUE;
}

void
_gtk_file_chooser_ossys_run (GtkDialog *dialog, gboolean begins)
{
  System *s = system_of (dialog, FALSE);

  if (!s)
    return;
  s->running = begins;
  if (begins && s->stands && !s->choice)
    ask_or_show (s);
}

gboolean
_gtk_file_chooser_ossys_answering (GtkDialog *dialog)
{
  System *s = system_of (dialog, FALSE);

  return s && s->answering;
}
