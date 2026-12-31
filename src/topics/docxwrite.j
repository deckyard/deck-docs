# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the DOCX (Office Open XML WordprocessingML) writer.
# Spliced into docs.j via include - not a standalone module.
#
# Every part is assembled as text pieces joined once (see emit.j for why).
# Relationship ids are fixed by position, not threaded through the writer:
# picture i is `rIdImg<i+1>` and external link k is `rIdLink<k+1>` in every
# part that can hold them, so a block deep in a table needs no state.

/** The WordprocessingML main namespace. */
def const NS_W as string init "http://schemas.openxmlformats.org/wordprocessingml/2006/main";

/** The relationships namespace for `r:id` attributes. */
def const NS_R as string init "http://schemas.openxmlformats.org/officeDocument/2006/relationships";

/** The package relationships namespace. */
def const NS_PKG_RELS as string init "http://schemas.openxmlformats.org/package/2006/relationships";

/** The relationship type prefix of the office document relationships. */
def const REL as string init "http://schemas.openxmlformats.org/officeDocument/2006/relationships/";

/** The XML declaration every part starts with. */
def const XML_DECL as string init "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n";

/** English Metric Units per pixel at 96 dpi. */
def const EMU_PER_PX as int init 9525;

/** The paragraph style id of each heading level, 1 to 6. */
def const HEADING_STYLES as list of string init [
    "Heading1",
    "Heading2",
    "Heading3",
    "Heading4",
    "Heading5",
    "Heading6"
];

/**
 * The write context: what a block needs to know about the document.
 *
 * @field media {list of string} picture names, in `Document.media` order
 * @field mediaIds {map of string to int} picture name to its index in `media`
 * @field sizes {list of list of int} each picture's `[width, height]` in pixels
 * @field links {list of string} external link targets, in first-use order
 * @field linkIds {map of string to int} link target to its index in `links`
 * @field lists {int} how many list definitions there are
 * @field notes {int} how many footnotes there are
 * @field textWidth {int} the text column's width in twips
 * @field contents {map of int to list of ContentsEntry} what a table of contents
 *   of each depth lists
 */
def struct DocxContext {
    media as list of string,
    mediaIds as map of string to int,
    sizes as list of list of int,
    links as list of string,
    linkIds as map of string to int,
    lists as int,
    notes as int,
    textWidth as int,
    contents as map of int to list of ContentsEntry
};

/**
 * Write a document as DOCX.
 *
 * Comments and deleted tracked text are not written; inserted tracked text is
 * written as plain text.
 *
 * @param d {Document} the document
 * @return {bytes} the `.docx` file
 * @throws {Error} kind "docs" for a document `checkDocument` refuses; kind
 *   "limit" past one of its caps
 * @example
 *   fs.writeBytes("report.docx", docs.writeDocx($d));
 */
export func writeDocx(d as Document) as bytes {
    checkDocument($d);
    def names as list of string init [];
    def mediaIds as map of string to int init {};
    def sizes as list of list of int init [];
    for (def i in 0..len($d.media)) {
        $mediaIds[$d.media[$i].name] = $i;
        $names[] = $d.media[$i].name;
        $sizes[] = [$d.media[$i].width, $d.media[$i].height];
    }
    def links as list of string init documentLinks($d);
    def linkIds as map of string to int init {};
    for (def k in 0..len($links)) {
        $linkIds[$links[$k]] = $k;
    }
    def ctx as DocxContext init DocxContext{
        media: $names,
        mediaIds: $mediaIds,
        sizes: $sizes,
        links: $links,
        linkIds: $linkIds,
        lists: len($d.lists),
        notes: len($d.notes),
        textWidth: $d.page.width - $d.page.marginLeft - $d.page.marginRight,
        contents: contentsEntries($d)
    };
    def body as string init docxDocument($d, $ctx);
    def drawn as int init docxPictures($body);
    def members as list of archive.Entry init [];
    $members[] = member("[Content_Types].xml", docxContentTypes($d));
    $members[] = member("_rels/.rels", docxPackageRels());
    $members[] = member("docProps/core.xml", docxCore($d.meta));
    $members[] = member("docProps/app.xml", docxApp());
    $members[] = member("word/document.xml", docxNumber($body, 0));
    $members[] = member("word/_rels/document.xml.rels", docxPartRels($ctx, true, $d));
    $members[] = member("word/styles.xml", docxStyles($d.fonts));
    $members[] = member(
        "word/settings.xml",
        docxSettings($d.meta.language, len($ctx.contents) > 0));
    if (len($d.lists) > 0) {
        $members[] = member("word/numbering.xml", docxNumbering($d.lists));
    }
    if (len($d.notes) > 0) {
        def notes as string init docxFootnotes($d.notes, $ctx);
        $members[] = member("word/footnotes.xml", docxNumber($notes, $drawn));
        $drawn = $drawn + docxPictures($notes);
        $members[] = member("word/_rels/footnotes.xml.rels", docxPartRels($ctx, false, $d));
    }
    if (len($d.header) > 0) {
        def header as string init docxHeaderFooter("hdr", $d.header, $ctx);
        $members[] = member("word/header1.xml", docxNumber($header, $drawn));
        $drawn = $drawn + docxPictures($header);
        $members[] = member("word/_rels/header1.xml.rels", docxPartRels($ctx, false, $d));
    }
    if (len($d.footer) > 0) {
        $members[] = member(
            "word/footer1.xml",
            docxNumber(docxHeaderFooter("ftr", $d.footer, $ctx), $drawn));
        $members[] = member("word/_rels/footer1.xml.rels", docxPartRels($ctx, false, $d));
    }
    for (def m in $d.media) {
        $members[] = binaryMember("word/media/" + partSegment($m.name, false), $m.data);
    }
    return zipOf($members);
}

/**
 * Every distinct external link target in the document, in first-use order:
 * the body, the header, the footer, then the notes.
 *
 * @param d {Document} the document
 * @return {list of string} the targets (bookmark links, `#name`, left out)
 */
