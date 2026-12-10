/* Spell checking and the Office fonts' stand-ins as the GTK programs meet them (components/ossys-lgpl/ports/enchant/test/run.ts):
 * Enchant with its built-in Hunspell provider and the image's dictionaries, the user's own word list, and
 * fontconfig's answer for Office's font names with the image's configuration and cache. Part of OSSys
 * (LGPL-2.1-or-later). Prints "ok ..." lines, "FAIL ..." for anything wrong. */
#include <enchant.h>
#include <fontconfig/fontconfig.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int failed;
#define CHECK(c, ...) do { if (c) printf("ok "); else { printf("FAIL "); failed = 1; } printf(__VA_ARGS__); printf("\n"); } while (0)

static void listed(const char *const tag, const char *const name, const char *const desc, const char *const file, void *data) {
  (void)name; (void)desc; (void)file;
  char *seen = data;
  strncat(seen, tag, 200 - strlen(seen) - 2);
  strcat(seen, " ");
}

static int check(EnchantDict *d, const char *word) { return enchant_dict_check(d, word, -1) == 0; }

int main(void) {
  EnchantBroker *b = enchant_broker_init();
  char seen[200] = "";
  enchant_broker_list_dicts(b, listed, seen);
  CHECK(strstr(seen, "en_GB") && strstr(seen, "en_US"), "dictionaries listed: %s", seen);
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  EnchantDict *gb = enchant_broker_request_dict(b, "en_GB");
  clock_gettime(CLOCK_MONOTONIC, &t1);
  printf("(en_GB loaded in %ld ms)\n", (long)((t1.tv_sec - t0.tv_sec) * 1000 + (t1.tv_nsec - t0.tv_nsec) / 1000000));
  EnchantDict *us = enchant_broker_request_dict(b, "en_US");
  CHECK(gb && us, "en_GB and en_US given (%s)", enchant_broker_get_error(b) ? enchant_broker_get_error(b) : "");
  if (!gb || !us) return 1;
  CHECK(check(gb, "colour") && !check(gb, "color") && check(gb, "organise"), "en_GB: colour, organise right, color wrong");
  CHECK(check(us, "color") && !check(us, "colour"), "en_US: color right, colour wrong");
  size_t n = 0;
  char **s = enchant_dict_suggest(gb, "speling", -1, &n);
  int has = 0;
  for (size_t i = 0; i < n; i++) has |= strcmp(s[i], "spelling") == 0;
  CHECK(has, "en_GB suggests spelling for speling (%zu suggestions, first %s)", n, n ? s[0] : "none");
  enchant_dict_free_string_list(gb, s);
  CHECK(!check(gb, "ossysword"), "ossysword not a word yet");
  enchant_dict_add(gb, "ossysword", -1);
  enchant_broker_free_dict(b, gb);
  enchant_broker_free_dict(b, us);
  enchant_broker_free(b);
  /* The user's word list, read again by a new broker. */
  b = enchant_broker_init();
  gb = enchant_broker_request_dict(b, "en_GB");
  CHECK(gb && check(gb, "ossysword"), "the word added is in the user's list for the next broker");
  FILE *pwl = fopen("/home/.config/enchant/en_GB.dic", "r");
  CHECK(pwl != NULL, "the user's list is ~/.config/enchant/en_GB.dic");
  if (pwl) fclose(pwl);
  enchant_broker_free_dict(b, gb);
  enchant_broker_free(b);

  /* fontconfig: Office's names give their stand-ins. */
  static const char *const pairs[][2] = {
    { "Calibri", "Carlito" }, { "Cambria", "Caladea" }, { "Arial", "Liberation Sans" }, { "Helvetica", "Liberation Sans" },
    { "Times New Roman", "Liberation Serif" }, { "Courier New", "Liberation Mono" }, { "sans-serif", "DejaVu Sans" },
  };
  FcInit();
  for (size_t i = 0; i < sizeof pairs / sizeof pairs[0]; i++) {
    FcPattern *p = FcNameParse((const FcChar8 *)pairs[i][0]);
    FcConfigSubstitute(NULL, p, FcMatchPattern);
    FcDefaultSubstitute(p);
    FcResult r;
    FcPattern *m = FcFontMatch(NULL, p, &r);
    FcChar8 *family = NULL, *file = NULL;
    if (m) { FcPatternGetString(m, FC_FAMILY, 0, &family); FcPatternGetString(m, FC_FILE, 0, &file); }
    CHECK(family && strcmp((char *)family, pairs[i][1]) == 0, "%s is %s (%s)", pairs[i][0], family ? (char *)family : "nothing",
      file ? (char *)file : "");
    if (m) FcPatternDestroy(m);
    FcPatternDestroy(p);
  }
  return failed;
}
