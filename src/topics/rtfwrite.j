# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the RTF writer (Rich Text Format 1.9.1, 7-bit ASCII).
# Spliced into docs.j via include - not a standalone module.
#
# The output is pure ASCII: every other character is a `\uN?` escape under
# `\uc1`. A formatted run is a group, so its properties end with its `}` and
# the paragraph keeps its style's. Each paragraph repeats its style's
# formatting after `\sN`, as RTF readers do not apply the stylesheet.
# Raw strings hold the control words. A raw string still reads `\u` followed
# by four hex digits as an escape, so `\u` is never written before a number
# inside one literal here.

/** Twips per pixel at 96 dpi. */
def const RTF_TWIPS_PER_PX as int init 15;

/** The body font, `\f0`, when the document names none (`Fonts.body`). */
def const RTF_BODY_FONT as string init "Calibri";

/** The font of `"code"` paragraphs and code runs when the document names none. */
def const RTF_CODE_FONT as string init "Courier New";

/** The bullet of each list level, repeating every three levels. */
def const RTF_BULLETS as list of int init [8226, 9702, 9642];

/**
 * One paragraph style: its number, the name Word knows it by, and the
 * paragraph and character formatting each paragraph of it repeats.
 *
 * @field num {int} the `\sN` number
 * @field name {string} the style name
 * @field para {string} paragraph control words
 * @field chars {string} character control words
 */
def struct RtfStyleDef {
    num as int,
    name as string,
    para as string,
    chars as string
};

/**
 * The write context: what a block needs to know about the document.
 *
 * @field media {map of string to int} picture name to its position in `Document.media`
 * @field data {list of bytes} each picture's encoded data
 * @field blips {list of string} each picture's blip word, `""` for a GIF
 * @field sizes {list of list of int} each picture's `[width, height, pixelWidth, pixelHeight]`
 * @field fonts {map of string to int} font name to font number, the body font `0`
 * @field code {int} the code font's number
 * @field heading {int} the heading font's number
 * @field colors {map of string to int} colour (six upper-case hex digits) to colour table index
 * @field styles {map of string to RtfStyleDef} the paragraph styles by role
 * @field lists {int} how many list definitions there are
 * @field notes {list of Note} the footnotes, written where they are referred to
 * @field textWidth {int} the text column's width in twips
 * @field contents {map of int to list of ContentsEntry} what a table of contents
 *   of each depth lists
 */
def struct RtfContext {
    media as map of string to int,
    data as list of bytes,
    blips as list of string,
    sizes as list of list of int,
    fonts as map of string to int,
    code as int,
    heading as int,
    colors as map of string to int,
    styles as map of string to RtfStyleDef,
    lists as int,
    notes as list of Note,
    textWidth as int,
    contents as map of int to list of ContentsEntry
};

/**
 * Write a document as RTF.
 *
 * The file is 7-bit ASCII. Comments, deleted tracked text and the document
 * language are not written, inserted tracked text is plain text; a footnote is
 * written where it is referred to, so a note no inline refers to is left out.
 *
 * @param d {Document} the document
 * @return {bytes} the `.rtf` file
 * @throws {Error} what `checkDocument` throws; kind "docs" for a GIF picture,
 *   which RTF cannot hold
 * @example
 *   fs.writeBytes("report.rtf", docs.writeRtf($d));
 */
export func writeRtf(d as Document) as bytes {
    checkDocument($d);
    def ctx as RtfContext init rtfContext($d);
    def p as list of string init [
        '{\rtf1\ansi\ansicpg1252\deff0\uc1',
        "\n",
        rtfFontTable($ctx.fonts, $ctx.code),
        rtfColorTable($ctx.colors),
        rtfStylesheet($ctx.styles)
    ];
    if (len($d.lists) > 0) {
        $p[] = rtfListTables($d.lists);
    }
    $p[] = rtfInfo($d.meta);
    def pg as Page init $d.page;
    $p[] = '\paperw' + convert.toString($pg.width) + '\paperh' + convert.toString($pg.height) +
        '\margl' +
        convert.toString($pg.marginLeft) + '\margr' + convert.toString($pg.marginRight) + '\margt' +
        convert.toString($pg.marginTop) + '\margb' + convert.toString($pg.marginBottom) + "\n";
    if (len($d.header) > 0) {
        $p[] = '{\header' + "\n" + rtfBlocks($d.header, $ctx, 0, false) + '}' + "\n";
    }
    if (len($d.footer) > 0) {
        $p[] = '{\footer' + "\n" + rtfBlocks($d.footer, $ctx, 0, false) + '}' + "\n";
    }
    $p[] = rtfBlocks($d.blocks, $ctx, 0, false);
    $p[] = '}' + "\n";
    return encoding.encode("utf-8", strings.join($p, ""));
}