func documentLinks(d as Document) {
    def all as list of string init blockLinks($d.blocks, 0);
    for (def t in blockLinks($d.header, 0)) {
        $all[] = $t;
    }
    for (def t in blockLinks($d.footer, 0)) {
        $all[] = $t;
    }
    for (def n in 0..len($d.notes)) {
        for (def t in blockLinks($d.notes[$n].blocks, 0)) {
            $all[] = $t;
        }
    }
    def seen as map of string to bool init {};
    def out as list of string init [];
    for (def t in $all) {
        if (not maps.has($seen, $t)) {
            $seen[$t] = true;
            $out[] = $t;
        }
    }
    return $out;
}

/**
 * The external link targets of paragraphs, in document order, each once per
 * paragraph run of one link, those of deleted tracked text left out. Blocks
 * are read in place, not copied; the depth is bounded, as `checkDocument` has
 * run.
 *
 * @param blocks {list of Block} the blocks
 * @param depth {int} table nesting depth
 * @return {list of string} the targets, with repeats
 */
func blockLinks(blocks as list of Block, depth as int) {
    checkDepth($depth, "a table");
    def out as list of string init [];
    for (def i in 0..len($blocks)) {
        def last as string init "";
        def count as int init 0;
        if ($blocks[$i].kind == "paragraph") {
            $count = len($blocks[$i].inlines);
        }
        for (def j in 0..$count) {
            if ($blocks[$i].inlines[$j].change == "delete") {
                continue;
            }
            def link as string init $blocks[$i].inlines[$j].link;
            if ($link != "" and $link != $last and not strings.startsWith($link, "#")) {
                $out[] = $link;
            }
            $last = $link;
        }
        for (def r in 0..len($blocks[$i].rows)) {
            for (def c in 0..len($blocks[$i].rows[$r].cells)) {
                for (def t in blockLinks($blocks[$i].rows[$r].cells[$c].blocks, $depth + 1)) {
                    $out[] = $t;
                }
            }
        }
    }
    return $out;
}

/**
 * `[Content_Types].xml`: the media type of every part.
 *
 * @param d {Document} the document
 * @return {string} the part
 */
func docxContentTypes(d as Document) {
    def wml as string init "application/vnd.openxmlformats-officedocument.wordprocessingml.";
    def p as list of string init [
        XML_DECL,
        "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">",
        "<Default Extension=\"rels\" " +
            "ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>",
        "<Default Extension=\"xml\" ContentType=\"application/xml\"/>",
        "<Default Extension=\"png\" ContentType=\"image/png\"/>",
        "<Default Extension=\"jpeg\" ContentType=\"image/jpeg\"/>",
        "<Default Extension=\"jpg\" ContentType=\"image/jpeg\"/>",
        "<Default Extension=\"gif\" ContentType=\"image/gif\"/>",
        "<Override PartName=\"/word/document.xml\" ContentType=\"" + $wml + "document.main+xml\"/>",
        "<Override PartName=\"/word/styles.xml\" ContentType=\"" + $wml + "styles+xml\"/>",
        "<Override PartName=\"/word/settings.xml\" ContentType=\"" + $wml + "settings+xml\"/>",
        "<Override PartName=\"/docProps/core.xml\" " +
            "ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>",
        "<Override PartName=\"/docProps/app.xml\" " +
            "ContentType=\"application/" +
            "vnd.openxmlformats-officedocument.extended-properties+xml\"/>"
    ];
    if (len($d.lists) > 0) {
        $p[] = "<Override PartName=\"/word/numbering.xml\" ContentType=\"" + $wml +
            "numbering+xml\"/>";
    }
    if (len($d.notes) > 0) {
        $p[] = "<Override PartName=\"/word/footnotes.xml\" ContentType=\"" + $wml +
            "footnotes+xml\"/>";
    }
    if (len($d.header) > 0) {
        $p[] = "<Override PartName=\"/word/header1.xml\" ContentType=\"" + $wml + "header+xml\"/>";
    }
    if (len($d.footer) > 0) {
        $p[] = "<Override PartName=\"/word/footer1.xml\" ContentType=\"" + $wml + "footer+xml\"/>";
    }
    # A picture whose extension has no Default of its type names its own.
    for (def i in 0..len($d.media)) {
        def ext as string init strings.trimPrefix($d.media[$i].contentType, "image/");
        def low as string init strings.lower($d.media[$i].name);
        if (strings.endsWith($low, "." + $ext) or
            ($ext == "jpeg" and
            strings.endsWith($low, ".jpg"))) {
            continue;
        }
        $p[] = "<Override PartName=\"/word/media/" +
            xmlAttribute(partSegment($d.media[$i].name, false)) + "\" ContentType=\"" +
            $d.media[$i].contentType + "\"/>";
    }
    $p[] = "</Types>";
    return strings.join($p, "");
}

/**
 * `_rels/.rels`: the package's relationships to the document and its properties.
 *
 * @return {string} the part
 */
func docxPackageRels() {
    return XML_DECL + "<Relationships xmlns=\"" + NS_PKG_RELS + "\">" +
        "<Relationship Id=\"rId1\" Type=\"" + REL +
        "officeDocument\" Target=\"word/document.xml\"/>" +
        "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/" +
        "relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>" +
        "<Relationship Id=\"rId3\" Type=\"" + REL +
        "extended-properties\" Target=\"docProps/app.xml\"/>" +
        "</Relationships>";
}

/**
 * A part's relationships: every picture and external link, and for the main
 * document its styles, settings, numbering, footnotes, header and footer.
 *
 * @param ctx {DocxContext} the write context
 * @param main {bool} whether this is `document.xml`'s
 * @param d {Document} the document
 * @return {string} the part
 */
