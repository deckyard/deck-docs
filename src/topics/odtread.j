# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the ODT (OpenDocument text) reader.
# Spliced into docs.j via include - not a standalone module.
#
# The parts are walked with the byte scanner (scan.j): ODT paragraphs are
# mixed content, which a decoded tree flattens out of order. What a block
# refers to by position (notes, comments, list numbering, inserted tracked
# text, pictures) is found by a scan of the whole part before the walk and
# looked up by byte offset, so the walk carries no growing state.

/** The text namespace, which `content.xml` must bind to the `text` prefix. */
def const ODT_NS_TEXT as string init "urn:oasis:names:tc:opendocument:xmlns:text:1.0";

/** The office namespace, which `content.xml` must bind to the `office` prefix. */
def const ODT_NS_OFFICE as string init "urn:oasis:names:tc:opendocument:xmlns:office:1.0";

/** The most spaces one `text:s` may stand for. */
def const ODT_MAX_SPACES as int init 10000;

/** The most cells one table row may hold, repeats counted. */
def const ODT_MAX_CELLS as int init 16384;

/** Paragraph style names (spaces decoded, lower case) and the role each gives. */
def const ODT_ROLES as map of string to string init {
    "standard": "",
    "default paragraph style": "",
    "text body": "",
    "body text": "",
    "first line indent": "",
    "table contents": "",
    "table heading": "",
    "footnote": "",
    "endnote": "",
    "header": "",
    "footer": "",
    "list paragraph": "",
    "title": "title",
    "subtitle": "subtitle",
    "quotations": "quote",
    "quote": "quote",
    "preformatted text": "code",
    "caption": "caption",
    "list heading": "term",
    "list contents": "definition",
    "horizontal line": "rule",
    "heading": "heading"
};

/** Monospace font families (lower case) read as code. */
def const ODT_MONOSPACE as list of string init [
    "courier",
    "courier new",
    "consolas",
    "menlo",
    "monaco",
    "lucida console",
    "monospace",
    "inconsolata",
    "cousine",
    "source code pro"
];

/**
 * A style as declared: what the reader resolves inheritance from.
 *
 * @field parent {string} the `style:parent-style-name`
 * @field display {string} the `style:display-name`
 * @field text {map of string to string} its text properties, by local name
 * @field para {map of string to string} its paragraph properties, by local name
 */
def struct OdtRawStyle {
    parent as string,
    display as string,
    text as map of string to string,
    para as map of string to string
};

/**
 * A paragraph style, resolved.
 *
 * @field role {string} the paragraph role (`Block.style`)
 * @field level {int} a heading role's level from the style name, else 0
 * @field align {string} the alignment its direct formatting sets
 * @field breakBefore {bool} a page break before the paragraph
 * @field breakAfter {bool} a page break after the paragraph
 * @field props {map of string to string} the text properties its direct formatting sets
 */
def struct OdtPara {
    role as string,
    level as int,
    align as string,
    breakBefore as bool,
    breakAfter as bool,
    props as map of string to string
};

/**
 * What the walk of one part looks up.
 *
 * @field paras {map of string to OdtPara} paragraph styles by name
 * @field texts {map of string to map of string to string} text styles by name, inheritance merged
 * @field runs {map of string to RunStyle} each text style's run formatting on its own
 * @field fonts {map of string to string} font declaration name to family, and `"fixed/<name>"` for
 *   fixed pitch
 * @field lists {map of int to int} a `text:list`'s offset to its list number
 * @field notes {map of int to int} a `text:note`'s offset to its note index
 * @field comments {map of int to int} an `office:annotation`'s offset to its comment index
 * @field inserts {list of int} inserted tracked ranges, start and end offsets in pairs, in order
 * @field deletes {map of string to string} a deletion's change id to the deleted text
 * @field media {map of string to string} a picture reference to its media name, `""` when
 *   unsupported
 * @field codeFont {string} the document's code font, which a code run does not keep as its own
 */
def struct OdtReadContext {
    paras as map of string to OdtPara,
    texts as map of string to map of string to string,
    runs as map of string to RunStyle,
    fonts as map of string to string,
    lists as map of int to int,
    notes as map of int to int,
    comments as map of int to int,
    inserts as list of int,
    deletes as map of string to string,
    media as map of string to string,
    codeFont as string
};

/**
 * One open element of the paragraph walk.
 *
 * @field limit {int} the offset of its closing tag
 * @field end {int} the offset just past it
 * @field props {map of string to string} the text properties in effect
 * @field style {RunStyle} the run formatting in effect
 * @field link {string} the link in effect
 * @field hidden {bool} whether its text is hidden
 */
def struct OdtOpen {
    limit as int,
    end as int,
    props as map of string to string,
    style as RunStyle,
    link as string,
    hidden as bool
};

/**
 * What a document has used of the caps so far, counted as it is read and
 * before a repeated cell or row is built, over the whole document.
 *
 * @field blocks {int} blocks, against `MAX_BLOCKS`
 * @field cells {int} table cells, repeats multiplied, against `MAX_CELLS`
 * @field text {int} characters of text as expanded, against `MAX_TEXT`
 * @field inlines {int} inlines, repeats multiplied, against `MAX_DOC_INLINES`
 * @field hidden {bool} whether hidden text was left out
 */
def struct OdtUse {
    blocks as int,
    cells as int,
    text as int,
    inlines as int,
    hidden as bool
};

/**
 * The accumulator a walk appends its blocks to and hands back.
 *
 * @field blocks {list of Block} the blocks so far
 * @field used {OdtUse} the use, these blocks included
 * @field tables {int} how many tables the blocks are in
 * @field reach {int} in the table being read (the last block), the last row a
 *   span from above covers, -1 for none
 * @field spans {list of int} in that table, the row and cell index of each
 *   cell spanning rows, in pairs
 */
def struct OdtBlocksOut {
    blocks as list of Block,
    used as OdtUse,
    tables as int,
    reach as int,
    spans as list of int
};

/**
 * The inlines of a paragraph, and the use after them.
 *
 * @field inlines {list of Inline} the inlines
 * @field used {OdtUse} the use, these inlines included
 * @field hidden {bool} whether the paragraph is hidden as a whole
 */
def struct OdtInlinesOut {
    inlines as list of Inline,
    used as OdtUse,
    hidden as bool
};

/**
 * The pictures a package's frames refer to.
 *
 * @field media {list of Media} the pictures, in first-use order
 * @field names {map of string to string} a reference and size (`odtMediaKey`)
 *   to its media name, `""` when unsupported
 * @field shown {map of string to string} a member and size in pixels to its media name,
 *   and a member alone to the first one
 */
def struct OdtMediaScan {
    media as list of Media,
    names as map of string to string,
    shown as map of string to string
};

/**
 * Read an ODT (OpenDocument text) file.
 *
 * Paragraph roles come from the named paragraph styles (`Heading 1`,
 * `Title`, `Quotations`, `Preformatted Text`, ...); character formatting from
 * the text styles and the direct formatting of paragraph styles; lists,
 * tables with spans, pictures, links, notes, comments, tracked changes, the
 * header and footer of the standard master page, the page layout and the
 * properties are read. A flat `.fodt` is not.
 *
 * @param b {bytes} the `.odt` file
 * @return {Document} the document
 * @throws {Error} kind "docs" for a file that is not a well-formed ODT
 *   document, or holds a value the model cannot (a span past `MAX_SPAN`, a
 *   font size or page size out of range); kind "limit" past `MAX_BLOCKS`,
 *   `MAX_CELLS`, `MAX_TEXT`, `MAX_INLINES`, `MAX_NESTING` or the container
 *   caps
 * @example
 *   def d as docs.Document init docs.readOdt(fs.readBytes("report.odt"));
 */
export func readOdt(b as bytes) as Document {
    if (len($b) > 0 and ($b[0] == LT or $b[0] == 0xef)) {
        fail("a flat ODT (.fodt) is not supported, only the packaged .odt");
    }
    def parts as map of string to bytes init unzip($b, "ODT");
    if (not maps.has($parts, "mimetype")) {
        fail("not an ODT file: no \"mimetype\" member");
    }
    def mime as string init partText($parts, "mimetype", "ODT");
    if ($mime != ODT_MIMETYPE) {
        fail("not an ODT file: the mimetype is " + quoted($mime));
    }
    def d as Document init newDocument();
    try {
        $d = odtReadParts($parts);
        checkDocument($d);
    } catch (e) {
        rethrowAs($e, "ODT");
    }
    return $d;
}

/**
 * Read the parts of an ODT package.
 *
 * @param parts {map of string to bytes} the members
 * @return {Document} the document
 */
