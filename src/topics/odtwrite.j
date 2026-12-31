# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the ODT (OpenDocument text) writer.
# Spliced into docs.j via include - not a standalone module.
#
# Every part is assembled as text pieces joined once (see emit.j). Automatic
# styles are found by a first pass: each distinct run formatting becomes a
# text style T1.., each paragraph role and alignment pair a paragraph style
# P1... What needs a running count (table and frame names, note numbers, the
# first segment of a list) is written as a U+0001 marker and numbered by one
# pass over the finished part, so no counter is threaded through the writer.
# `checkDocument` refuses control characters, so a marker cannot come from the
# text.

/** The media type of an ODT package, the `mimetype` member's content. */
def const ODT_MIMETYPE as string init "application/vnd.oasis.opendocument.text";

/** The ODF version the written parts declare. */
def const ODT_VERSION as string init "1.3";

/** The namespace declarations of every written part. */
def const ODT_NAMESPACES as string init " " +
    "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\"" +
    " xmlns:style=\"urn:oasis:names:tc:opendocument:xmlns:style:1.0\"" +
    " xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\"" +
    " xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\"" +
    " xmlns:draw=\"urn:oasis:names:tc:opendocument:xmlns:drawing:1.0\"" +
    " xmlns:fo=\"urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0\"" +
    " xmlns:xlink=\"http://www.w3.org/1999/xlink\"" +
    " xmlns:dc=\"http://purl.org/dc/elements/1.1/\"" +
    " xmlns:meta=\"urn:oasis:names:tc:opendocument:xmlns:meta:1.0\"" +
    " xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\"";

/** The font code is set in when the document names none (`Fonts.code`). */
def const ODT_CODE_FONT as string init "Liberation Mono";

/** The marker that opens and closes a placeholder numbered after writing. */
def const ODT_MARK as string init "\u0001";

/**
 * The write context: the automatic styles and what blocks refer to.
 *
 * @field textStyles {map of string to string} run formatting key to text style name
 * @field paraStyles {map of string to string} role style and alignment key to paragraph style name
 * @field media {map of string to list of int} picture name to `[width, height]` in pixels
 * @field types {map of string to string} picture name to its media type
 * @field lists {int} how many list definitions there are
 * @field notes {list of Note} the footnotes, written where they are referred to
 * @field contents {map of int to list of ContentsEntry} what a table of contents
 *   of each depth lists
 */
def struct OdtContext {
    textStyles as map of string to string,
    paraStyles as map of string to string,
    media as map of string to list of int,
    types as map of string to string,
    lists as int,
    notes as list of Note,
    contents as map of int to list of ContentsEntry
};

/**
 * Write a document as ODT (OpenDocument text, ODF 1.3).
 *
 * Footnotes are written where they are referred to, so a note no inline
 * refers to is left out. Comments and deleted tracked text are not written;
 * inserted tracked text is written as plain text. The same document always
 * gives the same bytes.
 *
 * @param d {Document} the document
 * @return {bytes} the `.odt` file
 * @throws {Error} kind "docs" for a document `checkDocument` refuses; kind
 *   "limit" past one of its caps
 * @example
 *   fs.writeBytes("report.odt", docs.writeOdt($d));
 */
export func writeOdt(d as Document) as bytes {
    checkDocument($d);
    def sizes as map of string to list of int init {};
    def types as map of string to string init {};
    for (def i in 0..len($d.media)) {
        $sizes[$d.media[$i].name] = [$d.media[$i].width, $d.media[$i].height];
        $types[$d.media[$i].name] = $d.media[$i].contentType;
    }
    def found as list of list of string init odtStyleKeys($d);
    def textStyles as map of string to string init {};
    for (def k in $found[0]) {
        $textStyles[$k] = "T" + convert.toString(len($textStyles) + 1);
    }
    def paraStyles as map of string to string init {};
    for (def k in $found[1]) {
        $paraStyles[$k] = "P" + convert.toString(len($paraStyles) + 1);
    }
    def ctx as OdtContext init OdtContext{
        textStyles: $textStyles,
        paraStyles: $paraStyles,
        media: $sizes,
        types: $types,
        lists: len($d.lists),
        notes: $d.notes,
        contents: contentsEntries($d)
    };
    def auto as string init odtAutomaticStyles($d, $found[0], $found[1]);
    def fonts as string init odtFontFaces($found[2], odtCodeFont($d.fonts));
    def members as list of archive.Entry init [];
    $members[] = archive.Entry{
        name: "mimetype",
        data: encoding.encode("utf-8", ODT_MIMETYPE),
        stored: true
    };
    $members[] = member("META-INF/manifest.xml", odtManifest($d.media));
    $members[] = member("content.xml", odtContent($d, $ctx, $auto, $fonts));
    $members[] = member("styles.xml", odtStylesPart($d, $ctx, $auto, $fonts));
    $members[] = member("meta.xml", odtMeta($d.meta));
    for (def m in $d.media) {
        $members[] = binaryMember("Pictures/" + $m.name, $m.data);
    }
    return zipOf($members);
}

/**
 * The automatic styles a document needs, found by walking every block once:
 * the run formatting keys, the paragraph style keys and the fonts (the
 * document's first, code, body, heading), each in first-use order.
 *
 * @param d {Document} the document
 * @return {list of list of string} `[textKeys, paraKeys, fonts]`
 */
func odtStyleKeys(d as Document) {
    def tagged as list of string init odtBlockKeys($d.blocks, "", 0);
    for (def k in odtBlockKeys($d.header, "header", 0)) {
        $tagged[] = $k;
    }
    for (def k in odtBlockKeys($d.footer, "footer", 0)) {
        $tagged[] = $k;
    }
    for (def n in 0..len($d.notes)) {
        for (def k in odtBlockKeys($d.notes[$n].blocks, "note", 0)) {
            $tagged[] = $k;
        }
    }
    def textKeys as list of string init [];
    def paraKeys as list of string init [];
    def fonts as list of string init [odtCodeFont($d.fonts)];
    for (def f in [$d.fonts.body, $d.fonts.heading]) {
        if ($f != "" and not lists.contains($fonts, $f)) {
            $fonts[] = $f;
        }
    }
    def seen as map of string to bool init {};
    for (def k in $tagged) {
        if (maps.has($seen, $k)) {
            continue;
        }
        $seen[$k] = true;
        if (strings.startsWith($k, "t")) {
            $textKeys[] = $k[1..];
        } elseif (strings.startsWith($k, "p")) {
            $paraKeys[] = $k[1..];
        } elseif (not lists.contains($fonts, $k[1..])) {
            $fonts[] = $k[1..];
        }
    }
    return [$textKeys, $paraKeys, $fonts];
}

