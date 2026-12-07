// C ABI of rust/lens-harper (harper-core offline grammar). Usage: lens_harper_warm(); s = lens_harper_lint(t); lens_harper_free(s);
#ifndef LENS_HARPER_H
#define LENS_HARPER_H

/// Loads Harper's curated dictionary + lint group (~300 ms once) so later lints take ~1 ms.
void lens_harper_warm(void);
/// JSON array of lints for NUL-terminated UTF-8 text, ranges in UTF-16 units; NULL on error. Free with lens_harper_free.
char *lens_harper_lint(const char *utf8_text);
/// Frees a string returned by lens_harper_lint (NULL is a no-op).
void lens_harper_free(char *ptr);

#endif