func odtReadParts(parts as map of string to bytes) {
    def content as bytes init encoding.encode("utf-8", partText($parts, "content.xml", "ODT"));
    def styles as bytes init encoding.encode("utf-8", "");
    if (maps.has($parts, "styles.xml")) {
        $styles = encoding.encode("utf-8", partText($parts, "styles.xml", "ODT"));
    }
    def croot as Node init rootNode($content);
    if (localName($croot.name) != "document-content") {
        fail("content.xml holds <" + $croot.name + ">, not an office:document-content");
    }
    if (nodeAttr($content, $croot, "text") != ODT_NS_TEXT or nodeAttr($content, $croot, "office") !=
        ODT_NS_OFFICE) {
        fail("content.xml must bind the text and office namespaces to the prefixes \"text\" and " +
            "\"office\"");
    }
    def ctop as list of Node init childNodes($content, $croot.openEnd, $croot.innerEnd);
    def stop as list of Node init [];
    if (len($styles) > 0) {
        def sroot as Node init rootNode($styles);
        $stop = childNodes($styles, $sroot.openEnd, $sroot.innerEnd);
    }
    # Fonts and named styles are shared; automatic styles belong to their part.
    def fonts as map of string to string init {};
    def named as map of string to OdtRawStyle init {};
    def listStyles as map of string to ListDef init {};
    def defaultText as map of string to string init {};
    for (def n in $stop) {
        def tag as string init localName($n.name);
        if ($tag == "font-face-decls") {
            $fonts = odtReadFonts($styles, $n, $fonts);
        } elseif ($tag == "styles") {
            $named = odtRawStyles($styles, $n, $named);
            $listStyles = odtListStyles($styles, $n, $listStyles);
            $defaultText = odtDefaultText($styles, $n, $defaultText);
        }
    }
    def docFonts as Fonts init odtDocFonts($named, $defaultText, $fonts);
    def cauto as map of string to OdtRawStyle init $named;
    def clists as map of string to ListDef init $listStyles;
    for (def n in $ctop) {
        def tag as string init localName($n.name);
        if ($tag == "font-face-decls") {
            $fonts = odtReadFonts($content, $n, $fonts);
        } elseif ($tag == "automatic-styles") {
            $cauto = odtRawStyles($content, $n, $cauto);
            $clists = odtListStyles($content, $n, $clists);
        }
    }
    def body as Node init findChild($ctop, "body");
    if (not isNode($body)) {
        fail("content.xml has no office:body");
    }
    def textNode as Node init findChild(
        childNodes($content, $body.openEnd, $body.innerEnd),
        "text");
    if (not isNode($textNode)) {
        fail("not an ODT document: the body holds no office:text");
    }
    def scanned as OdtMediaScan init OdtMediaScan{media: [], names: {}, shown: {}};
    $scanned = odtScanMedia($content, $parts, $scanned);
    if (len($styles) > 0) {
        $scanned = odtScanMedia($styles, $parts, $scanned);
    }
    # Tracked changes: the deleted text is kept in the change list, and the
    # inserted ranges are marked in the body.
    def tracked as list of Node init elementsNamed(
        $content,
        $textNode.openEnd,
        $textNode.innerEnd,
        "text:tracked-changes");
    def skipFrom as int init -1;
    def skipTo as int init -1;
    def regions as map of string to string init {};
    def deletes as map of string to string init {};
    def used as OdtUse init OdtUse{blocks: 0, cells: 0, text: 0, inlines: 0, hidden: false};
    if (len($tracked) > 1) {
        fail("more than one text:tracked-changes in office:text");
    }
    if (len($tracked) > 0) {
        $skipFrom = $tracked[0].start;
        $skipTo = $tracked[0].end;
        for (def region in childNodes($content, $tracked[0].openEnd, $tracked[0].innerEnd)) {
            if (localName($region.name) != "changed-region") {
                continue;
            }
            def id as string init nodeAttr($content, $region, "id");
            for (def ch in childNodes($content, $region.openEnd, $region.innerEnd)) {
                def kind as string init localName($ch.name);
                if ($kind == "insertion" or $kind == "deletion" or $kind == "format-change") {
                    $regions[$id] = $kind;
                }
                if ($kind == "deletion") {
                    def gone as string init strings.join(
                        odtFlatParagraphs($content, $ch, 0, MAX_TEXT - $used.text),
                        "\n");
                    $used = odtCharge($used, 0, 0, len($gone));
                    $deletes[$id] = $gone;
                }
            }
        }
    }
    # A note inside a note is not a note of its own: notes do not nest, so
    # its text is read in place where it stands.
    def noteNodes as list of Node init odtOutermost(odtOutside(
        elementsNamed($content, $textNode.openEnd, $textNode.innerEnd, "text:note"),
        $skipFrom,
        $skipTo));
    def notes as map of int to int init {};
    for (def i in 0..len($noteNodes)) {
        $notes[$noteNodes[$i].start] = $i;
    }
    def commentNodes as list of Node init odtOutside(
        elementsNamed($content, $textNode.openEnd, $textNode.innerEnd, "office:annotation"),
        $skipFrom,
        $skipTo);
    def comments as map of int to int init {};
    def commentList as list of Comment init [];
    for (def n in $commentNodes) {
        $comments[$n.start] = len($commentList);
        def kids as list of Node init childNodes($content, $n.openEnd, $n.innerEnd);
        def paras as list of string init odtFlatParagraphs($content, $n, 0, MAX_TEXT - $used.text);
        def comment as Comment init Comment{
            author: childText($content, $kids, "creator"),
            date: childText($content, $kids, "date"),
            text: strings.join($paras, "\n")
        };
        $used = odtCharge($used, len($paras), 0, len($comment.text));
        $commentList[] = $comment;
    }
    def defs as list of ListDef init [];
    def clistIds as map of int to int init {};
    def listNodes as list of Node init odtOutside(
        elementsNamed($content, $textNode.openEnd, $textNode.innerEnd, "text:list"),
        $skipFrom,
        $skipTo);
    def lscan as list of int init odtListIds($content, $listNodes, $clists, len($defs));
    # lscan holds offset, id pairs; ids past the definitions so far are new.
    for (def i as int init 0; $i < len($lscan); $i = $i + 2) {
        $clistIds[$lscan[$i]] = $lscan[$i + 1];
    }
    $defs = odtListDefs($content, $listNodes, $lscan, $clists, $defs);
    def ctx as OdtReadContext init OdtReadContext{
        paras: odtResolveParas($cauto),
        texts: odtResolveTexts($cauto),
        runs: {},
        fonts: $fonts,
        lists: $clistIds,
        notes: $notes,
        comments: $comments,
        inserts: odtInsertRanges($content, $textNode, $regions, $skipFrom, $skipTo),
        deletes: $deletes,
        media: $scanned.names,
        codeFont: odtCodeFont($docFonts)
    };
    $ctx.runs = odtTextRuns($ctx);
    def d as Document init newDocument();
    def main as OdtBlocksOut init odtReadBlocks(
        $content,
        $textNode.openEnd,
        $textNode.innerEnd,
        $ctx,
        0,
        0,
        0,
        odtFresh($used, 0));
    $d.blocks = $main.blocks;
    $used = $main.used;
    def noteList as list of Note init [];
    for (def n in $noteNodes) {
        def noteBody as Node init findChild(
            childNodes($content, $n.openEnd, $n.innerEnd),
            "note-body");
        if (not isNode($noteBody)) {
            fail("a text:note has no text:note-body");
        }
        def got as OdtBlocksOut init odtReadBlocks(
            $content,
            $noteBody.openEnd,
            $noteBody.innerEnd,
            $ctx,
            1,
            0,
            0,
            odtFresh($used, 0));
        $used = $got.used;
        $noteList[] = Note{blocks: $got.blocks};
    }
    $d.notes = $noteList;
    $d.comments = $commentList;
    $d.media = $scanned.media;
    if (len($styles) > 0) {
        def sauto as map of string to OdtRawStyle init $named;
        def slists as map of string to ListDef init $listStyles;
        def autoNode as Node init findChild($stop, "automatic-styles");
        if (isNode($autoNode)) {
            $sauto = odtRawStyles($styles, $autoNode, $sauto);
            $slists = odtListStyles($styles, $autoNode, $slists);
        }
        def master as Node init odtMasterPage($styles, $stop);
        if (isNode($master)) {
            if (isNode($autoNode)) {
                $d.page = odtPageLayout(
                    $styles,
                    $autoNode,
                    nodeAttr($styles, $master, "page-layout-name"));
            }
            def sListNodes as list of Node init elementsNamed(
                $styles,
                $master.openEnd,
                $master.innerEnd,
                "text:list");
            def sscan as list of int init odtListIds($styles, $sListNodes, $slists, len($defs));
            def slistIds as map of int to int init {};
            for (def i as int init 0; $i < len($sscan); $i = $i + 2) {
                $slistIds[$sscan[$i]] = $sscan[$i + 1];
            }
            $defs = odtListDefs($styles, $sListNodes, $sscan, $slists, $defs);
            def sctx as OdtReadContext init OdtReadContext{
                paras: odtResolveParas($sauto),
                texts: odtResolveTexts($sauto),
                runs: {},
                fonts: $fonts,
                lists: $slistIds,
                notes: {},
                comments: {},
                inserts: [],
                deletes: {},
                media: $scanned.names,
                codeFont: odtCodeFont($docFonts)
            };
            $sctx.runs = odtTextRuns($sctx);
            for (def part in childNodes($styles, $master.openEnd, $master.innerEnd)) {
                def tag as string init localName($part.name);
                if (nodeAttr($styles, $part, "display") == "false") {
                    continue;
                }
                if ($tag != "header" and $tag != "footer") {
                    continue;
                }
                def got as OdtBlocksOut init odtReadBlocks(
                    $styles,
                    $part.openEnd,
                    $part.innerEnd,
                    $sctx,
                    1,
                    0,
                    0,
                    odtFresh($used, 0));
                $used = $got.used;
                if ($tag == "header") {
                    $d.header = $got.blocks;
                } else {
                    $d.footer = $got.blocks;
                }
            }
        }
    }
    $d.lists = $defs;
    $d.fonts = $docFonts;
    if ($used.hidden) {
        $d = dropUnreferred($d);
    }
    if (maps.has($parts, "meta.xml")) {
        $d.meta = odtReadMeta(encoding.encode("utf-8", partText($parts, "meta.xml", "ODT")));
    }
    return $d;
}

/**
 * Add to what a document uses, refusing it past a cap.
 *
 * @param used {OdtUse} the use so far
 * @param blocks {int} blocks to add
 * @param cells {int} table cells to add
 * @param text {int} characters of text to add
 * @return {OdtUse} the use with these added
 * @throws {Error} kind "limit" past `MAX_BLOCKS`, `MAX_CELLS` or `MAX_TEXT`
 */
func odtCharge(used as OdtUse, blocks as int, cells as int, text as int) {
    def out as OdtUse init OdtUse{
        blocks: $used.blocks + $blocks,
        cells: $used.cells + $cells,
        text: $used.text + $text,
        inlines: $used.inlines,
        hidden: $used.hidden
    };
    if ($out.blocks > MAX_BLOCKS) {
        failLimit("more than " + convert.toString(MAX_BLOCKS) + " blocks");
    }
    if ($out.cells > MAX_CELLS) {
        failLimit("more than " + convert.toString(MAX_CELLS) + " table cells");
    }
    if ($out.text > MAX_TEXT) {
        failLimit("more than " + convert.toString(MAX_TEXT) + " characters of text");
    }
    return $out;
}

/**
 * Charge what one step used again, for the copies a repeat makes of it.
 *
 * @param used {OdtUse} the use after the step
 * @param before {OdtUse} the use before it
 * @param copies {int} how many more copies are made
 * @return {OdtUse} the use with the copies added
 * @throws {Error} kind "limit" as `odtCharge`, or past `MAX_DOC_INLINES`
 */
func odtChargeCopies(used as OdtUse, before as OdtUse, copies as int) {
    if ($copies <= 0) {
        return $used;
    }
    def out as OdtUse init odtCharge(
        $used,
        ($used.blocks - $before.blocks) * $copies,
        ($used.cells - $before.cells) * $copies,
        ($used.text - $before.text) * $copies);
    $out.inlines = $used.inlines + ($used.inlines - $before.inlines) * $copies;
    if ($out.inlines > MAX_DOC_INLINES) {
        failLimit("more than " + convert.toString(MAX_DOC_INLINES) + " inlines");
    }
    return $out;
}

/**
 * The nodes that do not start inside a range.
 *
 * @param nodes {list of Node} the nodes
 * @param from {int} the range's start, -1 for none
 * @param limit {int} the range's end
 * @return {list of Node} the nodes outside it
 */
func odtOutside(nodes as list of Node, from as int, limit as int) {
    if ($from < 0) {
        return $nodes;
    }
    def out as list of Node init [];
    for (def n in $nodes) {
        if ($n.start < $from or $n.start >= $limit) {
            $out[] = $n;
        }
    }
    return $out;
}

/**
 * The nodes that do not start inside another of the list.
 *
 * @param nodes {list of Node} the nodes, by their start
 * @return {list of Node} the outermost ones
 */
func odtOutermost(nodes as list of Node) {
    def out as list of Node init [];
    def end as int init -1;
    for (def n in $nodes) {
        if ($n.start >= $end) {
            $out[] = $n;
            $end = $n.end;
        }
    }
    return $out;
}

/**
 * Add a part's font declarations: name to family, and `"fixed/<name>"` for
 * each one of fixed pitch.
 *
 * @param src {bytes} the part
 * @param decls {Node} the `office:font-face-decls` element
 * @param into {map of string to string} the declarations so far
 * @return {map of string to string} the declarations with these added
 */
func odtReadFonts(src as bytes, decls as Node, into as map of string to string) {
    def out as map of string to string init $into;
    for (def f in childNodes($src, $decls.openEnd, $decls.innerEnd)) {
        if (localName($f.name) != "font-face") {
            continue;
        }
        def name as string init nodeAttr($src, $f, "name");
        def family as string init odtUnquote(nodeAttr($src, $f, "font-family"));
        if ($family == "") {
            $family = $name;
        }
        $out[$name] = $family;
        if (nodeAttr($src, $f, "font-pitch") == "fixed" or
            nodeAttr($src, $f, "font-family-generic") == "modern") {
            $out["fixed/" + $name] = "true";
        }
    }
    return $out;
}

/**
 * The text properties of the paragraph default style (`style:default-style`),
 * the fonts a document names for its body.
 *
 * @param src {bytes} the part
 * @param container {Node} `office:styles`
 * @param into {map of string to string} the properties so far
 * @return {map of string to string} the font properties by local name
 */
func odtDefaultText(src as bytes, container as Node, into as map of string to string) {
    def out as map of string to string init $into;
    for (def s in childNodes($src, $container.openEnd, $container.innerEnd)) {
        if (localName($s.name) != "default-style" or nodeAttr($src, $s, "family") != "paragraph") {
            continue;
        }
        def props as Node init findChild(
            childNodes($src, $s.openEnd, $s.innerEnd),
            "text-properties");
        if (not isNode($props)) {
            continue;
        }
        for (def a in ["font-name", "font-family"]) {
            if (nodeAttr($src, $props, $a) != "") {
                $out[$a] = nodeAttr($src, $props, $a);
            }
        }
    }
    return $out;
}

