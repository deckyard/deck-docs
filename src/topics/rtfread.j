# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the RTF reader.
# Spliced into docs.j via include - not a standalone module.
#
# Two passes. The tokenizer walks the bytes once into a kind byte and one
# packed eight-byte value per token (`RtfTokens`), finding runs of plain text
# with `binary.indexOf` and checking that the braces balance. The second pass
# walks the tokens with a stack of group states: character and paragraph
# formatting are group-scoped, as RTF defines them. Tables in the header
# destinations (fonts, colours, styles, lists, info) and pictures are read
# from their token range and jumped over; footnotes, the header, the footer
# and comments are flows of their own, pushed when their group opens. All
# accumulators are locals or fields indexed in place, never passed through a
# call that copies them.

/** A `{`. */
def const RTF_OPEN as int init 0;

/** A `}`. */
def const RTF_CLOSE as int init 1;

/** A control word: `words` holds it, `params` its parameter, `extras` 1 when it has one. */
def const RTF_WORD as int init 2;

/** A control symbol: `words` holds its character. */
def const RTF_SYMBOL as int init 3;

/** Text: `params` and `extras` are its byte range in the source. */
def const RTF_TEXT as int init 4;

/** A `\'hh` byte: `params` holds its value. */
def const RTF_HEX as int init 5;

/** `\binN` data: `params` and `extras` are its byte range in the source. */
def const RTF_BIN as int init 6;

/**
 * The factor a token's value packs its two parts with (2^28): a document is
 * smaller, so a byte position fits in the low part.
 */
def const RTF_SHIFT as int init 268435456;

/**
 * The most tokens (braces, control words and symbols, `\'hh` bytes, runs of
 * text) one RTF document may hold: 4 Mi, about 190,000 paragraphs as this
 * deck writes them. A token takes 9 bytes while reading, 36 MiB at the cap.
 */
def const RTF_MAX_TOKENS as int init 4194304;

/** The most cells one row definition may hold (Word stops at 63). */
def const RTF_MAX_DEFS as int init 16384;

/** How many token values the reader reads from the packed buffer at a time. */
def const RTF_WINDOW as int init 4096;

/** Control characters a document cannot hold; raw in RTF text they are dropped. */
def const RTF_CONTROLS as string init '[\x00-\x08\x0B\x0C\x0E-\x1F]';