func docxPartRels(ctx as DocxContext, main as bool, d as Document) {
    def p as list of string init [XML_DECL, "<Relationships xmlns=\"" + NS_PKG_RELS + "\">"];
    if ($main) {
        $p[] = "<Relationship Id=\"rIdStyles\" Type=\"" + REL + "styles\" Target=\"styles.xml\"/>";
        $p[] = "<Relationship Id=\"rIdSettings\" Type=\"" + REL +
            "settings\" Target=\"settings.xml\"/>";
        if (len($d.lists) > 0) {
            $p[] = "<Relationship Id=\"rIdNumbering\" Type=\"" + REL +
                "numbering\" Target=\"numbering.xml\"/>";
        }
        if (len($d.notes) > 0) {
            $p[] = "<Relationship Id=\"rIdFootnotes\" Type=\"" + REL +
                "footnotes\" Target=\"footnotes.xml\"/>";
        }
        if (len($d.header) > 0) {
            $p[] = "<Relationship Id=\"rIdHeader\" Type=\"" + REL +
                "header\" Target=\"header1.xml\"/>";
        }
        if (len($d.footer) > 0) {
            $p[] = "<Relationship Id=\"rIdFooter\" Type=\"" + REL +
                "footer\" Target=\"footer1.xml\"/>";
        }
    }
    for (def i in 0..len($ctx.media)) {
        $p[] = "<Relationship Id=\"rIdImg" + convert.toString($i + 1) + "\" Type=\"" + REL +
            "image\" Target=\"media/" + xmlAttribute(partSegment($ctx.media[$i], false)) + "\"/>";
    }
    for (def k in 0..len($ctx.links)) {
        $p[] = "<Relationship Id=\"rIdLink" + convert.toString($k + 1) + "\" Type=\"" + REL +
            "hyperlink\" Target=\"" + xmlAttribute($ctx.links[$k]) + "\" TargetMode=\"External\"/>";
    }
    $p[] = "</Relationships>";
    return strings.join($p, "");
}

/**
 * `docProps/core.xml`: the document properties that are set.
 *
 * @param m {Meta} the properties
 * @return {string} the part
 */
func docxCore(m as Meta) {
    def p as list of string init [
        XML_DECL,
        "<cp:coreProperties " +
            "xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" ",
        "xmlns:dc=\"http://purl.org/dc/elements/1.1/\" " +
            "xmlns:dcterms=\"http://purl.org/dc/terms/\" ",
        "xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">"
    ];
    def fields as list of list of string init [
        ["dc:title", $m.title],
        ["dc:subject", $m.subject],
        ["dc:creator", $m.author],
        ["cp:keywords", $m.keywords],
        ["dc:description", $m.description],
        ["dc:language", $m.language]
    ];
    for (def f in $fields) {
        if ($f[1] != "") {
            $p[] = "<" + $f[0] + ">" + xmlEscape($f[1]) + "</" + $f[0] + ">";
        }
    }
    if ($m.created != "") {
        $p[] = "<dcterms:created xsi:type=\"dcterms:W3CDTF\">" + normalDate($m.created) +
            "</dcterms:created>";
    }
    if ($m.modified != "") {
        $p[] = "<dcterms:modified xsi:type=\"dcterms:W3CDTF\">" + normalDate($m.modified) +
            "</dcterms:modified>";
    }
    $p[] = "</cp:coreProperties>";
    return strings.join($p, "");
}

/**
 * `docProps/app.xml`: the producing application.
 *
 * @return {string} the part
 */
func docxApp() {
    return XML_DECL +
        "<Properties " +
        "xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\">" +
        "<Application>@deckyard/docs</Application></Properties>";
}

/**
 * `word/settings.xml`: the document language, when set, and for a document
 * with a table of contents the request to update its fields when opened
 * (Word asks first), which fills in the page numbers.
 *
 * @param language {string} a BCP 47 tag, or `""`
 * @param update {bool} whether to ask for the fields to be updated
 * @return {string} the part
 */
func docxSettings(language as string, update as bool) {
    def body as string init "";
    if ($update) {
        $body = "<w:updateFields w:val=\"true\"/>";
    }
    if ($language != "") {
        $body = $body + "<w:themeFontLang w:val=\"" + xmlAttribute($language) + "\"/>";
    }
    return XML_DECL + "<w:settings xmlns:w=\"" + NS_W + "\">" + $body + "</w:settings>";
}

/**
 * Text for character data, refusing what XML 1.0 cannot carry. The writers
 * escape with `xmlEscape` alone, as `checkDocument` has checked every string;
 * this is for text that has not been checked (a template's values).
 *
 * @param s {string} the text
 * @return {string} the escaped text
 * @throws {Error} kind "docs" for a C0 control character other than tab, line
 *   feed or carriage return, or U+FFFE / U+FFFF
 */
func xmlText(s as string) {
    checkXmlString($s);
    return xmlEscape($s);
}

/**
 * `word/document.xml`: the body and the section properties.
 *
 * @param d {Document} the document
 * @param ctx {DocxContext} the write context
 * @return {string} the part
 */
func docxDocument(d as Document, ctx as DocxContext) {
    def pg as Page init $d.page;
    def refs as string init "";
    if (len($d.header) > 0) {
        $refs = $refs + "<w:headerReference w:type=\"default\" r:id=\"rIdHeader\"/>";
    }
    if (len($d.footer) > 0) {
        $refs = $refs + "<w:footerReference w:type=\"default\" r:id=\"rIdFooter\"/>";
    }
    def orient as string init "";
    if ($pg.width > $pg.height) {
        $orient = " w:orient=\"landscape\"";
    }
    def sect as string init "<w:sectPr>" + $refs + "<w:pgSz w:w=\"" + convert.toString($pg.width) +
        "\" w:h=\"" + convert.toString($pg.height) + "\"" + $orient + "/>" + "<w:pgMar w:top=\"" +
        convert.toString($pg.marginTop) + "\" w:right=\"" + convert.toString($pg.marginRight) +
        "\" w:bottom=\"" + convert.toString($pg.marginBottom) + "\" w:left=\"" +
        convert.toString($pg.marginLeft) + "\" w:header=\"720\" w:footer=\"720\" w:gutter=\"0\"/>" +
        "</w:sectPr>";
    return XML_DECL + "<w:document " + docxNamespaces() + "><w:body>" +
        docxBlocks($d.blocks, 0, $ctx, 0, false) + $sect + "</w:body></w:document>";
}