/**
 * The font family text properties name, through the font declarations.
 *
 * @param props {map of string to string} the properties, by local name
 * @param fonts {map of string to string} the font declarations
 * @return {string} the family without `;`, or `""`
 */
func odtFamilyOf(props as map of string to string, fonts as map of string to string) {
    def family as string init "";
    if (maps.has($props, "font-name")) {
        $family = $props["font-name"];
        if (maps.has($fonts, $family)) {
            $family = $fonts[$family];
        }
    } elseif (maps.has($props, "font-family")) {
        $family = odtUnquote($props["font-family"]);
    }
    return firstFont($family);
}

/**
 * The document's fonts: the default style's, `Heading 1`'s (else
 * `Heading`'s) and `Preformatted Text`'s.
 *
 * @param named {map of string to OdtRawStyle} the named styles
 * @param defaultText {map of string to string} the default style's font properties
 * @param fonts {map of string to string} the font declarations
 * @return {Fonts} the fonts, `heading` `""` when it is the body font
 */
func odtDocFonts(
    named as map of string to OdtRawStyle,
    defaultText as map of string to string,
    fonts as map of string to string) {
    def f as Fonts init fonts(odtFamilyOf($defaultText, $fonts), "", "");
    for (def name in ["paragraph/Heading", "paragraph/Heading_20_1"]) {
        if (maps.has($named, $name)) {
            def h as string init odtFamilyOf($named[$name].text, $fonts);
            if ($h != "") {
                $f.heading = $h;
            }
        }
    }
    if (maps.has($named, "paragraph/Preformatted_20_Text")) {
        $f.code = odtFamilyOf($named["paragraph/Preformatted_20_Text"].text, $fonts);
    }
    if ($f.heading == $f.body) {
        $f.heading = "";
    }
    return $f;
}

/**
 * A font family without the quotes ODF may put around it.
 *
 * @param s {string} the family as written
 * @return {string} the family
 */
func odtUnquote(s as string) {
    def t as string init strings.trim($s);
    if (len($t) >= 2 and ($t[..1] == "'" or $t[..1] == "\"") and $t[len($t) - 1..] == $t[..1]) {
        return $t[1..len($t) - 1];
    }
    return $t;
}

/**
 * Add the paragraph and text styles of a styles container, keyed
 * `paragraph/<name>` and `text/<name>`.
 *
 * @param src {bytes} the part
 * @param container {Node} `office:styles` or `office:automatic-styles`
 * @param into {map of string to OdtRawStyle} the styles so far
 * @return {map of string to OdtRawStyle} the styles with these added
 */
func odtRawStyles(src as bytes, container as Node, into as map of string to OdtRawStyle) {
    def out as map of string to OdtRawStyle init $into;
    for (def s in childNodes($src, $container.openEnd, $container.innerEnd)) {
        if (localName($s.name) != "style") {
            continue;
        }
        def family as string init nodeAttr($src, $s, "family");
        if ($family != "paragraph" and $family != "text") {
            continue;
        }
        def raw as OdtRawStyle init OdtRawStyle{
            parent: nodeAttr($src, $s, "parent-style-name"),
            display: nodeAttr($src, $s, "display-name"),
            text: {},
            para: {}
        };
        for (def p in childNodes($src, $s.openEnd, $s.innerEnd)) {
            def tag as string init localName($p.name);
            if ($tag == "text-properties") {
                for (def a in [
                    "font-weight",
                    "font-style",
                    "text-underline-style",
                    "text-line-through-style",
                    "text-position",
                    "color",
                    "font-size",
                    "font-name",
                    "font-family",
                    "background-color",
                    "display"
                ]) {
                    def v as string init nodeAttr($src, $p, $a);
                    if ($v != "") {
                        $raw.text[$a] = $v;
                    }
                }
            } elseif ($tag == "paragraph-properties") {
                for (def a in ["text-align", "break-before", "break-after"]) {
                    def v as string init nodeAttr($src, $p, $a);
                    if ($v != "") {
                        $raw.para[$a] = $v;
                    }
                }
            }
        }
        $out[$family + "/" + nodeAttr($src, $s, "name")] = $raw;
    }
    return $out;
}

/**
 * The role a paragraph style name gives, from its name or display name.
 *
 * @param name {string} the style name (`Heading_20_1`)
 * @param display {string} the display name, or `""`
 * @return {list of string} `[role, level]`; role `"?"` when the name gives none
 */
func odtRoleOf(name as string, display as string) {
    for (def n in [strings.replace($name, "_20_", " "), $display]) {
        def key as string init strings.lower(strings.trim($n));
        if ($key == "") {
            continue;
        }
        if (maps.has(ODT_ROLES, $key)) {
            return [ODT_ROLES[$key], "0"];
        }
        if (regex.matches('^heading [0-9]+$', $key)) {
            def level as int init convert.toInt($key[8..]);
            return ["heading", convert.toString(math.max(1, math.min($level, 6)))];
        }
    }
    return ["?", "0"];
}

/**
 * Resolve every paragraph style: its role from the first ancestor that names
 * one, the direct formatting of the styles below that ancestor, and whether
 * any of the chain hides the text.
 *
 * @param raws {map of string to OdtRawStyle} the declared styles
 * @return {map of string to OdtPara} the paragraph styles by name
 * @throws {Error} kind "docs" for a cycle of parent styles; kind "limit" past `MAX_NESTING`
 */
func odtResolveParas(raws as map of string to OdtRawStyle) {
    def out as map of string to OdtPara init {};
    for (def key in $raws) {
        if (not strings.startsWith($key, "paragraph/")) {
            continue;
        }
        def name as string init $key[10..];
        def props as map of string to string init {};
        def para as map of string to string init {};
        def role as string init "";
        def level as int init 0;
        def cur as string init $name;
        def named as bool init false;
        def steps as int init 0;
        while (maps.has($raws, "paragraph/" + $cur)) {
            $steps = $steps + 1;
            if ($steps > MAX_NESTING) {
                failLimit("paragraph style " + quoted($name) + " inherits more than " +
                    convert.toString(MAX_NESTING) + " deep, or in a cycle");
            }
            if (maps.has($raws["paragraph/" + $cur].text, "display") and
                not maps.has($props, "display")) {
                $props["display"] = $raws["paragraph/" + $cur].text["display"];
            }
            if (not $named) {
                def r as list of string init odtRoleOf($cur, $raws["paragraph/" + $cur].display);
                if ($r[0] != "?") {
                    $role = $r[0];
                    $level = convert.toInt($r[1]);
                    $named = true;
                }
            }
            if ($named) {
                $cur = $raws["paragraph/" + $cur].parent;
                continue;
            }
            for (def k in $raws["paragraph/" + $cur].text) {
                if (not maps.has($props, $k)) {
                    $props[$k] = $raws["paragraph/" + $cur].text[$k];
                }
            }
            for (def k in $raws["paragraph/" + $cur].para) {
                if (not maps.has($para, $k)) {
                    $para[$k] = $raws["paragraph/" + $cur].para[$k];
                }
            }
            $cur = $raws["paragraph/" + $cur].parent;
        }
        def align as string init "";
        if (maps.has($para, "text-align")) {
            $align = odtAlignOf($para["text-align"]);
        }
        $out[$name] = OdtPara{
            role: $role,
            level: $level,
            align: $align,
            breakBefore: maps.has($para, "break-before") and $para["break-before"] == "page",
            breakAfter: maps.has($para, "break-after") and $para["break-after"] == "page",
            props: $props
        };
    }
    return $out;
}

/**
 * The model's alignment of an `fo:text-align` value.
 *
 * @param v {string} the ODF value
 * @return {string} `""`, `"center"`, `"right"` or `"justify"`
 * @throws {Error} kind "docs" for a value ODF does not define
 */
func odtAlignOf(v as string) {
    if ($v == "start" or $v == "left") {
        return "";
    }
    if ($v == "end" or $v == "right") {
        return "right";
    }
    if ($v == "center" or $v == "justify") {
        return $v;
    }
    fail("unknown fo:text-align " + quoted($v));
}

/**
 * Resolve every text style's properties along its parent chain.
 *
 * @param raws {map of string to OdtRawStyle} the declared styles
 * @return {map of string to map of string to string} the text styles by name
 * @throws {Error} kind "limit" for a chain past `MAX_NESTING` or a cycle
 */
func odtResolveTexts(raws as map of string to OdtRawStyle) {
    def out as map of string to map of string to string init {};
    for (def key in $raws) {
        if (not strings.startsWith($key, "text/")) {
            continue;
        }
        def props as map of string to string init {};
        def cur as string init $key[5..];
        def steps as int init 0;
        while (maps.has($raws, "text/" + $cur)) {
            $steps = $steps + 1;
            if ($steps > MAX_NESTING) {
                failLimit("text style " + quoted($key[5..]) + " inherits more than " +
                    convert.toString(MAX_NESTING) + " deep, or in a cycle");
            }
            for (def k in $raws["text/" + $cur].text) {
                if (not maps.has($props, $k)) {
                    $props[$k] = $raws["text/" + $cur].text[$k];
                }
            }
            $cur = $raws["text/" + $cur].parent;
        }
        $out[$key[5..]] = $props;
    }
    return $out;
}

/**
 * Each text style's run formatting on its own, for a span whose paragraph
 * sets no text properties: worked out once per style instead of per span.
 *
 * @param ctx {OdtReadContext} the read context, its text styles resolved
 * @return {map of string to RunStyle} the formatting by style name
 */
func odtTextRuns(ctx as OdtReadContext) {
    def out as map of string to RunStyle init {};
    for (def name in $ctx.texts) {
        $out[$name] = odtRunOf($ctx.texts[$name], $ctx);
    }
    return $out;
}

/**
 * Whether text properties hide the text (`text:display="none"`).
 *
 * @param props {map of string to string} the properties, by local name
 * @return {bool} whether it is hidden
 */
func odtNotShown(props as map of string to string) {
    return maps.has($props, "display") and $props["display"] == "none";
}

/**
 * Text properties over others: `over` wins.
 *
 * @param base {map of string to string} the properties in effect
 * @param over {map of string to string} the properties set on top
 * @return {map of string to string} the merged properties
 */
func odtMergeProps(base as map of string to string, over as map of string to string) {
    if (len($over) == 0) {
        return $base;
    }
    def out as map of string to string init $base;
    for (def k in $over) {
        $out[$k] = $over[$k];
    }
    return $out;
}

/**
 * The run formatting text properties give.
 *
 * @param props {map of string to string} the properties, by local name
 * @param ctx {OdtReadContext} the read context, for the font declarations
 * @return {RunStyle} the formatting
 */