/** The probes the tokenizer finds text boundaries with. */
def const RTF_PROBES as list of bytes init [
    encoding.encode("utf-8", '\'),
    encoding.encode("utf-8", '{'),
    encoding.encode("utf-8", '}'),
    encoding.encode("utf-8", "\r"),
    encoding.encode("utf-8", "\n")
];

/** Control words the reader acts on, to a dispatch code (see `rtfDocument`). */
def const RTF_CODES as map of string to int init {
    "b": 1,
    "i": 2,
    "ul": 3,
    "uld": 3,
    "uldash": 3,
    "uldashd": 3,
    "uldashdd": 3,
    "uldb": 3,
    "ulhwave": 3,
    "ulldash": 3,
    "ulth": 3,
    "ulthd": 3,
    "ulthdash": 3,
    "ulthdashd": 3,
    "ulthdashdd": 3,
    "ulthldash": 3,
    "ululdbwave": 3,
    "ulw": 3,
    "ulwave": 3,
    "ulnone": 4,
    "strike": 5,
    "striked": 5,
    "super": 7,
    "sub": 8,
    "nosupersub": 9,
    "f": 10,
    "fs": 11,
    "cf": 12,
    "highlight": 13,
    "cb": 14,
    "plain": 15,
    "v": 16,
    "deleted": 17,
    "revised": 18,
    "uc": 19,
    "pard": 30,
    "s": 31,
    "ql": 32,
    "qc": 33,
    "qr": 34,
    "qj": 35,
    "qd": 35,
    "ls": 36,
    "ilvl": 37,
    "intbl": 38,
    "itap": 39,
    "outlinelevel": 40,
    "pagebb": 41,
    "par": 50,
    "cell": 51,
    "nestcell": 52,
    "row": 53,
    "nestrow": 54,
    "sect": 55,
    "page": 56,
    "line": 57,
    "tab": 58,
    "u": 59,
    "trowd": 61,
    "cellx": 62,
    "clmgf": 63,
    "clmrg": 64,
    "clvmgf": 65,
    "clvmrg": 66,
    "trhdr": 67,
    "ansi": 70,
    "mac": 71,
    "pc": 72,
    "pca": 73,
    "ansicpg": 74,
    "deff": 75,
    "paperw": 76,
    "pgwsxn": 76,
    "paperh": 77,
    "pghsxn": 77,
    "margl": 78,
    "marglsxn": 78,
    "margr": 79,
    "margrsxn": 79,
    "margt": 80,
    "margtsxn": 80,
    "margb": 81,
    "margbsxn": 81
};

/** Control words that stand for a character. */
def const RTF_CHARS as map of string to string init {
    "emdash": "—",
    "endash": "–",
    "bullet": "•",
    "lquote": "‘",
    "rquote": "’",
    "ldblquote": "“",
    "rdblquote": "”",
    "enspace": " ",
    "emspace": " ",
    "qmspace": " ",
    "zwj": "‍",
    "zwnj": "‌",
    "zwbo": "​"
};

/**
 * Destinations the reader knows, to a code. 99 is a destination skipped
 * whole: a fallback (`\listtext`, `\nonshppict`), an index entry, a header
 * of a kind the model has no place for, or a table of revisions.
 */
def const RTF_DESTS as map of string to int init {
    "fonttbl": 1,
    "colortbl": 2,
    "stylesheet": 3,
    "info": 4,
    "listtable": 5,
    "listoverridetable": 6,
    "pict": 7,
    "footnote": 8,
    "header": 9,
    "headerr": 9,
    "footer": 10,
    "footerr": 10,
    "annotation": 11,
    "field": 12,
    "fldinst": 13,
    "fldrslt": 14,
    "atnid": 15,
    "atnauthor": 16,
    "atndate": 17,
    "pn": 18,
    "shppict": 19,
    "nesttableprops": 20,
    "upr": 21,
    "ud": 22,
    "listtext": 99,
    "pntext": 99,
    "pntxta": 99,
    "pntxtb": 99,
    "nonshppict": 99,
    "nonesttables": 99,
    "headerl": 99,
    "headerf": 99,
    "footerl": 99,
    "footerf": 99,
    "ftnsep": 99,
    "ftnsepc": 99,
    "ftncn": 99,
    "aftnsep": 99,
    "aftnsepc": 99,
    "aftncn": 99,
    "filetbl": 99,
    "revtbl": 99,
    "rsidtbl": 99,
    "template": 99,
    "tc": 99,
    "tcn": 99,
    "xe": 99,
    "txe": 99,
    "rxe": 99,
    "private": 99,
    "do": 99,
    "bkmkstart": 99,
    "bkmkend": 99,
    "datafield": 99
};

/** Monospace font names (lower case), beyond those the font table marks fixed-pitch. */
def const RTF_MONO_FONTS as list of string init [
    "courier",
    "courier new",
    "consolas",
    "lucida console",
    "lucida sans typewriter",
    "menlo",
    "monaco",
    "andale mono",
    "source code pro",
    "inconsolata",
    "cascadia code",
    "fira code",
    "fixedsys",
    "terminal"
];

/** The paragraph style names (lower case) that carry a role. */
def const RTF_ROLE_NAMES as map of string to string init {
    "title": "title",
    "subtitle": "subtitle",
    "quote": "quote",
    "quotations": "quote",
    "block text": "quote",
    "intense quote": "quote",
    "source code": "code",
    "preformatted text": "code",
    "html preformatted": "code",
    "code": "code",
    "caption": "caption",
    "term": "term",
    "definition term": "term",
    "list heading": "term",
    "definition": "definition",
    "list contents": "definition",
    "horizontal rule": "rule",
    "horizontal line": "rule"
};

/** List number formats by `\levelnfc` code; any other code reads as decimal. */
def const RTF_NFC as map of int to string init {
    0: "decimal",
    1: "upperRoman",
    2: "lowerRoman",
    3: "upperLetter",
    4: "lowerLetter",
    22: "decimal",
    23: "bullet",
    255: "bullet"
};

/**
 * The tokens of an RTF document. Each token is a kind and one packed value
 * `a * RTF_SHIFT + b`, `b` in `0..RTF_SHIFT - 1`: for a `{` `a` is the index
 * of its `}`; for a control word `a` is its parameter and `b` its name's
 * index in `names` times two, plus one when it has a parameter; for a
 * control symbol `b` is its name's index times two; for `\'hh` `a` is the
 * byte; for text and `\bin` data `a` and `b` are its byte range in the document,
 * which the readers take beside the tokens.
 *
 * @field kinds {bytes} each token's kind (`RTF_OPEN` ...)
 * @field vals {bytes} each token's packed value, eight bytes little-endian
 * @field names {list of string} the control words and symbols, each once
 * @field codes {list of int} each name's dispatch code in `RTF_CODES`, 0 for none
 */
def struct RtfTokens {
    kinds as bytes,
    vals as bytes,
    names as list of string,
    codes as list of int
};

/**
 * A font table entry.
 *
 * @field name {string} the family name, `""` when it could not be decoded
 * @field cp {int} its code page, 0 for the document's
 * @field mono {bool} whether it is monospace
 */
def struct RtfFont {
    name as string,
    cp as int,
    mono as bool
};

/**
 * A paragraph style as read: its role and the character formatting a
 * paragraph of it has without saying so.
 *
 * @field role {string} the paragraph role
 * @field level {int} a heading's level
 * @field bold {bool} bold
 * @field italic {bool} italic
 * @field underline {bool} underlined
 * @field strike {bool} struck through
 * @field font {int} font number
 * @field size {int} size in half-points
 * @field color {int} colour table index
 */
def struct RtfStyleInfo {
    role as string,
    level as int,
    bold as bool,
    italic as bool,
    underline as bool,
    strike as bool,
    font as int,
    size as int,
    color as int
};

/**
 * What the header destinations said.
 *
 * @field cp {int} the document's code page
 * @field deff {int} the default font
 * @field fonts {map of int to RtfFont} the font table
 * @field colors {list of string} the colour table, `""` for automatic
 * @field styles {map of int to RtfStyleInfo} the paragraph styles by number
 * @field listDefs {map of int to ListDef} list definitions by `\listid`
 * @field lsMap {map of int to int} `\ls` number to `Document.lists` position (1-based)
 * @field codeFont {string} the code style's font, which a code run does not keep as its own
 */
def struct RtfInfo {
    cp as int,
    deff as int,
    fonts as map of int to RtfFont,
    colors as list of string,
    styles as map of int to RtfStyleInfo,
    listDefs as map of int to ListDef,
    lsMap as map of int to int,
    codeFont as string
};

/**
 * The state of one group: character and paragraph formatting, and what the
 * group is.
 *
 * @field bold {bool} bold
 * @field italic {bool} italic
 * @field underline {bool} underlined
 * @field strike {bool} struck through
 * @field superscript {bool} raised
 * @field subscript {bool} lowered
 * @field hidden {bool} hidden text, which is dropped
 * @field font {int} font number
 * @field size {int} size in half-points
 * @field color {int} colour table index
 * @field highlight {int} highlight colour index, 0 for none
 * @field change {string} `""`, `"insert"` or `"delete"`
 * @field uc {int} fallback characters after each `\uN`
 * @field link {string} the hyperlink target of a field result
 * @field field {string} the instruction of the field this group is
 * @field ends {int} the destination code that closes with this group, 0 for none
 * @field nestProps {bool} inside `\nesttableprops`
 * @field style {int} paragraph style number
 * @field align {string} paragraph alignment
 * @field ls {int} list override number, 0 for none
 * @field ilvl {int} list level
 * @field intbl {bool} the paragraph is in a table
 * @field itap {int} the paragraph's table depth as given by `\itap`
 * @field outline {int} outline level, -1 for none
 * @field pagebb {bool} a page break before the paragraph
 * @field pnList {int} an old-style numbered paragraph's list, 0 for none
 * @field pnLevel {int} its level
 */
def struct RtfState {
    bold as bool,
    italic as bool,
    underline as bool,
    strike as bool,
    superscript as bool,
    subscript as bool,
    hidden as bool,
    font as int,
    size as int,
    color as int,
    highlight as int,
    change as string,
    uc as int,
    link as string,
    field as string,
    ends as int,
    nestProps as bool,
    style as int,
    align as string,
    ls as int,
    ilvl as int,
    intbl as bool,
    itap as int,
    outline as int,
    pagebb as bool,
    pnList as int,
    pnLevel as int
};

/**
 * One cell of a row definition.
 *
 * @field right {int} its right edge in twips
 * @field hmerge {int} 1 for `\clmgf`, 2 for `\clmrg`, else 0
 * @field vmerge {int} 1 for `\clvmgf`, 2 for `\clvmrg`, else 0
 */
def struct RtfCellDef {
    right as int,
    hmerge as int,
    vmerge as int
};

/**
 * A finished row before its spans are resolved.
 *
 * @field cells {list of Cell} its cells, one per RTF cell
 * @field defs {list of RtfCellDef} its row definition, no longer than `cells`
 * @field header {bool} whether it repeats as a header (`\trhdr`)
 */
def struct RtfRow {
    cells as list of Cell,
    defs as list of RtfCellDef,
    header as bool
};

/**
 * A table being read at one depth.
 *
 * @field rows {list of RtfRow} its finished rows
 * @field cells {list of Cell} the current row's finished cells
 * @field blocks {list of Block} the current cell's blocks
 * @field open {bool} whether the current cell has content
 */
def struct RtfTable {
    rows as list of RtfRow,
    cells as list of Cell,
    blocks as list of Block,
    open as bool
};

/**
 * One flow of text: the body, a footnote, the header, the footer or a comment.
 *
 * @field blocks {list of Block} its finished blocks
 * @field inlines {list of Inline} the current paragraph's inlines
 * @field pieces {list of string} text not yet made an inline
 * @field pstyle {RunStyle} the formatting of `pieces`
 * @field plink {string} their link
 * @field pchange {string} their tracked change
 * @field pageOnly {bool} the current paragraph holds only a page break
 * @field tables {list of RtfTable} the open tables, outermost first; entries
 *   from `level` on are empty
 * @field level {int} how many tables are open
 * @field defs {list of list of RtfCellDef} the row definition being read, per depth
 * @field headers {list of bool} whether that row is a header row, per depth
 * @field defLevel {int} the depth `\cellx` adds to
 * @field cellH {int} the horizontal merge of the next `\cellx`
 * @field cellV {int} the vertical merge of the next `\cellx`
 * @field placed {int} the blocks placed in every flow so far, kept on the body flow
 * @field cells {int} the table cells ended in every flow so far, kept on the body flow
 * @field chars {int} the characters of text read in every flow so far, kept on the body flow
 * @field runs {int} the inlines read in every flow so far, kept on the body flow
 */
def struct RtfFlow {
    blocks as list of Block,
    inlines as list of Inline,
    pieces as list of string,
    pstyle as RunStyle,
    plink as string,
    pchange as string,
    pageOnly as bool,
    tables as list of RtfTable,
    level as int,
    defs as list of list of RtfCellDef,
    headers as list of bool,
    defLevel as int,
    cellH as int,
    cellV as int,
    placed as int,
    cells as int,
    chars as int,
    runs as int
};

/**
 * A picture as read.
 *
 * @field kind {int} 1 PNG, 2 JPEG, -1 a format the model cannot hold, 0 none given
 * @field data {bytes} the picture
 * @field width {int} display width in pixels, 0 when not given
 * @field height {int} display height in pixels, 0 when not given
 * @field alt {string} its description
 */
def struct RtfPict {
    kind as int,
    data as bytes,
    width as int,
    height as int,
    alt as string
};

/**
 * Read an RTF document.
 *
 * Text, paragraph roles from the stylesheet, character formatting, lists,
 * tables with spans and nesting, hyperlink fields, footnotes, comments, PNG
 * and JPEG pictures, the header, the footer, the document properties and the
 * page are read. Single-byte text is decoded through the code page of its
 * font's character set or the document's (`\ansicpg`); code pages 1250 to
 * 1258 and Mac Roman are supported. Unknown control words and `{\*...}`
 * destinations are skipped, as RTF requires; pictures in other formats (WMF,
 * EMF, PICT, DIB) are left out.
 *
 * What the model cannot hold is made to fit: a font size is cut to 2..3276
 * half-points, a page side to 1..`MAX_PAGE_TWIPS` twips (a side of 0 or less
 * is ignored) and margins that leave no room for text are narrowed, a
 * negative margin is taken as its size, a picture size past `MAX_PICTURE_PX`
 * is replaced by the picture's own, a date out of range is dropped, a note in
 * a note becomes text, and control characters, U+FFFE and U+FFFF are dropped.
 *
 * @param b {bytes} the `.rtf` file
 * @return {Document} the document, one `checkDocument` accepts
 * @throws {Error} kind "docs" for a file that is not RTF, unbalanced braces, a
 *   byte in an unsupported code page, a malformed picture, a `\uN` outside
 *   -32768..65535, an unpaired surrogate, a negative `\ucN`; kind "limit" for
 *   groups nested past `MAX_NESTING`, more than `RTF_MAX_TOKENS` tokens,
 *   `MAX_BLOCKS` blocks, `MAX_CELLS` cells, `RTF_MAX_DEFS` cells in a row
 *   definition, `MAX_DOC_INLINES` inlines, `MAX_INLINES` inlines in a
 *   paragraph, `MAX_TEXT` characters, or a span past `MAX_SPAN`
 * @example
 *   def d as docs.Document init docs.readRtf(fs.readBytes("letter.rtf"));
 */
export func readRtf(b as bytes) as Document {
    def d as Document init newDocument();
    try {
        $d = rtfDocument(rtfTokenize($b), $b);
        checkDocument($d);
    } catch (e) {
        rethrowAs($e, "RTF");
    }
    return $d;
}

/**
 * The tokens of a document, checked to be RTF with balanced braces.
 *
 * @param src {bytes} the document
 * @return {RtfTokens} the tokens
 * @throws {Error} kind "docs" for a document not starting with `{\rtf1`,
 *   unbalanced braces, a malformed control word or content after the last
 *   brace; kind "limit" for groups nested past `MAX_NESTING`, more than
 *   `RTF_MAX_TOKENS` tokens or a document of `RTF_SHIFT` bytes or more
 */
func rtfTokenize(src as bytes) {
    def n as int init len($src);
    if ($n < 6 or $src[..6] != encoding.encode("utf-8", '{\rtf1')) {
        fail("not an RTF document: it does not start with " + quoted('{\rtf1'));
    }
    if ($n >= RTF_SHIFT) {
        failLimit("an RTF document of " + convert.toString($n) + " bytes, more than 256 MiB");
    }
    rtfPrecount($src);
    def kinds as bytes init binary.make(0);
    def vals as bytes init binary.make(8192);
    def names as list of string init [];
    def codes as list of int init [];
    def ids as map of string to int init {};
    def stack as list of int init [];
    def top as int init 0;
    # The next position of each probe at or after i, -1 until searched.
    def next as list of int init [-1, -1, -1, -1, -1];
    def i as int init 0;
    def closed as bool init false;
    while ($i < $n and not $closed) {
        if (len($kinds) * 8 >= len($vals)) {
            # Full: doubled, up to the cap.
            if (len($kinds) >= RTF_MAX_TOKENS) {
                failLimit("more than " + convert.toString(RTF_MAX_TOKENS) + " RTF tokens");
            }
            $vals = binary.concat(
                $vals,
                binary.make(math.min(len($vals), RTF_MAX_TOKENS * 8 - len($vals))));
        }
        def c as int init $src[$i];
        if ($c == 0x5c) {
            if ($i + 1 >= $n) {
                fail("a backslash at the end of the document");
            }
            def c2 as int init $src[$i + 1] | 0x20;
            if ($c2 >= 0x61 and $c2 <= 0x7a) {
                def j as int init $i + 2;
                while ($j < $n) {
                    def l as int init $src[$j] | 0x20;
                    if ($l < 0x61 or $l > 0x7a) {
                        break;
                    }
                    $j = $j + 1;
                }
                if ($j - $i - 1 > 32) {
                    fail("a control word longer than 32 letters at byte " + convert.toString($i));
                }
                def word as string init encoding.decode("ascii", $src[$i + 1..$j]);
                def neg as bool init false;
                if ($j + 1 < $n and $src[$j] == 0x2d and $src[$j + 1] >= 0x30 and $src[$j + 1] <=
                    0x39) {
                    $neg = true;
                    $j = $j + 1;
                }
                def ds as int init $j;
                def v as int init 0;
                while ($j < $n and $src[$j] >= 0x30 and $src[$j] <= 0x39) {
                    $v = $v * 10 + $src[$j] - 0x30;
                    $j = $j + 1;
                    if ($j - $ds > 10) {
                        fail("a control word parameter longer than 10 digits at byte " +
                            convert.toString($i));
                    }
                }
                def has as int init 0;
                if ($j > $ds) {
                    $has = 1;
                }
                if ($neg) {
                    $v = -$v;
                }
                if ($j < $n and $src[$j] == 0x20) {
                    $j = $j + 1;
                }
                if ($has == 1 and $word == "bin") {
                    if ($v < 0 or $j + $v > $n) {
                        fail("\\bin data runs past the end of the document");
                    }
                    $vals = binary.setInt(
                        "le",
                        $vals,
                        len($kinds) * 8,
                        $j * RTF_SHIFT + $j + $v,
                        8);
                    $kinds[] = RTF_BIN;
                    $i = $j + $v;
                } else {
                    def id as int init len($names);
                    if (maps.has($ids, $word)) {
                        $id = $ids[$word];
                    } else {
                        $ids[$word] = $id;
                        $names[] = $word;
                        if (maps.has(RTF_CODES, $word)) {
                            $codes[] = RTF_CODES[$word];
                        } else {
                            $codes[] = 0;
                        }
                    }
                    $vals = binary.setInt(
                        "le",
                        $vals,
                        len($kinds) * 8,
                        $v * RTF_SHIFT + $id * 2 + $has,
                        8);
                    $kinds[] = RTF_WORD;
                    $i = $j;
                }
            } elseif ($c2 == 0x27) {
                if ($i + 3 >= $n) {
                    fail("a \\' escape at the end of the document");
                }
                def hi as int init rtfHexDigit($src[$i + 2]);
                def lo as int init rtfHexDigit($src[$i + 3]);
                if ($hi < 0 or $lo < 0) {
                    fail("a \\' escape without two hex digits at byte " + convert.toString($i));
                }
                $vals = binary.setInt(
                    "le",
                    $vals,
                    len($kinds) * 8,
                    ($hi * 16 + $lo) * RTF_SHIFT,
                    8);
                $kinds[] = RTF_HEX;
                $i = $i + 4;
            } else {
                def sym as string init convert.fromCodepoint($src[$i + 1]);
                if ($src[$i + 1] == 0x0d) {
                    $sym = "\n";
                }
                def id as int init len($names);
                if (maps.has($ids, $sym)) {
                    $id = $ids[$sym];
                } else {
                    $ids[$sym] = $id;
                    $names[] = $sym;
                    $codes[] = 0;
                }
                $vals = binary.setInt("le", $vals, len($kinds) * 8, $id * 2, 8);
                $kinds[] = RTF_SYMBOL;
                $i = $i + 2;
            }
        } elseif ($c == 0x7b) {
            if ($top >= MAX_NESTING) {
                failLimit("RTF groups nested more than " + convert.toString(MAX_NESTING) + " deep");
            }
            if ($top < len($stack)) {
                $stack[$top] = len($kinds);
            } else {
                $stack[] = len($kinds);
            }
            $top = $top + 1;
            $vals = binary.setInt("le", $vals, len($kinds) * 8, 0, 8);
            $kinds[] = RTF_OPEN;
            $i = $i + 1;
        } elseif ($c == 0x7d) {
            if ($top == 0) {
                fail("unbalanced braces: a closing brace at byte " + convert.toString($i) +
                    " closes no group");
            }
            $top = $top - 1;
            $vals = binary.setInt("le", $vals, $stack[$top] * 8, len($kinds) * RTF_SHIFT, 8);
            $vals = binary.setInt("le", $vals, len($kinds) * 8, 0, 8);
            $kinds[] = RTF_CLOSE;
            $i = $i + 1;
            $closed = $top == 0;
        } elseif ($c == 0x0d or $c == 0x0a) {
            $i = $i + 1;
        } else {
            def end as int init $n;
            for (def k in 0..5) {
                if ($next[$k] < $i) {
                    $next[$k] = binary.indexOf($src, RTF_PROBES[$k], $i);
                    if ($next[$k] < 0) {
                        $next[$k] = $n;
                    }
                }
                if ($next[$k] < $end) {
                    $end = $next[$k];
                }
            }
            $vals = binary.setInt("le", $vals, len($kinds) * 8, $i * RTF_SHIFT + $end, 8);
            $kinds[] = RTF_TEXT;
            $i = $end;
        }
    }
    if (not $closed) {
        fail("unbalanced braces: " + convert.toString($top) + " groups are not closed");
    }
    while ($i < $n) {
        def c as int init $src[$i];
        if ($c != 0x20 and $c != 0x0d and $c != 0x0a and $c != 0x09 and $c != 0) {
            fail("content after the document's closing brace at byte " + convert.toString($i));
        }
        $i = $i + 1;
    }
    return RtfTokens{kinds: $kinds, vals: $vals, names: $names, codes: $codes};
}

/**
 * Refuse a document that holds more control words and symbols than
 * `RTF_MAX_TOKENS`, before tokenizing it: each backslash that is not the
 * second of an escaped `\\` starts a token. Counted only for a document that
 * could pass the cap and holds no `\bin` data, whose bytes are not tokens.
 *
 * @param src {bytes} the document
 * @throws {Error} kind "limit" past `RTF_MAX_TOKENS`
 */
func rtfPrecount(src as bytes) {
    if (len($src) <= RTF_MAX_TOKENS) {
        return;
    }
    def s as string init encoding.decode("iso-8859-1", $src);
    if (strings.contains($s, '\bin')) {
        return;
    }
    def words as int init strings.count($s, '\') - strings.count($s, '\\');
    if ($words > RTF_MAX_TOKENS) {
        failLimit("more than " + convert.toString(RTF_MAX_TOKENS) + " RTF tokens");
    }
}

/**
 * The first part of a token's value: a `{`'s matching `}`, a word's
 * parameter, a `\'hh` byte, or where text or `\bin` data starts.
 *
 * @param tk {RtfTokens} the tokens
 * @param i {int} the token
 * @return {int} the value
 */
func rtfA(tk as RtfTokens, i as int) {
    return binary.readInt("le", $tk.vals, $i * 8, 8) // RTF_SHIFT;
}

/**
 * Where text or `\bin` data ends.
 *
 * @param tk {RtfTokens} the tokens
 * @param i {int} the token
 * @return {int} the byte after its last
 */
func rtfB(tk as RtfTokens, i as int) {
    return binary.readInt("le", $tk.vals, $i * 8, 8) % RTF_SHIFT;
}

/**
 * A control word's or symbol's name.
 *
 * @param tk {RtfTokens} the tokens
 * @param i {int} the token, a control word or symbol
 * @return {string} the name
 */
func rtfName(tk as RtfTokens, i as int) {
    return $tk.names[(binary.readInt("le", $tk.vals, $i * 8, 8) % RTF_SHIFT) >> 1];
}

/**
 * Whether a control word has a parameter.
 *
 * @param tk {RtfTokens} the tokens
 * @param i {int} the token, a control word
 * @return {bool} true when it has one
 */
func rtfHas(tk as RtfTokens, i as int) {
    return binary.readInt("le", $tk.vals, $i * 8, 8) % 2 == 1;
}

/**
 * Whether a token is the control word or symbol `name`.
 *
 * @param tk {RtfTokens} the tokens
 * @param i {int} the token
 * @param name {string} the name
 * @return {bool} true when it is
 */
func rtfIs(tk as RtfTokens, i as int, name as string) {
    def k as int init $tk.kinds[$i];
    return ($k == RTF_WORD or $k == RTF_SYMBOL) and rtfName($tk, $i) == $name;
}

/**
 * The value of a hex digit.
 *
 * @param c {int} the byte
 * @return {int} 0 to 15, or -1 for a byte that is not a hex digit
 */
func rtfHexDigit(c as int) {
    if ($c >= 0x30 and $c <= 0x39) {
        return $c - 0x30;
    }
    if ($c >= 0x61 and $c <= 0x66) {
        return $c - 0x57;
    }
    if ($c >= 0x41 and $c <= 0x46) {
        return $c - 0x37;
    }
    return -1;
}

/**
 * The state of the document's outermost group.
 *
 * @return {RtfState} default character and paragraph formatting
 */
func rtfBaseState() {
    return RtfState{
        bold: false,
        italic: false,
        underline: false,
        strike: false,
        superscript: false,
        subscript: false,
        hidden: false,
        font: 0,
        size: 24,
        color: 0,
        highlight: 0,
        change: "",
        uc: 1,
        link: "",
        field: "",
        ends: 0,
        nestProps: false,
        style: 0,
        align: "",
        ls: 0,
        ilvl: 0,
        intbl: false,
        itap: 0,
        outline: -1,
        pagebb: false,
        pnList: 0,
        pnLevel: 0
    };
}

/**
 * An empty flow.
 *
 * @return {RtfFlow} the flow
 */
func rtfNewFlow() {
    return RtfFlow{
        blocks: [],
        inlines: [],
        pieces: [],
        pstyle: plain(),
        plink: "",
        pchange: "",
        pageOnly: false,
        tables: [],
        level: 0,
        defs: [],
        headers: [],
        defLevel: 1,
        cellH: 0,
        cellV: 0,
        placed: 0,
        cells: 0,
        chars: 0,
        runs: 0
    };
}

/**
 * Walk the tokens into a document.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @return {Document} the document
 * @throws {Error} kind "docs" for malformed content; kind "limit" past a cap
 */
func rtfDocument(tk as RtfTokens, src as bytes) {
    def doc as Document init newDocument();
    $doc.page = Page{
        width: 12240,
        height: 15840,
        marginTop: 1440,
        marginBottom: 1440,
        marginLeft: 1800,
        marginRight: 1800
    };
    def ctx as RtfInfo init RtfInfo{
        cp: 1252,
        deff: 0,
        fonts: {},
        colors: [""],
        styles: {},
        listDefs: {},
        lsMap: {},
        codeFont: RTF_CODE_FONT
    };
    def st as RtfState init rtfBaseState();
    def stack as list of RtfState init [];
    def top as int init 0;
    def flows as list of RtfFlow init [rtfNewFlow()];
    def fl as int init 0;
    def cur as RunStyle init plain();
    def dirty as bool init true;
    def skip as int init 0;
    def high as int init -1;
    def tables as map of int to list of string init {};
    def headerDone as bool init false;
    def footerDone as bool init false;
    def author as string init "";
    def initials as string init "";
    def date as string init "";
    def pnKey as string init "";
    def pnId as int init 0;
    # How many footnote flows are open: a note in a note becomes text.
    def inNote as int init 0;
    def n as int init len($tk.kinds);
    # The values of tokens base to base + len(win) - 1, read in one call.
    def win as list of int init [];
    def base as int init 0;
    def i as int init 0;
    while ($i < $n) {
        if ($i - $base >= len($win)) {
            $base = $i;
            $win = binary.readInts("le", $tk.vals, $i * 8, math.min(RTF_WINDOW, $n - $i), 8);
        }
        def k as int init $tk.kinds[$i];
        def v as int init $win[$i - $base];
        if ($skip > 0 and $k != RTF_TEXT and $k != RTF_OPEN and $k != RTF_CLOSE) {
            # The fallback after \uN: a control word or symbol, a \'hh or \bin
            # data counts as one character, and is skipped, not acted on.
            $skip = $skip - 1;
            $i = $i + 1;
            continue;
        }
        def code as int init 0;
        if ($k == RTF_WORD) {
            $code = $tk.codes[($v % RTF_SHIFT) >> 1];
        }
        if ($high >= 0 and $k != RTF_TEXT and $code != 59) {
            fail("an unpaired UTF-16 surrogate in a \\u escape");
        }
        def piece as string init "";
        def special as string init "";
        if ($k == RTF_TEXT) {
            def a as int init $v // RTF_SHIFT;
            def b as int init $v % RTF_SHIFT;
            if ($skip > 0) {
                def drop as int init math.min($skip, $b - $a);
                $a = $a + $drop;
                $skip = $skip - $drop;
            }
            if ($a < $b) {
                if ($high >= 0) {
                    fail("an unpaired UTF-16 surrogate in a \\u escape");
                }
                if (not $st.hidden) {
                    $piece = rtfDecode($src[$a..$b], rtfFontCp($ctx, $st.font));
                }
            }
        } elseif ($k == RTF_WORD) {
            def p as int init $v // RTF_SHIFT;
            def has as bool init $v % 2 == 1;
            if ($code == 0) {
                if (not $st.hidden) {
                    def w as string init $tk.names[($v % RTF_SHIFT) >> 1];
                    if (maps.has(RTF_CHARS, $w)) {
                        $piece = RTF_CHARS[$w];
                    }
                }
            } elseif ($code < 30) {
                $st = rtfCharWord($st, $code, $p, $has, $ctx.deff);
                $dirty = true;
            } elseif ($code < 50) {
                $st = rtfParaWord($st, $code, $p, $has);
                $dirty = true;
            } elseif ($code == 50) {
                $flows = rtfEndPara($flows, $fl, $st, $ctx, rtfLevel($st), true);
                if ($st.pnList == 0) {
                    $pnKey = "";
                }
            } elseif ($code == 51 or $code == 52) {
                def lvl as int init math.max(rtfLevel($st), 1);
                $flows = rtfEndPara($flows, $fl, $st, $ctx, $lvl, true);
                $flows = rtfEndCell($flows, $fl, $lvl);
            } elseif ($code == 53 or $code == 54) {
                def lvl as int init 1;
                if ($code == 54) {
                    $lvl = math.max(rtfLevel($st), 1);
                }
                $flows = rtfEndPara($flows, $fl, $st, $ctx, $lvl, false);
                $flows = rtfEndRow($flows, $fl, $lvl);
            } elseif ($code == 55) {
                $flows = rtfEndPara($flows, $fl, $st, $ctx, rtfLevel($st), false);
            } elseif ($code == 56) {
                $flows = rtfEndPara($flows, $fl, $st, $ctx, rtfLevel($st), false);
                $flows = rtfPlace($flows, $fl, pageBreak(), rtfLevel($st));
                $flows[$fl].pageOnly = true;
            } elseif ($code == 57 and not $st.hidden) {
                $special = "break";
            } elseif ($code == 58 and not $st.hidden) {
                $special = "tab";
            } elseif ($code == 59 and $has) {
                def u as int init rtfUnit($p);
                if ($u >= 0xD800 and $u < 0xDC00) {
                    if ($high >= 0) {
                        fail("an unpaired UTF-16 surrogate in a \\u escape");
                    }
                    $high = $u;
                } elseif ($u >= 0xDC00 and $u < 0xE000) {
                    if ($high < 0) {
                        fail("an unpaired UTF-16 surrogate in a \\u escape");
                    }
                    if (not $st.hidden) {
                        $piece = convert.fromCodepoint(0x10000 + (($high - 0xD800) << 10) +
                            ($u - 0xDC00));
                    }
                    $high = -1;
                } else {
                    if ($high >= 0) {
                        fail("an unpaired UTF-16 surrogate in a \\u escape");
                    }
                    if (not $st.hidden) {
                        $piece = rtfUnitText($u);
                    }
                }
                $skip = $st.uc;
            } elseif ($code >= 61 and $code < 70) {
                $flows = rtfRowWord($flows, $fl, $st, $code, $p);
            } elseif ($code >= 70) {
                $ctx = rtfDocWord($ctx, $code, $p);
                $doc.page = rtfPageWord($doc.page, $code, $p);
                if ($code == 75) {
                    $st.font = $p;
                    $dirty = true;
                }
            }
        } elseif ($k == RTF_HEX) {
            if (not $st.hidden) {
                def cp as int init rtfFontCp($ctx, $st.font);
                if (not maps.has($tables, $cp)) {
                    $tables[$cp] = rtfCodeTable($cp);
                }
                # A run of \'hh (text in a non-Latin code page) becomes one piece.
                def run as list of string init [];
                while (true) {
                    def byte as int init binary.readInt("le", $tk.vals, $i * 8, 8) // RTF_SHIFT;
                    def ch as string init $tables[$cp][$byte];
                    if ($ch == "" and $byte >= 0x80) {
                        rtfBadByte($byte, $cp);
                    }
                    $run[] = $ch;
                    if ($i + 1 >= $n or $tk.kinds[$i + 1] != RTF_HEX) {
                        break;
                    }
                    $i = $i + 1;
                }
                $piece = strings.join($run, "");
            }
        } elseif ($k == RTF_SYMBOL) {
            def sym as string init $tk.names[($v % RTF_SHIFT) >> 1];
            if ($sym == "\n") {
                $flows = rtfEndPara($flows, $fl, $st, $ctx, rtfLevel($st), true);
            } elseif ($st.hidden) {
                $piece = "";
            } elseif ($sym == '\' or $sym == '{' or $sym == '}') {
                $piece = $sym;
            } elseif ($sym == "~") {
                $piece = " ";
            } elseif ($sym == "_") {
                $piece = "‑";
            }
        } elseif ($k == RTF_OPEN) {
            $skip = 0;
            def j as int init $i + 1;
            def starred as bool init false;
            if ($j < $n and rtfIs($tk, $j, "*")) {
                $starred = true;
                $j = $j + 1;
            }
            def dest as int init 0;
            if ($j < $n and $tk.kinds[$j] == RTF_WORD and maps.has(RTF_DESTS, rtfName($tk, $j))) {
                $dest = RTF_DESTS[rtfName($tk, $j)];
            } elseif ($starred) {
                $dest = 99;
            }
            def close as int init $v // RTF_SHIFT;
            if ($dest == 14 and $fl == 0 and rtfContentsDepth($st.field) > 0) {
                # A table of contents: one block; its result, the headings it
                # lists, is left out.
                $flows = rtfEndPara($flows, $fl, $st, $ctx, rtfLevel($st), false);
                $flows = rtfPlace(
                    $flows,
                    $fl,
                    contents(rtfContentsDepth($st.field), ""),
                    rtfLevel($st));
                $i = $close + 1;
                continue;
            }
            if ($dest == 99 or ($dest == 9 and $headerDone) or ($dest == 10 and $footerDone)) {
                $i = $close + 1;
                continue;
            }
            if ($dest >= 1 and $dest <= 7 or $dest == 13 or ($dest >= 15 and $dest <= 18)) {
                # A destination read from its token range and jumped over.
                if ($dest == 1) {
                    $ctx.fonts = rtfReadFonts($tk, $src, $j + 1, $close, $ctx.cp);
                } elseif ($dest == 2) {
                    $ctx.colors = rtfReadColors($tk, $src, $j + 1, $close);
                } elseif ($dest == 3) {
                    $ctx.styles = rtfReadStyles($tk, $src, $j + 1, $close, $ctx);
                    if (rtfStyleFont($ctx, "code", 0) != "") {
                        $ctx.codeFont = rtfStyleFont($ctx, "code", 0);
                    }
                } elseif ($dest == 4) {
                    $doc.meta = rtfReadInfo($tk, $src, $j + 1, $close, $ctx.cp);
                } elseif ($dest == 5) {
                    $ctx.listDefs = rtfListTable($tk, $j + 1, $close);
                } elseif ($dest == 6) {
                    for (def o in rtfOverrides($tk, $j + 1, $close)) {
                        def ld as ListDef init bullets();
                        if (maps.has($ctx.listDefs, $o[1])) {
                            $ld = $ctx.listDefs[$o[1]];
                        }
                        if ($o[2] > 0) {
                            $ld.start = $o[2];
                        }
                        $doc.lists[] = $ld;
                        $ctx.lsMap[$o[0]] = len($doc.lists);
                    }
                } elseif ($dest == 7) {
                    def pic as RtfPict init rtfReadPicture($tk, $src, $j + 1, $close, $ctx.cp);
                    if ($pic.kind > 0 and not $st.hidden) {
                        def m as Media init rtfMedia($pic, len($doc.media) + 1);
                        $doc.media[] = $m;
                        $flows = rtfFlush($flows, $fl);
                        $flows = rtfAddInline($flows, $fl, image($m.name, $pic.alt));
                    }
                } elseif ($dest == 13) {
                    $st.field = rtfRangeText($tk, $src, $j + 1, $close, $ctx.cp);
                } elseif ($dest == 15) {
                    $initials = strings.trim(rtfRangeText($tk, $src, $j + 1, $close, $ctx.cp));
                } elseif ($dest == 16) {
                    $author = strings.trim(rtfRangeText($tk, $src, $j + 1, $close, $ctx.cp));
                } elseif ($dest == 17) {
                    $date = rtfDttm(strings.trim(rtfRangeText($tk, $src, $j + 1, $close, $ctx.cp)));
                } elseif ($dest == 18) {
                    def pn as list of int init rtfPn($tk, $j + 1, $close);
                    if ($pn[0] > 0) {
                        def key as string init convert.toString($pn[0]) + "/" +
                            convert.toString($pn[2]);
                        if ($key != $pnKey) {
                            $doc.lists[] = rtfPnList($pn[0], $pn[2]);
                            $pnKey = $key;
                            $pnId = len($doc.lists);
                        }
                        $st.pnList = $pnId;
                        $st.pnLevel = $pn[1];
                    }
                }
                $i = $close + 1;
                continue;
            }
            # A group: push its state.
            if ($top < len($stack)) {
                $stack[$top] = $st;
            } else {
                $stack[] = $st;
            }
            $top = $top + 1;
            $st.ends = 0;
            if ($dest == 8 or $dest == 9 or $dest == 10 or $dest == 11) {
                if ($fl + 1 < len($flows)) {
                    $flows[$fl + 1] = rtfNewFlow();
                } else {
                    $flows[] = rtfNewFlow();
                }
                $fl = $fl + 1;
                if ($dest == 8) {
                    $inNote = $inNote + 1;
                }
                $st = rtfParaWord($st, 30, 0, false);
                $st.ends = $dest;
                $st.link = "";
            } elseif ($dest == 12) {
                $st.field = "";
            } elseif ($dest == 14) {
                def target as string init rtfHyperlink($st.field);
                if ($target != "") {
                    $st.link = $target;
                }
            } elseif ($dest == 20) {
                $st.nestProps = true;
            } elseif ($dest == 21) {
                # \upr holds an ANSI group, then the same as Unicode in \ud.
                def first as int init $j + 1;
                while ($first < $close and $tk.kinds[$first] != RTF_OPEN) {
                    $first = $first + 1;
                }
                if ($first < $close) {
                    $i = rtfA($tk, $first) + 1;
                    continue;
                }
            }
            if ($dest != 0) {
                $i = $j + 1;
                continue;
            }
        } elseif ($k == RTF_CLOSE) {
            $skip = 0;
            if ($top == 1) {
                $flows = rtfFinishFlow($flows, $fl, $st, $ctx);
            } elseif ($st.ends != 0) {
                $flows = rtfFinishFlow($flows, $fl, $st, $ctx);
                def blocks as list of Block init $flows[$fl].blocks;
                $flows[$fl].blocks = [];
                $fl = $fl - 1;
                if ($st.ends == 8) {
                    $inNote = $inNote - 1;
                }
                if ($st.ends == 8 and $inNote > 0) {
                    # Notes do not nest: the inner one's text stays where it was.
                    def inner as string init strings.join(blocksText($blocks, 0, []), " ");
                    if ($inner != "") {
                        $flows = rtfAddText($flows, $fl, $inner, plain(), "", "");
                    }
                } elseif ($st.ends == 8) {
                    $doc.notes[] = Note{blocks: rtfTrimNote($blocks)};
                    $flows = rtfFlush($flows, $fl);
                    $flows = rtfAddInline($flows, $fl, noteRef(len($doc.notes) - 1));
                } elseif ($st.ends == 9) {
                    $doc.header = $blocks;
                    $headerDone = true;
                } elseif ($st.ends == 10) {
                    $doc.footer = $blocks;
                    $footerDone = true;
                } else {
                    if ($author == "") {
                        $author = $initials;
                    }
                    $doc.comments[] = Comment{
                        author: $author,
                        date: $date,
                        text: strings.trim(strings.join(blocksText($blocks, 0, []), "\n"))
                    };
                    $author = "";
                    $initials = "";
                    $date = "";
                    def c as Inline init text("");
                    $c.kind = "comment";
                    $c.note = len($doc.comments) - 1;
                    $flows = rtfFlush($flows, $fl);
                    $flows = rtfAddInline($flows, $fl, $c);
                }
            }
            if ($top > 0) {
                $top = $top - 1;
                $st = $stack[$top];
            }
            $dirty = true;
        }
        if ($piece != "" or $special != "") {
            if ($dirty) {
                $cur = rtfRunStyle($st, $ctx);
                $dirty = false;
            }
            if ($piece != "") {
                $flows = rtfAddText($flows, $fl, $piece, $cur, $st.link, $st.change);
            } else {
                $flows = rtfFlush($flows, $fl);
                def x as Inline init inlineOf($special);
                $x.style = $cur;
                $x.link = $st.link;
                $x.change = $st.change;
                $flows = rtfAddInline($flows, $fl, $x);
            }
        }
        if (($code >= 50 or $k == RTF_SYMBOL or $k == RTF_CLOSE) and $fl == 0 and
            len($flows[0].blocks) > 0) {
            # Finished body blocks move to the document as they come, so the
            # body is never held twice.
            for (def x in 0..len($flows[0].blocks)) {
                $doc.blocks[] = $flows[0].blocks[$x];
            }
            $flows[0].blocks = [];
        }
        $i = $i + 1;
    }
    if ($high >= 0) {
        fail("an unpaired UTF-16 surrogate in a \\u escape");
    }
    $doc.page = rtfFitPage($doc.page);
    $doc.fonts = rtfDocFonts($ctx);
    return $doc;
}

/**
 * The font of the first paragraph style of a role.
 *
 * @param ctx {RtfInfo} the context, its fonts and styles read
 * @param role {string} the role
 * @param level {int} a heading's level, else 0
 * @return {string} the font's name without `;`, or `""`
 */
func rtfStyleFont(ctx as RtfInfo, role as string, level as int) {
    def nums as list of int init [];
    for (def n in $ctx.styles) {
        $nums[] = $n;
    }
    for (def n in lists.sort($nums)) {
        def sty as RtfStyleInfo init $ctx.styles[$n];
        if ($sty.role == $role and $sty.level == $level and maps.has($ctx.fonts, $sty.font)) {
            return strings.replace($ctx.fonts[$sty.font].name, ";", "");
        }
    }
    return "";
}

/**
 * The document's fonts: the default font (`\deff`), `heading 1`'s and the
 * code style's.
 *
 * @param ctx {RtfInfo} the context, its fonts and styles read
 * @return {Fonts} the fonts, `heading` `""` when it is the body font
 */
func rtfDocFonts(ctx as RtfInfo) {
    def body as string init "";
    if (maps.has($ctx.fonts, $ctx.deff)) {
        $body = strings.replace($ctx.fonts[$ctx.deff].name, ";", "");
    }
    def heading as string init rtfStyleFont($ctx, "heading", 1);
    if ($heading == $body) {
        $heading = "";
    }
    return fonts($body, $heading, rtfStyleFont($ctx, "code", 0));
}

/**
 * The UTF-16 code unit of a `\uN`: N from -32768 to 65535, a negative N
 * standing for N + 65536.
 *
 * @param p {int} the parameter
 * @return {int} the code unit, 0 to 65535
 * @throws {Error} kind "docs" for N out of range
 */
func rtfUnit(p as int) {
    if ($p < -32768 or $p > 65535) {
        fail("a \\u escape out of range: " + convert.toString($p));
    }
    if ($p < 0) {
        return $p + 65536;
    }
    return $p;
}

/**
 * The text of a `\uN` code unit that is not a surrogate half: a control
 * character other than tab, line feed and carriage return, U+FFFE and U+FFFF
 * are not characters a document holds, and are dropped.
 *
 * @param u {int} the code unit
 * @return {string} the character, `""` when dropped
 */
func rtfUnitText(u as int) {
    if (($u < 0x20 and $u != 9 and $u != 10 and $u != 13) or $u >= 0xFFFE) {
        return "";
    }
    return convert.fromCodepoint($u);
}

/**
 * The table depth of the current paragraph.
 *
 * @param st {RtfState} the group state
 * @return {int} 0 outside tables
 */
func rtfLevel(st as RtfState) {
    if ($st.itap > 0) {
        return $st.itap;
    }
    if ($st.intbl) {
        return 1;
    }
    return 0;
}

/**
 * A character formatting word applied to a state.
 *
 * @param st {RtfState} the state
 * @param code {int} the word's dispatch code, 1 to 29
 * @param p {int} its parameter
 * @param has {bool} whether it has one
 * @param deff {int} the default font, for `\plain`
 * @return {RtfState} the new state
 * @throws {Error} kind "docs" for a negative `\ucN`
 */
func rtfCharWord(st as RtfState, code as int, p as int, has as bool, deff as int) {
    def s as RtfState init $st;
    def on as bool init not ($has and $p == 0);
    if ($code == 1) {
        $s.bold = $on;
    } elseif ($code == 2) {
        $s.italic = $on;
    } elseif ($code == 3) {
        $s.underline = $on;
    } elseif ($code == 4) {
        $s.underline = false;
    } elseif ($code == 5) {
        $s.strike = $on;
    } elseif ($code == 7) {
        $s.superscript = $on;
        $s.subscript = false;
    } elseif ($code == 8) {
        $s.subscript = $on;
        $s.superscript = false;
    } elseif ($code == 9) {
        $s.superscript = false;
        $s.subscript = false;
    } elseif ($code == 10) {
        $s.font = $p;
    } elseif ($code == 11) {
        $s.size = 24;
        if ($has and $p > 0) {
            $s.size = math.min(math.max($p, 2), 3276);
        }
    } elseif ($code == 12) {
        $s.color = $p;
    } elseif ($code == 13 or $code == 14) {
        $s.highlight = $p;
    } elseif ($code == 15) {
        $s.bold = false;
        $s.italic = false;
        $s.underline = false;
        $s.strike = false;
        $s.superscript = false;
        $s.subscript = false;
        $s.hidden = false;
        $s.font = $deff;
        $s.size = 24;
        $s.color = 0;
        $s.highlight = 0;
        $s.change = "";
    } elseif ($code == 16) {
        $s.hidden = $on;
    } elseif ($code == 17 or $code == 18) {
        $s.change = "";
        if ($on and $code == 17) {
            $s.change = "delete";
        } elseif ($on) {
            $s.change = "insert";
        }
    } elseif ($code == 19) {
        $s.uc = rtfUc($p);
    }
    return $s;
}

/**
 * A paragraph formatting word applied to a state.
 *
 * @param st {RtfState} the state
 * @param code {int} the word's dispatch code, 30 to 49
 * @param p {int} its parameter
 * @param has {bool} whether it has one
 * @return {RtfState} the new state
 */
func rtfParaWord(st as RtfState, code as int, p as int, has as bool) {
    def s as RtfState init $st;
    if ($code == 30) {
        $s.style = 0;
        $s.align = "";
        $s.ls = 0;
        $s.ilvl = 0;
        $s.intbl = false;
        $s.itap = 0;
        $s.outline = -1;
        $s.pagebb = false;
        $s.pnList = 0;
        $s.pnLevel = 0;
    } elseif ($code == 31) {
        $s.style = $p;
    } elseif ($code == 32) {
        $s.align = "";
    } elseif ($code == 33) {
        $s.align = "center";
    } elseif ($code == 34) {
        $s.align = "right";
    } elseif ($code == 35) {
        $s.align = "justify";
    } elseif ($code == 36) {
        $s.ls = $p;
    } elseif ($code == 37) {
        $s.ilvl = math.min(math.max($p, 0), 8);
    } elseif ($code == 38) {
        $s.intbl = true;
    } elseif ($code == 39) {
        $s.itap = math.max($p, 0);
        checkDepth($s.itap, "a table");
    } elseif ($code == 40) {
        $s.outline = $p;
    } elseif ($code == 41) {
        $s.pagebb = not ($has and $p == 0);
    }
    return $s;
}

/**
 * A document-level word applied to the reading context: the character set,
 * the code page and the default font.
 *
 * @param ctx {RtfInfo} the context
 * @param code {int} the word's dispatch code, 70 or more
 * @param p {int} its parameter
 * @return {RtfInfo} the new context
 */
func rtfDocWord(ctx as RtfInfo, code as int, p as int) {
    def c as RtfInfo init $ctx;
    if ($code == 70) {
        $c.cp = 1252;
    } elseif ($code == 71) {
        $c.cp = 10000;
    } elseif ($code == 72) {
        $c.cp = 437;
    } elseif ($code == 73) {
        $c.cp = 850;
    } elseif ($code == 74) {
        $c.cp = $p;
    } elseif ($code == 75) {
        $c.deff = $p;
    }
    return $c;
}

/**
 * A page size or margin word applied to the page.
 *
 * @param pg {Page} the page
 * @param code {int} the word's dispatch code, 70 or more
 * @param p {int} its parameter
 * @return {Page} the new page: a side of 0 or less is ignored, one past
 *   `MAX_PAGE_TWIPS` cut to it, a negative margin taken as its size
 */
func rtfPageWord(pg as Page, code as int, p as int) {
    def out as Page init $pg;
    if (($code == 76 or $code == 77) and $p <= 0) {
        return $out;
    }
    def side as int init math.min($p, MAX_PAGE_TWIPS);
    def margin as int init math.min(math.abs($p), MAX_PAGE_TWIPS);
    if ($code == 76) {
        $out.width = $side;
    } elseif ($code == 77) {
        $out.height = $side;
    } elseif ($code == 78) {
        $out.marginLeft = $margin;
    } elseif ($code == 79) {
        $out.marginRight = $margin;
    } elseif ($code == 80) {
        $out.marginTop = $margin;
    } elseif ($code == 81) {
        $out.marginBottom = $margin;
    }
    return $out;
}

/**
 * A page whose margins leave room for text: margins that fill a side are
 * cut to just under half of it each.
 *
 * @param pg {Page} the page as read
 * @return {Page} the page
 */
func rtfFitPage(pg as Page) {
    def out as Page init $pg;
    if ($out.marginLeft + $out.marginRight >= $out.width) {
        $out.marginLeft = ($out.width - 1) // 2;
        $out.marginRight = ($out.width - 1) // 2;
    }
    if ($out.marginTop + $out.marginBottom >= $out.height) {
        $out.marginTop = ($out.height - 1) // 2;
        $out.marginBottom = ($out.height - 1) // 2;
    }
    return $out;
}

/**
 * A row definition word: `\trowd` starts a definition, `\cellx` adds a cell
 * with the merge flags given before it, `\trhdr` marks a header row.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param st {RtfState} the group state
 * @param code {int} the word's dispatch code, 61 to 67
 * @param p {int} its parameter
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `RTF_MAX_DEFS` cells in the definition
 */
func rtfRowWord(flows as list of RtfFlow, f as int, st as RtfState, code as int, p as int) {
    if ($code == 61) {
        def lvl as int init 1;
        if ($st.nestProps) {
            $lvl = math.max(rtfLevel($st), 1);
        }
        while (len($flows[$f].defs) < $lvl) {
            $flows[$f].defs[] = [];
            $flows[$f].headers[] = false;
        }
        $flows[$f].defs[$lvl - 1] = [];
        $flows[$f].headers[$lvl - 1] = false;
        $flows[$f].defLevel = $lvl;
        $flows[$f].cellH = 0;
        $flows[$f].cellV = 0;
        return $flows;
    }
    def lvl as int init $flows[$f].defLevel;
    while (len($flows[$f].defs) < $lvl) {
        $flows[$f].defs[] = [];
        $flows[$f].headers[] = false;
    }
    if ($code == 62) {
        if (len($flows[$f].defs[$lvl - 1]) >= RTF_MAX_DEFS) {
            failLimit("a row definition of more than " + convert.toString(RTF_MAX_DEFS) + " cells");
        }
        $flows[$f].defs[$lvl - 1][] = RtfCellDef{
            right: $p,
            hmerge: $flows[$f].cellH,
            vmerge: $flows[$f].cellV
        };
        $flows[$f].cellH = 0;
        $flows[$f].cellV = 0;
    } elseif ($code == 63) {
        $flows[$f].cellH = 1;
    } elseif ($code == 64) {
        $flows[$f].cellH = 2;
    } elseif ($code == 65) {
        $flows[$f].cellV = 1;
    } elseif ($code == 66) {
        $flows[$f].cellV = 2;
    } elseif ($code == 67) {
        $flows[$f].headers[$lvl - 1] = true;
    }
    return $flows;
}

/**
 * The code page text in a font is decoded with.
 *
 * @param ctx {RtfInfo} the context
 * @param font {int} the font number
 * @return {int} the font's code page, or the document's
 */
func rtfFontCp(ctx as RtfInfo, font as int) {
    if (maps.has($ctx.fonts, $font) and $ctx.fonts[$font].cp != 0) {
        return $ctx.fonts[$font].cp;
    }
    return $ctx.cp;
}

/**
 * The `encoding` codec of a code page.
 *
 * @param cp {int} the Windows code page number
 * @return {string} the codec name, `""` for a code page the reader does not support
 */
func rtfCodec(cp as int) {
    if ($cp >= 1250 and $cp <= 1258) {
        return "windows-" + convert.toString($cp);
    }
    if ($cp == 10000) {
        return "macintosh";
    }
    if ($cp == 20127) {
        return "ascii";
    }
    if ($cp == 28591) {
        return "iso-8859-1";
    }
    return "";
}

/**
 * The code page of a font character set (`\fcharsetN`).
 *
 * @param charset {int} the character set
 * @return {int} the code page, 0 for the document's
 */
func rtfCharsetCp(charset as int) {
    def cps as map of int to int init {
        0: 1252,
        77: 10000,
        128: 932,
        129: 949,
        130: 1361,
        134: 936,
        136: 950,
        161: 1253,
        162: 1254,
        163: 1258,
        177: 1255,
        178: 1256,
        186: 1257,
        204: 1251,
        222: 874,
        238: 1250,
        254: 437,
        255: 850
    };
    if (maps.has($cps, $charset)) {
        return $cps[$charset];
    }
    return 0;
}

/**
 * Decode single-byte text in a code page.
 *
 * @param raw {bytes} the text
 * @param cp {int} the code page
 * @return {string} the text, without the control characters a document cannot hold
 * @throws {Error} kind "docs" for a byte above 0x7F in an unsupported code page, or one the code
 *   page does not define
 */
func rtfDecode(raw as bytes, cp as int) {
    def codec as string init rtfCodec($cp);
    if ($codec == "") {
        $codec = "ascii";
    }
    def out as string init "";
    try {
        $out = encoding.decode($codec, $raw);
        if (regex.matches(RTF_CONTROLS, $out)) {
            $out = regex.replace(RTF_CONTROLS, $out, "");
        }
    } catch (e) {
        for (def b in $raw) {
            if ($b >= 0x80) {
                rtfBadByte($b, $cp);
            }
        }
        rtfBadByte(0, $cp);
    }
    return $out;
}

/**
 * Refuse a byte that cannot be decoded.
 *
 * @param b {int} the byte
 * @param cp {int} the code page
 * @throws {Error} kind "docs" always
 */
func rtfBadByte(b as int, cp as int) {
    if (rtfCodec($cp) == "") {
        fail("text in code page " + convert.toString($cp) +
            ", which the RTF reader does not support");
    }
    fail("byte " + convert.toString($b) + " has no character in code " +
        "page " + convert.toString($cp));
}

/**
 * Each byte's character in a code page, for `\'hh`.
 *
 * @param cp {int} the code page
 * @return {list of string} 256 entries, `""` for a byte with no character or a control character a
 *   document cannot hold
 */
func rtfCodeTable(cp as int) {
    def codec as string init rtfCodec($cp);
    def out as list of string init [];
    for (def b in 0..256) {
        if ($b < 0x20 and $b != 9 and $b != 10 and $b != 13) {
            $out[] = "";
        } elseif ($b < 0x80) {
            $out[] = convert.fromCodepoint($b);
        } elseif ($codec == "") {
            $out[] = "";
        } else {
            def one as bytes init binary.make(1, $b);
            def ch as string init "";
            try {
                $ch = encoding.decode($codec, $one);
            } catch (e) {
                $ch = "";
            }
            $out[] = $ch;
        }
    }
    return $out;
}

/**
 * The text of a token range: text, `\'hh`, `\uN` with its fallback skipped,
 * character words, `\tab`, `\line` and escaped symbols, from nested groups
 * too; `{\*...}` groups and other words are left out.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the first token
 * @param upto {int} the token after the last
 * @param cp {int} the code page
 * @return {string} the text
 * @throws {Error} kind "docs" for a bad `\uN` or `\ucN`, or a byte the code page does not define
 */
func rtfRangeText(tk as RtfTokens, src as bytes, from as int, upto as int, cp as int) {
    def p as list of string init [];
    def skip as int init 0;
    def uc as int init 1;
    def high as int init -1;
    def table as list of string init [];
    def i as int init $from;
    while ($i < $upto) {
        def k as int init $tk.kinds[$i];
        if ($skip > 0 and $k != RTF_TEXT and $k != RTF_OPEN and $k != RTF_CLOSE) {
            $skip = $skip - 1;
            $i = $i + 1;
            continue;
        }
        def w as string init "";
        if ($k == RTF_WORD) {
            $w = rtfName($tk, $i);
        }
        if ($high >= 0 and $k != RTF_TEXT and $w != "u") {
            fail("an unpaired UTF-16 surrogate in a \\u escape");
        }
        if ($k == RTF_OPEN) {
            $skip = 0;
            if ($i + 1 < $upto and rtfIs($tk, $i + 1, "*")) {
                $i = rtfA($tk, $i) + 1;
                continue;
            }
        } elseif ($k == RTF_CLOSE) {
            $skip = 0;
        } elseif ($k == RTF_TEXT) {
            def a as int init rtfA($tk, $i);
            def b as int init rtfB($tk, $i);
            def drop as int init math.min($skip, $b - $a);
            $a = $a + $drop;
            $skip = $skip - $drop;
            if ($a < $b) {
                if ($high >= 0) {
                    fail("an unpaired UTF-16 surrogate in a \\u escape");
                }
                $p[] = rtfDecode($src[$a..$b], $cp);
            }
        } elseif ($k == RTF_HEX) {
            if (len($table) == 0) {
                $table = rtfCodeTable($cp);
            }
            def byte as int init rtfA($tk, $i);
            if ($table[$byte] == "" and $byte >= 0x80) {
                rtfBadByte($byte, $cp);
            }
            $p[] = $table[$byte];
        } elseif ($k == RTF_SYMBOL) {
            def s as string init rtfName($tk, $i);
            if ($s == '\' or $s == '{' or $s == '}') {
                $p[] = $s;
            } elseif ($s == "~") {
                $p[] = " ";
            }
        } elseif ($k == RTF_WORD) {
            if ($w == "u" and rtfHas($tk, $i)) {
                def u as int init rtfUnit(rtfA($tk, $i));
                if ($u >= 0xD800 and $u < 0xDC00) {
                    if ($high >= 0) {
                        fail("an unpaired UTF-16 surrogate in a \\u escape");
                    }
                    $high = $u;
                } elseif ($u >= 0xDC00 and $u < 0xE000) {
                    if ($high < 0) {
                        fail("an unpaired UTF-16 surrogate in a \\u escape");
                    }
                    $p[] = convert.fromCodepoint(
                        0x10000 + (($high - 0xD800) << 10) + ($u - 0xDC00));
                    $high = -1;
                } else {
                    if ($high >= 0) {
                        fail("an unpaired UTF-16 surrogate in a \\u escape");
                    }
                    $p[] = rtfUnitText($u);
                }
                $skip = $uc;
            } elseif ($w == "uc") {
                $uc = rtfUc(rtfA($tk, $i));
            } elseif ($w == "tab") {
                $p[] = "\t";
            } elseif ($w == "line") {
                $p[] = "\n";
            } elseif (maps.has(RTF_CHARS, $w)) {
                $p[] = RTF_CHARS[$w];
            }
        }
        $i = $i + 1;
    }
    if ($high >= 0) {
        fail("an unpaired UTF-16 surrogate in a \\u escape");
    }
    return strings.join($p, "");
}

/**
 * The fallback count of a `\ucN`.
 *
 * @param p {int} N
 * @return {int} N
 * @throws {Error} kind "docs" for a negative N
 */
func rtfUc(p as int) {
    if ($p < 0) {
        fail("a negative \\uc count: " + convert.toString($p));
    }
    return $p;
}

/**
 * Whether a token range starts a group of a control word: `{\word` or
 * `{\*\word`.
 *
 * @param tk {RtfTokens} the tokens
 * @param i {int} the `{` token
 * @return {string} the word, `""` for none
 */
func rtfGroupWord(tk as RtfTokens, i as int) {
    def j as int init $i + 1;
    if ($j < len($tk.kinds) and rtfIs($tk, $j, "*")) {
        $j = $j + 1;
    }
    if ($j < len($tk.kinds) and $tk.kinds[$j] == RTF_WORD) {
        return rtfName($tk, $j);
    }
    return "";
}

/**
 * The font table. Entries are groups (`{\f0\fswiss Arial;}`) or follow one
 * another (`\f0\fswiss Arial;\f1 ...;`); a name ends at `;`.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the first token after `\fonttbl`
 * @param upto {int} the table's `}`
 * @param docCp {int} the document's code page
 * @return {map of int to RtfFont} the fonts by number
 */
func rtfReadFonts(tk as RtfTokens, src as bytes, from as int, upto as int, docCp as int) {
    def out as map of int to RtfFont init {};
    def num as int init -1;
    def cp as int init 0;
    def charset as int init -1;
    def fixed as bool init false;
    def pieces as list of string init [];
    def bad as bool init false;
    def i as int init $from;
    while ($i < $upto) {
        def k as int init $tk.kinds[$i];
        def piece as string init "";
        if ($k == RTF_OPEN and $i + 1 < $upto and rtfIs($tk, $i + 1, "*")) {
            $i = rtfA($tk, $i) + 1;
            continue;
        }
        if ($k == RTF_WORD) {
            def w as string init rtfName($tk, $i);
            def p as int init rtfA($tk, $i);
            if ($w == "f") {
                $num = $p;
                $cp = 0;
                $charset = -1;
                $fixed = false;
                $pieces = [];
                $bad = false;
            } elseif ($w == "fcharset") {
                $charset = $p;
                $cp = rtfCharsetCp($p);
            } elseif ($w == "cpg") {
                $cp = $p;
            } elseif ($w == "fmodern" or ($w == "fprq" and $p == 1)) {
                $fixed = true;
            } elseif ($w == "u" and rtfHas($tk, $i)) {
                # A surrogate half in a font name is dropped.
                def v as int init rtfUnit(rtfA($tk, $i));
                if ($v < 0xD800 or $v >= 0xE000) {
                    $pieces[] = rtfUnitText($v);
                }
            }
        } elseif ($k == RTF_TEXT or $k == RTF_HEX) {
            # A name in a code page the reader cannot decode is dropped.
            def raw as bytes init binary.make(1, rtfA($tk, $i) & 0xff);
            if ($k == RTF_TEXT) {
                $raw = $src[rtfA($tk, $i)..rtfB($tk, $i)];
            }
            def useCp as int init $cp;
            if ($useCp == 0) {
                $useCp = $docCp;
            }
            try {
                $piece = rtfDecode($raw, $useCp);
            } catch (e) {
                $bad = true;
                $piece = "";
            }
        }
        def semi as int init strings.indexOf($piece, ";");
        if ($semi >= 0) {
            $pieces[] = $piece[..$semi];
            if ($num >= 0) {
                $out[$num] = rtfFontOf(strings.join($pieces, ""), $cp, $charset, $fixed, $bad);
            }
            $num = -1;
            $pieces = [];
        } elseif ($piece != "") {
            $pieces[] = $piece;
        }
        $i = $i + 1;
    }
    if ($num >= 0 and len($pieces) > 0) {
        $out[$num] = rtfFontOf(strings.join($pieces, ""), $cp, $charset, $fixed, $bad);
    }
    return $out;
}

/**
 * A font table entry from what the table said.
 *
 * @param name {string} the name as read
 * @param cp {int} its code page, 0 for the document's
 * @param charset {int} its character set, -1 when not given
 * @param fixed {bool} whether the table marks it fixed-pitch
 * @param bad {bool} whether its name could not be decoded
 * @return {RtfFont} the entry
 */
func rtfFontOf(name as string, cp as int, charset as int, fixed as bool, bad as bool) {
    def n as string init strings.trim($name);
    if ($bad) {
        $n = "";
    }
    def low as string init strings.lower($n);
    # East Asian fonts are fixed-pitch in the table without being code fonts.
    def cjk as bool init $charset == 128 or $charset == 129 or $charset == 130 or $charset == 134 or
        $charset == 136;
    def mono as bool init ($fixed and not $cjk) or lists.contains(RTF_MONO_FONTS, $low) or
        strings.contains($low, " mono");
    return RtfFont{name: $n, cp: $cp, mono: $mono};
}

/**
 * The colour table: entries end at `;`, the first is usually empty (automatic).
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the first token after `\colortbl`
 * @param upto {int} the table's `}`
 * @return {list of string} the colours as six hex digits, `""` for automatic
 */
func rtfReadColors(tk as RtfTokens, src as bytes, from as int, upto as int) {
    def out as list of string init [];
    def rgb as list of int init [0, 0, 0];
    def given as bool init false;
    def i as int init $from;
    while ($i < $upto) {
        def k as int init $tk.kinds[$i];
        if ($k == RTF_OPEN and $i + 1 < $upto and rtfIs($tk, $i + 1, "*")) {
            $i = rtfA($tk, $i) + 1;
            continue;
        }
        if ($k == RTF_WORD) {
            def w as string init rtfName($tk, $i);
            def p as int init math.min(math.max(rtfA($tk, $i), 0), 255);
            if ($w == "red") {
                $rgb[0] = $p;
                $given = true;
            } elseif ($w == "green") {
                $rgb[1] = $p;
                $given = true;
            } elseif ($w == "blue") {
                $rgb[2] = $p;
                $given = true;
            }
        } elseif ($k == RTF_TEXT) {
            for (def b in $src[rtfA($tk, $i)..rtfB($tk, $i)]) {
                if ($b == 0x3b) {
                    if ($given) {
                        $out[] = rtfHex2($rgb[0]) + rtfHex2($rgb[1]) + rtfHex2($rgb[2]);
                    } else {
                        $out[] = "";
                    }
                    $rgb = [0, 0, 0];
                    $given = false;
                }
            }
        }
        $i = $i + 1;
    }
    if (len($out) == 0) {
        $out[] = "";
    }
    return $out;
}

/**
 * A byte as two upper-case hex digits.
 *
 * @param v {int} 0 to 255
 * @return {string} the digits
 */
func rtfHex2(v as int) {
    def digits as string init "0123456789ABCDEF";
    return $digits[$v >> 4..($v >> 4) + 1] + $digits[$v & 15..($v & 15) + 1];
}

/**
 * The stylesheet's paragraph styles. Character, section and table styles
 * (`\cs`, `\ds`, `\ts`) are left out.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the first token after `\stylesheet`
 * @param upto {int} the stylesheet's `}`
 * @param ctx {RtfInfo} the context, for fonts
 * @return {map of int to RtfStyleInfo} the styles by number
 */
func rtfReadStyles(tk as RtfTokens, src as bytes, from as int, upto as int, ctx as RtfInfo) {
    def out as map of int to RtfStyleInfo init {};
    def i as int init $from;
    while ($i < $upto) {
        if ($tk.kinds[$i] != RTF_OPEN) {
            $i = $i + 1;
            continue;
        }
        def close as int init rtfA($tk, $i);
        if (rtfIs($tk, $i + 1, "*")) {
            $i = $close + 1;
            continue;
        }
        def st as RtfState init rtfBaseState();
        $st.font = $ctx.deff;
        def num as int init 0;
        def outline as int init -1;
        def para as bool init true;
        def j as int init $i + 1;
        while ($j < $close) {
            def k as int init $tk.kinds[$j];
            if ($k == RTF_OPEN) {
                $j = rtfA($tk, $j) + 1;
                continue;
            }
            if ($k == RTF_WORD) {
                def w as string init rtfName($tk, $j);
                def p as int init rtfA($tk, $j);
                if ($w == "s") {
                    $num = $p;
                } elseif ($w == "cs" or $w == "ds" or $w == "ts") {
                    $para = false;
                } elseif ($w == "outlinelevel") {
                    $outline = $p;
                } elseif (maps.has(RTF_CODES, $w) and RTF_CODES[$w] < 30) {
                    $st = rtfCharWord($st, RTF_CODES[$w], $p, rtfHas($tk, $j), $ctx.deff);
                }
            }
            $j = $j + 1;
        }
        if ($para) {
            def name as string init rtfRangeText($tk, $src, $i + 1, $close, $ctx.cp);
            def semi as int init strings.indexOf($name, ";");
            if ($semi >= 0) {
                $name = $name[..$semi];
            }
            def mono as bool init maps.has($ctx.fonts, $st.font) and $ctx.fonts[$st.font].mono;
            def role as list of string init rtfRoleOf(
                strings.lower(strings.trim($name)),
                $outline,
                $mono);
            $out[$num] = RtfStyleInfo{
                role: $role[0],
                level: convert.toInt($role[1]),
                bold: $st.bold,
                italic: $st.italic,
                underline: $st.underline,
                strike: $st.strike,
                font: $st.font,
                size: $st.size,
                color: $st.color
            };
        }
        $i = $close + 1;
    }
    return $out;
}

/**
 * The paragraph role of a style.
 *
 * @param name {string} the style name, lower case
 * @param outline {int} its outline level, -1 for none
 * @param mono {bool} whether its font is monospace
 * @return {list of string} `[role, level]`
 */
func rtfRoleOf(name as string, outline as int, mono as bool) {
    if (strings.startsWith($name, "heading ") and len($name) == 9) {
        def d as string init $name[8..9];
        if ($d >= "1" and $d <= "9") {
            return ["heading", convert.toString(math.min(convert.toInt($d), 6))];
        }
    }
    if (maps.has(RTF_ROLE_NAMES, $name)) {
        return [RTF_ROLE_NAMES[$name], "0"];
    }
    if ($outline >= 0 and $outline <= 8) {
        return ["heading", convert.toString(math.min($outline + 1, 6))];
    }
    if ($mono) {
        return ["code", "0"];
    }
    return ["", "0"];
}

/**
 * The style a paragraph has, or Normal's defaults when the stylesheet does
 * not define it.
 *
 * @param ctx {RtfInfo} the context
 * @param num {int} the style number
 * @return {RtfStyleInfo} the style
 */
func rtfStyleFor(ctx as RtfInfo, num as int) {
    if (maps.has($ctx.styles, $num)) {
        return $ctx.styles[$num];
    }
    return RtfStyleInfo{
        role: "",
        level: 0,
        bold: false,
        italic: false,
        underline: false,
        strike: false,
        font: $ctx.deff,
        size: 24,
        color: 0
    };
}

/**
 * The formatting of text in a state: what differs from the paragraph's
 * style. A monospace font makes the text code; the deck's own code font is
 * then not named.
 *
 * @param st {RtfState} the state
 * @param ctx {RtfInfo} the context
 * @return {RunStyle} the formatting
 */
func rtfRunStyle(st as RtfState, ctx as RtfInfo) {
    def sty as RtfStyleInfo init rtfStyleFor($ctx, $st.style);
    def r as RunStyle init plain();
    $r.bold = $st.bold and not $sty.bold;
    $r.italic = $st.italic and not $sty.italic;
    $r.underline = $st.underline and not $sty.underline;
    $r.strike = $st.strike and not $sty.strike;
    $r.superscript = $st.superscript;
    $r.subscript = $st.subscript;
    $r.highlight = $st.highlight > 0;
    if ($st.font != $sty.font and maps.has($ctx.fonts, $st.font)) {
        def fo as RtfFont init $ctx.fonts[$st.font];
        if ($fo.mono) {
            $r.code = true;
            if ($fo.name != $ctx.codeFont) {
                $r.font = $fo.name;
            }
        } else {
            $r.font = $fo.name;
        }
    }
    if ($st.size != $sty.size) {
        $r.size = $st.size;
    }
    if ($st.color != $sty.color and $st.color > 0 and $st.color < len($ctx.colors)) {
        $r.color = $ctx.colors[$st.color];
    }
    return $r;
}

/**
 * The info group: the document properties.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the first token after `\info`
 * @param upto {int} the group's `}`
 * @param cp {int} the document's code page
 * @return {Meta} the properties
 */
func rtfReadInfo(tk as RtfTokens, src as bytes, from as int, upto as int, cp as int) {
    def m as Meta init emptyMeta();
    def i as int init $from;
    while ($i < $upto) {
        if ($tk.kinds[$i] != RTF_OPEN) {
            $i = $i + 1;
            continue;
        }
        def close as int init rtfA($tk, $i);
        def w as string init rtfGroupWord($tk, $i);
        if ($w == "upr" or $w == "ud") {
            # Both hold the same groups; \ud's Unicode ones come last and win.
            $i = $i + 1;
            continue;
        }
        def first as int init $i + 2;
        if ($tk.kinds[$i + 1] == RTF_SYMBOL) {
            $first = $i + 3;
        }
        if ($w == "title") {
            $m.title = strings.trim(rtfRangeText($tk, $src, $first, $close, $cp));
        } elseif ($w == "subject") {
            $m.subject = strings.trim(rtfRangeText($tk, $src, $first, $close, $cp));
        } elseif ($w == "author") {
            $m.author = strings.trim(rtfRangeText($tk, $src, $first, $close, $cp));
        } elseif ($w == "keywords") {
            $m.keywords = strings.trim(rtfRangeText($tk, $src, $first, $close, $cp));
        } elseif ($w == "doccomm") {
            $m.description = strings.trim(rtfRangeText($tk, $src, $first, $close, $cp));
        } elseif ($w == "creatim") {
            $m.created = rtfTimeOf($tk, $first, $close);
        } elseif ($w == "revtim") {
            $m.modified = rtfTimeOf($tk, $first, $close);
        }
        $i = $close + 1;
    }
    return $m;
}

/**
 * A time group (`\yr \mo \dy \hr \min \sec`) as ISO 8601 local time.
 *
 * @param tk {RtfTokens} the tokens
 * @param from {int} the first token
 * @param upto {int} the token after the last
 * @return {string} `YYYY-MM-DDTHH:MM:SS`, `""` without a year
 */
func rtfTimeOf(tk as RtfTokens, from as int, upto as int) {
    def parts as map of string to int init {"yr": 0, "mo": 1, "dy": 1, "hr": 0, "min": 0, "sec": 0};
    for (def i in $from..$upto) {
        if ($tk.kinds[$i] == RTF_WORD and maps.has($parts, rtfName($tk, $i))) {
            $parts[rtfName($tk, $i)] = rtfA($tk, $i);
        }
    }
    if ($parts["yr"] <= 0) {
        return "";
    }
    return rtfIso(
        $parts["yr"],
        $parts["mo"],
        $parts["dy"],
        $parts["hr"],
        $parts["min"],
        $parts["sec"]);
}

/**
 * A date and time as ISO 8601.
 *
 * @param yr {int} year
 * @param mo {int} month
 * @param dy {int} day
 * @param hr {int} hour
 * @param mi {int} minute
 * @param sec {int} second
 * @return {string} `YYYY-MM-DDTHH:MM:SS`, `""` for a date that does not exist
 */
func rtfIso(yr as int, mo as int, dy as int, hr as int, mi as int, sec as int) {
    if ($yr < 1 or $yr > 9999 or $mo < 1 or $mo > 12 or $dy < 1 or $dy > 31 or $hr < 0 or $hr >
        23 or
        $mi < 0 or $mi > 59 or $sec < 0 or $sec > 59) {
        return "";
    }
    def y as string init convert.toString($yr);
    while (len($y) < 4) {
        $y = "0" + $y;
    }
    return normalDate($y + "-" + rtfPad2($mo) + "-" + rtfPad2($dy) + "T" + rtfPad2($hr) + ":" +
        rtfPad2($mi) + ":" + rtfPad2($sec));
}

/**
 * A number as at least two digits.
 *
 * @param v {int} the number
 * @return {string} the digits
 */
func rtfPad2(v as int) {
    if ($v >= 0 and $v < 10) {
        return "0" + convert.toString($v);
    }
    return convert.toString($v);
}

/**
 * A comment's date, a Word DTTM (minute, hour, day, month and year since 1900
 * packed into an integer), as ISO 8601.
 *
 * @param piece {string} the number as written
 * @return {string} the time, `""` when there is none
 */
func rtfDttm(piece as string) {
    if (not regex.matches('^[0-9]{1,10}$', $piece)) {
        return "";
    }
    def v as int init convert.toInt($piece);
    if ($v == 0) {
        return "";
    }
    return rtfIso(
        (($v >> 20) & 511) + 1900,
        ($v >> 16) & 15,
        ($v >> 11) & 31,
        ($v >> 6) & 31,
        $v & 63,
        0);
}

/**
 * The list table: each list's number format and start, from its first level.
 *
 * @param tk {RtfTokens} the tokens
 * @param from {int} the first token after `\listtable`
 * @param upto {int} the table's `}`
 * @return {map of int to ListDef} the lists by `\listid`
 */
func rtfListTable(tk as RtfTokens, from as int, upto as int) {
    def out as map of int to ListDef init {};
    def i as int init $from;
    while ($i < $upto) {
        if ($tk.kinds[$i] != RTF_OPEN) {
            $i = $i + 1;
            continue;
        }
        def close as int init rtfA($tk, $i);
        if (rtfGroupWord($tk, $i) == "list") {
            def id as int init 0;
            def nfc as int init -1;
            def start as int init 1;
            def levels as int init 0;
            def j as int init $i + 2;
            while ($j < $close) {
                if ($tk.kinds[$j] == RTF_OPEN) {
                    if (rtfGroupWord($tk, $j) == "listlevel") {
                        $levels = $levels + 1;
                        if ($levels == 1) {
                            def lv as list of int init rtfLevelProps($tk, $j + 2, rtfA($tk, $j));
                            $nfc = $lv[0];
                            $start = $lv[1];
                        }
                    }
                    $j = rtfA($tk, $j) + 1;
                    continue;
                }
                if ($tk.kinds[$j] == RTF_WORD and rtfName($tk, $j) == "listid") {
                    $id = rtfA($tk, $j);
                }
                $j = $j + 1;
            }
            $out[$id] = rtfListDef($nfc, $start);
        }
        $i = $close + 1;
    }
    return $out;
}

/**
 * A list level's number format and start.
 *
 * @param tk {RtfTokens} the tokens
 * @param from {int} the first token after `\listlevel`
 * @param upto {int} the level's `}`
 * @return {list of int} `[levelnfc, levelstartat]`
 */
func rtfLevelProps(tk as RtfTokens, from as int, upto as int) {
    def nfc as int init -1;
    def nfcn as int init -1;
    def start as int init 1;
    def i as int init $from;
    while ($i < $upto) {
        if ($tk.kinds[$i] == RTF_OPEN) {
            $i = rtfA($tk, $i) + 1;
            continue;
        }
        if ($tk.kinds[$i] == RTF_WORD) {
            def w as string init rtfName($tk, $i);
            if ($w == "levelnfc") {
                $nfc = rtfA($tk, $i);
            } elseif ($w == "levelnfcn") {
                $nfcn = rtfA($tk, $i);
            } elseif ($w == "levelstartat") {
                $start = rtfA($tk, $i);
            }
        }
        $i = $i + 1;
    }
    if ($nfc < 0) {
        $nfc = $nfcn;
    }
    return [$nfc, $start];
}

/**
 * A list definition from a level's number format code and start.
 *
 * @param nfc {int} the `\levelnfc` code, -1 when not given
 * @param start {int} the first number
 * @return {ListDef} the definition
 */
func rtfListDef(nfc as int, start as int) {
    def format as string init "decimal";
    if ($nfc < 0) {
        $format = "bullet";
    } elseif (maps.has(RTF_NFC, $nfc)) {
        $format = RTF_NFC[$nfc];
    }
    if ($format == "bullet") {
        return bullets();
    }
    return ListDef{ordered: true, start: math.max($start, 1), format: $format};
}

/**
 * The list override table: which list each `\lsN` uses, and a start it overrides.
 *
 * @param tk {RtfTokens} the tokens
 * @param from {int} the first token after `\listoverridetable`
 * @param upto {int} the table's `}`
 * @return {list of list of int} `[ls, listid, start]` per override, start 0 when not overridden
 */
func rtfOverrides(tk as RtfTokens, from as int, upto as int) {
    def out as list of list of int init [];
    def i as int init $from;
    while ($i < $upto) {
        if ($tk.kinds[$i] != RTF_OPEN) {
            $i = $i + 1;
            continue;
        }
        def close as int init rtfA($tk, $i);
        if (rtfGroupWord($tk, $i) == "listoverride") {
            def ls as int init 0;
            def id as int init 0;
            def start as int init 0;
            def overridden as bool init false;
            for (def j in $i + 2..$close) {
                if ($tk.kinds[$j] == RTF_WORD) {
                    def w as string init rtfName($tk, $j);
                    if ($w == "ls") {
                        $ls = rtfA($tk, $j);
                    } elseif ($w == "listid") {
                        $id = rtfA($tk, $j);
                    } elseif ($w == "listoverridestartat") {
                        $overridden = true;
                    } elseif ($w == "levelstartat" and $overridden and $start == 0) {
                        $start = math.max(rtfA($tk, $j), 1);
                    }
                }
            }
            if ($ls > 0) {
                $out[] = [$ls, $id, $start];
            }
        }
        $i = $close + 1;
    }
    return $out;
}

/**
 * An old-style paragraph numbering group (`\pn`).
 *
 * @param tk {RtfTokens} the tokens
 * @param from {int} the first token after `\pn`
 * @param upto {int} the group's `}`
 * @return {list of int} `[format, level, start]`; format 0 for none, 1 bullet,
 *   2 decimal, 3 upper letter, 4 lower letter, 5 upper Roman, 6 lower Roman
 */
func rtfPn(tk as RtfTokens, from as int, upto as int) {
    def formats as map of string to int init {
        "pnlvlblt": 1,
        "pndec": 2,
        "pnucltr": 3,
        "pnlcltr": 4,
        "pnucrm": 5,
        "pnlcrm": 6
    };
    def format as int init 0;
    def level as int init 0;
    def start as int init 1;
    def i as int init $from;
    while ($i < $upto) {
        if ($tk.kinds[$i] == RTF_OPEN) {
            $i = rtfA($tk, $i) + 1;
            continue;
        }
        if ($tk.kinds[$i] == RTF_WORD) {
            def w as string init rtfName($tk, $i);
            if (maps.has($formats, $w) and $format != 1) {
                $format = $formats[$w];
            } elseif ($w == "pnlvl") {
                $level = math.min(math.max(rtfA($tk, $i) - 1, 0), 8);
            } elseif ($w == "pnstart") {
                $start = math.max(rtfA($tk, $i), 1);
            } elseif ($w == "pnlvlcont") {
                return [0, 0, 1];
            }
        }
        $i = $i + 1;
    }
    return [$format, $level, $start];
}

/**
 * The list definition of an old-style numbering.
 *
 * @param format {int} the format code from `rtfPn`, 1 or more
 * @param start {int} the first number
 * @return {ListDef} the definition
 */
func rtfPnList(format as int, start as int) {
    if ($format == 1) {
        return bullets();
    }
    def names as list of string init [
        "",
        "",
        "decimal",
        "upperLetter",
        "lowerLetter",
        "upperRoman",
        "lowerRoman"
    ];
    return ListDef{ordered: true, start: $start, format: $names[$format]};
}

/**
 * A picture group: its format, size, data and description.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the first token after `\pict`
 * @param upto {int} the group's `}`
 * @param cp {int} the document's code page, for the description
 * @return {RtfPict} the picture
 * @throws {Error} kind "docs" for picture data that is not hex
 */
func rtfReadPicture(tk as RtfTokens, src as bytes, from as int, upto as int, cp as int) {
    def kind as int init 0;
    def goal as list of int init [0, 0];
    def scale as list of int init [100, 100];
    def hex as list of string init [];
    def bin as bytes init binary.make(0);
    def alt as string init "";
    def i as int init $from;
    while ($i < $upto) {
        def k as int init $tk.kinds[$i];
        if ($k == RTF_OPEN) {
            if (rtfGroupWord($tk, $i) == "picprop") {
                $alt = rtfShapeProp($tk, $src, $i, rtfA($tk, $i), "wzDescription", $cp);
            }
            $i = rtfA($tk, $i) + 1;
            continue;
        }
        if ($k == RTF_WORD) {
            def w as string init rtfName($tk, $i);
            def p as int init rtfA($tk, $i);
            if ($w == "pngblip") {
                $kind = 1;
            } elseif ($w == "jpegblip") {
                $kind = 2;
            } elseif ($w == "emfblip" or $w == "wmetafile" or $w == "macpict" or $w == "dibitmap" or
                $w == "wbitmap" or
                $w == "pmmetafile") {
                $kind = -1;
            } elseif ($w == "picwgoal") {
                $goal[0] = $p;
            } elseif ($w == "pichgoal") {
                $goal[1] = $p;
            } elseif ($w == "picscalex" and $p > 0) {
                $scale[0] = $p;
            } elseif ($w == "picscaley" and $p > 0) {
                $scale[1] = $p;
            }
        } elseif ($k == RTF_TEXT) {
            $hex[] = encoding.decode("ascii", $src[rtfA($tk, $i)..rtfB($tk, $i)]);
        } elseif ($k == RTF_BIN) {
            $bin = $src[rtfA($tk, $i)..rtfB($tk, $i)];
        }
        $i = $i + 1;
    }
    def data as bytes init $bin;
    if ($kind > 0 and len($bin) == 0) {
        def digits as string init strings.replace(
            strings.replace(strings.join($hex, ""), " ", ""),
            "\t",
            "");
        try {
            $data = encoding.fromText("hex", $digits);
        } catch (e) {
            fail("picture data is not hex: " + quoted($digits));
        }
    }
    # A size out of range is taken as not given: the picture's own is used.
    def size as list of int init [0, 0];
    for (def d in 0..2) {
        if ($goal[$d] > 0 and $goal[$d] <= 0x7FFFFFFF and $scale[$d] <= 0x7FFFFFFF) {
            $size[$d] = ($goal[$d] * $scale[$d]) // (100 * RTF_TWIPS_PER_PX);
        }
        if ($size[$d] > MAX_PICTURE_PX) {
            $size[$d] = 0;
        }
    }
    return RtfPict{kind: $kind, data: $data, width: $size[0], height: $size[1], alt: $alt};
}

/**
 * The value of a shape property (`{\sp{\sn name}{\sv value}}`) in a group.
 *
 * @param tk {RtfTokens} the tokens
 * @param src {bytes} the document
 * @param from {int} the group's `{`
 * @param upto {int} the group's `}`
 * @param name {string} the property name
 * @param cp {int} the document's code page
 * @return {string} its value, `""` when not there
 */
func rtfShapeProp(
    tk as RtfTokens,
    src as bytes,
    from as int,
    upto as int,
    name as string,
    cp as int) {
    for (def i in $from + 1..$upto) {
        if ($tk.kinds[$i] == RTF_OPEN and rtfGroupWord($tk, $i) == "sp") {
            def sn as string init "";
            def sv as string init "";
            def j as int init $i + 2;
            while ($j < rtfA($tk, $i)) {
                if ($tk.kinds[$j] == RTF_OPEN) {
                    def w as string init rtfGroupWord($tk, $j);
                    if ($w == "sn") {
                        $sn = strings.trim(rtfRangeText($tk, $src, $j + 2, rtfA($tk, $j), $cp));
                    } elseif ($w == "sv") {
                        $sv = rtfRangeText($tk, $src, $j + 2, rtfA($tk, $j), $cp);
                    }
                    $j = rtfA($tk, $j) + 1;
                    continue;
                }
                $j = $j + 1;
            }
            if ($sn == $name) {
                return $sv;
            }
        }
    }
    return "";
}

/**
 * A picture as a document's media, its size from the picture when the RTF
 * does not give one.
 *
 * @param pic {RtfPict} the picture, PNG or JPEG
 * @param n {int} its 1-based position, for its name
 * @return {Media} the media
 * @throws {Error} kind "docs" when the data is not the PNG or JPEG it claims
 */
func rtfMedia(pic as RtfPict, n as int) {
    def info as list of int init pictureInfo($pic.data);
    def names as list of string init ["png", "jpeg"];
    if ($info[0] != $pic.kind - 1) {
        fail("a picture marked " + $names[$pic.kind - 1] + " holds other data");
    }
    def w as int init $pic.width;
    def h as int init $pic.height;
    if ($w <= 0 or $h <= 0) {
        $w = $info[1];
        $h = $info[2];
    }
    $w = math.min($w, MAX_PICTURE_PX);
    $h = math.min($h, MAX_PICTURE_PX);
    def ext as list of string init [".png", ".jpg"];
    return Media{
        name: "image" + convert.toString($n) + $ext[$pic.kind - 1],
        contentType: "image/" + $names[$pic.kind - 1],
        data: $pic.data,
        width: math.max($w, 1),
        height: math.max($h, 1)
    };
}

/**
 * The target of a `HYPERLINK` field instruction: its URL, with `#name`
 * appended for a `\l` bookmark.
 *
 * @param instr {string} the field instruction
 * @return {string} the target, `""` for another field
 */
func rtfHyperlink(instr as string) {
    # The common form, one quoted URL, without splitting into characters.
    def plainLink as regex.Match init regex.find('^\s*HYPERLINK\s+"([^"\\]*)"\s*$', $instr);
    if ($plainLink.start >= 0) {
        return $plainLink.groups[0];
    }
    def args as list of string init rtfFieldArgs($instr);
    if (len($args) == 0 or strings.upper($args[0]) != "HYPERLINK") {
        return "";
    }
    def url as string init "";
    def anchor as string init "";
    def i as int init 1;
    while ($i < len($args)) {
        def a as string init $args[$i];
        if ($a == '\l' and $i + 1 < len($args)) {
            $anchor = $args[$i + 1];
            $i = $i + 2;
        } elseif (($a == '\o' or $a == '\t') and $i + 1 < len($args)) {
            $i = $i + 2;
        } elseif (strings.startsWith($a, '\')) {
            $i = $i + 1;
        } else {
            if ($url == "") {
                $url = $a;
            }
            $i = $i + 1;
        }
    }
    if ($anchor != "") {
        # A bookmark name cannot hold a double quote.
        return $url + "#" + strings.replace($anchor, "\"", "");
    }
    return $url;
}

/**
 * The depth of a `TOC` field instruction: its `\o "1-N"` switch, 3 without
 * one.
 *
 * @param instr {string} the field instruction
 * @return {int} the depth, 1 to 6; 0 when it is no `TOC` field
 */
func rtfContentsDepth(instr as string) {
    if (not regex.matches('^\s*TOC(\s|$)', $instr)) {
        return 0;
    }
    def found as regex.Match init regex.find('\\o\s*"1-([1-9])"', $instr);
    if ($found.start < 0) {
        return 3;
    }
    return math.min(convert.toInt($found.groups[0]), 6);
}

/**
 * A field instruction split into arguments: words, and quoted strings with
 * `\\` and `\"` unescaped.
 *
 * @param instr {string} the instruction
 * @return {list of string} the arguments
 */
func rtfFieldArgs(instr as string) {
    def out as list of string init [];
    def cs as list of string init strings.chars($instr);
    def i as int init 0;
    while ($i < len($cs)) {
        def c as string init $cs[$i];
        if ($c == " " or $c == "\t" or $c == "\n" or $c == " ") {
            $i = $i + 1;
            continue;
        }
        def p as list of string init [];
        if ($c == "\"") {
            $i = $i + 1;
            while ($i < len($cs) and $cs[$i] != "\"") {
                if ($cs[$i] == '\' and $i + 1 < len($cs) and
                    ($cs[$i + 1] == '\' or $cs[$i + 1] == "\"")) {
                    $i = $i + 1;
                }
                $p[] = $cs[$i];
                $i = $i + 1;
            }
            $i = $i + 1;
        } else {
            while ($i < len($cs) and $cs[$i] != " " and $cs[$i] != "\t" and $cs[$i] != "\"") {
                $p[] = $cs[$i];
                $i = $i + 1;
            }
        }
        $out[] = strings.join($p, "");
    }
    return $out;
}

/**
 * Add text to the current paragraph, starting a new inline when its
 * formatting, link or tracked change differs from the pending text's.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param piece {string} the text
 * @param style {RunStyle} its formatting
 * @param link {string} its link
 * @param change {string} its tracked change
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_TEXT` characters in the document
 */
func rtfAddText(
    flows as list of RtfFlow,
    f as int,
    piece as string,
    style as RunStyle,
    link as string,
    change as string) {
    $flows[0].chars = $flows[0].chars + len($piece);
    if ($flows[0].chars > MAX_TEXT) {
        failLimit("more than " + convert.toString(MAX_TEXT) + " characters of text");
    }
    if (len($flows[$f].pieces) > 0 and
        ($flows[$f].pstyle != $style or $flows[$f].plink != $link or
        $flows[$f].pchange != $change)) {
        $flows = rtfFlush($flows, $f);
    }
    if (len($flows[$f].pieces) == 0) {
        $flows[$f].pstyle = $style;
        $flows[$f].plink = $link;
        $flows[$f].pchange = $change;
    }
    $flows[$f].pieces[] = $piece;
    $flows[$f].pageOnly = false;
    return $flows;
}

/**
 * Count one more inline against `MAX_INLINES` in the current paragraph and
 * `MAX_DOC_INLINES` over the whole document.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past either cap
 */
func rtfCountInline(flows as list of RtfFlow, f as int) {
    if (len($flows[$f].inlines) >= MAX_INLINES) {
        failLimit("a paragraph of more than " + convert.toString(MAX_INLINES) + " inlines");
    }
    if ($flows[0].runs >= MAX_DOC_INLINES) {
        failLimit("more than " + convert.toString(MAX_DOC_INLINES) + " inlines");
    }
    $flows[0].runs = $flows[0].runs + 1;
    return $flows;
}

/**
 * Add an inline to the current paragraph.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param x {Inline} the inline
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_INLINES` inlines in the paragraph or
 *   `MAX_DOC_INLINES` in the document
 */
func rtfAddInline(flows as list of RtfFlow, f as int, x as Inline) {
    $flows = rtfCountInline($flows, $f);
    $flows[$f].inlines[] = $x;
    $flows[$f].pageOnly = false;
    return $flows;
}

/**
 * Make the pending text of a flow an inline.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the flow
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_INLINES` inlines in the paragraph or
 *   `MAX_DOC_INLINES` in the document
 */
func rtfFlush(flows as list of RtfFlow, f as int) {
    if (len($flows[$f].pieces) == 0) {
        return $flows;
    }
    $flows = rtfCountInline($flows, $f);
    def x as Inline init text(strings.join($flows[$f].pieces, ""));
    $x.style = $flows[$f].pstyle;
    $x.link = $flows[$f].plink;
    $x.change = $flows[$f].pchange;
    $flows[$f].inlines[] = $x;
    $flows[$f].pieces = [];
    return $flows;
}

/**
 * End the current paragraph and place it at a table depth.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param st {RtfState} the group state, for the paragraph's properties
 * @param ctx {RtfInfo} the context
 * @param level {int} the table depth, 0 outside tables
 * @param always {bool} whether an empty paragraph counts (`\par`, `\cell`)
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks
 */
func rtfEndPara(
    flows as list of RtfFlow,
    f as int,
    st as RtfState,
    ctx as RtfInfo,
    level as int,
    always as bool) {
    $flows = rtfFlush($flows, $f);
    if (len($flows[$f].inlines) == 0 and (not $always or $flows[$f].pageOnly)) {
        $flows[$f].pageOnly = false;
        return $flows;
    }
    if ($st.pagebb) {
        $flows = rtfPlace($flows, $f, pageBreak(), $level);
    }
    $flows = rtfReach($flows, $f, $level);
    # Appended where it is built: a block passed on as an argument would be copied.
    if ($level == 0) {
        $flows[$f].blocks[] = rtfParaBlock($flows[$f].inlines, $st, $ctx);
    } else {
        $flows[$f].tables[$level - 1].blocks[] = rtfParaBlock($flows[$f].inlines, $st, $ctx);
        $flows[$f].tables[$level - 1].open = true;
    }
    $flows[$f].inlines = [];
    $flows[$f].pageOnly = false;
    return $flows;
}

/**
 * A paragraph block from its inlines and properties.
 *
 * @param inlines {list of Inline} its content
 * @param st {RtfState} the group state at its end
 * @param ctx {RtfInfo} the context
 * @return {Block} the paragraph
 */
func rtfParaBlock(inlines as list of Inline, st as RtfState, ctx as RtfInfo) {
    def b as Block init paragraph($inlines);
    def sty as RtfStyleInfo init rtfStyleFor($ctx, $st.style);
    $b.style = $sty.role;
    $b.level = $sty.level;
    if ($b.style == "" and $st.outline >= 0 and $st.outline <= 8) {
        $b.style = "heading";
        $b.level = math.min($st.outline + 1, 6);
    }
    $b.align = $st.align;
    if ($st.ls > 0 and maps.has($ctx.lsMap, $st.ls)) {
        $b.listId = $ctx.lsMap[$st.ls];
        $b.listLevel = $st.ilvl;
    } elseif ($st.pnList > 0) {
        $b.listId = $st.pnList;
        $b.listLevel = $st.pnLevel;
    }
    return $b;
}

/**
 * Get a flow ready for one more block at a table depth: close tables deeper
 * than it, open tables down to it, and count the block.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param level {int} the table depth, 0 outside tables
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks or `MAX_NESTING` tables
 */
func rtfReach(flows as list of RtfFlow, f as int, level as int) {
    checkDepth($level, "a table");
    $flows = rtfLevelTo($flows, $f, $level);
    $flows = rtfCountPlaced($flows);
    return $flows;
}

/**
 * Close tables deeper than a depth and open tables down to it.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param level {int} the table depth, 0 outside tables
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks
 */
func rtfLevelTo(flows as list of RtfFlow, f as int, level as int) {
    while ($flows[$f].level > $level) {
        $flows = rtfCloseTable($flows, $f);
    }
    while ($flows[$f].level < $level) {
        if ($flows[$f].level == len($flows[$f].tables)) {
            $flows[$f].tables[] = RtfTable{rows: [], cells: [], blocks: [], open: false};
        }
        $flows[$f].level = $flows[$f].level + 1;
    }
    return $flows;
}

/**
 * Count one more block against `MAX_BLOCKS`, over the whole document.
 *
 * @param flows {list of RtfFlow} the flows
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks
 */
func rtfCountPlaced(flows as list of RtfFlow) {
    if ($flows[0].placed >= MAX_BLOCKS) {
        failLimit("more than " + convert.toString(MAX_BLOCKS) + " blocks");
    }
    $flows[0].placed = $flows[0].placed + 1;
    return $flows;
}

/**
 * Place a block in a flow at a table depth, closing tables deeper than it
 * and opening tables down to it.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param blk {Block} the block
 * @param level {int} the table depth, 0 outside tables
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks
 */
func rtfPlace(flows as list of RtfFlow, f as int, blk as Block, level as int) {
    $flows = rtfReach($flows, $f, $level);
    if ($level == 0) {
        $flows[$f].blocks[] = $blk;
        return $flows;
    }
    $flows[$f].tables[$level - 1].blocks[] = $blk;
    $flows[$f].tables[$level - 1].open = true;
    return $flows;
}

/**
 * End the current cell at a table depth.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param level {int} the table depth, 1 or more
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" past `MAX_CELLS` cells or `MAX_BLOCKS` blocks
 */
func rtfEndCell(flows as list of RtfFlow, f as int, level as int) {
    if ($flows[0].cells >= MAX_CELLS) {
        failLimit("more than " + convert.toString(MAX_CELLS) + " table cells");
    }
    $flows[0].cells = $flows[0].cells + 1;
    $flows = rtfLevelTo($flows, $f, $level);
    def t as int init $level - 1;
    if (len($flows[$f].tables[$t].blocks) == 0) {
        $flows = rtfCountPlaced($flows);
        $flows[$f].tables[$t].blocks[] = paragraph([]);
    }
    $flows[$f].tables[$t].cells[] = Cell{
        blocks: $flows[$f].tables[$t].blocks,
        colspan: 1,
        rowspan: 1
    };
    $flows[$f].tables[$t].blocks = [];
    $flows[$f].tables[$t].open = false;
    return $flows;
}

/**
 * End the current row at a table depth, with the row definition read for it.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @param level {int} the table depth, 1 or more
 * @return {list of RtfFlow} the flows
 */
func rtfEndRow(flows as list of RtfFlow, f as int, level as int) {
    while ($flows[$f].level > $level) {
        $flows = rtfCloseTable($flows, $f);
    }
    if ($flows[$f].level < $level) {
        return $flows;
    }
    def t as int init $level - 1;
    if ($flows[$f].tables[$t].open) {
        $flows = rtfEndCell($flows, $f, $level);
    }
    if (len($flows[$f].tables[$t].cells) == 0) {
        return $flows;
    }
    def defs as list of RtfCellDef init [];
    def header as bool init false;
    if ($t < len($flows[$f].defs)) {
        # The part the row's cells use: a definition can be far longer.
        def used as int init math.min(len($flows[$f].defs[$t]), len($flows[$f].tables[$t].cells));
        $defs = $flows[$f].defs[$t][..$used];
        $header = $flows[$f].headers[$t];
    }
    $flows[$f].tables[$t].rows[] = RtfRow{
        cells: $flows[$f].tables[$t].cells,
        defs: $defs,
        header: $header
    };
    $flows[$f].tables[$t].cells = [];
    return $flows;
}

/**
 * Close the innermost open table: end its open cell and row, resolve its
 * spans, and place it in its parent cell or the flow. Its slot in `tables` is
 * emptied for the next table: a shorter list would copy the tables around it.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the current flow
 * @return {list of RtfFlow} the flows
 * @throws {Error} kind "limit" for a span past `MAX_SPAN`, or past `MAX_BLOCKS` blocks
 */
func rtfCloseTable(flows as list of RtfFlow, f as int) {
    def t as int init $flows[$f].level - 1;
    if ($flows[$f].tables[$t].open) {
        $flows = rtfEndCell($flows, $f, $t + 1);
    }
    if (len($flows[$f].tables[$t].cells) > 0) {
        $flows = rtfEndRow($flows, $f, $t + 1);
    }
    if (len($flows[$f].tables[$t].rows) == 0) {
        $flows[$f].tables[$t].blocks = [];
        $flows[$f].level = $t;
        return $flows;
    }
    def blk as Block init rtfTableBlock($flows[$f].tables[$t].rows);
    $flows[$f].tables[$t] = RtfTable{rows: [], cells: [], blocks: [], open: false};
    $flows[$f].level = $t;
    $flows = rtfCountPlaced($flows);
    if ($t == 0) {
        $flows[$f].blocks[] = $blk;
    } else {
        $flows[$f].tables[$t - 1].blocks[] = $blk;
        $flows[$f].tables[$t - 1].open = true;
    }
    return $flows;
}

/**
 * A table block from its rows: each cell's column span from the row's cell
 * edges against every edge in the table and from `\clmrg` cells merged into
 * it, its row span from `\clvmrg` cells below it.
 *
 * @param rows {list of RtfRow} the rows
 * @return {Block} the table
 * @throws {Error} kind "limit" for a column or row span past `MAX_SPAN`
 */
func rtfTableBlock(rows as list of RtfRow) {
    def all as list of int init [];
    for (def ri in 0..len($rows)) {
        for (def di in 0..len($rows[$ri].defs)) {
            $all[] = $rows[$ri].defs[$di].right;
        }
    }
    $all = lists.sort($all);
    def edges as list of int init [];
    for (def e in $all) {
        if (len($edges) == 0 or $edges[len($edges) - 1] != $e) {
            $edges[] = $e;
        }
    }
    def out as list of Row init [];
    def headerRows as int init 0;
    def counting as bool init true;
    # owners[c] is [row, cell] of the cell a vertical merge in column c joins,
    # [-1, -1] once a cell that is not merged covers the column.
    def owners as map of int to list of int init {};
    for (def ri in 0..len($rows)) {
        def nd as int init len($rows[$ri].defs);
        def cells as list of Cell init [];
        def prevKept as bool init false;
        def left as int init math.MIN_INT;
        def col as int init 0;
        for (def k in 0..len($rows[$ri].cells)) {
            def start as int init $col;
            def width as int init 1;
            def hm as int init 0;
            def vm as int init 0;
            if ($k < $nd) {
                def right as int init $rows[$ri].defs[$k].right;
                $start = rtfEdgeCount($edges, $left);
                $width = math.max(rtfEdgeCount($edges, $right) - $start, 1);
                $hm = $rows[$ri].defs[$k].hmerge;
                $vm = $rows[$ri].defs[$k].vmerge;
                $left = $right;
            }
            $col = $start + $width;
            if ($hm == 2 and $k > 0) {
                if ($prevKept) {
                    def last as int init len($cells) - 1;
                    $cells[$last].colspan = rtfSpan($cells[$last].colspan + $width, "column");
                }
                continue;
            }
            if ($vm == 2 and maps.has($owners, $start) and $owners[$start][0] >= 0) {
                def o as list of int init $owners[$start];
                $out[$o[0]].cells[$o[1]].rowspan = rtfSpan(
                    $out[$o[0]].cells[$o[1]].rowspan + 1,
                    "row");
                $prevKept = false;
                continue;
            }
            $cells[] = Cell{
                blocks: $rows[$ri].cells[$k].blocks,
                colspan: rtfSpan($width, "column"),
                rowspan: 1
            };
            $prevKept = true;
            for (def c in $start..$start + $width) {
                if (maps.has($owners, $c)) {
                    $owners[$c] = [-1, -1];
                }
            }
            if ($vm == 1) {
                $owners[$start] = [$ri, len($cells) - 1];
            }
        }
        $out[] = Row{cells: $cells};
        if ($counting and $rows[$ri].header) {
            $headerRows = $headerRows + 1;
        } else {
            $counting = false;
        }
    }
    # Built here: table() would copy the rows it is given.
    def b as Block init table([], 0);
    $b.rows = $out;
    $b.headerRows = $headerRows;
    return $b;
}

/**
 * Check a span against `MAX_SPAN`.
 *
 * @param span {int} the span
 * @param what {string} `"column"` or `"row"`, for the message
 * @return {int} the span
 * @throws {Error} kind "limit" past `MAX_SPAN`
 */
func rtfSpan(span as int, what as string) {
    if ($span > MAX_SPAN) {
        failLimit("a cell spanning more than " + convert.toString(MAX_SPAN) + " " + $what + "s");
    }
    return $span;
}

/**
 * How many edges lie at or left of a position, by binary search.
 *
 * @param edges {list of int} the sorted edges
 * @param x {int} the position
 * @return {int} the count
 */
func rtfEdgeCount(edges as list of int, x as int) {
    def lo as int init 0;
    def hi as int init len($edges);
    while ($lo < $hi) {
        def mid as int init ($lo + $hi) // 2;
        if ($edges[$mid] <= $x) {
            $lo = $mid + 1;
        } else {
            $hi = $mid;
        }
    }
    return $lo;
}

/**
 * Finish a flow: end its last paragraph and close its tables.
 *
 * @param flows {list of RtfFlow} the flows
 * @param f {int} the flow
 * @param st {RtfState} the group state at its end
 * @param ctx {RtfInfo} the context
 * @return {list of RtfFlow} the flows
 */
func rtfFinishFlow(flows as list of RtfFlow, f as int, st as RtfState, ctx as RtfInfo) {
    $flows = rtfEndPara($flows, $f, $st, $ctx, rtfLevel($st), false);
    while ($flows[$f].level > 0) {
        $flows = rtfCloseTable($flows, $f);
    }
    return $flows;
}

/**
 * A footnote's blocks with the space after its number removed.
 *
 * @param blocks {list of Block} the blocks as read
 * @return {list of Block} the blocks
 */
func rtfTrimNote(blocks as list of Block) {
    def out as list of Block init $blocks;
    if (len($out) == 0 or $out[0].kind != "paragraph" or len($out[0].inlines) == 0) {
        return $out;
    }
    def first as Inline init $out[0].inlines[0];
    if ($first.kind == "text" and strings.startsWith($first.text, " ")) {
        if (len($first.text) == 1) {
            $out[0].inlines = $out[0].inlines[1..];
        } else {
            $out[0].inlines[0].text = $first.text[1..];
        }
    }
    return $out;
}