/**
 * The namespace declarations a part with paragraphs carries.
 *
 * @return {string} the attributes
 */
func docxNamespaces() {
    return "xmlns:w=\"" + NS_W + "\" xmlns:r=\"" + NS_R + "\" " +
        "xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" " +
        "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" " +
        "xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"";
}

/**
 * A header (`hdr`) or footer (`ftr`) part.
 *
 * @param root {string} `"hdr"` or `"ftr"`
 * @param blocks {list of Block} its content
 * @param ctx {DocxContext} the write context
 * @return {string} the part
 */
func docxHeaderFooter(root as string, blocks as list of Block, ctx as DocxContext) {
    return XML_DECL + "<w:" + $root + " " + docxNamespaces() + ">" +
        docxBlocks($blocks, 0, $ctx, 0, false) +
        "</w:" + $root + ">";
}

/**
 * `word/footnotes.xml`: the two separators Word expects, then the notes,
 * note i as id i + 1.
 *
 * @param notes {list of Note} the notes
 * @param ctx {DocxContext} the write context
 * @return {string} the part
 */
func docxFootnotes(notes as list of Note, ctx as DocxContext) {
    def p as list of string init [
        XML_DECL,
        "<w:footnotes " + docxNamespaces() + ">",
        "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p>" +
            "</w:footnote>",
        "<w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:r>" +
            "<w:continuationSeparator/></w:r></w:p></w:footnote>"
    ];
    # The note's number is drawn by a footnoteRef run in its first paragraph.
    def lead as string init "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr>" +
        "<w:footnoteRef/></w:r><w:r><w:t xml:space=\"preserve\"> </w:t></w:r>";
    for (def i in 0..len($notes)) {
        def body as string init "";
        if (len($notes[$i].blocks) == 0) {
            $body = "<w:p>" + $lead + "</w:p>";
        } elseif ($notes[$i].blocks[0].kind == "paragraph") {
            $body = docxParagraph($notes[$i].blocks[0], $ctx, $lead, false) +
                docxBlocks($notes[$i].blocks, 1, $ctx, 0, false);
        } else {
            $body = docxBlocks($notes[$i].blocks, 0, $ctx, 0, false);
        }
        $p[] = "<w:footnote w:id=\"" + convert.toString($i + 1) + "\">" + $body + "</w:footnote>";
    }
    $p[] = "</w:footnotes>";
    return strings.join($p, "");
}

/**
 * Blocks as body XML, read in place.
 *
 * @param blocks {list of Block} the blocks
 * @param from {int} the index of the first block to write
 * @param ctx {DocxContext} the write context
 * @param depth {int} table nesting depth
 * @param header {bool} whether they stand in a table's header row (text set bold)
 * @return {string} the XML
 */
func docxBlocks(
    blocks as list of Block,
    from as int,
    ctx as DocxContext,
    depth as int,
    header as bool) {
    checkDepth($depth, "a table");
    def p as list of string init [];
    for (def i in $from..len($blocks)) {
        def kind as string init $blocks[$i].kind;
        if ($kind == "paragraph") {
            $p[] = docxParagraph($blocks[$i], $ctx, "", $header);
        } elseif ($kind == "table") {
            $p[] = docxTable($blocks[$i], $ctx, $depth);
        } elseif ($kind == "toc") {
            $p[] = docxContents($blocks[$i], $ctx.contents[$blocks[$i].level]);
        } else {
            $p[] = "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>";
        }
    }
    return strings.join($p, "");
}

/**
 * A table of contents: a content control Word knows as one (its gallery
 * "Table of Contents"), holding the title and a `TOC` field whose result
 * lists the headings, without page numbers until the field is updated.
 *
 * @param b {Block} the `"toc"` block
 * @param entries {list of ContentsEntry} the headings it lists
 * @return {string} the `w:sdt` element
 */
func docxContents(b as Block, entries as list of ContentsEntry) {
    def p as list of string init [
        "<w:sdt><w:sdtPr><w:docPartObj><w:docPartGallery w:val=\"Table of Contents\"/>" +
            "<w:docPartUnique/></w:docPartObj></w:sdtPr><w:sdtContent>"
    ];
    if (len($b.inlines) > 0) {
        $p[] = "<w:p><w:pPr><w:pStyle w:val=\"TOCHeading\"/></w:pPr><w:r>" +
            "<w:t xml:space=\"preserve\">" + xmlEscape(inlinesText($b.inlines)) +
            "</w:t></w:r></w:p>";
    }
    def begin as string init "<w:r><w:fldChar w:fldCharType=\"begin\" w:dirty=\"true\"/></w:r>" +
        "<w:r><w:instrText xml:space=\"preserve\"> TOC \\o \"1-" +
        convert.toString($b.level) + "\" \\h \\z \\u </w:instrText></w:r>" +
        "<w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>";
    def end as string init "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>";
    if (len($entries) == 0) {
        $p[] = "<w:p><w:pPr><w:pStyle w:val=\"TOC1\"/></w:pPr>" + $begin + $end + "</w:p>";
    }
    for (def i in 0..len($entries)) {
        def runs as string init "<w:r><w:t xml:space=\"preserve\">" +
            xmlEscape($entries[$i].text) + "</w:t></w:r>";
        if ($i == 0) {
            $runs = $begin + $runs;
        }
        if ($i == len($entries) - 1) {
            $runs = $runs + $end;
        }
        $p[] = "<w:p><w:pPr><w:pStyle w:val=\"TOC" + convert.toString($entries[$i].level) +
            "\"/></w:pPr>" + $runs + "</w:p>";
    }
    $p[] = "</w:sdtContent></w:sdt>";
    return strings.join($p, "");
}

