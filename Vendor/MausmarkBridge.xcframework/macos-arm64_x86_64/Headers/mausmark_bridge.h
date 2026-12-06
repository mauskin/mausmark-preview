#ifndef MAUSMARK_BRIDGE_H
#define MAUSMARK_BRIDGE_H
#include <stddef.h>
#include <stdint.h>
#include "abi.h"
// Anonymous enums: Swift imports the constants as Int, matching mb_type/mb_level/mb_flags.
// mb_level holds the heading level, the text join, or the table cell alignment, by node kind.
enum {
#define MB_KIND(name, value) MB_##name = value,
    MM_NODE_KINDS(MB_KIND)
#undef MB_KIND
};
enum {
#define MB_JOIN(name, value) MB_JOIN_##name = value,
    MM_JOINS(MB_JOIN)
#undef MB_JOIN
};
enum {
#define MB_LIST(name, value) MB_LIST_##name = value,
    MM_LIST_FLAGS(MB_LIST)
#undef MB_LIST
};
enum {
#define MB_ALIGN(name, value) MB_ALIGN_##name = value,
    MM_TABLE_ALIGNMENTS(MB_ALIGN)
#undef MB_ALIGN
};
enum { MB_ABI_VERSION = MM_ABI_VERSION };
typedef struct MB_Document MB_Document;
MB_Document *mb_create(const uint8_t *bytes, size_t length);
void mb_destroy(MB_Document *document);
size_t mb_count(const MB_Document *document);
int mb_failed(const MB_Document *document);
int mb_type(const MB_Document *document, size_t index);
int mb_level(const MB_Document *document, size_t index);
int mb_flags(const MB_Document *document, size_t index);
size_t mb_end(const MB_Document *document, size_t index);
// Allocated UTF-8, caller frees with mb_free. join adds the node's join prefix;
// decode replaces CommonMark entities; field also handles backslash escapes.
char *mb_text(const MB_Document *document, size_t index, int join, int decode);
// Concatenates a run of same-type chunks from index (exclusive end in *next).
// lines: MB_LINES_NONE stops at a line join; MB_LINES_LITERAL joins lines with
// '\n'; MB_LINES_SOFT treats line joins as CommonMark soft breaks (a space).
enum { MB_LINES_NONE = 0, MB_LINES_LITERAL = 1, MB_LINES_SOFT = 2 };
char *mb_text_run(const MB_Document *document, size_t index, size_t end, int join, int decode, int lines, size_t *next);
char *mb_destination(MB_Document *document, size_t index);
// NULL means no title (or allocation failure, reported by mb_failed).
char *mb_title(MB_Document *document, size_t index);
size_t mb_content(MB_Document *document, size_t index);
void mb_free(void *p);
// The parser ABI version the library was built with; compare with MB_ABI_VERSION.
int mb_abi_version(void);
#endif