/**
 * The style keys blocks use, each once, tagged `t` (text style), `p`
 * (paragraph style) or `f` (font), in first-use order. Blocks are read in
 * place, not copied: a document's body is the largest value the writer holds.
 *
 * @param blocks {list of Block} the blocks
 * @param where {string} where they stand (see `odtRoleStyle`)
 * @param depth {int} table nesting depth
 * @return {list of string} the tagged keys
 */
func odtBlockKeys(blocks as list of Block, where as string, depth as int) {
    checkDepth($depth, "a table");
    def out as list of string init [];
    def seen as map of string to bool init {};
    for (def i in 0..len($blocks)) {
        if ($blocks[$i].kind == "table") {
            for (def r in 0..len($blocks[$i].rows)) {
                def cw as string init "td";
                if ($r < $blocks[$i].headerRows) {
                    $cw = "th";
                }
                for (def c in 0..len($blocks[$i].rows[$r].cells)) {
                    for (def k in odtBlockKeys(
                        $blocks[$i].rows[$r].cells[$c].blocks,
                        $cw,
                        $depth + 1)) {
                        if (not maps.has($seen, $k)) {
                            $seen[$k] = true;
                            $out[] = $k;
                        }
                    }
                }
            }
            continue;
        }
        if ($blocks[$i].kind != "paragraph") {
            continue;
        }
        if ($blocks[$i].align != "") {
            def pk as string init "p" + odtRoleStyle($blocks[$i], $where) + "|" +
                odtAlign($blocks[$i].align);
            if (not maps.has($seen, $pk)) {
                $seen[$pk] = true;
                $out[] = $pk;
            }
        }
        for (def j in 0..len($blocks[$i].inlines)) {
            if ($blocks[$i].inlines[$j].kind != "text") {
                continue;
            }
            def tk as string init odtRunKey($blocks[$i].inlines[$j].style);
            if ($tk == "" or maps.has($seen, "t" + $tk)) {
                continue;
            }
            $seen["t" + $tk] = true;
            $out[] = "t" + $tk;
            def fk as string init "f" + $blocks[$i].inlines[$j].style.font;
            if ($fk != "f" and not maps.has($seen, $fk)) {
                $seen[$fk] = true;
                $out[] = $fk;
            }
        }
    }
    return $out;
}

/**
 * The key of a run's formatting, which names its text style; `""` for plain.
 *
 * @param s {RunStyle} the formatting
 * @return {string} the key
 */
func odtRunKey(s as RunStyle) {
    if (not ($s.bold or $s.italic or $s.underline or $s.strike or $s.code or $s.superscript or
        $s.subscript or $s.highlight) and $s.color == "" and $s.size == 0 and $s.font == "") {
        return "";
    }
    return strings.join(
        [
            convert.toString($s.bold),
            convert.toString($s.italic),
            convert.toString($s.underline),
            convert.toString($s.strike),
            convert.toString($s.code),
            convert.toString($s.superscript),
            convert.toString($s.subscript),
            convert.toString($s.highlight),
            strings.upper($s.color),
            convert.toString($s.size),
            $s.font
        ],
        "|");
}

/**
 * The font code is set in.
 *
 * @param f {Fonts} the document's fonts
 * @return {string} `f.code`, or `ODT_CODE_FONT` when it is `""`
 */
func odtCodeFont(f as Fonts) {
    if ($f.code == "") {
        return ODT_CODE_FONT;
    }
    return $f.code;
}

/**
 * The `style:text-properties` attributes of a run formatting.
 *
 * @param s {RunStyle} the formatting
 * @param code {string} the font a code run without one of its own is set in
 * @return {string} the attributes, each preceded by a space
 */