/**
 * One paragraph.
 *
 * @param b {Block} the paragraph
 * @param ctx {DocxContext} the write context
 * @param lead {string} runs to put first (a footnote's number), or `""`
 * @param header {bool} whether it stands in a table's header row (text set bold)
 * @return {string} the `w:p` element
 */
func docxParagraph(b as Block, ctx as DocxContext, lead as string, header as bool) {
    def props as list of string init [];
    def styleId as string init docxStyleId($b);
    if ($styleId != "") {
        $props[] = "<w:pStyle w:val=\"" + $styleId + "\"/>";
    }
    if ($b.listId != 0) {
        $props[] = "<w:numPr><w:ilvl w:val=\"" + convert.toString($b.listLevel) +
            "\"/><w:numId w:val=\"" +
            convert.toString($b.listId) + "\"/></w:numPr>";
    }
    if ($b.align != "") {
        def jc as map of string to string init {
            "center": "center",
            "right": "right",
            "justify": "both",
            "left": "left"
        };
        $props[] = "<w:jc w:val=\"" + $jc[$b.align] + "\"/>";
    }
    def ppr as string init "";
    if (len($props) > 0) {
        $ppr = "<w:pPr>" + strings.join($props, "") + "</w:pPr>";
    }
    return "<w:p>" + $ppr + $lead + docxInlines($b.inlines, $ctx, $header) + "</w:p>";
}

/**
 * The paragraph style id of a block's role.
 *
 * @param b {Block} the paragraph
 * @return {string} the style id, `""` for body text
 */
func docxStyleId(b as Block) {
    if ($b.style == "") {
        return "";
    }
    if ($b.style == "heading") {
        return HEADING_STYLES[$b.level - 1];
    }
    def ids as map of string to string init {
        "title": "Title",
        "subtitle": "Subtitle",
        "quote": "Quote",
        "code": "SourceCode",
        "caption": "Caption",
        "term": "Term",
        "definition": "Definition",
        "rule": "HorizontalRule"
    };
    return $ids[$b.style];
}

/**
 * A paragraph's inlines as runs; consecutive inlines with the same link share
 * one `w:hyperlink`.
 *
 * @param inlines {list of Inline} the inlines
 * @param ctx {DocxContext} the write context
 * @param header {bool} whether they stand in a table's header row (text set bold)
 * @return {string} the XML
 */
func docxInlines(inlines as list of Inline, ctx as DocxContext, header as bool) {
    def p as list of string init [];
    def i as int init 0;
    while ($i < len($inlines)) {
        if ($inlines[$i].change == "delete") {
            $i = $i + 1;
            continue;
        }
        def target as string init $inlines[$i].link;
        if ($target == "") {
            $p[] = docxInline($inlines[$i], $ctx, $header);
            $i = $i + 1;
            continue;
        }
        def runs as list of string init [];
        while ($i < len($inlines) and $inlines[$i].link == $target) {
            $runs[] = docxInline($inlines[$i], $ctx, $header);
            $i = $i + 1;
        }
        if (strings.startsWith($target, "#")) {
            $p[] = "<w:hyperlink w:anchor=\"" + xmlAttribute($target[1..]) + "\">" +
                strings.join($runs, "") +
                "</w:hyperlink>";
        } else {
            $p[] = "<w:hyperlink r:id=\"rIdLink" +
                convert.toString($ctx.linkIds[$target] + 1) +
                "\">" + strings.join($runs, "") + "</w:hyperlink>";
        }
    }
    return strings.join($p, "");
}

/**
 * The position of a string in a list.
 *
 * @param xs {list of string} the list
 * @param s {string} the string
 * @return {int} its index, or -1
 */
func indexOfString(xs as list of string, s as string) {
    for (def i in 0..len($xs)) {
        if ($xs[$i] == $s) {
            return $i;
        }
    }
    return -1;
}

/**
 * One inline as one or more runs, deleted tracked text as none. Line ends and
 * tabs inside a text inline are written as breaks and tabs.
 *
 * @param x {Inline} the inline
 * @param ctx {DocxContext} the write context
 * @param header {bool} whether it stands in a table's header row (set bold)
 * @return {string} the runs
 */
func docxInline(x as Inline, ctx as DocxContext, header as bool) {
    if ($x.change == "delete") {
        return "";
    }
    def rpr as string init docxRunProps($x.style, $x.link != "", $header);
    if ($x.kind == "text") {
        if ($x.text == "") {
            return "<w:r>" + $rpr + "</w:r>";
        }
        if (not strings.contains($x.text, "\n") and not strings.contains($x.text, "\t") and
            not strings.contains($x.text, "\r")) {
            return "<w:r>" + $rpr + "<w:t xml:space=\"preserve\">" + xmlEscape($x.text) +
                "</w:t></w:r>";
        }
        def pieces as list of string init [];
        def lines as list of string init strings.split(lineFeeds($x.text), "\n");
        for (def li in 0..len($lines)) {
            if ($li > 0) {
                $pieces[] = "<w:br/>";
            }
            def cells as list of string init strings.split($lines[$li], "\t");
            for (def ci in 0..len($cells)) {
                if ($ci > 0) {
                    $pieces[] = "<w:tab/>";
                }
                if ($cells[$ci] != "") {
                    $pieces[] = "<w:t xml:space=\"preserve\">" +
                        xmlEscape($cells[$ci]) +
                        "</w:t>";
                }
            }
        }
        return "<w:r>" + $rpr + strings.join($pieces, "") + "</w:r>";
    }
    if ($x.kind == "tab") {
        return "<w:r>" + $rpr + "<w:tab/></w:r>";
    }
    if ($x.kind == "break") {
        return "<w:r>" + $rpr + "<w:br/></w:r>";
    }
    if ($x.kind == "note") {
        return "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr>" +
            "<w:footnoteReference w:id=\"" +
            convert.toString($x.note + 1) + "\"/></w:r>";
    }
    if ($x.kind == "image") {
        return "<w:r>" + $rpr + docxDrawing($x, $ctx) + "</w:r>";
    }
    # A comment anchor: comments are read, not written.
    return "";
}