func odtRunOf(props as map of string to string, ctx as OdtReadContext) {
    def s as RunStyle init plain();
    if (len($props) == 0) {
        return $s;
    }
    if (maps.has($props, "font-weight")) {
        def w as string init $props["font-weight"];
        $s.bold = $w == "bold" or ($w == "600" or $w == "700" or $w == "800" or $w == "900");
    }
    if (maps.has($props, "font-style")) {
        $s.italic = $props["font-style"] == "italic" or $props["font-style"] == "oblique";
    }
    if (maps.has($props, "text-underline-style")) {
        $s.underline = $props["text-underline-style"] != "none";
    }
    if (maps.has($props, "text-line-through-style")) {
        $s.strike = $props["text-line-through-style"] != "none";
    }
    if (maps.has($props, "text-position")) {
        def pos as string init strings.trim($props["text-position"]);
        if (strings.startsWith($pos, "super")) {
            $s.superscript = true;
        } elseif (strings.startsWith($pos, "sub") or strings.startsWith($pos, "-")) {
            $s.subscript = $pos != "-0%";
        } elseif (not strings.startsWith($pos, "0")) {
            $s.superscript = true;
        }
    }
    if (maps.has($props, "color") and regex.matches('^#[0-9A-Fa-f]{6}$', $props["color"])) {
        $s.color = strings.upper($props["color"][1..]);
    }
    if (maps.has($props, "background-color") and $props["background-color"] != "transparent") {
        $s.highlight = true;
    }
    if (maps.has($props, "font-size") and not strings.endsWith($props["font-size"], "%")) {
        # half-points: 1 pt is 25400 / 72 micrometres
        $s.size = (2 * odtLengthUm($props["font-size"]) * 144 + 25400) // 50800;
        if ($s.size < 1 or $s.size > 3276) {
            fail("a font size of " + quoted($props["font-size"]) + ", outside 1pt to 1638pt");
        }
        # half a point rounds up to the smallest size every format writes
        $s.size = math.max($s.size, 2);
    }
    def family as string init "";
    def fixedPitch as bool init false;
    if (maps.has($props, "font-name")) {
        def name as string init $props["font-name"];
        $family = $name;
        if (maps.has($ctx.fonts, $name)) {
            $family = $ctx.fonts[$name];
        }
        $fixedPitch = maps.has($ctx.fonts, "fixed/" + $name);
    } elseif (maps.has($props, "font-family")) {
        $family = odtUnquote($props["font-family"]);
    }
    $family = firstFont($family);
    if ($family != "") {
        def lower as string init strings.lower($family);
        $s.code = $fixedPitch or strings.contains($lower, " mono") or
            lists.contains(ODT_MONOSPACE, $lower);
        if (not ($s.code and $family == $ctx.codeFont)) {
            $s.font = $family;
        }
    }
    return $s;
}

/**
 * A length in micrometres.
 *
 * @param s {string} a length with its unit: cm, mm, in, pt, pc or px
 * @return {int} the length in micrometres, rounded
 * @throws {Error} kind "docs" for anything else, or a length past 1 km
 */
func odtLengthUm(s as string) {
    def t as string init strings.trim($s);
    def units as map of string to float init {
        "cm": 10000.0,
        "mm": 1000.0,
        "in": 25400.0,
        "pt": 25400.0 / 72.0,
        "pc": 25400.0 / 6.0,
        "px": 25400.0 / 96.0
    };
    if (len($t) > 2 and maps.has($units, $t[len($t) - 2..])) {
        def number as string init $t[..len($t) - 2];
        if (regex.matches('^-?[0-9]{0,12}\.?[0-9]{1,12}$', $number)) {
            def um as float init convert.toFloat($number) * $units[$t[len($t) - 2..]];
            if ($um > 1.0e9 or $um < -1.0e9) {
                fail("a length of " + quoted($s) + ", past 1 km");
            }
            return math.round($um);
        }
    }
    fail("bad length " + quoted($s));
}

/**
 * Micrometres as twips, rounded.
 *
 * @param um {int} the length in micrometres
 * @return {int} the length in twips
 */
func odtUmTwips(um as int) {
    return (2 * $um * 36 + 635) // 1270;
}

/**
 * Micrometres as pixels at 96 dpi, rounded.
 *
 * @param um {int} the length in micrometres
 * @return {int} the length in pixels
 */
func odtUmPx(um as int) {
    return (2 * $um * 12 + 3175) // 6350;
}

/**
 * Add the list styles of a styles container: each one's definition from its
 * first level.
 *
 * @param src {bytes} the part
 * @param container {Node} `office:styles` or `office:automatic-styles`
 * @param into {map of string to ListDef} the list styles so far
 * @return {map of string to ListDef} the list styles with these added
 * @throws {Error} kind "docs" for a start value that is not a number of 1 or more
 */
func odtListStyles(src as bytes, container as Node, into as map of string to ListDef) {
    def out as map of string to ListDef init $into;
    def formats as map of string to string init {
        "1": "decimal",
        "a": "lowerLetter",
        "A": "upperLetter",
        "i": "lowerRoman",
        "I": "upperRoman"
    };
    for (def s in childNodes($src, $container.openEnd, $container.innerEnd)) {
        if (localName($s.name) != "list-style") {
            continue;
        }
        def def1 as ListDef init bullets();
        for (def lvl in childNodes($src, $s.openEnd, $s.innerEnd)) {
            if (nodeAttr($src, $lvl, "level") != "1") {
                continue;
            }
            if (localName($lvl.name) == "list-level-style-number") {
                def fmt as string init nodeAttr($src, $lvl, "num-format");
                if ($fmt != "") {
                    def start as int init 1;
                    def raw as string init nodeAttr($src, $lvl, "start-value");
                    if ($raw != "") {
                        $start = odtListStart($raw);
                    }
                    def name as string init "decimal";
                    if (maps.has($formats, $fmt)) {
                        $name = $formats[$fmt];
                    }
                    $def1 = ListDef{ordered: true, start: $start, format: $name};
                }
            }
            break;
        }
        $out[nodeAttr($src, $s, "name")] = $def1;
    }
    return $out;
}

/**
 * The first number of a list.
 *
 * @param raw {string} the `text:start-value`
 * @return {int} the number
 * @throws {Error} kind "docs" for anything but 1 to `MAX_LIST_START`
 */
func odtListStart(raw as string) {
    def t as string init strings.trim($raw);
    if (not regex.matches('^[0-9]{1,10}$', $t) or convert.toInt($t) < 1 or
        convert.toInt($t) > MAX_LIST_START) {
        fail("bad text:start-value " + quoted($raw));
    }
    return convert.toInt($t);
}

/**
 * A count attribute: a whole number of 1 or more.
 *
 * @param raw {string} the attribute value
 * @param what {string} the attribute, for the message
 * @return {int} the count
 * @throws {Error} kind "docs" for anything else
 */
func odtCount(raw as string, what as string) {
    def t as string init strings.trim($raw);
    if (not regex.matches('^[0-9]{1,9}$', $t) or convert.toInt($t) < 1) {
        fail("bad " + $what + " " + quoted($raw));
    }
    return convert.toInt($t);
}

/**
 * Number the lists of a part: a list nested in another continues its list,
 * one with `text:continue-list` or `text:continue-numbering` continues the
 * list it names or the last one of its style, and any other starts a list.
 *
 * @param src {bytes} the part
 * @param nodes {list of Node} every `text:list`, in document order
 * @param styles {map of string to ListDef} the list styles
 * @param base {int} how many lists are numbered already
 * @return {list of int} offset and list number pairs, one per node
 */
func odtListIds(
    src as bytes,
    nodes as list of Node,
    styles as map of string to ListDef,
    base as int) {
    def out as list of int init [];
    def ends as list of int init [];
    def ids as list of int init [];
    def names as list of string init [];
    def byXmlId as map of string to int init {};
    def byStyle as map of string to int init {};
    def next as int init $base;
    for (def n in $nodes) {
        while (len($ends) > 0 and $ends[len($ends) - 1] <= $n.start) {
            $ends = $ends[..len($ends) - 1];
            $ids = $ids[..len($ids) - 1];
            $names = $names[..len($names) - 1];
        }
        def style as string init nodeAttr($src, $n, "style-name");
        def cont as string init nodeAttr($src, $n, "continue-list");
        def id as int init 0;
        if (len($ends) > 0 and ($style == "" or $style == $names[len($names) - 1])) {
            $id = $ids[len($ids) - 1];
            $style = $names[len($names) - 1];
        } elseif ($cont != "" and maps.has($byXmlId, $cont)) {
            $id = $byXmlId[$cont];
        } elseif (nodeAttr($src, $n, "continue-numbering") == "true" and
            maps.has($byStyle, $style)) {
            $id = $byStyle[$style];
        } else {
            $next = $next + 1;
            $id = $next;
        }
        def xmlId as string init nodeAttr($src, $n, "id");
        if ($xmlId != "") {
            $byXmlId[$xmlId] = $id;
        }
        $byStyle[$style] = $id;
        $out[] = $n.start;
        $out[] = $id;
        $ends[] = $n.end;
        $ids[] = $id;
        $names[] = $style;
    }
    return $out;
}

/**
 * Add the definitions of the lists `odtListIds` started.
 *
 * @param src {bytes} the part
 * @param nodes {list of Node} every `text:list`, in document order
 * @param scan {list of int} the offset and list number pairs
 * @param styles {map of string to ListDef} the list styles
 * @param defs {list of ListDef} the definitions so far
 * @return {list of ListDef} the definitions with the new lists added
 */
func odtListDefs(
    src as bytes,
    nodes as list of Node,
    scan as list of int,
    styles as map of string to ListDef,
    defs as list of ListDef) {
    def out as list of ListDef init $defs;
    for (def i in 0..len($nodes)) {
        if ($scan[2 * $i + 1] <= len($out)) {
            continue;
        }
        def style as string init nodeAttr($src, $nodes[$i], "style-name");
        if (maps.has($styles, $style)) {
            $out[] = $styles[$style];
        } else {
            $out[] = bullets();
        }
    }
    return $out;
}

/**
 * The inserted tracked ranges of the body: from each `text:change-start` of
 * an insertion to its `text:change-end`.
 *
 * @param src {bytes} the part
 * @param textNode {Node} the `office:text` element
 * @param regions {map of string to string} change id to its kind
 * @param skipFrom {int} the start of the change list, -1 for none
 * @param skipTo {int} the end of the change list
 * @return {list of int} start and end offsets in pairs, in document order
 * @throws {Error} kind "docs" for a mark of a change the list does not hold
 */
func odtInsertRanges(
    src as bytes,
    textNode as Node,
    regions as map of string to string,
    skipFrom as int,
    skipTo as int) {
    def out as list of int init [];
    def ends as map of string to int init {};
    for (def n in odtOutside(
        elementsNamed($src, $textNode.openEnd, $textNode.innerEnd, "text:change"),
        $skipFrom,
        $skipTo)) {
        odtCheckChange($src, $n, $regions);
    }
    for (def n in odtOutside(
        elementsNamed($src, $textNode.openEnd, $textNode.innerEnd, "text:change-end"),
        $skipFrom,
        $skipTo)) {
        odtCheckChange($src, $n, $regions);
        $ends[nodeAttr($src, $n, "change-id")] = $n.start;
    }
    for (def n in odtOutside(
        elementsNamed($src, $textNode.openEnd, $textNode.innerEnd, "text:change-start"),
        $skipFrom,
        $skipTo)) {
        odtCheckChange($src, $n, $regions);
        def id as string init nodeAttr($src, $n, "change-id");
        if ($regions[$id] == "insertion" and maps.has($ends, $id) and
            $ends[$id] > $n.end) {
            $out[] = $n.end;
            $out[] = $ends[$id];
        }
    }
    return $out;
}

/**
 * Refuse a change mark whose change the document does not hold.
 *
 * @param src {bytes} the part
 * @param node {Node} the mark
 * @param regions {map of string to string} change id to its kind
 * @throws {Error} kind "docs" for an id no `text:changed-region` has
 */
func odtCheckChange(src as bytes, node as Node, regions as map of string to string) {
    def id as string init nodeAttr($src, $node, "change-id");
    if (not maps.has($regions, $id)) {
        fail("a " + $node.name + " refers to change " + quoted($id) +
            ", which the document does not hold");
    }
}

/**
 * Whether an offset lies in an inserted tracked range.
 *
 * @param ranges {list of int} start and end offsets in pairs, in document order
 * @param at {int} the offset
 * @return {string} `"insert"` or `""`
 */
func odtChangeAt(ranges as list of int, at as int) {
    def lo as int init 0;
    def hi as int init len($ranges) // 2;
    # the last range starting at or before the offset
    while ($lo < $hi) {
        def mid as int init ($lo + $hi) // 2;
        if ($ranges[2 * $mid] <= $at) {
            $lo = $mid + 1;
        } else {
            $hi = $mid;
        }
    }
    if ($lo > 0 and $at < $ranges[2 * ($lo - 1) + 1]) {
        return "insert";
    }
    return "";
}