/**
 * The write context of a document: its pictures, and the fonts and colours
 * its runs use, in first-use order.
 *
 * @param d {Document} the document
 * @return {RtfContext} the context
 * @throws {Error} kind "docs" for a picture that is not a PNG, JPEG or GIF
 */
func rtfContext(d as Document) {
    def names as map of string to int init {};
    def data as list of bytes init [];
    def blips as list of string init [];
    def sizes as list of list of int init [];
    for (def k in 0..len($d.media)) {
        # Read in place: a loop variable would copy each picture's data.
        def w as int init $d.media[$k].width;
        def h as int init $d.media[$k].height;
        def info as list of int init pictureInfo($d.media[$k].data);
        def blip as string init "";
        if ($info[0] == 0) {
            $blip = '\pngblip';
        } elseif ($info[0] == 1) {
            $blip = '\jpegblip';
        }
        $names[$d.media[$k].name] = $k;
        $data[] = $d.media[$k].data;
        $blips[] = $blip;
        $sizes[] = [$w, $h, $info[1], $info[2]];
    }
    def body as string init $d.fonts.body;
    if ($body == "") {
        $body = RTF_BODY_FONT;
    }
    def code as string init $d.fonts.code;
    if ($code == "") {
        $code = RTF_CODE_FONT;
    }
    def heading as string init $d.fonts.heading;
    if ($heading == "") {
        $heading = $body;
    }
    def used as RtfUse init RtfUse{fonts: {}, colors: {}};
    for (def f in [$body, $code, $heading]) {
        if (not maps.has($used.fonts, $f)) {
            $used.fonts[$f] = len($used.fonts);
        }
    }
    $used = rtfScanBlocks($used, $d.blocks, 0);
    $used = rtfScanBlocks($used, $d.header, 0);
    $used = rtfScanBlocks($used, $d.footer, 0);
    for (def k in 0..len($d.notes)) {
        $used = rtfScanBlocks($used, $d.notes[$k].blocks, 0);
    }
    return RtfContext{
        media: $names,
        data: $data,
        blips: $blips,
        sizes: $sizes,
        fonts: $used.fonts,
        code: $used.fonts[$code],
        heading: $used.fonts[$heading],
        colors: $used.colors,
        styles: rtfStyles($used.fonts[$heading], $used.fonts[$code]),
        lists: len($d.lists),
        notes: $d.notes,
        textWidth: $d.page.width - $d.page.marginLeft - $d.page.marginRight,
        contents: contentsEntries($d)
    };
}

/**
 * The fonts and colours a document's runs use, in first-use order.
 *
 * @field fonts {map of string to int} font name to font number
 * @field colors {map of string to int} colour to colour table index
 */
def struct RtfUse {
    fonts as map of string to int,
    colors as map of string to int
};

/**
 * Add the fonts and colours blocks use, depth first through table cells.
 * Blocks are read in place by index: a loop variable would copy each one.
 *
 * @param used {RtfUse} what is used so far
 * @param blocks {list of Block} the blocks
 * @param depth {int} the table depth of the blocks
 * @return {RtfUse} what is used with these blocks
 * @throws {Error} kind "limit" for tables nested past `MAX_NESTING`
 */
func rtfScanBlocks(used as RtfUse, blocks as list of Block, depth as int) {
    checkDepth($depth, "a table");
    for (def k in 0..len($blocks)) {
        for (def m in 0..len($blocks[$k].inlines)) {
            $used = rtfScanStyle($used, $blocks[$k].inlines[$m].style);
        }
        for (def r in 0..len($blocks[$k].rows)) {
            for (def c in 0..len($blocks[$k].rows[$r].cells)) {
                $used = rtfScanBlocks($used, $blocks[$k].rows[$r].cells[$c].blocks, $depth + 1);
            }
        }
    }
    return $used;
}

/**
 * Add the font and colours a run uses.
 *
 * @param used {RtfUse} what is used so far
 * @param s {RunStyle} the run's formatting
 * @return {RtfUse} what is used with this run
 */
func rtfScanStyle(used as RtfUse, s as RunStyle) {
    if ($s.font != "" and not maps.has($used.fonts, $s.font)) {
        $used.fonts[$s.font] = len($used.fonts);
    }
    if ($s.color != "") {
        def c as string init rtfColorKey($s.color);
        if (not maps.has($used.colors, $c)) {
            $used.colors[$c] = len($used.colors) + 1;
        }
    }
    if ($s.highlight and not maps.has($used.colors, "FFFF00")) {
        $used.colors["FFFF00"] = len($used.colors) + 1;
    }
    return $used;
}

/**
 * A run colour as a colour table key.
 *
 * @param color {string} six hex digits
 * @return {string} the digits in upper case
 */
func rtfColorKey(color as string) {
    return strings.upper($color);
}