/**
 * A run's properties, in the order the schema requires.
 *
 * @param s {RunStyle} the formatting
 * @param linked {bool} whether the run is inside a hyperlink
 * @param header {bool} whether it stands in a table's header row (set bold)
 * @return {string} the `w:rPr` element, or `""` when there is nothing to say
 */
func docxRunProps(s as RunStyle, linked as bool, header as bool) {
    if (not ($linked or $header or $s.bold or $s.italic or $s.underline or $s.strike or $s.code or
        $s.superscript or $s.subscript or $s.highlight) and $s.color == "" and $s.size == 0 and
        $s.font == "") {
        return "";
    }
    def p as list of string init [];
    if ($s.code) {
        $p[] = "<w:rStyle w:val=\"VerbatimChar\"/>";
    } elseif ($linked) {
        $p[] = "<w:rStyle w:val=\"Hyperlink\"/>";
    }
    if ($s.font != "") {
        $p[] = docxFonts($s.font);
    }
    if ($s.bold or $header) {
        $p[] = "<w:b/>";
    }
    if ($s.italic) {
        $p[] = "<w:i/>";
    }
    if ($s.strike) {
        $p[] = "<w:strike/>";
    }
    if ($s.color != "") {
        $p[] = "<w:color w:val=\"" + strings.upper($s.color) + "\"/>";
    }
    if ($s.size != 0) {
        $p[] = "<w:sz w:val=\"" + convert.toString($s.size) + "\"/>";
    }
    if ($s.highlight) {
        $p[] = "<w:highlight w:val=\"yellow\"/>";
    }
    if ($s.underline) {
        $p[] = "<w:u w:val=\"single\"/>";
    }
    if ($s.superscript) {
        $p[] = "<w:vertAlign w:val=\"superscript\"/>";
    } elseif ($s.subscript) {
        $p[] = "<w:vertAlign w:val=\"subscript\"/>";
    }
    if (len($p) == 0) {
        return "";
    }
    return "<w:rPr>" + strings.join($p, "") + "</w:rPr>";
}

/**
 * Stands where a drawing's number goes until its part is finished: a
 * character no document can hold. Each drawing has three.
 */
def const DOCX_MARK as string init "\u0001";

/**
 * How many drawings a part holds, before `docxNumber`.
 *
 * @param text {string} the part with placeholders
 * @return {int} the count
 */
func docxPictures(text as string) {
    return strings.count($text, DOCX_MARK) // 3;
}

/**
 * Number a finished part's drawings, so each has an id of its own, also when
 * one picture is shown twice.
 *
 * @param text {string} the part with placeholders
 * @param before {int} how many drawings the parts before it hold
 * @return {string} the part
 */