/**
 * What names a frame's picture: its reference and the size it is shown at, as
 * written (none when either side is missing).
 *
 * @param src {bytes} the part
 * @param frame {Node} the `draw:frame`
 * @param href {string} its image's reference
 * @return {string} the key
 */
func odtMediaKey(src as bytes, frame as Node, href as string) {
    def w as string init nodeAttr($src, $frame, "width");
    def h as string init nodeAttr($src, $frame, "height");
    if ($w == "" or $h == "") {
        return $href;
    }
    return $href + "\n" + $w + "\n" + $h;
}

/**
 * The pictures a part's frames refer to, added to those found so far. A
 * picture that is not a PNG, JPEG or GIF is recorded with no name and left
 * out.
 *
 * @param src {bytes} the part
 * @param parts {map of string to bytes} the package members
 * @param found {OdtMediaScan} the pictures so far
 * @return {OdtMediaScan} the pictures with this part's added
 * @throws {Error} kind "docs" for a reference to a member the package does
 *   not hold, or a malformed frame size
 */
func odtScanMedia(src as bytes, parts as map of string to bytes, found as OdtMediaScan) {
    def out as OdtMediaScan init $found;
    def taken as map of string to bool init {};
    def held as int init 0;
    for (def m in $out.media) {
        $taken[strings.lower($m.name)] = true;
        $held = $held + len($m.data);
    }
    for (def frame in elementsNamed($src, 0, len($src), "draw:frame")) {
        def image as Node init findChild(
            childNodes($src, $frame.openEnd, $frame.innerEnd),
            "image");
        if (not isNode($image)) {
            continue;
        }
        def href as string init nodeAttr($src, $image, "href");
        def key as string init odtMediaKey($src, $frame, $href);
        if ($href == "" or maps.has($out.names, $key) or strings.startsWith($href, "#") or
            regex.matches("^[A-Za-z][A-Za-z0-9+.-]*:", $href)) {
            continue;
        }
        # An IRI; one written without its escapes names the member as it is.
        def path as string init percentDecoded(strings.trimPrefix($href, "./"));
        if (not maps.has($parts, $path)) {
            $path = strings.trimPrefix($href, "./");
        }
        if (not maps.has($parts, $path)) {
            fail("a picture refers to " + quoted($href) + ", which the package does not hold");
        }
        def info as images.Info init images.Info{format: "", width: 0, height: 0};
        try {
            $info = images.info($parts[$path]);
        } catch (e) {
            if (isGeneric($e.kind)) {
                throw $e;
            }
        }
        def types as map of string to string init {
            "png": "image/png",
            "jpeg": "image/jpeg",
            "gif": "image/gif"
        };
        if (not maps.has($types, $info.format)) {
            $out.names[$key] = "";
            continue;
        }
        def w as int init $info.width;
        def h as int init $info.height;
        def rawW as string init nodeAttr($src, $frame, "width");
        def rawH as string init nodeAttr($src, $frame, "height");
        if ($rawW != "" and $rawH != "") {
            $w = odtUmPx(odtLengthUm($rawW));
            $h = odtUmPx(odtLengthUm($rawH));
        }
        # each side 1 to MAX_PICTURE_PX pixels, as every writer takes it
        $w = math.max(1, math.min($w, MAX_PICTURE_PX));
        $h = math.max(1, math.min($h, MAX_PICTURE_PX));
        # one media per size a picture is shown at; a frame without a size takes
        # the picture as it was first shown
        def shownAs as string init $path + "\n" + convert.toString($w) + "\n" +
            convert.toString($h);
        if (maps.has($out.shown, $shownAs)) {
            $out.names[$key] = $out.shown[$shownAs];
            continue;
        }
        if ($key == $href and maps.has($out.shown, $path)) {
            $out.names[$key] = $out.shown[$path];
            continue;
        }
        $held = countPictures($held, len($parts[$path]));
        def name as string init $path;
        def slash as int init strings.lastIndexOf($name, "/");
        if ($slash >= 0) {
            $name = $name[$slash + 1..];
        }
        # a plain file name: no backslash or control character, not empty, "." or ".."
        $name = regex.replace(CONTROL_CHARS, strings.replace($name, "\\", "_"), "_");
        if ($name == "" or $name == "." or $name == "..") {
            $name = "picture";
        }
        def plainName as string init $name;
        def n as int init len($out.media) + 1;
        while (maps.has($taken, strings.lower($name))) {
            $name = convert.toString($n) + "-" + $plainName;
            $n = $n + 1;
        }
        $taken[strings.lower($name)] = true;
        $out.media[] = Media{
            name: $name,
            contentType: $types[$info.format],
            data: $parts[$path],
            width: $w,
            height: $h
        };
        $out.names[$key] = $name;
        $out.shown[$shownAs] = $name;
        if (not maps.has($out.shown, $path)) {
            $out.shown[$path] = $name;
        }
    }
    return $out;
}

/**
 * Refuse a document whose text passes `MAX_TEXT`.
 *
 * @throws {Error} kind "limit", always
 */
func odtTextLimit() {
    failLimit("more than " + convert.toString(MAX_TEXT) + " characters of text");
}

/**
 * The plain text of every paragraph inside an element, in order, through
 * lists, sections and tables.
 *
 * @param src {bytes} the part
 * @param node {Node} the element
 * @param depth {int} nesting depth
 * @param room {int} how many characters the text may still take
 * @return {list of string} one string per paragraph
 * @throws {Error} kind "limit" past `room` characters or `MAX_NESTING`
 */
func odtFlatParagraphs(src as bytes, node as Node, depth as int, room as int) {
    checkDepth($depth, "an element");
    def out as list of string init [];
    def size as int init 0;
    for (def c in childNodes($src, $node.openEnd, $node.innerEnd)) {
        def tag as string init localName($c.name);
        if ($tag == "p" or $tag == "h") {
            def t as string init strings.trim(odtFlatText($src, $c, $depth + 1, $room - $size));
            $size = $size + len($t);
            $out[] = $t;
        } elseif ($tag == "list" or $tag == "list-item" or $tag == "list-header" or $tag ==
            "section" or
            $tag == "table" or $tag == "table-row" or $tag == "table-cell" or $tag ==
            "table-header-rows" or
            $tag == "table-rows") {
            for (def s in odtFlatParagraphs($src, $c, $depth + 1, $room - $size)) {
                $size = $size + len($s);
                $out[] = $s;
            }
        }
        if ($size > $room) {
            odtTextLimit();
        }
    }
    return $out;
}

/**
 * The text of a paragraph or an element inside one, spaces collapsed, notes
 * and comments left out.
 *
 * @param src {bytes} the part
 * @param node {Node} the element
 * @param depth {int} nesting depth
 * @param room {int} how many characters the text may still take
 * @return {string} the text
 * @throws {Error} kind "limit" past `room` characters or `MAX_NESTING`
 */
func odtFlatText(src as bytes, node as Node, depth as int, room as int) {
    checkDepth($depth, "an element");
    def parts as list of string init [];
    def size as int init 0;
    def at as int init $node.openEnd;
    def c as Node init nextChild($src, $at, $node.innerEnd);
    while (isNode($c)) {
        def part as string init odtChars($src, $at, $c.start, false);
        def tag as string init localName($c.name);
        if ($tag == "s") {
            $part = $part + odtSpaceCount($src, $c);
        } elseif ($tag == "tab") {
            $part = $part + "\t";
        } elseif ($tag == "line-break") {
            $part = $part + "\n";
        } elseif ($tag != "note" and $tag != "annotation" and
            not ($tag == "hidden-text" and nodeAttr($src, $c, "is-hidden") == "true") and
            not strings.startsWith($c.name, "draw:")) {
            $part = $part + odtFlatText($src, $c, $depth + 1, $room - $size);
        }
        $size = $size + len($part);
        if ($size > $room) {
            odtTextLimit();
        }
        $parts[] = $part;
        $at = $c.end;
        $c = nextChild($src, $at, $node.innerEnd);
    }
    $parts[] = odtChars($src, $at, $node.innerEnd, false);
    return strings.join($parts, "");
}

/**
 * Character data between two offsets, entities resolved and white space
 * collapsed as ODF does: a run of white space is one space, dropped when it
 * follows a space already written. CDATA sections count as text; comments and
 * processing instructions are dropped.
 *
 * @param src {bytes} the part
 * @param from {int} the first offset
 * @param limit {int} the offset to stop at
 * @param space {bool} whether what precedes ends with a collapsible space (or
 *   starts the paragraph)
 * @return {string} the text
 */
func odtChars(src as bytes, from as int, limit as int, space as bool) {
    if ($limit <= $from) {
        return "";
    }
    def t as string init charData($src, $from, $limit);
    if (regex.matches('[\t\r\n]|  ', $t)) {
        $t = regex.replace('[ \t\r\n]+', $t, " ");
    }
    if ($space and strings.startsWith($t, " ")) {
        return $t[1..];
    }
    return $t;
}

/**
 * The spaces a `text:s` stands for.
 *
 * @param src {bytes} the part
 * @param node {Node} the `text:s` element
 * @return {string} the spaces
 * @throws {Error} kind "docs" for a bad count; kind "limit" past `ODT_MAX_SPACES`
 */
func odtSpaceCount(src as bytes, node as Node) {
    def raw as string init nodeAttr($src, $node, "c");
    if ($raw == "") {
        return " ";
    }
    def n as int init odtCount($raw, "text:c");
    if ($n > ODT_MAX_SPACES) {
        failLimit("a text:s of " + convert.toString($n) + " spaces, past " +
            convert.toString(ODT_MAX_SPACES));
    }
    return strings.replicate(" ", $n);
}

/**
 * An empty accumulator for a walk.
 *
 * @param used {OdtUse} what the document has used so far
 * @param tables {int} how many tables the blocks are in
 * @return {OdtBlocksOut} no blocks, that use
 */
func odtFresh(used as OdtUse, tables as int) {
    return OdtBlocksOut{blocks: [], used: $used, tables: $tables, reach: -1, spans: []};
}

/**
 * Read the block-level children of an element into an accumulator:
 * paragraphs, headings, lists, tables, and the content of sections and
 * indexes.
 *
 * The accumulator is passed in and handed back, so each block is appended
 * once where it ends up instead of being copied out of every level of lists
 * and sections it sits in.
 *
 * @param src {bytes} the part
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @param ctx {OdtReadContext} the read context
 * @param depth {int} how deep they are in lists and sections, 0 in the body alone
 * @param listId {int} the list these blocks are items of, 0 for none
 * @param level {int} their list level
 * @param acc {OdtBlocksOut} the blocks so far
 * @return {OdtBlocksOut} the blocks with these appended
 * @throws {Error} kind "docs" for text between the blocks; kind "limit" past
 *   a cap
 */
func odtReadBlocks(
    src as bytes,
    from as int,
    limit as int,
    ctx as OdtReadContext,
    depth as int,
    listId as int,
    level as int,
    acc as OdtBlocksOut) {
    checkDepth($depth, "a list, section or table");
    def c as Node init nextElement($src, $from, $limit);
    while (isNode($c)) {
        def tag as string init localName($c.name);
        if ($tag == "p" or $tag == "h") {
            $acc = odtReadParagraph($src, $c, $ctx, $listId, $level, $acc);
        } elseif ($tag == "list") {
            if ($listId > 0) {
                $acc = odtReadList(
                    $src,
                    $c,
                    $ctx,
                    $depth + 1,
                    math.min($level + 1, 8),
                    $listId,
                    $acc);
            } else {
                $acc = odtReadList($src, $c, $ctx, $depth + 1, 0, 0, $acc);
            }
        } elseif ($tag == "table") {
            $acc = odtReadTable($src, $c, $ctx, $acc);
        } elseif ($tag == "table-of-content" and $depth == 0 and $listId == 0) {
            $acc = odtReadContents($src, $c, $acc);
        } elseif ($tag == "section" and odtSectionHidden($src, $c)) {
            $acc.used.hidden = true;
        } elseif ($tag == "section" or $tag == "index-body" or $tag == "index-title" or
            $tag == "table-of-content" or $tag == "illustration-index" or $tag == "table-index" or
            $tag == "object-index" or $tag == "user-index" or $tag == "alphabetical-index" or
            $tag == "bibliography" or $tag == "numbered-paragraph") {
            $acc = odtReadBlocks(
                $src,
                $c.openEnd,
                $c.innerEnd,
                $ctx,
                $depth + 1,
                $listId,
                $level,
                $acc);
        } elseif ($tag == "change") {
            # a deleted paragraph between paragraphs
            def gone as Inline init odtDeleted($src, $c, $ctx);
            if ($gone.kind != "") {
                $acc.used = odtCharge($acc.used, 1, 0, len($gone.text));
                $acc.blocks[] = paragraph([$gone]);
            }
        }
        $c = nextElement($src, $c.end, $limit);
    }
    return $acc;
}