/**
 * The font table: the document's fonts (body, code, heading), then every font
 * a run names.
 *
 * @param fonts {map of string to int} font name to number, the body font `0`
 * @param code {int} the code font's number, declared fixed pitch
 * @return {string} the `\fonttbl` group
 */
func rtfFontTable(fonts as map of string to int, code as int) {
    def p as list of string init ['{\fonttbl'];
    for (def name in $fonts) {
        def family as string init '\fnil';
        if ($fonts[$name] == $code) {
            $family = '\fmodern\fprq1';
        } elseif ($fonts[$name] == 0) {
            $family = '\fswiss';
        }
        $p[] = '{\f' + convert.toString($fonts[$name]) + $family + '\fcharset0 ' + rtfText($name) +
            ';}';
    }
    $p[] = '}' + "\n";
    return strings.join($p, "");
}

/**
 * The colour table: entry 0 is the automatic colour.
 *
 * @param colors {map of string to int} colour to index, in index order
 * @return {string} the `\colortbl` group
 */
func rtfColorTable(colors as map of string to int) {
    def p as list of string init ['{\colortbl;'];
    for (def c in $colors) {
        $p[] = '\red' + convert.toString(convert.toInt($c[0..2], 16)) + '\green' +
            convert.toString(convert.toInt($c[2..4], 16)) + '\blue' +
            convert.toString(convert.toInt($c[4..6], 16)) + ";";
    }
    $p[] = '}' + "\n";
    return strings.join($p, "");
}

/**
 * Every paragraph style the writer uses, keyed by role (a heading by
 * `heading1` to `heading6`).
 *
 * @param heading {int} the heading font's number (headings, title, subtitle)
 * @param code {int} the code font's number
 * @return {map of string to RtfStyleDef} the styles, in `\sN` order
 */
func rtfStyles(heading as int, code as int) {
    def body as string init '\f0\fs22';
    def hf as string init '\f' + convert.toString($heading);
    def out as map of string to RtfStyleDef init {
        "": RtfStyleDef{num: 0, name: "Normal", para: '\sa120', chars: $body}
    };
    def sizes as list of int init [32, 28, 26, 24, 22, 22];
    for (def i in 0..6) {
        $out["heading" + convert.toString($i + 1)] = RtfStyleDef{
            num: $i + 1,
            name: "heading " + convert.toString($i + 1),
            para: '\keepn\sb240\sa80\outlinelevel' + convert.toString($i),
            chars: $hf + '\b\fs' + convert.toString($sizes[$i])
        };
    }
    $out["title"] = RtfStyleDef{num: 7, name: "Title", para: '\sa240', chars: $hf + '\fs56'};
    $out["subtitle"] = RtfStyleDef{
        num: 8,
        name: "Subtitle",
        para: '\sa120',
        chars: $hf + '\i\fs30'
    };
    $out["quote"] = RtfStyleDef{
        num: 9,
        name: "Quote",
        para: '\li720\ri720\sa120',
        chars: $body + '\i'
    };
    $out["code"] = RtfStyleDef{
        num: 10,
        name: "Source Code",
        para: '\sa0',
        chars: '\f' + convert.toString($code) + '\fs20'
    };
    $out["caption"] = RtfStyleDef{num: 11, name: "caption", para: '\sa120', chars: '\f0\i\fs18'};
    $out["term"] = RtfStyleDef{num: 12, name: "Term", para: '\keepn\sa0', chars: $body + '\b'};
    $out["definition"] = RtfStyleDef{
        num: 13,
        name: "Definition",
        para: '\li720\sa120',
        chars: $body
    };
    $out["rule"] = RtfStyleDef{
        num: 14,
        name: "Horizontal Rule",
        para: '\brdrb\brdrs\brdrw10\brsp20\sa120',
        chars: $body
    };
    return $out;
}

/**
 * The stylesheet, every style but Normal based on Normal.
 *
 * @param styles {map of string to RtfStyleDef} the styles, in `\sN` order
 * @return {string} the `\stylesheet` group
 */
func rtfStylesheet(styles as map of string to RtfStyleDef) {
    def p as list of string init ['{\stylesheet'];
    for (def k in $styles) {
        def s as RtfStyleDef init $styles[$k];
        def based as string init "";
        if ($s.num != 0) {
            $based = '\sbasedon0';
        }
        $p[] = '{\s' + convert.toString($s.num) + $s.para + $s.chars + $based + '\snext0 ' +
            $s.name + ';}';
    }
    $p[] = '}' + "\n";
    return strings.join($p, "");
}

/**
 * The style of a paragraph's role.
 *
 * @param b {Block} the paragraph
 * @param styles {map of string to RtfStyleDef} the styles by role
 * @return {RtfStyleDef} its style
 */
func rtfStyleOf(b as Block, styles as map of string to RtfStyleDef) {
    if ($b.style == "heading") {
        return $styles["heading" + convert.toString($b.level)];
    }
    return $styles[$b.style];
}