func docxNumber(text as string, before as int) {
    def pieces as list of string init strings.split($text, DOCX_MARK);
    def out as list of string init [$pieces[0]];
    for (def i in 1..len($pieces)) {
        $out[] = convert.toString($before + ($i - 1) // 3 + 1);
        $out[] = $pieces[$i];
    }
    return strings.join($out, "");
}

/**
 * An inline picture.
 *
 * @param x {Inline} the `"image"` inline
 * @param ctx {DocxContext} the write context
 * @return {string} the `w:drawing` element
 */
func docxDrawing(x as Inline, ctx as DocxContext) {
    def idx as int init $ctx.mediaIds[$x.media];
    def cx as string init convert.toString($ctx.sizes[$idx][0] * EMU_PER_PX);
    def cy as string init convert.toString($ctx.sizes[$idx][1] * EMU_PER_PX);
    return "<w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\">" +
        "<wp:extent cx=\"" + $cx + "\" cy=\"" + $cy + "\"/>" + "<wp:docPr id=\"" +
        DOCX_MARK + "\" name=\"Picture " + DOCX_MARK + "\" descr=\"" + xmlAttribute($x.text) +
        "\"/>" +
        "<a:graphic>" +
        "<a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\">" +
        "<pic:pic><pic:nvPicPr><pic:cNvPr id=\"" + DOCX_MARK + "\" name=\"" +
        xmlAttribute($x.media) + "\"/><pic:cNvPicPr/></pic:nvPicPr>" +
        "<pic:blipFill><a:blip r:embed=\"rIdImg" +
        convert.toString($idx + 1) + "\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>" +
        "<pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"" + $cx + "\" cy=\"" + $cy +
        "\"/></a:xfrm>" +
        "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData>" +
        "</a:graphic>" +
        "</wp:inline></w:drawing>";
}

/**
 * A table: its grid, then its rows, a cell covered by a row span from above
 * written as a `vMerge` continuation.
 *
 * @param b {Block} the table
 * @param ctx {DocxContext} the write context
 * @param depth {int} table nesting depth
 * @return {string} the `w:tbl` element
 */
func docxTable(b as Block, ctx as DocxContext, depth as int) {
    checkDepth($depth + 1, "a table");
    # covered[c] counts the rows column c is still covered by a span from
    # above, and span[c] the width of that span.
    def covered as list of int init [];
    def span as list of int init [];
    # how many columns are covered from above in the next row
    def open as int init 0;
    def width as int init 0;
    def rowsXml as list of string init [];
    for (def ri in 0..len($b.rows)) {
        def n as int init len($b.rows[$ri].cells);
        def cells as list of string init [];
        def col as int init 0;
        def k as int init 0;
        # the covered columns this row has not reached yet
        def left as int init $open;
        while ($k < $n or $left > 0) {
            if ($col < len($covered) and $covered[$col] > 0) {
                def w as int init $span[$col];
                $cells[] = "<w:tc><w:tcPr>" + gridSpan($w) + "<w:vMerge/></w:tcPr><w:p/></w:tc>";
                for (def c in $col..$col + $w) {
                    $covered[$c] = $covered[$c] - 1;
                    if ($covered[$c] == 0) {
                        $open = $open - 1;
                    }
                }
                $left = $left - $w;
                $col = $col + $w;
                continue;
            }
            if ($k >= $n) {
                # the row ends before a covered column: an empty cell up to it
                $cells[] = "<w:tc><w:tcPr></w:tcPr><w:p/></w:tc>";
                $col = $col + 1;
                continue;
            }
            # Spans are within MAX_SPAN, as checkDocument has run.
            def cs as int init $b.rows[$ri].cells[$k].colspan;
            def rs as int init $b.rows[$ri].cells[$k].rowspan;
            while (len($covered) < $col + $cs) {
                $covered[] = 0;
                $span[] = 0;
            }
            def merge as string init "";
            if ($rs > 1) {
                $merge = "<w:vMerge w:val=\"restart\"/>";
                for (def x in $col..$col + $cs) {
                    $covered[$x] = $rs - 1;
                    $span[$x] = $cs;
                }
                $open = $open + $cs;
            }
            def isHead as bool init $ri < $b.headerRows;
            $cells[] = "<w:tc><w:tcPr>" + gridSpan($cs) + $merge + "</w:tcPr>" +
                docxCellBlocks($b.rows[$ri].cells[$k].blocks, $ctx, $depth + 1, $isHead) +
                "</w:tc>";
            $k = $k + 1;
            $col = $col + $cs;
        }
        $width = math.max($width, $col);
        def trPr as string init "";
        if ($ri < $b.headerRows) {
            $trPr = "<w:trPr><w:tblHeader/></w:trPr>";
        }
        $rowsXml[] = "<w:tr>" + $trPr + strings.join($cells, "") + "</w:tr>";
    }
    def colWidth as int init $ctx.textWidth // math.max($width, 1);
    def grid as list of string init [];
    for (def c in 0..$width) {
        $grid[] = "<w:gridCol w:w=\"" + convert.toString($colWidth) + "\"/>";
    }
    return "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableGrid\"/><w:tblW w:w=\"0\" w:type=\"auto\"/>" +
        "<w:tblLook w:val=\"04A0\" w:firstRow=\"1\" w:lastRow=\"0\" w:firstColumn=\"0\" " +
        "w:lastColumn=\"0\" w:noHBand=\"0\" w:noVBand=\"1\"/>" +
        "</w:tblPr><w:tblGrid>" + strings.join($grid, "") + "</w:tblGrid>" +
        strings.join($rowsXml, "") + "</w:tbl>";
}

/**
 * A `gridSpan` property for a span wider than one column.
 *
 * @param n {int} the span
 * @return {string} the element, or `""` for 1
 */
func gridSpan(n as int) {
    if ($n <= 1) {
        return "";
    }
    return "<w:gridSpan w:val=\"" + convert.toString($n) + "\"/>";
}

/**
 * A cell's blocks; a cell must end with a paragraph, so one is added after a
 * trailing table or in an empty cell. Header-row text is set bold.
 *
 * @param blocks {list of Block} the blocks
 * @param ctx {DocxContext} the write context
 * @param depth {int} table nesting depth
 * @param header {bool} whether the cell is in a header row
 * @return {string} the XML
 */
func docxCellBlocks(blocks as list of Block, ctx as DocxContext, depth as int, header as bool) {
    def out as string init docxBlocks($blocks, 0, $ctx, $depth, $header);
    if (len($blocks) == 0 or $blocks[len($blocks) - 1].kind != "paragraph") {
        return $out + "<w:p></w:p>";
    }
    return $out;
}

/**
 * `word/numbering.xml`: one abstract numbering per list, nine levels each,
 * and one instance per list, numbered from 1 as `Block.listId` counts.
 *
 * @param lists {list of ListDef} the lists
 * @return {string} the part
 */
func docxNumbering(lists as list of ListDef) {
    def p as list of string init [XML_DECL, "<w:numbering xmlns:w=\"" + NS_W + "\">"];
    def bulletChars as list of string init ["•", "◦", "▪"];
    for (def i in 0..len($lists)) {
        def l as ListDef init $lists[$i];
        $p[] = "<w:abstractNum w:abstractNumId=\"" + convert.toString($i) +
            "\"><w:multiLevelType w:val=\"hybridMultilevel\"/>";
        for (def lvl in 0..9) {
            def start as int init 1;
            if ($lvl == 0) {
                $start = $l.start;
            }
            def fmt as string init $l.format;
            def text as string init "%" + convert.toString($lvl + 1) + ".";
            if (not $l.ordered) {
                $fmt = "bullet";
                $text = $bulletChars[$lvl % 3];
            }
            $p[] = "<w:lvl w:ilvl=\"" + convert.toString($lvl) + "\"><w:start w:val=\"" +
                convert.toString($start) +
                "\"/><w:numFmt w:val=\"" + $fmt + "\"/><w:lvlText w:val=\"" + xmlAttribute($text) +
                "\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"" +
                convert.toString(720 * ($lvl + 1)) +
                "\" w:hanging=\"360\"/></w:pPr></w:lvl>";
        }
        $p[] = "</w:abstractNum>";
    }
    for (def i in 0..len($lists)) {
        $p[] = "<w:num w:numId=\"" + convert.toString($i + 1) + "\"><w:abstractNumId w:val=\"" +
            convert.toString($i) +
            "\"/></w:num>";
    }
    $p[] = "</w:numbering>";
    return strings.join($p, "");
}

/**
 * A `w:rFonts` element naming one font for every script.
 *
 * @param font {string} the font, `""` for none
 * @return {string} the element, or `""`
 */
func docxFonts(font as string) {
    if ($font == "") {
        return "";
    }
    def f as string init xmlAttribute($font);
    return "<w:rFonts w:ascii=\"" + $f + "\" w:hAnsi=\"" + $f + "\" w:cs=\"" + $f + "\"/>";
}

/**
 * `word/styles.xml`: the paragraph and character styles the writer refers to,
 * in the document's fonts (Calibri and Courier New where it names none).
 *
 * @param fonts {Fonts} the document's fonts
 * @return {string} the part
 */
func docxStyles(fonts as Fonts) {
    def body as string init $fonts.body;
    if ($body == "") {
        $body = "Calibri";
    }
    def code as string init docxFonts($fonts.code);
    if ($code == "") {
        $code = docxFonts("Courier New");
    }
    def heading as string init docxFonts($fonts.heading);
    def p as list of string init [
        XML_DECL,
        "<w:styles xmlns:w=\"" + NS_W + "\">",
        "<w:docDefaults><w:rPrDefault><w:rPr>" + docxFonts($body),
        "<w:sz w:val=\"22\"/><w:szCs w:val=\"22\"/></w:rPr></w:rPrDefault>",
        "<w:pPrDefault><w:pPr><w:spacing w:after=\"120\" w:line=\"264\" w:lineRule=\"auto\"/>" +
            "</w:pPr></w:pPrDefault></w:docDefaults>",
        paraStyle("Normal", "Normal", "", "", ""),
        paraStyle(
            "Title",
            "Title",
            "<w:spacing w:after=\"240\"/>",
            $heading + "<w:sz w:val=\"56\"/>",
            ""),
        paraStyle(
            "Subtitle",
            "Subtitle",
            "",
            $heading + "<w:i/><w:color w:val=\"595959\"/><w:sz w:val=\"30\"/>",
            ""),
        paraStyle(
            "Quote",
            "Quote",
            "<w:ind w:left=\"720\" w:right=\"720\"/>",
            "<w:i/><w:color w:val=\"404040\"/>",
            ""),
        paraStyle(
            "SourceCode",
            "Source Code",
            "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"F2F2F2\"/><w:spacing w:after=\"0\"/>",
            $code + "<w:sz w:val=\"20\"/>",
            ""),
        paraStyle("Caption", "caption", "", "<w:i/><w:sz w:val=\"18\"/>", ""),
        paraStyle("Term", "Term", "<w:keepNext/><w:spacing w:after=\"0\"/>", "<w:b/>", ""),
        paraStyle("Definition", "Definition", "<w:ind w:left=\"720\"/>", "", ""),
        paraStyle(
            "HorizontalRule",
            "Horizontal Rule",
            "<w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"auto\"/>" +
                "</w:pBdr>",
            "",
            "")
    ];
    def sizes as list of int init [32, 28, 26, 24, 22, 22];
    for (def i in 0..6) {
        $p[] = paraStyle(
            HEADING_STYLES[$i],
            "heading " + convert.toString($i + 1),
            "<w:keepNext/><w:spacing w:before=\"240\" w:after=\"80\"/><w:outlineLvl w:val=\"" +
                convert.toString($i) + "\"/>",
            $heading + "<w:b/><w:sz w:val=\"" + convert.toString($sizes[$i]) + "\"/>",
            "");
    }
    $p[] = paraStyle(
        "TOCHeading",
        "TOC Heading",
        "<w:keepNext/><w:spacing w:before=\"240\" w:after=\"80\"/>",
        $heading + "<w:b/><w:sz w:val=\"32\"/>",
        "");
    for (def i in 1..7) {
        $p[] = paraStyle(
            "TOC" + convert.toString($i),
            "toc " + convert.toString($i),
            "<w:spacing w:after=\"60\"/><w:ind w:left=\"" + convert.toString(($i - 1) * 220) +
                "\"/>",
            "",
            "");
    }
    $p[] = "<w:style w:type=\"character\" w:styleId=\"Hyperlink\"><w:name w:val=\"Hyperlink\"/>" +
        "<w:rPr><w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/></w:rPr></w:style>";
    $p[] = "<w:style w:type=\"character\" w:styleId=\"VerbatimChar\">" +
        "<w:name w:val=\"Verbatim Char\"/><w:rPr>" + $code +
        "<w:sz w:val=\"20\"/></w:rPr></w:style>";
    $p[] = "<w:style w:type=\"character\" w:styleId=\"FootnoteReference\">" +
        "<w:name w:val=\"footnote reference\"/><w:rPr><w:vertAlign w:val=\"superscript\"/>" +
        "</w:rPr></w:style>";
    $p[] = paraStyle(
        "FootnoteText",
        "footnote text",
        "<w:spacing w:after=\"0\"/>",
        "<w:sz w:val=\"20\"/>",
        "");
    $p[] = "<w:style w:type=\"table\" w:styleId=\"TableGrid\"><w:name w:val=\"Table Grid\"/>" +
        "<w:tblPr><w:tblBorders>" +
        "<w:top w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>" +
        "<w:left w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>" +
        "<w:bottom w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>" +
        "<w:right w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>" +
        "<w:insideH w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>" +
        "<w:insideV w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>" +
        "</w:tblBorders></w:tblPr></w:style>";
    $p[] = "</w:styles>";
    return strings.join($p, "");
}

/**
 * One paragraph style.
 *
 * @param id {string} its style id
 * @param name {string} its name (Word's built-in name where there is one)
 * @param ppr {string} paragraph properties, or `""`
 * @param rpr {string} run properties, or `""`
 * @param next {string} the style of the paragraph after, or `""`
 * @return {string} the `w:style` element
 */
func paraStyle(id as string, name as string, ppr as string, rpr as string, next as string) {
    def out as string init "<w:style w:type=\"paragraph\" w:styleId=\"" + $id + "\"";
    if ($id == "Normal") {
        $out = $out + " w:default=\"1\"";
    }
    $out = $out + "><w:name w:val=\"" + $name + "\"/>";
    if ($id != "Normal") {
        $out = $out + "<w:basedOn w:val=\"Normal\"/>";
    }
    if ($next != "") {
        $out = $out + "<w:next w:val=\"" + $next + "\"/>";
    }
    $out = $out + "<w:qFormat/>";
    if ($ppr != "") {
        $out = $out + "<w:pPr>" + $ppr + "</w:pPr>";
    }
    if ($rpr != "") {
        $out = $out + "<w:rPr>" + $rpr + "</w:rPr>";
    }
    return $out + "</w:style>";
}