/**
 * Whether a section is hidden: always (`text:display="none"`), or by a
 * condition that held when the file was written (`text:is-hidden`).
 *
 * @param src {bytes} the part
 * @param node {Node} the `text:section` element
 * @return {bool} whether it is hidden
 */
func odtSectionHidden(src as bytes, node as Node) {
    def display as string init nodeAttr($src, $node, "display");
    return $display == "none" or
        ($display == "condition" and nodeAttr($src, $node, "is-hidden") == "true");
}

/**
 * Read a table of contents in the body as one `"toc"` block: its depth from
 * the source's `text:outline-level` (3 without one, at most 6), its title the
 * text of the body's `text:index-title`. The entries are left out: they are
 * the document's headings, which a writer lists again.
 *
 * @param src {bytes} the part
 * @param node {Node} the `text:table-of-content` element
 * @param acc {OdtBlocksOut} the blocks so far
 * @return {OdtBlocksOut} the blocks with the contents appended
 * @throws {Error} kind "limit" past a cap
 */
func odtReadContents(src as bytes, node as Node, acc as OdtBlocksOut) {
    def depth as int init 3;
    def title as string init "";
    for (def c in childNodes($src, $node.openEnd, $node.innerEnd)) {
        def tag as string init localName($c.name);
        if ($tag == "table-of-content-source") {
            def raw as string init nodeAttr($src, $c, "text:outline-level");
            if (regex.matches('^[1-9][0-9]?$', $raw)) {
                $depth = math.min(convert.toInt($raw), 6);
            }
        } elseif ($tag == "index-body") {
            for (def b in childNodes($src, $c.openEnd, $c.innerEnd)) {
                if (localName($b.name) == "index-title") {
                    $title = strings.trim(strings.join(
                        odtFlatParagraphs($src, $b, 1, MAX_TEXT - $acc.used.text),
                        " "));
                }
            }
        }
    }
    $acc.used = odtCharge($acc.used, 1, 0, len($title));
    $acc.blocks[] = contents($depth, $title);
    return $acc;
}

/**
 * Read a list: its items' blocks, at a level.
 *
 * @param src {bytes} the part
 * @param node {Node} the `text:list` element
 * @param ctx {OdtReadContext} the read context
 * @param depth {int} nesting depth
 * @param level {int} the level of its items
 * @param inherited {int} the list it continues when nested in an item, else 0
 * @param acc {OdtBlocksOut} the blocks so far
 * @return {OdtBlocksOut} the blocks with the items' appended
 */
func odtReadList(
    src as bytes,
    node as Node,
    ctx as OdtReadContext,
    depth as int,
    level as int,
    inherited as int,
    acc as OdtBlocksOut) {
    def id as int init $inherited;
    if ($id == 0 and maps.has($ctx.lists, $node.start)) {
        $id = $ctx.lists[$node.start];
    }
    def item as Node init nextElement($src, $node.openEnd, $node.innerEnd);
    while (isNode($item)) {
        def tag as string init localName($item.name);
        if ($tag == "list-item" or $tag == "list-header") {
            $acc = odtReadBlocks(
                $src,
                $item.openEnd,
                $item.innerEnd,
                $ctx,
                $depth + 1,
                $id,
                $level,
                $acc);
        }
        $item = nextElement($src, $item.end, $node.innerEnd);
    }
    return $acc;
}

/**
 * Read a paragraph or heading: a page break before or after it when its
 * style asks for one, and the paragraph unless it is an empty body paragraph
 * that only carries the break. A paragraph hidden as a whole is left out.
 *
 * @param src {bytes} the part
 * @param node {Node} the `text:p` or `text:h` element
 * @param ctx {OdtReadContext} the read context
 * @param listId {int} the list it is an item of, 0 for none
 * @param level {int} its list level
 * @param acc {OdtBlocksOut} the blocks so far
 * @return {OdtBlocksOut} the blocks with this one's appended
 */
func odtReadParagraph(
    src as bytes,
    node as Node,
    ctx as OdtReadContext,
    listId as int,
    level as int,
    acc as OdtBlocksOut) {
    def styleName as string init nodeAttr($src, $node, "style-name");
    def info as OdtPara init OdtPara{
        role: "",
        level: 0,
        align: "",
        breakBefore: false,
        breakAfter: false,
        props: {}
    };
    if (maps.has($ctx.paras, $styleName)) {
        $info = $ctx.paras[$styleName];
    }
    def read as OdtInlinesOut init odtReadInlines($src, $node, $ctx, $info.props, $acc.used);
    $acc.used = $read.used;
    if ($read.hidden) {
        return $acc;
    }
    def b as Block init paragraph($read.inlines);
    $b.align = $info.align;
    if (localName($node.name) == "h" and $info.role != "title" and $info.role != "subtitle") {
        def raw as string init nodeAttr($src, $node, "outline-level");
        def outline as int init $info.level;
        if ($raw != "") {
            $outline = odtCount($raw, "text:outline-level");
        }
        $b.style = "heading";
        $b.level = math.max(1, math.min($outline, 6));
    } elseif ($info.role == "heading") {
        $b.style = "heading";
        $b.level = math.max(1, $info.level);
    } elseif ($info.role == "code") {
        $b.style = "code";
        $b.inlines = odtCodeText($b.inlines);
    } else {
        $b.style = $info.role;
    }
    if ($listId > 0) {
        $b.listId = $listId;
        $b.listLevel = $level;
    }
    def keep as bool init not ($info.breakBefore and len($b.inlines) == 0 and $b.style == "");
    def count as int init 0;
    if ($info.breakBefore) {
        $count = $count + 1;
    }
    if ($keep) {
        $count = $count + 1;
    }
    if ($info.breakAfter) {
        $count = $count + 1;
    }
    $acc.used = odtCharge($acc.used, $count, 0, 0);
    if ($info.breakBefore) {
        $acc.blocks[] = pageBreak();
    }
    if ($keep) {
        $acc.blocks[] = $b;
    }
    if ($info.breakAfter) {
        $acc.blocks[] = pageBreak();
    }
    return $acc;
}

/**
 * A code paragraph's inlines with its tabs and line breaks as `\t` and `\n`
 * in the text, as `fromDoctree` writes a code block.
 *
 * @param inlines {list of Inline} the inlines as read
 * @return {list of Inline} the inlines, neighbouring text of one formatting joined
 */
func odtCodeText(inlines as list of Inline) {
    def out as list of Inline init [];
    def run as list of string init [];
    for (def x in $inlines) {
        if ($x.kind == "tab" or $x.kind == "break") {
            $x.text = "\t";
            if ($x.kind == "break") {
                $x.text = "\n";
            }
            $x.kind = "text";
        }
        def last as int init len($out) - 1;
        if ($x.kind == "text" and $last >= 0 and $out[$last].kind == "text" and $out[$last].style ==
            $x.style and
            $out[$last].link == $x.link and $out[$last].change == $x.change) {
            $run[] = $x.text;
        } else {
            if (len($run) > 0) {
                $out = odtJoinRun($out, $run);
                $run = [];
            }
            $out[] = $x;
        }
    }
    if (len($run) > 0) {
        $out = odtJoinRun($out, $run);
    }
    return $out;
}

/**
 * The inlines of a paragraph, walked in document order with an explicit stack
 * of open spans and links, so the white space state crosses span boundaries.
 * Hidden text is left out.
 *
 * @param src {bytes} the part
 * @param p {Node} the paragraph element
 * @param ctx {OdtReadContext} the read context
 * @param base {map of string to string} the paragraph style's direct text properties
 * @param used {OdtUse} what the document has used so far
 * @return {OdtInlinesOut} the inlines, and the use after them
 * @throws {Error} kind "limit" past `MAX_INLINES`, `MAX_DOC_INLINES`,
 *   `MAX_TEXT` or `MAX_NESTING`
 */