/**
 * The list table and the list override table: one list of nine levels per
 * list definition, list i as `\lsN` with N = i + 1.
 *
 * @param lists {list of ListDef} the lists
 * @return {string} both groups
 */
func rtfListTables(lists as list of ListDef) {
    def nfc as map of string to int init {
        "decimal": 0,
        "upperRoman": 1,
        "lowerRoman": 2,
        "upperLetter": 3,
        "lowerLetter": 4,
        "bullet": 23
    };
    def p as list of string init ['{\*\listtable' + "\n"];
    for (def i in 0..len($lists)) {
        def l as ListDef init $lists[$i];
        def format as string init $l.format;
        if (not $l.ordered) {
            $format = "bullet";
        }
        $p[] = '{\list\listtemplateid' + convert.toString($i + 1) + '\listhybrid';
        for (def lvl in 0..9) {
            def start as int init 1;
            if ($lvl == 0) {
                $start = math.max($l.start, 1);
            }
            def code as string init convert.toString($nfc[$format]);
            # The level text starts with its length as \'hh; \'0N stands for
            # level N's number.
            def text as string init "";
            if ($format == "bullet") {
                $text = '{\leveltext\' + "'01" +
                    rtfText(convert.fromCodepoint(RTF_BULLETS[$lvl % 3])) + ';}{\levelnumbers;}';
            } else {
                $text = '{\leveltext\' + "'02" + '\' + "'0" + convert.toString($lvl) +
                    '.;}{\levelnumbers\' + "'01;\}";
            }
            $p[] = '{\listlevel\levelnfc' + $code + '\levelnfcn' + $code +
                '\leveljc0\leveljcn0\levelfollow0\levelstartat' +
                convert.toString($start) + $text + '\fi-360\li' +
                convert.toString(720 * ($lvl + 1)) + '}';
        }
        $p[] = '{\listname ;}\listid' + convert.toString($i + 1) + '}' + "\n";
    }
    $p[] = '}' + "\n";
    $p[] = '{\*\listoverridetable';
    for (def i in 0..len($lists)) {
        $p[] = '{\listoverride\listid' + convert.toString($i + 1) + '\listoverridecount0\ls' +
            convert.toString($i + 1) + '}';
    }
    $p[] = '}' + "\n";
    return strings.join($p, "");
}

/**
 * The information group: the document properties that are set.
 *
 * @param m {Meta} the properties
 * @return {string} the `\info` group
 */
func rtfInfo(m as Meta) {
    def p as list of string init ['{\info'];
    def fields as list of list of string init [
        ["title", $m.title],
        ["subject", $m.subject],
        ["author", $m.author],
        ["keywords", $m.keywords],
        ["doccomm", $m.description]
    ];
    for (def f in $fields) {
        if ($f[1] != "") {
            $p[] = '{\' + $f[0] + " " + rtfText($f[1]) + '}';
        }
    }
    if ($m.created != "") {
        $p[] = '{\creatim' + rtfTime($m.created) + '}';
    }
    if ($m.modified != "") {
        $p[] = '{\revtim' + rtfTime($m.modified) + '}';
    }
    $p[] = '}' + "\n";
    return strings.join($p, "");
}

/**
 * An ISO 8601 date, or date and time, as RTF time words. RTF has no time
 * zone, so an offset is dropped.
 *
 * @param iso {string} `YYYY-MM-DD`, optionally with `THH:MM[:SS[.fff]]` and a zone
 * @return {string} `\yrN\moN\dyN\hrN\minN\secN`
 */
func rtfTime(iso as string) {
    def m as regex.Match init regex.find(ISO_DATE, $iso);
    def words as list of string init ['\yr', '\mo', '\dy', '\hr', '\min', '\sec'];
    def out as string init "";
    for (def i in 0..6) {
        def v as int init 0;
        if ($m.groups[$i] != "") {
            $v = convert.toInt($m.groups[$i]);
        }
        $out = $out + $words[$i] + convert.toString($v);
    }
    return $out;
}

/**
 * Text as RTF: `\`, `{` and `}` escaped, a tab as `\tab`, a line end as
 * `\line`, and every character outside printable ASCII as `\uN?` (one above
 * U+FFFF as its UTF-16 surrogate pair).
 *
 * @param s {string} the text
 * @return {string} 7-bit RTF text
 * @throws {Error} kind "docs" for a control character other than tab, line feed or carriage return
 */