func odtTextProps(s as RunStyle, code as string) {
    def p as list of string init [];
    def font as string init $s.font;
    if ($font == "" and $s.code) {
        $font = $code;
    }
    if ($font != "") {
        $p[] = " style:font-name=\"" + xmlAttribute($font) + "\"";
    }
    if ($s.size != 0) {
        def pt as string init convert.toString($s.size // 2);
        if ($s.size % 2 == 1) {
            $pt = $pt + ".5";
        }
        $p[] = " fo:font-size=\"" + $pt + "pt\"";
    }
    if ($s.bold) {
        $p[] = " fo:font-weight=\"bold\"";
    }
    if ($s.italic) {
        $p[] = " fo:font-style=\"italic\"";
    }
    if ($s.underline) {
        $p[] = " style:text-underline-style=\"solid\" style:text-underline-width=\"auto\" " +
            "style:text-underline-color=\"font-color\"";
    }
    if ($s.strike) {
        $p[] = " style:text-line-through-style=\"solid\" style:text-line-through-type=\"single\"";
    }
    if ($s.superscript) {
        $p[] = " style:text-position=\"super 58%\"";
    } elseif ($s.subscript) {
        $p[] = " style:text-position=\"sub 58%\"";
    }
    if ($s.color != "") {
        $p[] = " fo:color=\"#" + strings.upper($s.color) + "\"";
    }
    if ($s.highlight) {
        $p[] = " fo:background-color=\"#FFFF00\"";
    }
    return strings.join($p, "");
}

/**
 * The run formatting a text style key stands for.
 *
 * @param key {string} a key from `odtRunKey`
 * @return {RunStyle} the formatting
 */
func odtRunOfKey(key as string) {
    def f as list of string init strings.split($key, "|");
    def s as RunStyle init plain();
    $s.bold = $f[0] == "true";
    $s.italic = $f[1] == "true";
    $s.underline = $f[2] == "true";
    $s.strike = $f[3] == "true";
    $s.code = $f[4] == "true";
    $s.superscript = $f[5] == "true";
    $s.subscript = $f[6] == "true";
    $s.highlight = $f[7] == "true";
    $s.color = $f[8];
    $s.size = convert.toInt($f[9]);
    # A font name may hold the separator; it is everything after the tenth.
    $s.font = strings.join($f[10..], "|");
    return $s;
}

/**
 * The named paragraph style of a block's role.
 *
 * @param b {Block} the paragraph
 * @param where {string} where it stands: `""` (body), `"th"`, `"td"`,
 *   `"note"`, `"header"` or `"footer"`
 * @return {string} the style name
 */
func odtRoleStyle(b as Block, where as string) {
    if ($b.style == "") {
        def plainStyles as map of string to string init {
            "": "Text_20_body",
            "th": "Table_20_Heading",
            "td": "Table_20_Contents",
            "note": "Footnote",
            "header": "Header",
            "footer": "Footer"
        };
        return $plainStyles[$where];
    }
    if ($b.style == "heading") {
        return "Heading_20_" + convert.toString($b.level);
    }
    def names as map of string to string init {
        "title": "Title",
        "subtitle": "Subtitle",
        "quote": "Quotations",
        "code": "Preformatted_20_Text",
        "caption": "Caption",
        "term": "List_20_Heading",
        "definition": "List_20_Contents",
        "rule": "Horizontal_20_Line"
    };
    return $names[$b.style];
}

/**
 * The `fo:text-align` value of an alignment.
 *
 * @param align {string} `"left"`, `"center"`, `"right"` or `"justify"`
 * @return {string} the ODF value
 */
func odtAlign(align as string) {
    def values as map of string to string init {
        "left": "start",
        "center": "center",
        "right": "end",
        "justify": "justify"
    };
    return $values[$align];
}

/**
 * A length in micrometres as centimetres, at most four decimals.
 *
 * @param um {int} the length in micrometres
 * @return {string} the length with its unit (`"2.5cm"`)
 */
func odtCm(um as int) {
    def sign as string init "";
    def n as int init $um;
    if ($n < 0) {
        $sign = "-";
        $n = -$n;
    }
    def whole as string init convert.toString($n // 10000);
    def frac as string init convert.toString($n % 10000 + 10000)[1..];
    $frac = strings.trimRightSet($frac, "0");
    if ($frac == "") {
        return $sign + $whole + "cm";
    }
    return $sign + $whole + "." + $frac + "cm";
}

/**
 * Twips as micrometres, rounded.
 *
 * @param twips {int} the length in twips
 * @return {int} the length in micrometres
 */
func odtTwipsUm(twips as int) {
    return (2 * $twips * 635 + 36) // 72;
}

/**
 * Pixels at 96 dpi as micrometres, rounded.
 *
 * @param px {int} the length in pixels
 * @return {int} the length in micrometres
 */
func odtPxUm(px as int) {
    return (2 * $px * 3175 + 12) // 24;
}

/**
 * The automatic styles both `content.xml` and `styles.xml` carry: text
 * styles, paragraph styles, the page break, table, cell and frame styles, and
 * one list style per list definition.
 *
 * @param d {Document} the document
 * @param textKeys {list of string} the run formatting keys, T1 first
 * @param paraKeys {list of string} the paragraph style keys, P1 first
 * @return {string} the `office:automatic-styles` content
 */
func odtAutomaticStyles(d as Document, textKeys as list of string, paraKeys as list of string) {
    def p as list of string init [];
    for (def i in 0..len($textKeys)) {
        $p[] = "<style:style style:name=\"T" + convert.toString($i + 1) +
            "\" style:family=\"text\"><style:text-properties" +
            odtTextProps(odtRunOfKey($textKeys[$i]), odtCodeFont($d.fonts)) +
            "/></style:style>";
    }
    for (def i in 0..len($paraKeys)) {
        def f as list of string init strings.split($paraKeys[$i], "|");
        $p[] = "<style:style style:name=\"P" + convert.toString($i + 1) +
            "\" style:family=\"paragraph\" style:parent-style-name=\"" + $f[0] +
            "\"><style:paragraph-properties fo:text-align=\"" + $f[1] + "\"/></style:style>";
    }
    $p[] = "<style:style style:name=\"PB\" style:family=\"paragraph\" " +
        "style:parent-style-name=\"Standard\">" +
        "<style:paragraph-properties fo:break-before=\"page\"/></style:style>";
    def textWidth as int init $d.page.width - $d.page.marginLeft - $d.page.marginRight;
    $p[] = "<style:style style:name=\"TB\" style:family=\"table\">" +
        "<style:table-properties style:width=\"" +
        odtCm(odtTwipsUm(math.max($textWidth, 1))) + "\" table:align=\"margins\"/></style:style>";
    $p[] = "<style:style style:name=\"TC\" style:family=\"table-cell\">" +
        "<style:table-cell-properties" +
        " fo:padding=\"0.097cm\" fo:border=\"0.5pt solid #000000\"/></style:style>";
    $p[] = "<style:style style:name=\"fr1\" style:family=\"graphic\"><style:graphic-properties" +
        " style:vertical-pos=\"top\" style:vertical-rel=\"baseline\"/></style:style>";
    for (def i in 0..len($d.lists)) {
        $p[] = odtListStyle("L" + convert.toString($i + 1), $d.lists[$i]);
    }
    return strings.join($p, "");
}

/**
 * One list style: ten levels, bullets or numbers in the definition's format,
 * the definition's start on the first level.
 *
 * @param name {string} the style name
 * @param l {ListDef} the list definition
 * @return {string} the `text:list-style` element
 */
func odtListStyle(name as string, l as ListDef) {
    def formats as map of string to string init {
        "decimal": "1",
        "lowerLetter": "a",
        "upperLetter": "A",
        "lowerRoman": "i",
        "upperRoman": "I"
    };
    def bulletChars as list of string init ["•", "◦", "▪"];
    def p as list of string init ["<text:list-style style:name=\"" + $name + "\">"];
    for (def lvl in 0..10) {
        def indent as string init odtCm(6350 * ($lvl + 1));
        def props as string init "<style:list-level-properties " +
            "text:list-level-position-and-space-mode=\"label-alignment\">" +
            "<style:list-level-label-alignment text:label-followed-by=\"listtab\" " +
            "text:list-tab-stop-position=\"" +
            $indent + "\" fo:text-indent=\"-0.635cm\" fo:margin-left=\"" + $indent +
            "\"/></style:list-level-properties>";
        def level as string init convert.toString($lvl + 1);
        if ($l.ordered) {
            def start as string init "";
            if ($lvl == 0 and $l.start != 1) {
                $start = " text:start-value=\"" + convert.toString($l.start) + "\"";
            }
            $p[] = "<text:list-level-style-number text:level=\"" + $level +
                "\" style:num-suffix=\".\" style:num-format=\"" +
                $formats[$l.format] + "\"" + $start + ">" + $props +
                "</text:list-level-style-number>";
        } else {
            $p[] = "<text:list-level-style-bullet text:level=\"" + $level +
                "\" text:bullet-char=\"" +
                $bulletChars[$lvl % 3] + "\">" + $props + "</text:list-level-style-bullet>";
        }
    }
    $p[] = "</text:list-style>";
    return strings.join($p, "");
}

/**
 * The font declarations: the document's fonts first, then every font a run
 * names.
 *
 * @param fonts {list of string} the font names
 * @param code {string} the code font, declared fixed pitch
 * @return {string} the `office:font-face-decls` element
 */
func odtFontFaces(fonts as list of string, code as string) {
    def p as list of string init ["<office:font-face-decls>"];
    for (def f in $fonts) {
        def family as string init $f;
        if (strings.contains($f, " ")) {
            $family = "'" + $f + "'";
        }
        def pitch as string init "";
        if ($f == $code) {
            $pitch = " style:font-family-generic=\"modern\" style:font-pitch=\"fixed\"";
        }
        $p[] = "<style:font-face style:name=\"" + xmlAttribute($f) + "\" svg:font-family=\"" +
            xmlAttribute($family) +
            "\"" + $pitch + "/>";
    }
    $p[] = "</office:font-face-decls>";
    return strings.join($p, "");
}

/**
 * `META-INF/manifest.xml`: every part of the package.
 *
 * @param media {list of Media} the pictures
 * @return {string} the part
 */
func odtManifest(media as list of Media) {
    def p as list of string init [
        XML_DECLARATION,
        "<manifest:manifest " +
            "xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" " +
            "manifest:version=\"" +
            ODT_VERSION + "\">",
        "<manifest:file-entry manifest:full-path=\"/\" manifest:version=\"" + ODT_VERSION +
            "\" manifest:media-type=\"" + ODT_MIMETYPE + "\"/>",
        "<manifest:file-entry manifest:full-path=\"content.xml\" " +
            "manifest:media-type=\"text/xml\"/>",
        "<manifest:file-entry manifest:full-path=\"styles.xml\" manifest:media-type=\"text/xml\"/>",
        "<manifest:file-entry manifest:full-path=\"meta.xml\" manifest:media-type=\"text/xml\"/>"
    ];
    for (def m in $media) {
        $p[] = "<manifest:file-entry manifest:full-path=\"Pictures/" + xmlAttribute($m.name) +
            "\" manifest:media-type=\"" + $m.contentType + "\"/>";
    }
    $p[] = "</manifest:manifest>";
    return strings.join($p, "");
}

/**
 * `meta.xml`: the document properties that are set.
 *
 * @param m {Meta} the properties
 * @return {string} the part
 */
func odtMeta(m as Meta) {
    def p as list of string init [
        XML_DECLARATION,
        "<office:document-meta" + ODT_NAMESPACES + " office:version=\"" + ODT_VERSION +
            "\"><office:meta>",
        "<meta:generator>@deckyard/docs</meta:generator>"
    ];
    def fields as list of list of string init [
        ["dc:title", $m.title],
        ["dc:subject", $m.subject],
        ["meta:keyword", $m.keywords],
        ["dc:description", $m.description],
        ["meta:initial-creator", $m.author],
        ["dc:creator", $m.author],
        ["meta:creation-date", normalDate($m.created)],
        ["dc:date", normalDate($m.modified)],
        ["dc:language", $m.language]
    ];
    for (def f in $fields) {
        if ($f[1] != "") {
            $p[] = "<" + $f[0] + ">" + xmlEscape($f[1]) + "</" + $f[0] + ">";
        }
    }
    $p[] = "</office:meta></office:document-meta>";
    return strings.join($p, "");
}

/**
 * `content.xml`: the automatic styles and the body.
 *
 * @param d {Document} the document
 * @param ctx {OdtContext} the write context
 * @param auto {string} the automatic styles
 * @param fonts {string} the font declarations
 * @return {string} the part
 */
func odtContent(d as Document, ctx as OdtContext, auto as string, fonts as string) {
    def body as string init odtBlocks($d.blocks, $ctx, "", false, 0);
    return odtNumber(XML_DECLARATION + "<office:document-content" + ODT_NAMESPACES +
        " office:version=\"" +
        ODT_VERSION + "\">" + $fonts + "<office:automatic-styles>" + $auto +
        "</office:automatic-styles><office:body><office:text>" + $body +
        "</office:text></office:body></office:document-content>");
}

/**
 * `styles.xml`: the named styles, the page layout, and the master page with
 * the header and footer.
 *
 * @param d {Document} the document
 * @param ctx {OdtContext} the write context
 * @param auto {string} the automatic styles the header and footer may use
 * @param fonts {string} the font declarations
 * @return {string} the part
 */
func odtStylesPart(d as Document, ctx as OdtContext, auto as string, fonts as string) {
    def pg as Page init $d.page;
    def orient as string init "portrait";
    if ($pg.width > $pg.height) {
        $orient = "landscape";
    }
    def layout as string init "<style:page-layout style:name=\"pm1\">" +
        "<style:page-layout-properties fo:page-width=\"" +
        odtCm(odtTwipsUm($pg.width)) + "\" fo:page-height=\"" + odtCm(odtTwipsUm($pg.height)) +
        "\" style:print-orientation=\"" + $orient + "\" fo:margin-top=\"" +
        odtCm(odtTwipsUm($pg.marginTop)) +
        "\" fo:margin-bottom=\"" + odtCm(odtTwipsUm($pg.marginBottom)) + "\" fo:margin-left=\"" +
        odtCm(odtTwipsUm($pg.marginLeft)) + "\" fo:margin-right=\"" +
        odtCm(odtTwipsUm($pg.marginRight)) +
        "\"/><style:header-style/><style:footer-style/></style:page-layout>";
    def master as string init "<style:master-page style:name=\"Standard\" " +
        "style:page-layout-name=\"pm1\">";
    if (len($d.header) > 0) {
        $master = $master + "<style:header>" + odtBlocks($d.header, $ctx, "header", false, 0) +
            "</style:header>";
    }
    if (len($d.footer) > 0) {
        $master = $master + "<style:footer>" + odtBlocks($d.footer, $ctx, "footer", false, 0) +
            "</style:footer>";
    }
    $master = $master + "</style:master-page>";
    return odtNumber(XML_DECLARATION + "<office:document-styles" + ODT_NAMESPACES +
        " office:version=\"" +
        ODT_VERSION + "\">" + $fonts + "<office:styles>" + odtNamedStyles($d.fonts) +
        "</office:styles>" +
        "<office:automatic-styles>" + $auto + $layout +
        "</office:automatic-styles><office:master-styles>" + $master +
        "</office:master-styles></office:document-styles>");
}

/**
 * A `style:font-name` attribute, preceded by a space.
 *
 * @param font {string} the font, `""` for none
 * @return {string} the attribute, or `""`
 */
func odtFontName(font as string) {
    if ($font == "") {
        return "";
    }
    return " style:font-name=\"" + xmlAttribute($font) + "\"";
}

/**
 * The named styles the writer refers to, in the document's fonts: the body
 * font on the default style, the heading font on `Heading` (which every
 * heading, the title and the subtitle inherit), the code font on
 * `Preformatted Text`.
 *
 * @param fonts {Fonts} the document's fonts
 * @return {string} the `office:styles` content
 */
func odtNamedStyles(fonts as Fonts) {
    def p as list of string init [
        "<style:default-style style:family=\"paragraph\">" +
            "<style:paragraph-properties fo:margin-top=\"0cm\" fo:margin-bottom=\"0cm\"/>" +
            "<style:text-properties" + odtFontName($fonts.body) +
            " fo:font-size=\"12pt\"/></style:default-style>",
        odtParaStyle("Standard", "", "", "", ""),
        odtParaStyle("Text_20_body", "Text body", "Standard", "fo:margin-bottom=\"0.247cm\"", ""),
        odtParaStyle(
            "Heading",
            "",
            "Standard",
            "fo:margin-top=\"0.423cm\" fo:margin-bottom=\"0.212cm\" fo:keep-with-next=\"always\"",
            strings.trim(odtFontName($fonts.heading) + " fo:font-size=\"14pt\"")),
        odtParaStyle(
            "Title",
            "",
            "Heading",
            "fo:text-align=\"center\"",
            "fo:font-size=\"28pt\" fo:font-weight=\"bold\""),
        odtParaStyle(
            "Subtitle",
            "",
            "Heading",
            "fo:text-align=\"center\"",
            "fo:font-size=\"18pt\""),
        odtParaStyle(
            "Quotations",
            "",
            "Standard",
            "fo:margin-left=\"1cm\" fo:margin-right=\"1cm\" fo:margin-bottom=\"0.247cm\"",
            ""),
        odtParaStyle(
            "Preformatted_20_Text",
            "Preformatted Text",
            "Standard",
            "",
            strings.trim(odtFontName(odtCodeFont($fonts)) + " fo:font-size=\"10pt\"")),
        odtParaStyle(
            "Caption",
            "",
            "Standard",
            "fo:margin-top=\"0.212cm\" fo:margin-bottom=\"0.212cm\"",
            "fo:font-style=\"italic\""),
        odtParaStyle(
            "List_20_Heading",
            "List Heading",
            "Standard",
            "fo:keep-with-next=\"always\"",
            "fo:font-weight=\"bold\""),
        odtParaStyle(
            "List_20_Contents",
            "List Contents",
            "Standard",
            "fo:margin-left=\"1cm\" fo:margin-bottom=\"0.247cm\"",
            ""),
        odtParaStyle(
            "Horizontal_20_Line",
            "Horizontal Line",
            "Standard",
            "fo:margin-bottom=\"0.5cm\" fo:border-bottom=\"0.5pt solid #808080\" " +
                "fo:padding=\"0cm\"",
            ""),
        odtParaStyle(
            "Footnote",
            "",
            "Standard",
            "fo:margin-left=\"0.6cm\" fo:text-indent=\"-0.6cm\"",
            "fo:font-size=\"10pt\""),
        odtParaStyle("Header", "", "Standard", "", ""),
        odtParaStyle("Footer", "", "Standard", "", ""),
        odtParaStyle("Table_20_Contents", "Table Contents", "Standard", "", ""),
        odtParaStyle(
            "Table_20_Heading",
            "Table Heading",
            "Table_20_Contents",
            "fo:text-align=\"center\"",
            "fo:font-weight=\"bold\"")
    ];
    def sizes as list of string init ["18pt", "16pt", "14pt", "13pt", "12pt", "12pt"];
    for (def i in 0..6) {
        def n as string init convert.toString($i + 1);
        $p[] = "<style:style style:name=\"Heading_20_" + $n + "\" style:display-name=\"Heading " +
            $n +
            "\" style:family=\"paragraph\" style:parent-style-name=\"Heading\" " +
            "style:next-style-name=\"Text_20_body\"" +
            " style:default-outline-level=\"" + $n +
            "\" style:class=\"text\"><style:text-properties fo:font-size=\"" +
            $sizes[$i] + "\" fo:font-weight=\"bold\"/></style:style>";
    }
    $p[] = "<style:style style:name=\"Contents_20_Heading\" style:display-name=\"Contents " +
        "Heading\" style:family=\"paragraph\" style:parent-style-name=\"Heading\" " +
        "style:class=\"index\"><style:text-properties fo:font-size=\"16pt\" " +
        "fo:font-weight=\"bold\"/></style:style>";
    for (def i in 1..7) {
        def n as string init convert.toString($i);
        $p[] = "<style:style style:name=\"Contents_20_" + $n + "\" style:display-name=\"Contents " +
            $n + "\" style:family=\"paragraph\" style:parent-style-name=\"Standard\" " +
            "style:class=\"index\"><style:paragraph-properties fo:margin-left=\"" +
            convert.toString(($i - 1) * 4) + "mm\"/>" +
            "</style:style>";
    }
    $p[] = "<style:style style:name=\"Internet_20_link\" style:display-name=\"Internet link\" " +
        "style:family=\"text\">" +
        "<style:text-properties fo:color=\"#000080\" style:text-underline-style=\"solid\" " +
        "style:text-underline-width=\"auto\"" +
        " style:text-underline-color=\"font-color\"/></style:style>";
    return strings.join($p, "");
}

/**
 * One named paragraph style.
 *
 * @param name {string} its style name
 * @param display {string} its display name, `""` when it is the name
 * @param parent {string} the style it inherits from, or `""`
 * @param para {string} paragraph property attributes, or `""`
 * @param text {string} text property attributes, or `""`
 * @return {string} the `style:style` element
 */
func odtParaStyle(
    name as string,
    display as string,
    parent as string,
    para as string,
    text as string) {
    def out as string init "<style:style style:name=\"" + $name + "\"";
    if ($display != "") {
        $out = $out + " style:display-name=\"" + $display + "\"";
    }
    $out = $out + " style:family=\"paragraph\"";
    if ($parent != "") {
        $out = $out + " style:parent-style-name=\"" + $parent + "\"";
    }
    $out = $out + " style:class=\"text\">";
    if ($para != "") {
        $out = $out + "<style:paragraph-properties " + $para + "/>";
    }
    if ($text != "") {
        $out = $out + "<style:text-properties " + $text + "/>";
    }
    return $out + "</style:style>";
}

/**
 * Number the placeholders of a finished part: `T` a table name, `I` a frame
 * name, `C` a table of contents' name and `H` its title's, `N` a note's
 * opening with its number, `L<id>` a list segment's `xml:id` the first time a
 * list appears and `text:continue-list` after.
 *
 * @param text {string} the part with placeholders
 * @return {string} the part
 */
func odtNumber(text as string) {
    if (not strings.contains($text, ODT_MARK)) {
        return $text;
    }
    def pieces as list of string init strings.split($text, ODT_MARK);
    def out as list of string init [];
    def tables as int init 0;
    def frames as int init 0;
    def notes as int init 0;
    def contents as int init 0;
    def lists as map of string to bool init {};
    for (def i in 0..len($pieces)) {
        def s as string init $pieces[$i];
        if ($i % 2 == 0) {
            $out[] = $s;
        } elseif ($s == "T") {
            $tables = $tables + 1;
            $out[] = "Table" + convert.toString($tables);
        } elseif ($s == "I") {
            $frames = $frames + 1;
            $out[] = "Image" + convert.toString($frames);
        } elseif ($s == "C") {
            $contents = $contents + 1;
            $out[] = "Table of Contents" + convert.toString($contents);
        } elseif ($s == "H") {
            $out[] = "Table of Contents" + convert.toString($contents) + "_Head";
        } elseif ($s == "N") {
            $notes = $notes + 1;
            def n as string init convert.toString($notes);
            $out[] = "<text:note text:id=\"ftn" + $n +
                "\" text:note-class=\"footnote\"><text:note-citation>" + $n +
                "</text:note-citation>";
        } else {
            def id as string init "list" + $s[1..];
            if (maps.has($lists, $id)) {
                $out[] = " text:continue-list=\"" + $id + "\"";
            } else {
                $lists[$id] = true;
                $out[] = " xml:id=\"" + $id + "\"";
            }
        }
    }
    return strings.join($out, "");
}

/**
 * Blocks as body XML. Consecutive list items of one list share one
 * `text:list`, nested by their levels.
 *
 * @param blocks {list of Block} the blocks
 * @param ctx {OdtContext} the write context
 * @param where {string} where they stand (see `odtRoleStyle`)
 * @param inNote {bool} whether they are inside a footnote
 * @param depth {int} nesting depth
 * @return {string} the XML
 */
func odtBlocks(
    blocks as list of Block,
    ctx as OdtContext,
    where as string,
    inNote as bool,
    depth as int) {
    checkDepth($depth, "a table");
    def p as list of string init [];
    # open is the level of the innermost open list item, -1 when no list is open.
    def open as int init -1;
    def cur as int init 0;
    for (def i in 0..len($blocks)) {
        def kind as string init $blocks[$i].kind;
        def listId as int init $blocks[$i].listId;
        if ($kind == "paragraph" and $listId != 0) {
            if ($open >= 0 and $listId != $cur) {
                $p[] = odtCloseList($open);
                $open = -1;
            }
            def lvl as int init $blocks[$i].listLevel;
            if ($open < 0) {
                def id as string init convert.toString($listId);
                $p[] = "<text:list text:style-name=\"L" + $id + "\"" + ODT_MARK + "L" + $id +
                    ODT_MARK + ">" +
                    strings.replicate("<text:list-item><text:list>", $lvl) + "<text:list-item>";
            } elseif ($lvl > $open) {
                $p[] = "<text:list>" +
                    strings.replicate("<text:list-item><text:list>", $lvl - $open - 1) +
                    "<text:list-item>";
            } else {
                $p[] = strings.replicate("</text:list-item></text:list>", $open - $lvl) +
                    "</text:list-item><text:list-item>";
            }
            $open = $lvl;
            $cur = $listId;
            $p[] = odtParagraph($blocks[$i], $ctx, $where, $inNote, $depth);
            continue;
        }
        if ($open >= 0) {
            $p[] = odtCloseList($open);
            $open = -1;
        }
        if ($kind == "paragraph") {
            $p[] = odtParagraph($blocks[$i], $ctx, $where, $inNote, $depth);
        } elseif ($kind == "table") {
            $p[] = odtTable($blocks[$i], $ctx, $inNote, $depth);
        } elseif ($kind == "toc") {
            $p[] = odtContents($blocks[$i], $ctx.contents[$blocks[$i].level]);
        } else {
            $p[] = "<text:p text:style-name=\"PB\"/>";
        }
    }
    if ($open >= 0) {
        $p[] = odtCloseList($open);
    }
    return strings.join($p, "");
}

/**
 * A table of contents: a `text:table-of-content` over the outline down to its
 * depth, its body listing the headings as they stand (without page numbers
 * until the word processor updates the index).
 *
 * @param b {Block} the `"toc"` block
 * @param entries {list of ContentsEntry} the headings it lists
 * @return {string} the XML
 */
func odtContents(b as Block, entries as list of ContentsEntry) {
    def title as string init xmlEscape(inlinesText($b.inlines));
    def p as list of string init [
        "<text:table-of-content text:name=\"" + ODT_MARK + "C" + ODT_MARK +
            "\" text:protected=\"true\">" +
            "<text:table-of-content-source text:outline-level=\"" + convert.toString($b.level) +
            "\"><text:index-title-template text:style-name=\"Contents_20_Heading\">" + $title +
            "</text:index-title-template>"
    ];
    for (def i in 1..$b.level + 1) {
        def n as string init convert.toString($i);
        $p[] = "<text:table-of-content-entry-template text:outline-level=\"" + $n +
            "\" text:style-name=\"Contents_20_" + $n + "\">" +
            "<text:index-entry-text/><text:index-entry-tab-stop style:type=\"right\" " +
            "style:leader-char=\".\"/><text:index-entry-page-number/>" +
            "</text:table-of-content-entry-template>";
    }
    $p[] = "</text:table-of-content-source><text:index-body>";
    if ($title != "") {
        $p[] = "<text:index-title text:name=\"" + ODT_MARK + "H" + ODT_MARK + "\"><text:p " +
            "text:style-name=\"Contents_20_Heading\">" + $title + "</text:p></text:index-title>";
    }
    for (def e in $entries) {
        $p[] = "<text:p text:style-name=\"Contents_20_" + convert.toString($e.level) + "\">" +
            xmlEscape($e.text) + "</text:p>";
    }
    $p[] = "</text:index-body></text:table-of-content>";
    return strings.join($p, "");
}

/**
 * The tags that close a list whose innermost open item is at a level.
 *
 * @param open {int} the level of the innermost open item
 * @return {string} the closing tags
 */
func odtCloseList(open as int) {
    return strings.replicate("</text:list-item></text:list>", $open + 1);
}

/**
 * One paragraph, a heading as `text:h`.
 *
 * @param b {Block} the paragraph
 * @param ctx {OdtContext} the write context
 * @param where {string} where it stands (see `odtRoleStyle`)
 * @param inNote {bool} whether it is inside a footnote
 * @param depth {int} nesting depth
 * @return {string} the element
 */
func odtParagraph(b as Block, ctx as OdtContext, where as string, inNote as bool, depth as int) {
    def styleName as string init odtRoleStyle($b, $where);
    if ($b.align != "") {
        $styleName = $ctx.paraStyles[$styleName + "|" + odtAlign($b.align)];
    }
    def body as string init odtKeepEnd(odtInlines($b.inlines, $ctx, $inNote, $depth));
    if ($b.style == "heading") {
        return "<text:h text:style-name=\"" + $styleName + "\" text:outline-level=\"" +
            convert.toString($b.level) + "\">" + $body + "</text:h>";
    }
    if ($body == "") {
        return "<text:p text:style-name=\"" + $styleName + "\"/>";
    }
    return "<text:p text:style-name=\"" + $styleName + "\">" + $body + "</text:p>";
}

/**
 * A paragraph's content with a space at its end as `text:s`: ODF drops a
 * literal space there, as at the start.
 *
 * @param body {string} the written inlines
 * @return {string} the XML
 */
func odtKeepEnd(body as string) {
    if (not strings.endsWith($body, " ") and not strings.endsWith($body, " </text:span>") and
        not strings.endsWith($body, "</text:a>")) {
        return $body;
    }
    return regex.replace(" ((?:</text:(?:span|a)>)*)$", $body, "<text:s/>$1");
}

/**
 * A paragraph's inlines; consecutive inlines with the same link share one
 * `text:a`, a linked picture gets a `draw:a` of its own.
 *
 * @param inlines {list of Inline} the inlines
 * @param ctx {OdtContext} the write context
 * @param inNote {bool} whether they are inside a footnote
 * @param depth {int} nesting depth
 * @return {string} the XML
 */
func odtInlines(inlines as list of Inline, ctx as OdtContext, inNote as bool, depth as int) {
    def p as list of string init [];
    def i as int init 0;
    while ($i < len($inlines)) {
        if ($inlines[$i].change == "delete") {
            $i = $i + 1;
            continue;
        }
        def target as string init $inlines[$i].link;
        if ($target == "") {
            $p[] = odtInline($inlines[$i], $ctx, $inNote, $depth);
            $i = $i + 1;
            continue;
        }
        def href as string init xmlAttribute($target);
        if ($inlines[$i].kind == "image") {
            $p[] = "<draw:a xlink:type=\"simple\" xlink:href=\"" + $href + "\">" +
                odtInline($inlines[$i], $ctx, $inNote, $depth) + "</draw:a>";
            $i = $i + 1;
            continue;
        }
        def runs as list of string init [];
        while ($i < len($inlines) and $inlines[$i].link == $target and
            $inlines[$i].kind != "image") {
            $runs[] = odtInline($inlines[$i], $ctx, $inNote, $depth);
            $i = $i + 1;
        }
        $p[] = "<text:a xlink:type=\"simple\" xlink:href=\"" + $href +
            "\" text:style-name=\"Internet_20_link\">" + strings.join($runs, "") + "</text:a>";
    }
    return strings.join($p, "");
}

/**
 * One inline. Line ends and tabs inside a text inline are written as line
 * breaks and tabs, runs of spaces as `text:s`.
 *
 * @param x {Inline} the inline
 * @param ctx {OdtContext} the write context
 * @param inNote {bool} whether it is inside a footnote
 * @param depth {int} nesting depth
 * @return {string} the XML
 */
func odtInline(x as Inline, ctx as OdtContext, inNote as bool, depth as int) {
    if ($x.change == "delete") {
        return "";
    }
    if ($x.kind == "text") {
        if ($x.text == "") {
            return "";
        }
        if (not strings.contains($x.text, "\n") and not strings.contains($x.text, "\t") and
            not strings.contains($x.text, "\r")) {
            return odtSpan(odtTextRun($x.text), odtRunKey($x.style), $ctx);
        }
        def pieces as list of string init [];
        def lines as list of string init strings.split(lineFeeds($x.text), "\n");
        for (def li in 0..len($lines)) {
            if ($li > 0) {
                $pieces[] = "<text:line-break/>";
            }
            def cells as list of string init strings.split($lines[$li], "\t");
            for (def ci in 0..len($cells)) {
                if ($ci > 0) {
                    $pieces[] = "<text:tab/>";
                }
                $pieces[] = odtTextRun($cells[$ci]);
            }
        }
        return odtSpan(strings.join($pieces, ""), odtRunKey($x.style), $ctx);
    }
    if ($x.kind == "tab") {
        return "<text:tab/>";
    }
    if ($x.kind == "break") {
        return "<text:line-break/>";
    }
    if ($x.kind == "note") {
        return odtNote($x.note, $ctx, $inNote, $depth);
    }
    if ($x.kind == "image") {
        return odtFrame($x, $ctx);
    }
    # A comment anchor: comments are read, not written.
    return "";
}

/**
 * Written text in the span of its text style, if it has one.
 *
 * @param body {string} the written text
 * @param key {string} its run formatting key, `""` for plain
 * @param ctx {OdtContext} the write context
 * @return {string} the XML
 */
func odtSpan(body as string, key as string, ctx as OdtContext) {
    if ($key == "" or $body == "") {
        return $body;
    }
    return "<text:span text:style-name=\"" + $ctx.textStyles[$key] + "\">" + $body + "</text:span>";
}

/**
 * Text with no line end or tab, escaped, a run of spaces kept by `text:s`.
 * ODF collapses spaces in character data and drops one at the start of a
 * paragraph, so every space that starts the text or follows another one is
 * written as an element.
 *
 * @param s {string} the text
 * @return {string} the XML
 */
func odtTextRun(s as string) {
    if (not strings.startsWith($s, " ") and not strings.contains($s, "  ")) {
        return xmlEscape($s);
    }
    def out as list of string init [];
    def words as list of string init strings.split($s, " ");
    # Every word but the last is followed by one space; an empty word between
    # two separators is one more space of the same run.
    def run as int init 0;
    def started as bool init false;
    for (def k in 0..len($words)) {
        def w as string init $words[$k];
        if ($w == "" and $k < len($words) - 1) {
            $run = $run + 1;
            continue;
        }
        if ($run > 0) {
            $out[] = odtSpacesRun($run, $started);
            $run = 0;
        }
        $out[] = xmlEscape($w);
        if ($w != "") {
            $started = true;
        }
        if ($k < len($words) - 1) {
            $run = 1;
        }
    }
    if ($run > 0) {
        $out[] = odtSpacesRun($run, $started);
    }
    return strings.join($out, "");
}

/**
 * A run of spaces: one literal space then `text:s` for the rest, or all as
 * `text:s` at the start of the text.
 *
 * @param n {int} how many spaces
 * @param literal {bool} whether the first may be a literal space
 * @return {string} the XML
 */
func odtSpacesRun(n as int, literal as bool) {
    def rest as int init $n;
    def out as string init "";
    if ($literal) {
        $out = " ";
        $rest = $rest - 1;
    }
    if ($rest == 1) {
        return $out + "<text:s/>";
    }
    if ($rest > 1) {
        return $out + "<text:s text:c=\"" + convert.toString($rest) + "\"/>";
    }
    return $out;
}

/**
 * A footnote, written in place with its body.
 *
 * @param note {int} the note's index into `Document.notes`
 * @param ctx {OdtContext} the write context
 * @param inNote {bool} whether the reference is inside a footnote
 * @param depth {int} nesting depth
 * @return {string} the `text:note` element
 */
func odtNote(note as int, ctx as OdtContext, inNote as bool, depth as int) {
    def body as string init "";
    if (len($ctx.notes[$note].blocks) == 0) {
        $body = odtBlocks([paragraph([])], $ctx, "note", true, $depth + 1);
    } else {
        $body = odtBlocks($ctx.notes[$note].blocks, $ctx, "note", true, $depth + 1);
    }
    return ODT_MARK + "N" + ODT_MARK + "<text:note-body>" + $body + "</text:note-body></text:note>";
}

/**
 * An inline picture: a frame anchored as a character.
 *
 * @param x {Inline} the `"image"` inline
 * @param ctx {OdtContext} the write context
 * @return {string} the `draw:frame` element
 */
func odtFrame(x as Inline, ctx as OdtContext) {
    def size as list of int init $ctx.media[$x.media];
    def desc as string init "";
    if ($x.text != "") {
        $desc = "<svg:desc>" + xmlEscape($x.text) + "</svg:desc>";
    }
    return "<draw:frame draw:style-name=\"fr1\" draw:name=\"" + ODT_MARK + "I" + ODT_MARK +
        "\" text:anchor-type=\"as-char\" svg:width=\"" + odtCm(odtPxUm($size[0])) +
        "\" svg:height=\"" +
        odtCm(odtPxUm($size[1])) + "\" draw:z-index=\"0\"><draw:image xlink:href=\"Pictures/" +
        xmlAttribute(partSegment($x.media, true)) +
        "\" xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\" draw:mime-type=\"" +
        $ctx.types[$x.media] + "\"/>" + $desc + "</draw:frame>";
}

/**
 * A table: its columns, its header rows, then its body rows. A span is
 * written as the spanning cell followed by covered cells, as ODF requires.
 *
 * @param b {Block} the table
 * @param ctx {OdtContext} the write context
 * @param inNote {bool} whether it is inside a footnote
 * @param depth {int} nesting depth
 * @return {string} the `table:table` element
 */
func odtTable(b as Block, ctx as OdtContext, inNote as bool, depth as int) {
    checkDepth($depth + 1, "a table");
    # covered[c] counts the rows column c is still covered by a span from above.
    def covered as list of int init [];
    # how many columns are covered from above in the next row
    def open as int init 0;
    def width as int init 0;
    def rowsXml as list of string init [];
    for (def ri in 0..len($b.rows)) {
        def where as string init "td";
        if ($ri < $b.headerRows) {
            $where = "th";
        }
        def cells as list of string init [];
        def col as int init 0;
        def k as int init 0;
        def n as int init len($b.rows[$ri].cells);
        # the covered columns this row has not reached yet
        def left as int init $open;
        while ($k < $n or $left > 0) {
            if ($col < len($covered) and $covered[$col] > 0) {
                $cells[] = "<table:covered-table-cell/>";
                $covered[$col] = $covered[$col] - 1;
                if ($covered[$col] == 0) {
                    $open = $open - 1;
                }
                $left = $left - 1;
                $col = $col + 1;
                continue;
            }
            if ($k >= $n) {
                # the row ends before a covered column: an empty cell up to it
                $cells[] = "<table:table-cell table:style-name=\"TC\"/>";
                $col = $col + 1;
                continue;
            }
            # Spans are within MAX_SPAN, as checkDocument has run.
            def cs as int init $b.rows[$ri].cells[$k].colspan;
            def rs as int init $b.rows[$ri].cells[$k].rowspan;
            while (len($covered) < $col + $cs) {
                $covered[] = 0;
            }
            def spans as string init "";
            if ($cs > 1) {
                $spans = " table:number-columns-spanned=\"" + convert.toString($cs) + "\"";
            }
            if ($rs > 1) {
                $spans = $spans + " table:number-rows-spanned=\"" + convert.toString($rs) + "\"";
                for (def x in $col..$col + $cs) {
                    $covered[$x] = $rs - 1;
                }
                $open = $open + $cs;
            }
            def body as string init "<text:p text:style-name=\"" +
                odtRoleStyle(paragraph([]), $where) + "\"/>";
            if (len($b.rows[$ri].cells[$k].blocks) > 0) {
                $body = odtBlocks($b.rows[$ri].cells[$k].blocks, $ctx, $where, $inNote, $depth + 1);
            }
            $cells[] = "<table:table-cell table:style-name=\"TC\" office:value-type=\"string\"" +
                $spans + ">" + $body + "</table:table-cell>" +
                strings.replicate("<table:covered-table-cell/>", $cs - 1);
            $k = $k + 1;
            $col = $col + $cs;
        }
        $width = math.max($width, $col);
        $rowsXml[] = "<table:table-row>" + strings.join($cells, "") + "</table:table-row>";
    }
    def head as string init "";
    if ($b.headerRows > 0) {
        $head = "<table:table-header-rows>" + strings.join($rowsXml[..$b.headerRows], "") +
            "</table:table-header-rows>";
    }
    def columns as string init "<table:table-column/>";
    if ($width > 1) {
        $columns = "<table:table-column table:number-columns-repeated=\"" +
            convert.toString($width) + "\"/>";
    }
    return "<table:table table:name=\"" + ODT_MARK + "T" + ODT_MARK +
        "\" table:style-name=\"TB\">" + $columns +
        $head + strings.join($rowsXml[$b.headerRows..], "") + "</table:table>";
}