func odtReadInlines(
    src as bytes,
    p as Node,
    ctx as OdtReadContext,
    base as map of string to string,
    used as OdtUse) {
    def out as list of Inline init [];
    # text merged into the last inline, joined once instead of grown piece by piece
    def run as list of string init [];
    def stack as list of OdtOpen init [
        OdtOpen{
            limit: $p.innerEnd,
            end: $p.end,
            props: $base,
            style: odtRunOf($base, $ctx),
            link: "",
            hidden: odtNotShown($base)
        }
    ];
    # the stack is popped by moving top, not by slicing a copy of it
    def top as int init 0;
    def chars as int init $used.text;
    def tracked as bool init len($ctx.inserts) > 0;
    def dropped as bool init $used.hidden;
    # the paragraph is hidden as a whole
    def whole as bool init false;
    def space as bool init true;
    def at as int init $p.openEnd;
    while ($top >= 0) {
        if (len($out) > MAX_INLINES) {
            failLimit("a paragraph of more than " + convert.toString(MAX_INLINES) + " inlines");
        }
        if ($used.inlines + len($out) > MAX_DOC_INLINES) {
            failLimit("more than " + convert.toString(MAX_DOC_INLINES) + " inlines");
        }
        def limit as int init $stack[$top].limit;
        def c as Node init nextChild($src, $at, $limit);
        def stop as int init $limit;
        if (isNode($c)) {
            $stop = $c.start;
        }
        if ($stop > $at and not $stack[$top].hidden) {
            def t as string init odtChars($src, $at, $stop, $space);
            if ($t != "") {
                $chars = $chars + len($t);
                if ($chars > MAX_TEXT) {
                    odtTextLimit();
                }
                $space = strings.endsWith($t, " ");
                def change as string init "";
                if ($tracked) {
                    $change = odtChangeAt($ctx.inserts, $at);
                }
                def last as int init len($out) - 1;
                if ($last >= 0 and $out[$last].kind == "text" and $out[$last].change == $change and
                    $out[$last].link == $stack[$top].link and
                    $out[$last].style == $stack[$top].style) {
                    $run[] = $t;
                } else {
                    def x as Inline init text($t);
                    $x.style = $stack[$top].style;
                    $x.link = $stack[$top].link;
                    $x.change = $change;
                    if (len($run) > 0) {
                        $out = odtJoinRun($out, $run);
                        $run = [];
                    }
                    $out[] = $x;
                }
            }
        }
        if (not isNode($c)) {
            $at = $stack[$top].end;
            $top = $top - 1;
            continue;
        }
        $at = $c.end;
        if ($stack[$top].hidden) {
            $dropped = true;
            def inner as string init localName($c.name);
            # a span inside may show its text again
            if ($inner != "span" and $inner != "a") {
                continue;
            }
        }
        if ($c.name == "text:span" or $c.name == "text:a") {
            # the common container first; its text is read in place
            checkDepth($top + 1, "an inline element");
            def frame as OdtOpen init OdtOpen{
                limit: $c.innerEnd,
                end: $c.end,
                props: $stack[$top].props,
                style: $stack[$top].style,
                link: $stack[$top].link,
                hidden: $stack[$top].hidden
            };
            if ($c.name == "text:a") {
                $frame.link = odtLink(nodeAttr($src, $c, "href"));
            } else {
                def name as string init nodeAttr($src, $c, "style-name");
                if (maps.has($ctx.texts, $name) and len($ctx.texts[$name]) > 0) {
                    if (len($frame.props) == 0) {
                        $frame.props = $ctx.texts[$name];
                        $frame.style = $ctx.runs[$name];
                    } else {
                        $frame.props = odtMergeProps($frame.props, $ctx.texts[$name]);
                        $frame.style = odtRunOf($frame.props, $ctx);
                    }
                    $frame.hidden = odtNotShown($frame.props);
                }
            }
            $top = $top + 1;
            if ($top >= len($stack)) {
                $stack[] = $frame;
            } else {
                $stack[$top] = $frame;
            }
            $at = $c.openEnd;
            continue;
        }
        def tag as string init localName($c.name);
        if (($tag == "hidden-text" or $tag == "hidden-paragraph") and
            nodeAttr($src, $c, "is-hidden") == "true") {
            $dropped = true;
            if ($tag == "hidden-paragraph") {
                $whole = true;
                $out = [];
                $run = [];
                break;
            }
            continue;
        }
        if ($tag == "s") {
            def spaces as string init odtSpaceCount($src, $c);
            $chars = $chars + len($spaces);
            if ($chars > MAX_TEXT) {
                odtTextLimit();
            }
            def change as string init "";
            if ($tracked) {
                $change = odtChangeAt($ctx.inserts, $c.start);
            }
            def last as int init len($out) - 1;
            if ($last >= 0 and $out[$last].kind == "text" and $out[$last].change == $change and
                $out[$last].link == $stack[$top].link and
                $out[$last].style == $stack[$top].style) {
                $run[] = $spaces;
            } else {
                def x as Inline init text($spaces);
                $x.style = $stack[$top].style;
                $x.link = $stack[$top].link;
                $x.change = $change;
                if (len($run) > 0) {
                    $out = odtJoinRun($out, $run);
                    $run = [];
                }
                $out[] = $x;
            }
        } elseif ($tag == "tab" or $tag == "line-break") {
            def x as Inline init tab();
            if ($tag == "line-break") {
                $x = lineBreak();
            }
            $x.style = $stack[$top].style;
            $x.link = $stack[$top].link;
            if ($tracked) {
                $x.change = odtChangeAt($ctx.inserts, $c.start);
            }
            if (len($run) > 0) {
                $out = odtJoinRun($out, $run);
                $run = [];
            }
            $out[] = $x;
            $chars = $chars + 1;
            $space = false;
        } elseif ($tag == "note") {
            if (maps.has($ctx.notes, $c.start)) {
                if (len($run) > 0) {
                    $out = odtJoinRun($out, $run);
                    $run = [];
                }
                $out[] = noteRef($ctx.notes[$c.start]);
            } else {
                # a note inside a note: its text, where it stands
                def body as Node init findChild(
                    childNodes($src, $c.openEnd, $c.innerEnd),
                    "note-body");
                if (isNode($body)) {
                    def t as string init strings.join(
                        odtFlatParagraphs($src, $body, $top + 1, MAX_TEXT - $chars),
                        " ");
                    if ($t != "") {
                        $chars = $chars + len($t);
                        def x as Inline init text($t);
                        $x.style = $stack[$top].style;
                        $x.link = $stack[$top].link;
                        if (len($run) > 0) {
                            $out = odtJoinRun($out, $run);
                            $run = [];
                        }
                        $out[] = $x;
                        $space = strings.endsWith($t, " ");
                    }
                }
            }
        } elseif ($tag == "annotation") {
            if (maps.has($ctx.comments, $c.start)) {
                def x as Inline init inlineOf("comment");
                $x.note = $ctx.comments[$c.start];
                if (len($run) > 0) {
                    $out = odtJoinRun($out, $run);
                    $run = [];
                }
                $out[] = $x;
            }
        } elseif ($tag == "change") {
            def gone as Inline init odtDeleted($src, $c, $ctx);
            if ($gone.kind != "") {
                $chars = $chars + len($gone.text);
                if ($chars > MAX_TEXT) {
                    odtTextLimit();
                }
                if (len($run) > 0) {
                    $out = odtJoinRun($out, $run);
                    $run = [];
                }
                $out[] = $gone;
            }
        } elseif ($tag == "frame") {
            def kids as list of Node init childNodes($src, $c.openEnd, $c.innerEnd);
            def img as Node init findChild($kids, "image");
            def box as Node init findChild($kids, "text-box");
            if (isNode($img)) {
                def href as string init nodeAttr($src, $img, "href");
                def key as string init odtMediaKey($src, $c, $href);
                if (maps.has($ctx.media, $key) and $ctx.media[$key] != "") {
                    def alt as string init childText($src, $kids, "desc");
                    if ($alt == "") {
                        $alt = childText($src, $kids, "title");
                    }
                    def x as Inline init image($ctx.media[$key], $alt);
                    $x.link = $stack[$top].link;
                    if (len($run) > 0) {
                        $out = odtJoinRun($out, $run);
                        $run = [];
                    }
                    $out[] = $x;
                }
            } elseif (isNode($box)) {
                checkDepth($top + 1, "an inline element");
                def frame as OdtOpen init OdtOpen{
                    limit: $box.innerEnd,
                    end: $c.end,
                    props: $stack[$top].props,
                    style: $stack[$top].style,
                    link: $stack[$top].link,
                    hidden: $stack[$top].hidden
                };
                $top = $top + 1;
                if ($top >= len($stack)) {
                    $stack[] = $frame;
                } else {
                    $stack[$top] = $frame;
                }
                $at = $box.openEnd;
            }
        } elseif (not odtSkipInline($c.name, $tag)) {
            # span, link, field: a container whose text is read in place
            checkDepth($top + 1, "an inline element");
            def frame as OdtOpen init OdtOpen{
                limit: $c.innerEnd,
                end: $c.end,
                props: $stack[$top].props,
                style: $stack[$top].style,
                link: $stack[$top].link,
                hidden: $stack[$top].hidden
            };
            if ($tag == "span") {
                def name as string init nodeAttr($src, $c, "style-name");
                if (maps.has($ctx.texts, $name) and len($ctx.texts[$name]) > 0) {
                    $frame.props = odtMergeProps($frame.props, $ctx.texts[$name]);
                    $frame.style = odtRunOf($frame.props, $ctx);
                    $frame.hidden = odtNotShown($frame.props);
                }
            } elseif ($tag == "a") {
                $frame.link = odtLink(nodeAttr($src, $c, "href"));
            }
            $top = $top + 1;
            if ($top >= len($stack)) {
                $stack[] = $frame;
            } else {
                $stack[$top] = $frame;
            }
            $at = $c.openEnd;
        }
    }
    if (len($run) > 0) {
        $out = odtJoinRun($out, $run);
    }
    return OdtInlinesOut{
        inlines: $out,
        used: OdtUse{
            blocks: $used.blocks,
            cells: $used.cells,
            text: $chars,
            inlines: $used.inlines + len($out),
            hidden: $dropped
        },
        hidden: $whole or (len($out) == 0 and odtNotShown($base))
    };
}

/**
 * A link target as the model holds it: a bookmark name loses any double
 * quote, which no format can write in one.
 *
 * @param href {string} the `xlink:href`
 * @return {string} the link
 */
func odtLink(href as string) {
    if (strings.startsWith($href, "#")) {
        return strings.replace($href, "\"", "");
    }
    return $href;
}

/**
 * The inlines with pieces of text added to the last one's.
 *
 * @param inlines {list of Inline} the inlines, the last a text inline
 * @param run {list of string} the pieces, in order
 * @return {list of Inline} the inlines with the pieces joined on
 */
func odtJoinRun(inlines as list of Inline, run as list of string) {
    def last as int init len($inlines) - 1;
    $inlines[$last].text = $inlines[$last].text + strings.join($run, "");
    return $inlines;
}

/**
 * Whether an element inside a paragraph is passed over: markers (bookmarks,
 * reference and index marks, change boundaries, soft page breaks, comment
 * ends) and drawing shapes.
 *
 * @param name {string} the tag as written
 * @param tag {string} its local name
 * @return {bool} whether to skip it
 */
func odtSkipInline(name as string, tag as string) {
    if ($name != "draw:a" and
        (strings.startsWith($name, "draw:") or strings.startsWith($name, "office:"))) {
        return true;
    }
    return $tag == "soft-page-break" or $tag == "bookmark" or $tag == "bookmark-start" or
        $tag == "bookmark-end" or $tag == "change-start" or $tag == "change-end" or
        $tag == "reference-mark" or $tag == "reference-mark-start" or $tag ==
        "reference-mark-end" or
        strings.endsWith($tag, "-mark") or strings.endsWith($tag, "-mark-start") or
        strings.endsWith($tag, "-mark-end");
}

/**
 * The deleted text a `text:change` marks, as a deleted inline.
 *
 * @param src {bytes} the part
 * @param node {Node} the `text:change` element
 * @param ctx {OdtReadContext} the read context
 * @return {Inline} a `"text"` inline with change `"delete"`, or one of kind `""` when the change is
 *   not a deletion
 */
func odtDeleted(src as bytes, node as Node, ctx as OdtReadContext) {
    def id as string init nodeAttr($src, $node, "change-id");
    if (not maps.has($ctx.deletes, $id)) {
        return inlineOf("");
    }
    def x as Inline init text($ctx.deletes[$id]);
    $x.change = "delete";
    return $x;
}

/**
 * Read a table into an accumulator: its rows, the leading
 * `table:table-header-rows` as header rows; covered cells are left out.
 *
 * The table block is appended first and its rows are appended to it in
 * place, so a long table is never copied whole. A table with no row is left
 * out. The rows are normalised to what every writer accepts: a row with no
 * cell that no span from above covers gets one empty cell, and a row span
 * that runs past the last row is cut to end there.
 *
 * @param src {bytes} the part
 * @param node {Node} the `table:table` element
 * @param ctx {OdtReadContext} the read context
 * @param acc {OdtBlocksOut} the blocks so far
 * @return {OdtBlocksOut} the blocks with the table appended
 * @throws {Error} kind "docs" for a bad span or repeat; kind "limit" past a cap
 */
func odtReadTable(src as bytes, node as Node, ctx as OdtReadContext, acc as OdtBlocksOut) {
    checkDepth($acc.tables + 1, "a table");
    # a row of a nested table only stands inside a row of this one, so no row
    # element at all means no row
    def prefix as string init $node.name[..len($node.name) - len(localName($node.name))];
    if (openTagAt($src, probeOf("<" + $prefix + "table-row"), $node.openEnd, $node.innerEnd) < 0) {
        return $acc;
    }
    $acc.used = odtCharge($acc.used, 1, 0, 0);
    def idx as int init len($acc.blocks);
    $acc.blocks[] = table([], 0);
    $acc.reach = -1;
    $acc.spans = [];
    def columns as int init 0;
    def c as Node init nextElement($src, $node.openEnd, $node.innerEnd);
    while (isNode($c)) {
        def tag as string init localName($c.name);
        if ($tag == "table-row") {
            $acc = odtReadRow($src, $c, $ctx, $idx, $acc);
        } elseif ($tag == "table-header-rows" or $tag == "table-rows" or
            $tag == "table-row-group") {
            def before as int init len($acc.blocks[$idx].rows);
            $acc = odtReadRows($src, $c, $ctx, 0, $idx, $acc);
            if ($tag == "table-header-rows" and $before == 0) {
                $acc.blocks[$idx].headerRows = len($acc.blocks[$idx].rows);
            }
        } elseif ($tag == "table-column" or $tag == "table-columns" or $tag ==
            "table-header-columns" or
            $tag == "table-column-group") {
            $columns = $columns + odtColumnCount($src, $c, 0);
            if ($columns > MAX_CELLS) {
                failLimit("a table of more than " + convert.toString(MAX_CELLS) + " columns");
            }
        }
        $c = nextElement($src, $c.end, $node.innerEnd);
    }
    # a row span past the last row ends there
    def rows as int init len($acc.blocks[$idx].rows);
    for (def i as int init 0; $i < len($acc.spans); $i = $i + 2) {
        def ri as int init $acc.spans[$i];
        def ci as int init $acc.spans[$i + 1];
        if ($acc.blocks[$idx].rows[$ri].cells[$ci].rowspan > $rows - $ri) {
            $acc.blocks[$idx].rows[$ri].cells[$ci].rowspan = $rows - $ri;
        }
    }
    $acc.spans = [];
    $acc.reach = -1;
    return $acc;
}