func rtfText(s as string) {
    if (regex.matches('^[\x20-\x5B\x5D-\x7A\x7C\x7E]*$', $s)) {
        return $s;
    }
    def p as list of string init [];
    for (def ch in strings.chars(lineFeeds($s))) {
        def cp as int init convert.toCodepoint($ch);
        if ($cp >= 0x20 and $cp < 0x7f) {
            if ($ch == '\' or $ch == '{' or $ch == '}') {
                $p[] = '\' + $ch;
            } else {
                $p[] = $ch;
            }
        } elseif ($cp == 9) {
            $p[] = '\tab ';
        } elseif ($cp == 10) {
            $p[] = '\line ';
        } elseif ($cp == 0x7f) {
            $p[] = '\' + "'7f";
        } elseif ($cp < 0x20) {
            fail("a control character cannot be written to an RTF document: " + quoted($s));
        } elseif ($cp > 0xFFFF) {
            def v as int init $cp - 0x10000;
            $p[] = rtfUnicode(0xD800 + ($v >> 10));
            $p[] = rtfUnicode(0xDC00 + ($v & 0x3FF));
        } else {
            $p[] = rtfUnicode($cp);
        }
    }
    return strings.join($p, "");
}

/**
 * One UTF-16 code unit as `\uN?`, N signed as RTF requires.
 *
 * @param unit {int} the code unit, 0 to 0xFFFF
 * @return {string} the escape, `?` its fallback
 */
func rtfUnicode(unit as int) {
    def n as int init $unit;
    if ($n > 32767) {
        $n = $n - 65536;
    }
    return '\u' + convert.toString($n) + "?";
}

/**
 * Blocks as RTF.
 *
 * @param blocks {list of Block} the blocks
 * @param ctx {RtfContext} the write context
 * @param itap {int} the table depth the blocks are in, 0 outside tables
 * @param inNote {bool} whether the blocks are a footnote's
 * @return {string} the RTF
 */
func rtfBlocks(blocks as list of Block, ctx as RtfContext, itap as int, inNote as bool) {
    checkDepth($itap, "a table");
    def p as list of string init [];
    for (def b in $blocks) {
        $p[] = rtfBlock($b, $ctx, $itap, '\par', $ctx.textWidth, $inNote);
    }
    return strings.join($p, "");
}

/**
 * One block as RTF.
 *
 * @param b {Block} the block
 * @param ctx {RtfContext} the write context
 * @param itap {int} the table depth the block is in, 0 outside tables
 * @param end {string} the word that ends a paragraph: `\par`, `\cell` or `\nestcell`
 * @param width {int} the width a table may take, in twips
 * @param inNote {bool} whether the block is in a footnote
 * @return {string} the RTF
 */
func rtfBlock(
    b as Block,
    ctx as RtfContext,
    itap as int,
    end as string,
    width as int,
    inNote as bool) {
    if ($b.kind == "paragraph") {
        return rtfParagraph($b, $ctx, $itap, $end, $inNote, "");
    }
    if ($b.kind == "table") {
        return rtfTable($b, $ctx, $itap + 1, $width, $inNote);
    }
    if ($b.kind == "toc") {
        return rtfContents($b, $ctx.contents[$b.level]);
    }
    # A page break: checkDocument allows no other kind.
    return '\pard\plain' + rtfTableWords($itap) + '\page\par' + "\n";
}

/**
 * A table of contents: its title, then a `TOC` field whose result lists the
 * headings (indented by level), which a word processor updates with page
 * numbers.
 *
 * @param b {Block} the `"toc"` block
 * @param entries {list of ContentsEntry} the headings it lists
 * @return {string} the RTF
 */
func rtfContents(b as Block, entries as list of ContentsEntry) {
    def p as list of string init [];
    if (len($b.inlines) > 0) {
        $p[] = '\pard\plain\keepn\b\fs32 ' + rtfText(inlinesText($b.inlines)) + '\par' + "\n";
    }
    $p[] = '{\field{\*\fldinst TOC \\o "1-' + convert.toString($b.level) + '" \\h}{\fldrslt ';
    for (def e in $entries) {
        $p[] = '\pard\plain\li' + convert.toString(($e.level - 1) * 220) + ' ' +
            rtfText($e.text) + '\par' + "\n";
    }
    $p[] = '}}' + "\n";
    return strings.join($p, "");
}

/**
 * The words that put a paragraph into a table cell.
 *
 * @param itap {int} the table depth, 0 outside tables
 * @return {string} `""`, `\intbl` or `\intbl\itapN`
 */
func rtfTableWords(itap as int) {
    if ($itap == 0) {
        return "";
    }
    if ($itap == 1) {
        return '\intbl';
    }
    return '\intbl\itap' + convert.toString($itap);
}

/**
 * One paragraph.
 *
 * @param b {Block} the paragraph
 * @param ctx {RtfContext} the write context
 * @param itap {int} the table depth, 0 outside tables
 * @param end {string} the word that ends it: `\par`, `\cell` or `\nestcell`
 * @param inNote {bool} whether it is in a footnote
 * @param lead {string} RTF to put before its inlines (a footnote's number), or `""`
 * @return {string} the paragraph
 */
