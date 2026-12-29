/* gtkfilechooserossys.h: GTK's file chooser dialogs shown as OSSys's own chooser (gtkfilechooserossys.c).
 *
 * Copyright (c) 2026, Nick Brown. Part of OSSys's changes to GTK, under GTK's licence: the GNU Lesser General
 * Public License, version 2.1 or (at your option) any later version.
 */
#ifndef __GTK_FILE_CHOOSER_OSSYS_H__
#define __GTK_FILE_CHOOSER_OSSYS_H__

#include "gtkfilechooser.h"
#include "gtkfilechooserdialog.h"
#include "gtkdialog.h"

G_BEGIN_DECLS

/* The dialog is to appear, to go, or to come forward: TRUE if the system's chooser stands for it, and GTK does nothing. */
gboolean _gtk_file_chooser_ossys_show      (GtkWidget *dialog);
gboolean _gtk_file_chooser_ossys_hide      (GtkWidget *dialog);
gboolean _gtk_file_chooser_ossys_present   (GtkWindow *window);
/* gtk_dialog_run() on it begins (its dialog perhaps never hidden since the last answer) or ends. */
void     _gtk_file_chooser_ossys_run       (GtkDialog *dialog, gboolean begins);
/* Whether the answer being given is the system's: GTK's own widget is then not asked whether it is a good one. */
gboolean _gtk_file_chooser_ossys_answering (GtkDialog *dialog);

/* What a program sets and asks of the dialog, noted for the system's chooser and answered from what it gave. The
 * getters are TRUE if there is an answer (*out is then the caller's). */
void     _gtk_file_chooser_ossys_note_folder (GtkFileChooser *chooser, GFile *folder);
void     _gtk_file_chooser_ossys_note_file   (GtkFileChooser *chooser, GFile *file);
gboolean _gtk_file_chooser_ossys_note_name   (GtkFileChooser *chooser, const char *name);
gboolean _gtk_file_chooser_ossys_files       (GtkFileChooser *chooser, GSList **out);
gboolean _gtk_file_chooser_ossys_folder      (GtkFileChooser *chooser, GFile **out);
gboolean _gtk_file_chooser_ossys_name        (GtkFileChooser *chooser, char **out);

G_END_DECLS

#endif
