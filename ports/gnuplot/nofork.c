/* fork for a program built with -ossys-sjlj that links GLib (OSSys's own; LGPL-2.1-or-later).
 *
 * Such a program has no Asyncify, so it cannot fork, and ossys-cc refuses the link if the C library's fork
 * is in it. GLib's process spawning (gspawn) and test utilities name fork, and come into the link with
 * Pango's GIO even where nothing calls them. This fork, linked in place of the C library's, fails as fork does
 * in a program without Asyncify: -1, ENOSYS. (posix_spawn, system and popen are the kernel's, and work.) */
#include <errno.h>
#include <unistd.h>

pid_t fork(void)
{
	errno = ENOSYS;
	return -1;
}
