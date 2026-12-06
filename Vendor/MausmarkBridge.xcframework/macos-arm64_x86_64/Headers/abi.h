#ifndef MM_ABI_H
#define MM_ABI_H

// The C wire vocabulary. The code generator uses these same lists for JS.
// Explicit values make a layout change an intentional ABI change.
#define MM_NODE_KINDS(X) \
    X(DOC, 0) X(PARAGRAPH, 1) X(HEADING, 2) X(BLOCKQUOTE, 3) \
    X(LIST, 4) X(LIST_ITEM, 5) X(CODE_BLOCK, 6) X(HTML_BLOCK, 7) \
    X(THEMATIC_BREAK, 8) X(REF_DEFS, 9) X(REF_DEF, 10) \
    X(EMPH, 11) X(STRONG, 12) X(CODE_SPAN, 13) X(LINK, 14) \
    X(IMAGE, 15) X(HTML_INLINE, 16) X(SPAN, 17) X(CUSTOM, 18) \
    X(TEXT, 19) X(LITERAL_TEXT, 20) X(HARD_BREAK, 21) \
    X(URL, 22) X(TITLE, 23) X(LABEL, 24) X(BRACE_SPAN, 25) \
    X(TABLE, 26) X(TABLE_ROW, 27) X(TABLE_CELL, 28)

#define MM_REFERENCE_STYLES(X) \
    X(INLINE, 0) X(FULL, 1) X(COLLAPSED, 2) X(SHORTCUT, 3) \
    X(AUTOLINK_EMAIL, 4) X(AUTOLINK_URI, 5)

#define MM_JOINS(X) X(NONE, 0) X(SPACE, 1) X(NL, 2)
#define MM_TABLE_ALIGNMENTS(X) X(DEFAULT, 0) X(LEFT, 1) X(CENTER, 2) X(RIGHT, 3)
#define MM_LIST_FLAGS(X) X(ORDERED, 1) X(LOOSE, 2)
#define MM_DIALECTS(X) X(MARKDOWN, 0) X(COMMONMARK, 1)
#define MM_PARSE_FLAGS(X) MM_DIALECTS(X) X(NO_TABLE, 2)
#define MM_HTML_MODES(X) X(FULL, 0) X(FRAGMENT, 1) X(COMMONMARK, 2)

#define MM_ABI_VERSION 9

#endif
