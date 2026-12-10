/* What gspell asked ICU for (gspell/gspell-icu.c, replaced by this file in OSSys's build, components/ossys-lgpl/ports/gspell):
 * the name of a language from its code, "en_GB" as "English (United Kingdom)", for its language menus. Part of
 * OSSys (LGPL-2.1-or-later), written for it; a table of names in English, so gspell needs no ICU and its data (which
 * OSSys's ICU leaves out anyway). A language or region not in the table shows as its code. */
#include "gspell-icu.h"
#include <string.h>

static const char *const languages[][2] = {
  { "af", "Afrikaans" }, { "ar", "Arabic" }, { "bg", "Bulgarian" }, { "br", "Breton" }, { "ca", "Catalan" },
  { "cs", "Czech" }, { "cy", "Welsh" }, { "da", "Danish" }, { "de", "German" }, { "el", "Greek" },
  { "en", "English" }, { "eo", "Esperanto" }, { "es", "Spanish" }, { "et", "Estonian" }, { "eu", "Basque" },
  { "fa", "Persian" }, { "fi", "Finnish" }, { "fo", "Faroese" }, { "fr", "French" }, { "fy", "Western Frisian" },
  { "ga", "Irish" }, { "gd", "Scottish Gaelic" }, { "gl", "Galician" }, { "he", "Hebrew" }, { "hi", "Hindi" },
  { "hr", "Croatian" }, { "hu", "Hungarian" }, { "hy", "Armenian" }, { "id", "Indonesian" }, { "is", "Icelandic" },
  { "it", "Italian" }, { "ja", "Japanese" }, { "ko", "Korean" }, { "la", "Latin" }, { "lt", "Lithuanian" },
  { "lv", "Latvian" }, { "mt", "Maltese" }, { "nb", "Norwegian Bokmål" }, { "nl", "Dutch" },
  { "nn", "Norwegian Nynorsk" }, { "oc", "Occitan" }, { "pl", "Polish" }, { "pt", "Portuguese" },
  { "ro", "Romanian" }, { "ru", "Russian" }, { "sk", "Slovak" }, { "sl", "Slovenian" }, { "sq", "Albanian" },
  { "sr", "Serbian" }, { "sv", "Swedish" }, { "sw", "Swahili" }, { "tr", "Turkish" }, { "uk", "Ukrainian" },
  { "vi", "Vietnamese" }, { "zh", "Chinese" },
};
static const char *const regions[][2] = {
  { "AR", "Argentina" }, { "AT", "Austria" }, { "AU", "Australia" }, { "BE", "Belgium" }, { "BR", "Brazil" },
  { "CA", "Canada" }, { "CH", "Switzerland" }, { "CL", "Chile" }, { "CN", "China" }, { "CO", "Colombia" },
  { "DE", "Germany" }, { "DK", "Denmark" }, { "ES", "Spain" }, { "FR", "France" }, { "GB", "United Kingdom" },
  { "IE", "Ireland" }, { "IN", "India" }, { "IT", "Italy" }, { "LI", "Liechtenstein" }, { "LU", "Luxembourg" },
  { "MX", "Mexico" }, { "NL", "Netherlands" }, { "NO", "Norway" }, { "NZ", "New Zealand" }, { "PE", "Peru" },
  { "PT", "Portugal" }, { "SE", "Sweden" }, { "TW", "Taiwan" }, { "US", "United States" }, { "VE", "Venezuela" },
  { "ZA", "South Africa" },
};

static const char *find(const char *const table[][2], size_t n, const char *code, size_t len) {
  for (size_t i = 0; i < n; i++)
    if (strlen(table[i][0]) == len && strncmp(table[i][0], code, len) == 0) return table[i][1];
  return NULL;
}

char *_gspell_icu_loc_getDisplayNameSimple(const char *localeID, const char *inLocaleID) {
  (void)inLocaleID;
  if (localeID == NULL || *localeID == 0) return NULL;
  size_t len = strcspn(localeID, "_-.@");
  const char *language = find(languages, G_N_ELEMENTS(languages), localeID, len);
  if (language == NULL) return g_strdup(localeID);
  if (localeID[len] != '_' && localeID[len] != '-') return g_strdup(language);
  const char *rest = localeID + len + 1;
  size_t rlen = strcspn(rest, "_-.@");
  const char *region = find(regions, G_N_ELEMENTS(regions), rest, rlen);
  if (region != NULL) return g_strdup_printf("%s (%s)", language, region);
  return g_strdup_printf("%s (%.*s)", language, (int)rlen, rest);
}

char *_gspell_icu_get_language_name_from_code(const char *language_code, const char *inLocaleID) {
  return _gspell_icu_loc_getDisplayNameSimple(language_code, inLocaleID);
}