func rtfParagraph(
    b as Block,
    ctx as RtfContext,
    itap as int,
    end as string,
    inNote as bool,
    lead as string) {
    def s as RtfStyleDef init rtfStyleOf($b, $ctx.styles);
    def head as string init '\pard\plain' + rtfTableWords($itap) + '\s' + convert.toString($s.num) +
        $s.para;
    if ($b.listId != 0) {
        $head = $head + '\ls' + convert.toString($b.listId) + '\ilvl' +
            convert.toString($b.listLevel) + '\fi-360\li' +
            convert.toString(720 * ($b.listLevel + 1));
    }
    if ($b.align != "") {
        def q as map of string to string init {
            "left": '\ql',
            "center": '\qc',
            "right": '\qr',
            "justify": '\qj'
        };
        $head = $head + $q[$b.align];
    }
    return $head + $s.chars + " " + $lead + rtfInlines($b.inlines, $ctx, $inNote) + $end + "\n";
}

/**
 * A paragraph's inlines; consecutive inlines with the same link share one
 * `HYPERLINK` field.
 *
 * @param inlines {list of Inline} the inlines
 * @param ctx {RtfContext} the write context
 * @param inNote {bool} whether they are in a footnote
 * @return {string} the RTF
 */
func rtfInlines(inlines as list of Inline, ctx as RtfContext, inNote as bool) {
    def p as list of string init [];
    def i as int init 0;
    while ($i < len($inlines)) {
        if ($inlines[$i].change == "delete") {
            $i = $i + 1;
            continue;
        }
        def target as string init $inlines[$i].link;
        if ($target == "") {
            $p[] = rtfInline($inlines[$i], $ctx, $inNote);
            $i = $i + 1;
            continue;
        }
        def runs as list of string init [];
        while ($i < len($inlines) and $inlines[$i].link == $target) {
            $runs[] = rtfInline($inlines[$i], $ctx, $inNote);
            $i = $i + 1;
        }
        $p[] = '{\field{\*\fldinst{HYPERLINK ' + rtfFieldTarget($target) + '}}{\fldrslt{' +
            strings.join($runs, "") + '}}}';
    }
    return strings.join($p, "");
}

/**
 * A link target as `HYPERLINK` field arguments: a URL quoted, a `#name`
 * bookmark as `\l "name"`. A backslash is doubled for the field and again for
 * RTF; a double quote in a URL is percent-encoded.
 *
 * @param target {string} the link target
 * @return {string} the arguments, RTF-escaped
 */