/**
 * How many columns a column declaration or group stands for, repeats counted.
 *
 * @param src {bytes} the part
 * @param node {Node} a `table:table-column`, or a group of them
 * @param groups {int} how deep the column groups nest
 * @return {int} the columns
 * @throws {Error} kind "docs" for a bad repeat; kind "limit" past `MAX_CELLS`
 *   columns or `MAX_NESTING` groups
 */
func odtColumnCount(src as bytes, node as Node, groups as int) {
    checkDepth($groups, "a table column group");
    if (localName($node.name) == "table-column") {
        def raw as string init nodeAttr($src, $node, "number-columns-repeated");
        if ($raw == "") {
            return 1;
        }
        return odtCount($raw, "table:number-columns-repeated");
    }
    def n as int init 0;
    for (def c in elementNodes($src, $node.openEnd, $node.innerEnd)) {
        def tag as string init localName($c.name);
        if ($tag == "table-column" or $tag == "table-columns" or $tag == "table-header-columns" or
            $tag == "table-column-group") {
            $n = $n + odtColumnCount($src, $c, $groups + 1);
            if ($n > MAX_CELLS) {
                failLimit("a table of more than " + convert.toString(MAX_CELLS) + " columns");
            }
        }
    }
    return $n;
}

/**
 * The rows of a row group, nested groups included.
 *
 * @param src {bytes} the part
 * @param node {Node} the group element
 * @param ctx {OdtReadContext} the read context
 * @param groups {int} how deep the row groups nest
 * @param idx {int} the table's index in `acc.blocks`
 * @param acc {OdtBlocksOut} the blocks so far, the table among them
 * @return {OdtBlocksOut} the blocks with the rows appended to the table
 */
func odtReadRows(
    src as bytes,
    node as Node,
    ctx as OdtReadContext,
    groups as int,
    idx as int,
    acc as OdtBlocksOut) {
    checkDepth($groups, "a table row group");
    def c as Node init nextElement($src, $node.openEnd, $node.innerEnd);
    while (isNode($c)) {
        def tag as string init localName($c.name);
        if ($tag == "table-row") {
            $acc = odtReadRow($src, $c, $ctx, $idx, $acc);
        } elseif ($tag == "table-header-rows" or $tag == "table-rows" or
            $tag == "table-row-group") {
            $acc = odtReadRows($src, $c, $ctx, $groups + 1, $idx, $acc);
        }
        $c = nextElement($src, $c.end, $node.innerEnd);
    }
    return $acc;
}

/**
 * One row, repeated as `table:number-rows-repeated` says, appended to its
 * table.
 *
 * A repeated cell or row is read once and charged for every copy before the
 * copies are made, so a few bytes asking for a million rows of a thousand
 * cells are refused instead of built. A cell counts its spanned area.
 *
 * @param src {bytes} the part
 * @param node {Node} the `table:table-row` element
 * @param ctx {OdtReadContext} the read context
 * @param idx {int} the table's index in `acc.blocks`
 * @param acc {OdtBlocksOut} the blocks so far, the table among them
 * @return {OdtBlocksOut} the blocks with the row appended to the table
 * @throws {Error} kind "docs" for a bad span or repeat; kind "limit" past
 *   `MAX_SPAN`, `ODT_MAX_CELLS` cells in a row, or `MAX_CELLS`, `MAX_BLOCKS`,
 *   `MAX_DOC_INLINES` or `MAX_TEXT` in the document
 */
func odtReadRow(
    src as bytes,
    node as Node,
    ctx as OdtReadContext,
    idx as int,
    acc as OdtBlocksOut) {
    def times as int init 1;
    def raw as string init nodeAttr($src, $node, "number-rows-repeated");
    if ($raw != "") {
        $times = odtCount($raw, "table:number-rows-repeated");
    }
    def start as OdtUse init $acc.used;
    def cells as list of Cell init [];
    # cell index and row span of each cell spanning rows, in pairs
    def tall as list of int init [];
    def c as Node init nextElement($src, $node.openEnd, $node.innerEnd);
    while (isNode($c)) {
        if (localName($c.name) == "table-cell") {
            # the attributes first: a bad span or repeat is refused before the
            # content is read
            def colspan as int init 1;
            def rowspan as int init 1;
            def copies as int init 1;
            $raw = nodeAttr($src, $c, "number-columns-spanned");
            if ($raw != "") {
                $colspan = odtSpanCount($raw, "table:number-columns-spanned");
            }
            $raw = nodeAttr($src, $c, "number-rows-spanned");
            if ($raw != "") {
                $rowspan = odtSpanCount($raw, "table:number-rows-spanned");
            }
            $raw = nodeAttr($src, $c, "number-columns-repeated");
            if ($raw != "") {
                $copies = odtCount($raw, "table:number-columns-repeated");
            }
            if (len($cells) + $copies > ODT_MAX_CELLS) {
                failLimit("a table row of more than " + convert.toString(ODT_MAX_CELLS) + " cells");
            }
            def before as OdtUse init $acc.used;
            def inner as OdtBlocksOut init odtReadBlocks(
                $src,
                $c.openEnd,
                $c.innerEnd,
                $ctx,
                1,
                0,
                0,
                odtFresh(odtCharge($acc.used, 0, $colspan * $rowspan, 0), $acc.tables + 1));
            $acc.used = odtChargeCopies($inner.used, $before, $copies - 1);
            def cl as Cell init cell($inner.blocks);
            $cl.colspan = $colspan;
            $cl.rowspan = $rowspan;
            for (def i in 0..$copies) {
                if ($rowspan > 1) {
                    $tall[] = len($cells);
                    $tall[] = $rowspan;
                }
                $cells[] = $cl;
            }
        }
        $c = nextElement($src, $c.end, $node.innerEnd);
    }
    def row as Row init Row{cells: $cells};
    if (len($cells) == 0) {
        # an empty cell for an uncovered row, charged as such
        $acc.used = odtCharge($acc.used, 0, 1, 0);
    }
    $acc.used = odtChargeCopies($acc.used, $start, $times - 1);
    for (def k in 0..$times) {
        def ri as int init len($acc.blocks[$idx].rows);
        if (len($row.cells) == 0 and $ri > $acc.reach) {
            $row.cells = [cell([])];
        }
        for (def i as int init 0; $i < len($tall); $i = $i + 2) {
            $acc.spans[] = $ri;
            $acc.spans[] = $tall[$i];
            $acc.reach = math.max($acc.reach, $ri + $tall[$i + 1] - 1);
        }
        $acc.blocks[$idx].rows[] = $row;
    }
    return $acc;
}

/**
 * A span attribute: a whole number from 1 to `MAX_SPAN`.
 *
 * @param raw {string} the attribute value
 * @param what {string} the attribute, for the message
 * @return {int} the span
 * @throws {Error} kind "docs" for anything but a whole number of 1 or more;
 *   kind "limit" past `MAX_SPAN`
 */
func odtSpanCount(raw as string, what as string) {
    def n as int init odtCount($raw, $what);
    if ($n > MAX_SPAN) {
        failLimit("a " + $what + " of " + convert.toString($n) + ", past " +
            convert.toString(MAX_SPAN));
    }
    return $n;
}

/**
 * The master page whose header and footer the document has: `Standard`, or
 * the first.
 *
 * @param src {bytes} `styles.xml`
 * @param top {list of Node} its top-level elements
 * @return {Node} the `style:master-page`, or a missing node
 */
func odtMasterPage(src as bytes, top as list of Node) {
    def masters as Node init findChild($top, "master-styles");
    if (not isNode($masters)) {
        return missingNode();
    }
    def pages as list of Node init findChildren(
        childNodes($src, $masters.openEnd, $masters.innerEnd),
        "master-page");
    for (def p in $pages) {
        if (nodeAttr($src, $p, "name") == "Standard") {
            return $p;
        }
    }
    if (len($pages) > 0) {
        return $pages[0];
    }
    return missingNode();
}

/**
 * The page a page layout describes; what it leaves out stays A4's.
 *
 * @param src {bytes} `styles.xml`
 * @param auto {Node} its `office:automatic-styles`
 * @param name {string} the page layout's name
 * @return {Page} the page
 * @throws {Error} kind "docs" for a malformed length
 */
func odtPageLayout(src as bytes, auto as Node, name as string) {
    def pg as Page init a4();
    for (def s in childNodes($src, $auto.openEnd, $auto.innerEnd)) {
        if (localName($s.name) != "page-layout" or nodeAttr($src, $s, "name") != $name) {
            continue;
        }
        def props as Node init findChild(
            childNodes($src, $s.openEnd, $s.innerEnd),
            "page-layout-properties");
        if (not isNode($props)) {
            break;
        }
        def fields as list of string init [
            "page-width",
            "page-height",
            "margin-top",
            "margin-bottom",
            "margin-left",
            "margin-right"
        ];
        def got as list of int init [
            $pg.width,
            $pg.height,
            $pg.marginTop,
            $pg.marginBottom,
            $pg.marginLeft,
            $pg.marginRight
        ];
        for (def i in 0..len($fields)) {
            def raw as string init nodeAttr($src, $props, $fields[$i]);
            if ($raw != "") {
                $got[$i] = odtUmTwips(odtLengthUm($raw));
            }
            if ($i < 2 and ($got[$i] < 1 or $got[$i] > MAX_PAGE_TWIPS)) {
                fail("a page " + quoted($fields[$i] + " " + $raw) + " outside 1 to " +
                    convert.toString(MAX_PAGE_TWIPS) + " twips");
            }
            # a negative margin is read as its size
            $got[$i] = math.abs($got[$i]);
        }
        if ($got[4] + $got[5] >= $got[0] or $got[2] + $got[3] >= $got[1]) {
            fail("the page margins leave no room for text");
        }
        $pg = Page{
            width: $got[0],
            height: $got[1],
            marginTop: $got[2],
            marginBottom: $got[3],
            marginLeft: $got[4],
            marginRight: $got[5]
        };
        break;
    }
    return $pg;
}

/**
 * The document properties of `meta.xml`.
 *
 * @param src {bytes} `meta.xml`
 * @return {Meta} the properties; keywords joined by `", "`
 */
func odtReadMeta(src as bytes) {
    def m as Meta init emptyMeta();
    def root as Node init rootNode($src);
    def meta as Node init findChild(childNodes($src, $root.openEnd, $root.innerEnd), "meta");
    if (not isNode($meta)) {
        return $m;
    }
    def kids as list of Node init childNodes($src, $meta.openEnd, $meta.innerEnd);
    $m.title = childText($src, $kids, "title");
    $m.subject = childText($src, $kids, "subject");
    $m.description = childText($src, $kids, "description");
    $m.language = childText($src, $kids, "language");
    $m.created = odtDate(childText($src, $kids, "creation-date"));
    $m.modified = odtDate(childText($src, $kids, "date"));
    $m.author = childText($src, $kids, "initial-creator");
    if ($m.author == "") {
        $m.author = childText($src, $kids, "creator");
    }
    def words as list of string init [];
    for (def k in findChildren($kids, "keyword")) {
        $words[] = nodeText($src, $k);
    }
    $m.keywords = strings.join($words, ", ");
    return $m;
}

/**
 * A document date as the model holds it: ISO 8601, or `""` for a date in any
 * other form or one that does not exist, which is metadata not worth refusing a document over.
 *
 * @param raw {string} the date as written
 * @return {string} the date, or `""`
 */
func odtDate(raw as string) {
    if (normalDate($raw) != "") {
        return $raw;
    }
    return "";
}