func rtfFieldTarget(target as string) {
    if (strings.startsWith($target, "#")) {
        def name as string init $target[1..];
        return '\\l "' + rtfText(strings.replace($name, '\', '\\')) + "\"";
    }
    def url as string init strings.replace(strings.replace($target, '\', '\\'), "\"", "%22");
    return "\"" + rtfText($url) + "\"";
}

/**
 * One inline, `""` for deleted tracked text.
 *
 * @param x {Inline} the inline
 * @param ctx {RtfContext} the write context
 * @param inNote {bool} whether it is in a footnote
 * @return {string} the RTF
 * @throws {Error} kind "docs" for a GIF picture
 */
func rtfInline(x as Inline, ctx as RtfContext, inNote as bool) {
    if ($x.change == "delete") {
        return "";
    }
    def props as string init rtfRunProps($x.style, $ctx);
    if ($x.kind == "text") {
        if ($props == "") {
            return rtfText($x.text);
        }
        return '{' + $props + " " + rtfText($x.text) + '}';
    }
    if ($x.kind == "tab") {
        return '{' + $props + '\tab}';
    }
    if ($x.kind == "break") {
        return '{' + $props + '\line}';
    }
    if ($x.kind == "note") {
        return '{\super\chftn}{\footnote' + "\n" + rtfNote($ctx.notes[$x.note].blocks, $ctx) + '}';
    }
    if ($x.kind == "image") {
        return rtfPicture($x, $ctx);
    }
    # A comment anchor: comments are read, not written.
    return "";
}

/**
 * A footnote's blocks, its number in front of the first paragraph.
 *
 * @param blocks {list of Block} the note's content
 * @param ctx {RtfContext} the write context
 * @return {string} the RTF inside the `\footnote` group
 */
func rtfNote(blocks as list of Block, ctx as RtfContext) {
    def bs as list of Block init $blocks;
    if (len($bs) == 0) {
        $bs = [paragraph([])];
    }
    if ($bs[0].kind != "paragraph") {
        return rtfBlocks($bs, $ctx, 0, true);
    }
    return rtfParagraph($bs[0], $ctx, 0, '\par', true, '{\super\chftn} ') +
        rtfBlocks($bs[1..], $ctx, 0, true);
}

/**
 * A run's character formatting as control words.
 *
 * @param s {RunStyle} the formatting
 * @param ctx {RtfContext} the write context
 * @return {string} the words, `""` when there is nothing to say
 */
func rtfRunProps(s as RunStyle, ctx as RtfContext) {
    def p as string init "";
    if ($s.font != "") {
        $p = '\f' + convert.toString($ctx.fonts[$s.font]);
    } elseif ($s.code) {
        $p = '\f' + convert.toString($ctx.code);
    }
    if ($s.bold) {
        $p = $p + '\b';
    }
    if ($s.italic) {
        $p = $p + '\i';
    }
    if ($s.underline) {
        $p = $p + '\ul';
    }
    if ($s.strike) {
        $p = $p + '\strike';
    }
    if ($s.superscript) {
        $p = $p + '\super';
    } elseif ($s.subscript) {
        $p = $p + '\sub';
    }
    if ($s.color != "") {
        $p = $p + '\cf' + convert.toString($ctx.colors[rtfColorKey($s.color)]);
    }
    if ($s.size != 0) {
        $p = $p + '\fs' + convert.toString($s.size);
    }
    if ($s.highlight) {
        $p = $p + '\highlight' + convert.toString($ctx.colors["FFFF00"]);
    }
    return $p;
}

/**
 * An inline picture, its data as hex in lines of 128 digits, its alternative
 * text as the `wzDescription` shape property.
 *
 * @param x {Inline} the `"image"` inline
 * @param ctx {RtfContext} the write context
 * @return {string} the `\pict` group
 * @throws {Error} kind "docs" for a GIF
 */
func rtfPicture(x as Inline, ctx as RtfContext) {
    def idx as int init $ctx.media[$x.media];
    if ($ctx.blips[$idx] == "") {
        fail("picture " + quoted($x.media) + " is a GIF, which RTF cannot hold");
    }
    def sz as list of int init $ctx.sizes[$idx];
    def p as list of string init [
        '{\pict' + $ctx.blips[$idx] + '\picw' + convert.toString($sz[2]) + '\pich' +
            convert.toString($sz[3]) +
            '\picwgoal' + convert.toString($sz[0] * RTF_TWIPS_PER_PX) + '\pichgoal' +
            convert.toString($sz[1] * RTF_TWIPS_PER_PX)
    ];
    if ($x.text != "") {
        $p[] = '{\*\picprop{\sp{\sn wzDescription}{\sv ' + rtfText($x.text) + '}}}';
    }
    $p[] = "\n";
    def hex as string init encoding.toText("hex", $ctx.data[$idx]);
    def at as int init 0;
    while ($at < len($hex)) {
        def stop as int init math.min($at + 128, len($hex));
        $p[] = $hex[$at..$stop] + "\n";
        $at = $stop;
    }
    $p[] = '}';
    return strings.join($p, "");
}

/**
 * A table. Every grid column is an RTF cell: a column span is a `\clmgf`
 * cell followed by `\clmrg` cells, a row span a `\clvmgf` cell with `\clvmrg`
 * cells below it. A nested table writes its row properties after its cells,
 * in `\nesttableprops`.
 *
 * @param b {Block} the table
 * @param ctx {RtfContext} the write context
 * @param itap {int} the table's depth, 1 for a table in the body
 * @param width {int} the width it may take, in twips
 * @param inNote {bool} whether it is in a footnote
 * @return {string} the RTF
 * @throws {Error} kind "limit" for tables nested past `MAX_NESTING`
 */
func rtfTable(b as Block, ctx as RtfContext, itap as int, width as int, inNote as bool) {
    checkDepth($itap, "a table");
    def slots as list of list of list of int init rtfTableSlots($b.rows);
    def cols as int init 0;
    for (def row in $slots) {
        $cols = math.max($cols, len($row));
    }
    def colWidth as int init math.max($width // math.max($cols, 1), 1);
    def end as string init '\cell';
    if ($itap > 1) {
        $end = '\nestcell';
    }
    def p as list of string init [];
    for (def ri in 0..len($slots)) {
        def defs as list of string init ['\trowd\trgaph108\trleft0'];
        if ($ri < $b.headerRows) {
            $defs[] = '\trhdr';
        }
        def contents as list of string init [];
        for (def si in 0..len($slots[$ri])) {
            def slot as list of int init $slots[$ri][$si];
            def d as string init "";
            if ($slot[1] == 1) {
                $d = '\clmgf';
            } elseif ($slot[1] == 2) {
                $d = '\clmrg';
            }
            if ($slot[2] == 1) {
                $d = $d + '\clvmgf';
            } elseif ($slot[2] == 2) {
                $d = $d + '\clvmrg';
            }
            $defs[] = $d +
                '\clbrdrt\brdrs\brdrw10\clbrdrl\brdrs\brdrw10\clbrdrb\brdrs\brdrw10\clbrdrr\brdrs' +
                '\brdrw10\cellx' +
                convert.toString(($si + 1) * $colWidth);
            if ($slot[0] < 0) {
                $contents[] = '\pard\plain' + rtfTableWords($itap) + " " + $end + "\n";
            } else {
                def c as Cell init $b.rows[$ri].cells[$slot[0]];
                $contents[] = rtfCellBlocks(
                    $c.blocks,
                    $ctx,
                    $itap,
                    $end,
                    $colWidth * $c.colspan,
                    $inNote);
            }
        }
        if ($itap == 1) {
            $p[] = strings.join($defs, "") + "\n" + strings.join($contents, "") + '\row' + "\n";
        } else {
            $p[] = strings.join($contents, "") + '\pard\plain' + rtfTableWords($itap) +
                '{\*\nesttableprops' +
                strings.join($defs, "") + '\nestrow}{\nonesttables\par}' + "\n";
        }
    }
    return strings.join($p, "");
}

/**
 * A table's grid: per row, one slot per column, each `[cell, horizontal,
 * vertical]` with the cell's index in the row (-1 for a column a span
 * covers) and each merge 0 for none, 1 for the first cell, 2 for a merged one.
 *
 * @param rows {list of Row} the rows
 * @return {list of list of list of int} the slots
 */
func rtfTableSlots(rows as list of Row) {
    def slots as list of list of list of int init [];
    # covered[c] counts the rows column c is still covered by a span from
    # above, and span[c] the width of that span.
    def covered as list of int init [];
    def span as list of int init [];
    # how many columns are covered from above in the next row
    def open as int init 0;
    for (def r in $rows) {
        def row as list of list of int init [];
        def col as int init 0;
        def k as int init 0;
        # the covered columns this row has not reached yet
        def left as int init $open;
        while ($k < len($r.cells) or $left > 0) {
            if ($col < len($covered) and $covered[$col] > 0) {
                def w as int init $span[$col];
                for (def j in 0..$w) {
                    $row[] = [-1, rtfMergeFlag($w, $j), 2];
                }
                for (def x in $col..$col + $w) {
                    $covered[$x] = $covered[$x] - 1;
                    if ($covered[$x] == 0) {
                        $open = $open - 1;
                    }
                }
                $left = $left - $w;
                $col = $col + $w;
                continue;
            }
            if ($k >= len($r.cells)) {
                # the row ends before a covered column: an empty cell up to it
                $row[] = [-1, 0, 0];
                $col = $col + 1;
                continue;
            }
            def c as Cell init $r.cells[$k];
            while (len($covered) < $col + $c.colspan) {
                $covered[] = 0;
                $span[] = 0;
            }
            def v as int init 0;
            if ($c.rowspan > 1) {
                $v = 1;
                for (def x in $col..$col + $c.colspan) {
                    $covered[$x] = $c.rowspan - 1;
                    $span[$x] = $c.colspan;
                }
                $open = $open + $c.colspan;
            }
            for (def j in 0..$c.colspan) {
                def at as int init -1;
                if ($j == 0) {
                    $at = $k;
                }
                $row[] = [$at, rtfMergeFlag($c.colspan, $j), $v];
            }
            $k = $k + 1;
            $col = $col + $c.colspan;
        }
        $slots[] = $row;
    }
    return $slots;
}

/**
 * The horizontal merge flag of column j of a span.
 *
 * @param width {int} the span's width
 * @param j {int} the column within it
 * @return {int} 0 for a single column, 1 for the first, 2 for the rest
 */
func rtfMergeFlag(width as int, j as int) {
    if ($width <= 1) {
        return 0;
    }
    if ($j == 0) {
        return 1;
    }
    return 2;
}

/**
 * A cell's blocks, the last paragraph ending the cell; a paragraph is added
 * after a trailing table or in an empty cell.
 *
 * @param blocks {list of Block} the blocks
 * @param ctx {RtfContext} the write context
 * @param itap {int} the table depth
 * @param end {string} `\cell` or `\nestcell`
 * @param width {int} the cell's width in twips, for a nested table
 * @param inNote {bool} whether the table is in a footnote
 * @return {string} the RTF
 */
func rtfCellBlocks(
    blocks as list of Block,
    ctx as RtfContext,
    itap as int,
    end as string,
    width as int,
    inNote as bool) {
    def bs as list of Block init $blocks;
    if (len($bs) == 0 or $bs[len($bs) - 1].kind != "paragraph") {
        $bs[] = paragraph([]);
    }
    def p as list of string init [];
    def last as int init len($bs) - 1;
    for (def i in 0..$last) {
        $p[] = rtfBlock($bs[$i], $ctx, $itap, '\par', $width, $inNote);
    }
    $p[] = rtfParagraph($bs[$last], $ctx, $itap, $end, $inNote, "");
    return strings.join($p, "");
}
