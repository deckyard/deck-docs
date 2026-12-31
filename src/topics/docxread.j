# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - read a DOCX (Office Open XML) file into the document model.
# Spliced into docs.j via include - not a standalone module.
#
# The body is walked with the element scanner; each paragraph is handed to
# `xml.decode` on its own (WordprocessingML keeps text in `w:t` leaves, so a
# paragraph has no mixed content), and a table is walked row by row. Nothing
# accumulates through a call: every step returns what it read and its caller
# appends it. Lists and pictures are resolved in a pass after the walk: a
# paragraph carries its raw `numId` in `listId`, and an image its part path and
# size in `media`, until the pass numbers the lists and names the pictures in
# first-use order.

/**
 * A part's relationships.
 *
 * @field targets {map of string to string} relationship id to its target: a
 *   part path from the package root, or the URL of an external target
 * @field types {map of string to string} relationship id to its type URI
 * @field external {map of string to bool} the ids whose target is external
 */
def struct DxRels {
    targets as map of string to string,
    types as map of string to string,
    external as map of string to bool
};

/**
 * One style of `styles.xml`, as written.
 *
 * @field kind {string} `"paragraph"`, `"character"`, `"table"` or `"numbering"`
 * @field name {string} its name, lower case
 * @field basedOn {string} the id of the style it is based on, or `""`
 * @field outline {int} its outline level, or -1
 * @field numId {string} the numbering its paragraphs carry, or `""`
 * @field ilvl {int} that numbering's level, or -1
 * @field font {string} its `w:rFonts` ASCII font, or `""`
 * @field rpr {xml.Value} its run properties
 * @field hasRpr {bool} whether it has run properties
 */
def struct DxStyle {
    kind as string,
    name as string,
    basedOn as string,
    outline as int,
    numId as string,
    ilvl as int,
    font as string,
    rpr as xml.Value,
    hasRpr as bool
};

/**
 * What a paragraph style resolves to.
 *
 * @field style {string} the paragraph role (`Block.style`)
 * @field level {int} a heading's level
 * @field numId {string} the numbering the style carries, or `""`
 * @field ilvl {int} that numbering's level, or -1
 * @field vanish {int} whether its text is hidden (`dxVanish`)
 */
def struct DxParaStyle {
    style as string,
    level as int,
    numId as string,
    ilvl as int,
    vanish as int
};

/**
 * A container that declares namespace prefixes of its own.
 *
 * @field start {int} the offset of its open tag
 * @field end {int} the offset of its close tag
 * @field parent {int} the index of the scope it is in, -1 for none
 * @field names {map of string to string} its prefixes to their URIs
 */
def struct DxScope {
    start as int,
    end as int,
    parent as int,
    names as map of string to string
};

/**
 * The read context: what the walk looks up.
 *
 * @field paraStyles {map of string to DxParaStyle} paragraph style id to its role
 * @field charStyles {map of string to RunStyle} character style id to its formatting
 * @field charVanish {map of string to int} character style id to whether its
 *   text is hidden (`dxVanish`)
 * @field hides {bool} whether the styles or the part name `w:vanish` at all,
 *   so that a run of any other part is not asked
 * @field defaultPara {string} the default paragraph style's id
 * @field nums {map of string to ListDef} numbering id to its list definition
 * @field rels {DxRels} the relationships of the part being read
 * @field notes {map of string to int} footnote id to note index
 * @field endnotes {map of string to int} endnote id to note index
 * @field comments {map of string to int} comment id to comment index
 * @field namespaces {map of string to string} the prefixes the part's root declares
 * @field scopes {list of DxScope} the containers below it that declare more, in order
 * @field closes {map of int to int} the part's index of the elements the walk
 *   descends (`dxIndex`): open tag offset to close tag offset, -1 when unclosed
 * @field inNote {bool} whether the part read is a footnotes or endnotes part,
 *   whose note references are dropped (a note does not hold a note)
 */
def struct DxContext {
    paraStyles as map of string to DxParaStyle,
    charStyles as map of string to RunStyle,
    charVanish as map of string to int,
    hides as bool,
    defaultPara as string,
    nums as map of string to ListDef,
    rels as DxRels,
    notes as map of string to int,
    endnotes as map of string to int,
    comments as map of string to int,
    namespaces as map of string to string,
    scopes as list of DxScope,
    closes as map of int to int,
    inNote as bool
};

/**
 * One open complex field (`w:fldChar` begin to end). The innermost link and
 * whether any field is still in its instruction are kept on each entry for the
 * fields up to it, so a run asks the top entry alone.
 *
 * @field instr {list of string} its instruction text so far, in pieces
 * @field result {bool} whether its result part has started
 * @field link {string} the hyperlink target its instruction names, or `""`
 * @field within {string} the innermost link of this field and those around it
 * @field pending {bool} whether this field or one around it is in its instruction
 */
def struct DxField {
    instr as list of string,
    result as bool,
    link as string,
    within as string,
    pending as bool
};

/**
 * What a document has used up of the caps so far, over every part read.
 *
 * @field blocks {int} blocks, table cells' blocks included (`MAX_BLOCKS`)
 * @field cells {int} grid cells of every table, spans counted whole (`MAX_CELLS`)
 * @field chars {int} characters of text and field instructions (`MAX_TEXT`)
 * @field inlines {int} inlines of every paragraph (`MAX_DOC_INLINES`)
 * @field hidden {bool} whether a note reference was left out as hidden text
 */
def struct DxTally {
    blocks as int,
    cells as int,
    chars as int,
    inlines as int,
    hidden as bool
};

/**
 * A run with the hyperlink and tracked change around it.
 *
 * @field el {xml.Value} the `w:r` element
 * @field link {string} the enclosing hyperlink's target, or `""`
 * @field change {string} `""`, `"insert"` or `"delete"`
 */
def struct DxRun {
    el as xml.Value,
    link as string,
    change as string
};

/**
 * What reading a run of body content produced. The blocks go straight into a
 * document, so the body never has to be copied into one.
 *
 * @field doc {Document} the document the blocks are appended to (`doc.blocks`)
 * @field fields {list of DxField} the field stack; entries from `open` on are stale
 * @field open {int} how many fields are open after the blocks
 * @field sect {Node} the last `w:sectPr` among them, or a missing node
 * @field tally {DxTally} the caps used so far, this content included
 */
def struct DxBlocksOut {
    doc as Document,
    fields as list of DxField,
    open as int,
    sect as Node,
    tally as DxTally
};

/**
 * The notes or comments of a part, and the caps used after reading them.
 *
 * @field notes {list of Note} the notes
 * @field comments {list of Comment} the comments
 * @field tally {DxTally} the caps used so far, these included
 */
def struct DxNotesOut {
    notes as list of Note,
    comments as list of Comment,
    tally as DxTally
};

/**
 * The list and picture references in some blocks, in document order.
 *
 * @field nums {list of int} the numbering id of every list paragraph
 * @field media {list of string} the picture key of every image inline
 */
def struct DxRefs {
    nums as list of int,
    media as list of string
};

/**
 * The lists and pictures the walk found, and how to rewrite the references.
 *
 * @field lists {list of ListDef} the list definitions, in first-use order
 * @field media {list of Media} the pictures, in first-use order
 * @field listMap {map of int to int} numbering id to list number (1-based)
 * @field mediaMap {map of string to string} picture key to media name, `""` for a picture left out
 */
def struct DxFound {
    lists as list of ListDef,
    media as list of Media,
    listMap as map of int to int,
    mediaMap as map of string to string
};

/** The fonts a paragraph or character style is taken as code for. */
def const DX_MONO_FONTS as list of string init [
    "courier",
    "courier new",
    "consolas",
    "menlo",
    "monaco",
    "liberation mono",
    "dejavu sans mono",
    "lucida console",
    "andale mono",
    "source code pro",
    "cascadia code",
    "cascadia mono",
    "noto mono",
    "noto sans mono",
    "ubuntu mono",
    "roboto mono",
    "fira code",
    "fira mono",
    "jetbrains mono",
    "sf mono"
];

/**
 * The elements the block walk descends, by local name: their close tags are
 * found once per part by `dxIndex`, so nesting them costs no rescan per level.
 */
def const DX_INDEXED as list of string init [
    "tbl",
    "tr",
    "tc",
    "sdt",
    "sdtContent",
    "customXml",
    "smartTag",
    "ins",
    "del",
    "moveTo",
    "moveFrom"
];

/** EMU per pixel at 96 dpi. */
def const DX_EMU_PER_PX as int init 9525;

/**
 * Read a DOCX file.
 *
 * Paragraph roles come from the style names (Word localizes style ids, not the
 * built-in names), following `basedOn`, then from the outline level and a
 * monospace font. Lists, tables with spans and header rows, hyperlinks (also
 * as fields), pictures, footnotes and endnotes (both into `notes`), comments,
 * tracked changes, the default header and footer, the page and the core
 * properties are read. Pictures other than PNG, JPEG and GIF are left out.
 *
 * @param b {bytes} the `.docx` file
 * @return {Document} the document
 * @throws {Error} kind "docs" for a file that is not a well-formed DOCX: no
 *   `[Content_Types].xml`, no main document, a broken relationship, malformed
 *   XML, a value the model cannot hold (a span below 1, a font size outside 2
 *   to 3276 half-points, a page without a positive size); kind "limit" past
 *   `MAX_BLOCKS` blocks, `MAX_CELLS` table cells, `MAX_DOC_INLINES` inlines or
 *   `MAX_TEXT` characters in the whole document, `MAX_INLINES` inlines in a
 *   paragraph, a span past `MAX_SPAN`, `MAX_NESTING` levels or open fields, or
 *   the container caps
 * @example
 *   def d as docs.Document init docs.readDocx(fs.readBytes("report.docx"));
 *   io.printf("%s\n", docs.plainText($d));
 */
export func readDocx(b as bytes) as Document {
    def d as Document init newDocument();
    try {
        $d = dxRead($b);
    } catch (e) {
        rethrowAs($e, "DOCX");
    }
    return $d;
}

/**
 * Read a DOCX file; `readDocx` without the error translation.
 *
 * @param raw {bytes} the `.docx` file
 * @return {Document} the document
 */
func dxRead(raw as bytes) {
    def parts as map of string to bytes init unzip($raw, "DOCX");
    dxDecode(partText($parts, "[Content_Types].xml", "DOCX"), "[Content_Types].xml");
    if (not maps.has($parts, "_rels/.rels")) {
        fail("not a DOCX file: no \"_rels/.rels\" member");
    }
    def pkg as DxRels init dxReadRels($parts, "");
    def main as string init dxFindRel($pkg, "/officeDocument");
    if ($main == "") {
        fail("not a DOCX file: no officeDocument relationship");
    }
    if (not maps.has($parts, $main)) {
        fail("not a DOCX file: no " + quoted($main) + " member");
    }
    def rels as DxRels init dxReadRels($parts, $main);
    def styles as map of string to DxStyle init {};
    def defaultPara as string init "";
    def docFonts as Fonts init fonts("", "", "");
    def stylesPart as string init dxFindRel($rels, "/styles");
    if ($stylesPart != "") {
        def stylesXml as xml.Value init dxPartXml($parts, $stylesPart);
        $styles = dxReadStyles($stylesXml);
        $defaultPara = dxDefaultStyle($stylesXml);
        $docFonts = dxDocFonts($stylesXml, $styles);
    }
    def ctx as DxContext init DxContext{
        paraStyles: dxParaStyles($styles),
        charStyles: dxCharStyles($styles),
        charVanish: dxCharVanish($styles),
        hides: $stylesPart != "" and dxNamesVanish($parts[$stylesPart]),
        defaultPara: $defaultPara,
        nums: {},
        rels: $rels,
        notes: {},
        endnotes: {},
        comments: {},
        namespaces: {},
        scopes: [],
        closes: {},
        inNote: false
    };
    def numberingPart as string init dxFindRel($rels, "/numbering");
    if ($numberingPart != "") {
        $ctx.nums = dxReadNumbering(dxPartXml($parts, $numberingPart), $styles);
    }
    # Note ids first: the body refers to them.
    def footPart as string init dxFindRel($rels, "/footnotes");
    def endPart as string init dxFindRel($rels, "/endnotes");
    def commentPart as string init dxFindRel($rels, "/comments");
    $ctx.notes = dxNoteIds($parts, $footPart, 0);
    $ctx.endnotes = dxNoteIds($parts, $endPart, len($ctx.notes));
    $ctx.comments = dxNoteIds($parts, $commentPart, 0);
    def foot as DxNotesOut init dxReadNotes(
        $parts,
        $footPart,
        $ctx,
        DxTally{blocks: 0, cells: 0, chars: 0, inlines: 0, hidden: false});
    def endn as DxNotesOut init dxReadNotes($parts, $endPart, $ctx, $foot.tally);
    def com as DxNotesOut init dxReadComments($parts, $commentPart, $ctx, $endn.tally);
    def src as bytes init $parts[$main];
    def root as Node init rootNode($src);
    dxClosed($root);
    def body as Node init findChild(childNodes($src, $root.openEnd, $root.innerEnd), "body");
    if (not isNode($body)) {
        fail("the main document has no w:body");
    }
    dxClosed($body);
    $ctx.namespaces = dxNamespaces($src, $root, $body);
    $ctx.hides = $ctx.hides or dxNamesVanish($src);
    $ctx.closes = dxIndex($src);
    $ctx.scopes = dxScopes($src, $body.openEnd, $ctx);
    # The body is read into the document it is returned in, and every later
    # change is made through `$got.doc`, so the body is never copied.
    def got as DxBlocksOut init dxBlocks(
        dxNoBlocks($com.tally),
        $src,
        $body.openEnd,
        $body.innerEnd,
        $ctx,
        0);
    dxFieldsClosed($got);
    for (def n in $foot.notes) {
        $got.doc.notes[] = $n;
    }
    for (def n in $endn.notes) {
        $got.doc.notes[] = $n;
    }
    $got.doc.comments = $com.comments;
    $got.doc.fonts = $docFonts;
    if (isNode($got.sect)) {
        def sect as xml.Value init decodeLeaf($src, $got.sect, dxNamesAt($ctx, $got.sect.start));
        $got.doc.page = dxPage($sect, $got.doc.page);
        def hdr as string init dxSectionPart($sect, "headerReference", $rels);
        if ($hdr != "") {
            def h as DxBlocksOut init dxReadPart($parts, $hdr, $ctx, $got.tally);
            $got.tally = $h.tally;
            $got.doc.header = $h.doc.blocks;
        }
        def ftr as string init dxSectionPart($sect, "footerReference", $rels);
        if ($ftr != "") {
            def f as DxBlocksOut init dxReadPart($parts, $ftr, $ctx, $got.tally);
            $got.tally = $f.tally;
            $got.doc.footer = $f.doc.blocks;
        }
    }
    def corePart as string init dxFindRel($pkg, "/core-properties");
    if ($corePart != "" and maps.has($parts, $corePart)) {
        $got.doc.meta = dxMeta(dxPartXml($parts, $corePart));
    }
    if ($got.tally.hidden) {
        $got.doc = dropUnreferred($got.doc);
    }
    def found as DxFound init dxResolve($got.doc, $ctx.nums, $parts);
    # Only the blocks that refer to a list or a picture are rewritten.
    for (def i in 0..len($got.doc.blocks)) {
        if (dxNeedsRemap($got.doc.blocks[$i])) {
            $got.doc.blocks[$i] = dxRemapBlock(
                $got.doc.blocks[$i],
                $found.listMap,
                $found.mediaMap,
                0);
        }
    }
    $got.doc.header = dxRemap($got.doc.header, $found.listMap, $found.mediaMap, 0);
    $got.doc.footer = dxRemap($got.doc.footer, $found.listMap, $found.mediaMap, 0);
    for (def i in 0..len($got.doc.notes)) {
        $got.doc.notes[$i].blocks = dxRemap(
            $got.doc.notes[$i].blocks,
            $found.listMap,
            $found.mediaMap,
            0);
    }
    $got.doc.lists = $found.lists;
    $got.doc.media = $found.media;
    checkDocument($got.doc);
    return $got.doc;
}

/**
 * Decode an XML part.
 *
 * @param text {string} the part's text
 * @param name {string} the part's path, for messages
 * @return {xml.Value} its root element
 * @throws {Error} kind "docs" for malformed XML
 */
func dxDecode(text as string, name as string) {
    def out as xml.Value init xml.element("empty");
    try {
        $out = xml.decode($text);
    } catch (e) {
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("DOCX member " + quoted($name) + " is not well-formed XML: " + $e.message);
    }
    return $out;
}

/**
 * A part decoded whole; only for the small parts (styles, numbering,
 * relationships, properties).
 *
 * @param parts {map of string to bytes} the archive's members
 * @param name {string} the part's path
 * @return {xml.Value} its root element
 */
func dxPartXml(parts as map of string to bytes, name as string) {
    return dxDecode(partText($parts, $name, "DOCX"), $name);
}

/**
 * Refuse an element the scanner found without its closing tag.
 *
 * @param node {Node} the element
 * @throws {Error} kind "docs" when it is not closed
 */
func dxClosed(node as Node) {
    if (not $node.closed) {
        fail("the element " + quoted($node.name) + " is not closed");
    }
}

/**
 * An attribute by its local name, whatever its prefix.
 *
 * @param el {xml.Value} the element
 * @param local {string} the attribute's local name
 * @return {string} its value, or `""` when absent
 */
func dxAttr(el as xml.Value, local as string) {
    for (def n in xml.attrs($el)) {
        if (localName($n) == $local) {
            return xml.attr($el, $n);
        }
    }
    return "";
}

/**
 * Whether an element has an attribute, by its local name.
 *
 * @param el {xml.Value} the element
 * @param local {string} the attribute's local name
 * @return {bool} whether it is there
 */
func dxHasAttr(el as xml.Value, local as string) {
    for (def n in xml.attrs($el)) {
        if (localName($n) == $local) {
            return true;
        }
    }
    return false;
}

/**
 * The first direct child with a local name.
 *
 * @param el {xml.Value} the parent
 * @param local {string} the child's local name
 * @return {list of xml.Value} the child, or an empty list
 */
func dxChild(el as xml.Value, local as string) {
    for (def c in xml.children($el)) {
        if (xml.localName($c) == $local) {
            return [$c];
        }
    }
    return [];
}

/**
 * The `val` of a child, by the child's local name.
 *
 * @param el {xml.Value} the parent
 * @param local {string} the child's local name
 * @return {string} the child's `val`, or `""` without the child
 */
func dxChildVal(el as xml.Value, local as string) {
    def c as list of xml.Value init dxChild($el, $local);
    if (len($c) == 0) {
        return "";
    }
    return dxAttr($c[0], "val");
}

/**
 * The first descendant with a local name, depth first.
 *
 * @param el {xml.Value} the element to search under
 * @param local {string} the local name
 * @param depth {int} how deep the search is
 * @return {list of xml.Value} the element, or an empty list
 */
func dxFind(el as xml.Value, local as string, depth as int) {
    checkDepth($depth, "an element");
    for (def c in xml.children($el)) {
        if (xml.localName($c) == $local) {
            return [$c];
        }
        def sub as list of xml.Value init dxFind($c, $local, $depth + 1);
        if (len($sub) > 0) {
            return $sub;
        }
    }
    return [];
}

/**
 * An on/off property (`w:b`, `w:tblHeader`, ...): on without a `val`.
 *
 * @param el {xml.Value} the property element
 * @return {bool} whether it is on
 * @throws {Error} kind "docs" for a value that is not a boolean
 */
func dxOn(el as xml.Value) {
    if (not dxHasAttr($el, "val")) {
        return true;
    }
    def v as string init dxAttr($el, "val");
    if ($v == "1" or $v == "true" or $v == "on") {
        return true;
    }
    if ($v == "0" or $v == "false" or $v == "off") {
        return false;
    }
    fail("an on/off property " + quoted(xml.tag($el)) + " has the value " + quoted($v));
}

/**
 * A decimal attribute value.
 *
 * @param s {string} the value
 * @param what {string} what it is, for the message
 * @return {int} the number
 * @throws {Error} kind "docs" when it is not an integer
 */
func dxInt(s as string, what as string) {
    def out as int init 0;
    try {
        $out = convert.toInt(strings.trim($s));
    } catch (e) {
        fail($what + " is not an integer: " + quoted($s));
    }
    return $out;
}

/**
 * The relationships part of a part.
 *
 * @param part {string} the part's path, `""` for the package
 * @return {string} the path of its `.rels` part
 */
func dxRelsPath(part as string) {
    def slash as int init strings.lastIndexOf($part, "/");
    if ($slash < 0) {
        return "_rels/" + $part + ".rels";
    }
    return $part[..$slash] + "/_rels/" + $part[$slash + 1..] + ".rels";
}

/**
 * A relationship target as a part path from the package root.
 *
 * @param part {string} the path of the part the relationship belongs to
 * @param target {string} the target as written
 * @return {string} the part path
 * @throws {Error} kind "docs" for a target that leaves the package
 */
func dxPartPath(part as string, target as string) {
    def joined as string init $target;
    if (strings.startsWith($target, "/")) {
        $joined = $target[1..];
    } else {
        def slash as int init strings.lastIndexOf($part, "/");
        if ($slash >= 0) {
            $joined = $part[..$slash] + "/" + $target;
        }
    }
    def segs as list of string init [];
    for (def s in strings.split($joined, "/")) {
        if ($s == "" or $s == ".") {
            continue;
        }
        if ($s == "..") {
            if (len($segs) == 0) {
                fail("a relationship target leaves the package: " + quoted($target));
            }
            $segs = $segs[..len($segs) - 1];
            continue;
        }
        $segs[] = $s;
    }
    return strings.join($segs, "/");
}

/**
 * Read a part's relationships; a part without a `.rels` part has none.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param part {string} the part's path, `""` for the package
 * @return {DxRels} its relationships
 * @throws {Error} kind "docs" for a relationship without an id or target
 */
func dxReadRels(parts as map of string to bytes, part as string) {
    def out as DxRels init DxRels{targets: {}, types: {}, external: {}};
    def relPath as string init dxRelsPath($part);
    if (not maps.has($parts, $relPath)) {
        return $out;
    }
    def root as xml.Value init dxPartXml($parts, $relPath);
    for (def r in xml.children($root)) {
        if (xml.localName($r) != "Relationship") {
            continue;
        }
        def id as string init dxAttr($r, "Id");
        def target as string init dxAttr($r, "Target");
        if ($id == "" or not dxHasAttr($r, "Target")) {
            fail("a relationship in " + quoted($relPath) + " has no Id or Target");
        }
        $out.types[$id] = dxAttr($r, "Type");
        if (dxAttr($r, "TargetMode") == "External") {
            $out.targets[$id] = $target;
            $out.external[$id] = true;
        } else {
            $out.targets[$id] = dxPartPath($part, $target);
        }
    }
    return $out;
}

/**
 * The target of the first internal relationship whose type ends with a suffix.
 *
 * @param rels {DxRels} the relationships
 * @param suffix {string} the end of the type URI (`"/styles"`)
 * @return {string} the part path, or `""`
 */
func dxFindRel(rels as DxRels, suffix as string) {
    for (def id in $rels.types) {
        if (strings.endsWith($rels.types[$id], $suffix) and not maps.has($rels.external, $id)) {
            return $rels.targets[$id];
        }
    }
    return "";
}

/**
 * The namespace prefixes a part's root and body declare, for decoding
 * fragments of it.
 *
 * @param src {bytes} the part
 * @param root {Node} its root element
 * @param body {Node} its body element, or the root again
 * @return {map of string to string} prefix to namespace URI
 */
func dxNamespaces(src as bytes, root as Node, body as Node) {
    def out as map of string to string init {};
    for (def n in [$root, $body]) {
        def names as map of string to string init dxDeclared($src, $n, $out);
        for (def name in $names) {
            $out[$name] = $names[$name];
        }
    }
    return $out;
}

/**
 * The namespace prefixes an element declares.
 *
 * @param src {bytes} the part
 * @param n {Node} the element
 * @param around {map of string to string} the prefixes declared outside it
 * @return {map of string to string} prefix to namespace URI
 * @throws {Error} kind "docs" for an open tag that is not well-formed
 */
func dxDeclared(src as bytes, n as Node, around as map of string to string) {
    def out as map of string to string init {};
    def tag as string init byteText($src, $n.start, $n.openEnd);
    if (not strings.endsWith($tag, "/>")) {
        $tag = $tag[..len($tag) - 1] + "/>";
    }
    def el as xml.Value init xml.element("empty");
    try {
        $el = xml.decode($tag, xml.DecodeOptions{namespaces: $around});
    } catch (e) {
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("the open tag " + quoted($n.name) + " is not well-formed: " + $e.message);
    }
    for (def a in xml.attrs($el)) {
        if (strings.startsWith($a, "xmlns:")) {
            $out[$a[6..]] = xml.attr($el, $a);
        }
    }
    return $out;
}

/**
 * The containers of a part (`DX_INDEXED`) that declare prefixes of their own.
 *
 * @param src {bytes} the part
 * @param from {int} the offset past the open tags `dxNamespaces` has read
 * @param ctx {DxContext} the part's context, its index and prefixes read
 * @return {list of DxScope} the containers, in document order
 */
func dxScopes(src as bytes, from as int, ctx as DxContext) {
    def out as list of DxScope init [];
    def probe as bytes init probeOf("xmlns:");
    def n as int init len($src);
    def parent as int init -1;
    def at as int init indexOfByte($src, $probe, $from, $n);
    def lt as int init $from;
    def seen as int init $from;
    while ($at >= 0) {
        # an attribute value holds no `<`: the nearest one before opens the tag,
        # the tag of the last hit when there is none since
        def back as int init $at;
        while ($back > $seen and $src[$back] != LT) {
            $back = $back - 1;
        }
        if ($src[$back] == LT) {
            $lt = $back;
        }
        $seen = $at;
        def next as int init $at + 1;
        if (maps.has($ctx.closes, $lt) and $ctx.closes[$lt] >= 0) {
            def node as Node init dxIndexedNode($src, $lt, $n, $ctx.closes[$lt]);
            if ($at < $node.openEnd) {
                while ($parent >= 0 and $out[$parent].end < $lt) {
                    $parent = $out[$parent].parent;
                }
                $out[] = DxScope{start: $lt, end: $node.innerEnd, parent: $parent, names: {}};
                $parent = len($out) - 1;
                # the element's own prefixes over those around it
                def around as map of string to string init dxNamesIn(
                    $ctx.namespaces,
                    $out,
                    $parent);
                $out[$parent].names = dxDeclared($src, $node, $around);
                $next = $node.openEnd;
            }
        }
        $at = indexOfByte($src, $probe, $next, $n);
    }
    return $out;
}

/**
 * The prefixes in effect at an offset of a part.
 *
 * @param ctx {DxContext} the part's context
 * @param at {int} the offset of an element
 * @return {map of string to string} prefix to namespace URI
 */
func dxNamesAt(ctx as DxContext, at as int) {
    def lo as int init 0;
    def hi as int init len($ctx.scopes);
    # the last scope starting at or before the offset
    while ($lo < $hi) {
        def mid as int init ($lo + $hi) // 2;
        if ($ctx.scopes[$mid].start <= $at) {
            $lo = $mid + 1;
        } else {
            $hi = $mid;
        }
    }
    def i as int init $lo - 1;
    while ($i >= 0 and $ctx.scopes[$i].end < $at) {
        $i = $ctx.scopes[$i].parent;
    }
    return dxNamesIn($ctx.namespaces, $ctx.scopes, $i);
}

/**
 * A part's prefixes with those of a scope and the scopes around it.
 *
 * @param base {map of string to string} the prefixes the part's root declares
 * @param scopes {list of DxScope} the part's scopes
 * @param i {int} the innermost scope's index, -1 for none
 * @return {map of string to string} prefix to namespace URI
 */
func dxNamesIn(base as map of string to string, scopes as list of DxScope, i as int) {
    if ($i < 0) {
        return $base;
    }
    def out as map of string to string init dxNamesIn($base, $scopes, $scopes[$i].parent);
    for (def name in $scopes[$i].names) {
        $out[$name] = $scopes[$i].names[$name];
    }
    return $out;
}

/**
 * Read `styles.xml` into its styles, keyed by id.
 *
 * @param root {xml.Value} the decoded part
 * @return {map of string to DxStyle} the styles
 */
func dxReadStyles(root as xml.Value) {
    def out as map of string to DxStyle init {};
    for (def s in xml.children($root)) {
        if (xml.localName($s) != "style") {
            continue;
        }
        def st as DxStyle init DxStyle{
            kind: dxAttr($s, "type"),
            name: "",
            basedOn: "",
            outline: -1,
            numId: "",
            ilvl: -1,
            font: "",
            rpr: xml.element("rPr"),
            hasRpr: false
        };
        for (def c in xml.children($s)) {
            def ln as string init xml.localName($c);
            if ($ln == "name") {
                $st.name = strings.lower(strings.trim(dxAttr($c, "val")));
            } elseif ($ln == "basedOn") {
                $st.basedOn = dxAttr($c, "val");
            } elseif ($ln == "pPr") {
                def ol as string init dxChildVal($c, "outlineLvl");
                if ($ol != "") {
                    $st.outline = dxInt($ol, "an outline level");
                }
                def np as list of xml.Value init dxChild($c, "numPr");
                if (len($np) > 0) {
                    $st.numId = dxChildVal($np[0], "numId");
                    def il as string init dxChildVal($np[0], "ilvl");
                    if ($il != "") {
                        $st.ilvl = dxInt($il, "a list level");
                    }
                }
            } elseif ($ln == "rPr") {
                $st.rpr = $c;
                $st.hasRpr = true;
                def f as list of xml.Value init dxChild($c, "rFonts");
                if (len($f) > 0) {
                    $st.font = firstFont(dxAttr($f[0], "ascii"));
                }
            }
        }
        $out[dxAttr($s, "styleId")] = $st;
    }
    return $out;
}

/**
 * The document's fonts: the default run font, `heading 1`'s and the code
 * styles' (`Source Code`, else `Verbatim Char`). Only `w:ascii` names count;
 * a theme font (`w:asciiTheme`) is read as none.
 *
 * @param root {xml.Value} the decoded `styles.xml`
 * @param styles {map of string to DxStyle} its styles
 * @return {Fonts} the fonts, `heading` `""` when it is the body font
 */
func dxDocFonts(root as xml.Value, styles as map of string to DxStyle) {
    def f as Fonts init fonts("", "", "");
    def el as list of xml.Value init [$root];
    for (def name in ["docDefaults", "rPrDefault", "rPr", "rFonts"]) {
        if (len($el) > 0) {
            $el = dxChild($el[0], $name);
        }
    }
    if (len($el) > 0) {
        $f.body = firstFont(dxAttr($el[0], "ascii"));
    }
    def code as string init "";
    def verbatim as string init "";
    for (def id in $styles) {
        def st as DxStyle init $styles[$id];
        if ($st.name == "heading 1" and $st.kind == "paragraph") {
            $f.heading = $st.font;
        } elseif ($st.name == "source code" and $st.kind == "paragraph") {
            $code = $st.font;
        } elseif ($st.name == "verbatim char" and $st.kind == "character") {
            $verbatim = $st.font;
        }
    }
    $f.code = $code;
    if ($code == "") {
        $f.code = $verbatim;
    }
    if ($f.heading == $f.body) {
        $f.heading = "";
    }
    return $f;
}

/**
 * The id of the default paragraph style.
 *
 * @param root {xml.Value} the decoded `styles.xml`
 * @return {string} the style id, or `""`
 */
func dxDefaultStyle(root as xml.Value) {
    for (def s in xml.children($root)) {
        if (xml.localName($s) == "style" and dxAttr($s, "type") == "paragraph" and
            (dxAttr($s, "default") == "1" or dxAttr($s, "default") == "true")) {
            return dxAttr($s, "styleId");
        }
    }
    return "";
}

/**
 * A style and the styles it is based on, the style itself first.
 *
 * @param styles {map of string to DxStyle} every style
 * @param id {string} the style's id
 * @return {list of string} the ids
 * @throws {Error} kind "docs" for a cyclic or over-long `basedOn` chain
 */
func dxChain(styles as map of string to DxStyle, id as string) {
    def out as list of string init [];
    def cur as string init $id;
    while ($cur != "" and maps.has($styles, $cur)) {
        if (len($out) >= 64) {
            fail("the style " + quoted($id) + " has a cyclic or too long basedOn chain");
        }
        $out[] = $cur;
        $cur = $styles[$cur].basedOn;
    }
    return $out;
}

/**
 * The paragraph role a style name stands for.
 *
 * @param name {string} the style's name, lower case
 * @return {list of string} the role and, for a heading, its level as text;
 *   `["", "0"]` for a name with no role
 */
func dxRoleOfName(name as string) {
    if (strings.startsWith($name, "heading ") and len($name) == 9) {
        def digit as string init $name[8..];
        if ($digit >= "1" and $digit <= "9") {
            return ["heading", convert.toString(math.min(convert.toInt($digit), 6))];
        }
    }
    match ($name) {
        when "title" { return ["title", "0"]; }
        when "subtitle" { return ["subtitle", "0"]; }
        when "quote", "intense quote", "block text", "block quote" { return ["quote", "0"]; }
        when "caption", "image caption", "table caption" { return ["caption", "0"]; }
        when "source code", "html preformatted", "code" { return ["code", "0"]; }
        when "term", "definition term" { return ["term", "0"]; }
        when "definition" { return ["definition", "0"]; }
        when "horizontal rule" { return ["rule", "0"]; }
    }
    return ["", "0"];
}

/**
 * Whether a font is monospace.
 *
 * @param font {string} the font name
 * @return {bool} whether it is one of `DX_MONO_FONTS`
 */
func dxMono(font as string) {
    def f as string init strings.lower(strings.trim($font));
    for (def m in DX_MONO_FONTS) {
        if ($m == $f) {
            return true;
        }
    }
    return false;
}

/**
 * Resolve every paragraph style to its role, outline level and numbering.
 *
 * @param styles {map of string to DxStyle} every style
 * @return {map of string to DxParaStyle} paragraph style id to what it resolves to
 */
func dxParaStyles(styles as map of string to DxStyle) {
    def out as map of string to DxParaStyle init {};
    for (def id in $styles) {
        if ($styles[$id].kind != "paragraph") {
            continue;
        }
        def r as DxParaStyle init DxParaStyle{style: "", level: 0, numId: "", ilvl: -1, vanish: -1};
        def outline as int init -1;
        def font as string init "";
        for (def sid in dxChain($styles, $id)) {
            def s as DxStyle init $styles[$sid];
            if ($r.style == "") {
                def role as list of string init dxRoleOfName($s.name);
                if ($role[0] != "") {
                    $r.style = $role[0];
                    $r.level = convert.toInt($role[1]);
                }
            }
            if ($outline < 0) {
                $outline = $s.outline;
            }
            if ($font == "") {
                $font = $s.font;
            }
            if ($r.numId == "") {
                $r.numId = $s.numId;
            }
            if ($r.ilvl < 0) {
                $r.ilvl = $s.ilvl;
            }
            if ($r.vanish < 0 and $s.hasRpr) {
                $r.vanish = dxVanish($s.rpr);
            }
        }
        if ($r.style == "" and $outline >= 0 and $outline <= 5) {
            $r.style = "heading";
            $r.level = $outline + 1;
        }
        if ($r.style == "" and dxMono($font)) {
            $r.style = "code";
        }
        $out[$id] = $r;
    }
    return $out;
}

/**
 * Resolve every character style to the formatting it gives a run. A style
 * named for hyperlinks adds nothing (the link is the inline's `link`); one in
 * a monospace font, or named as code, sets `code` alone.
 *
 * @param styles {map of string to DxStyle} every style
 * @return {map of string to RunStyle} character style id to its formatting
 */
func dxCharStyles(styles as map of string to DxStyle) {
    def out as map of string to RunStyle init {};
    for (def id in $styles) {
        if ($styles[$id].kind != "character") {
            continue;
        }
        def chain as list of string init dxChain($styles, $id);
        def st as RunStyle init plain();
        def code as bool init false;
        for (def k in 0..len($chain)) {
            def s as DxStyle init $styles[$chain[len($chain) - 1 - $k]];
            if ($s.name == "hyperlink" or $s.name == "followedhyperlink") {
                continue;
            }
            if ($s.name == "verbatim char" or $s.name == "source code char" or $s.name ==
                "html code" or
                $s.name == "html typewriter" or $s.name == "html keyboard") {
                $code = true;
            }
            if ($s.hasRpr) {
                $st = dxApplyRpr($st, $s.rpr);
            }
        }
        if ($code or dxMono($st.font)) {
            $st = plain();
            $st.code = true;
        }
        $out[$id] = $st;
    }
    return $out;
}

/**
 * Whether run properties hide the text (`w:vanish`).
 *
 * @param rpr {xml.Value} a `w:rPr` element
 * @return {int} 1 for hidden, 0 for shown, -1 when they do not say
 */
func dxVanish(rpr as xml.Value) {
    def out as int init -1;
    for (def v in dxChild($rpr, "vanish")) {
        $out = 0;
        if (dxOn($v)) {
            $out = 1;
        }
    }
    return $out;
}

/**
 * Whether a part holds the name `vanish`.
 *
 * @param src {bytes} the part
 * @return {bool} whether it does
 */
func dxNamesVanish(src as bytes) {
    return indexOfByte($src, probeOf("vanish"), 0, len($src)) >= 0;
}

/**
 * Whether each character style hides its text, the nearest style of its
 * chain that says so deciding.
 *
 * @param styles {map of string to DxStyle} every style
 * @return {map of string to int} character style id to what `dxVanish` gives
 */
func dxCharVanish(styles as map of string to DxStyle) {
    def out as map of string to int init {};
    for (def id in $styles) {
        if ($styles[$id].kind != "character") {
            continue;
        }
        def v as int init -1;
        for (def sid in dxChain($styles, $id)) {
            if ($v < 0 and $styles[$sid].hasRpr) {
                $v = dxVanish($styles[$sid].rpr);
            }
        }
        $out[$id] = $v;
    }
    return $out;
}

/**
 * Whether a run or a paragraph mark is hidden: its own properties decide,
 * then its character style, then the paragraph's style.
 *
 * @param el {xml.Value} the `w:r` or `w:pPr` element
 * @param ctx {DxContext} the read context
 * @param base {bool} whether the paragraph's style hides its text
 * @return {bool} whether it is hidden
 */
func dxHidden(el as xml.Value, ctx as DxContext, base as bool) {
    for (def rpr in dxChild($el, "rPr")) {
        def v as int init dxVanish($rpr);
        if ($v < 0) {
            def rs as string init dxChildVal($rpr, "rStyle");
            if (maps.has($ctx.charVanish, $rs)) {
                $v = $ctx.charVanish[$rs];
            }
        }
        if ($v >= 0) {
            return $v == 1;
        }
    }
    return $base;
}

/**
 * Apply run properties to a formatting.
 *
 * @param base {RunStyle} the formatting so far
 * @param rpr {xml.Value} a `w:rPr` element
 * @return {RunStyle} the formatting with the properties applied
 * @throws {Error} kind "docs" for a malformed property value or a font size
 *   outside 2 to 3276 half-points
 */
func dxApplyRpr(base as RunStyle, rpr as xml.Value) {
    def st as RunStyle init $base;
    for (def c in xml.children($rpr)) {
        def ln as string init xml.localName($c);
        if ($ln == "b") {
            $st.bold = dxOn($c);
        } elseif ($ln == "i") {
            $st.italic = dxOn($c);
        } elseif ($ln == "u") {
            $st.underline = dxAttr($c, "val") != "none";
        } elseif ($ln == "strike" or $ln == "dstrike") {
            $st.strike = dxOn($c);
        } elseif ($ln == "vertAlign") {
            def v as string init dxAttr($c, "val");
            $st.superscript = $v == "superscript";
            $st.subscript = $v == "subscript";
        } elseif ($ln == "color") {
            def v as string init dxAttr($c, "val");
            if ($v == "auto" or $v == "") {
                $st.color = "";
            } elseif (regex.matches('^[0-9A-Fa-f]{6}$', $v)) {
                $st.color = strings.upper($v);
            } else {
                fail("a colour is six hex digits, not " + quoted($v));
            }
        } elseif ($ln == "sz") {
            $st.size = dxInt(dxAttr($c, "val"), "a font size");
            if ($st.size < 2 or $st.size > 3276) {
                fail("a font size of " + quoted(dxAttr($c, "val")) +
                    " half-points is outside 2 to 3276");
            }
        } elseif ($ln == "highlight") {
            $st.highlight = dxAttr($c, "val") != "none";
        } elseif ($ln == "rFonts") {
            if (dxHasAttr($c, "ascii")) {
                $st.font = firstFont(dxAttr($c, "ascii"));
            }
        }
    }
    return $st;
}

/**
 * Read `numbering.xml` into one list definition per numbering instance.
 *
 * @param root {xml.Value} the decoded part
 * @param styles {map of string to DxStyle} every style, for `w:numStyleLink`
 * @return {map of string to ListDef} numbering id to its list definition
 * @throws {Error} kind "docs" for an instance of no abstract numbering
 */
func dxReadNumbering(root as xml.Value, styles as map of string to DxStyle) {
    # abstractNumId -> [numFmt, start, numStyleLink] of level 0
    def abstract as map of string to list of string init {};
    def nums as map of string to xml.Value init {};
    for (def c in xml.children($root)) {
        def ln as string init xml.localName($c);
        if ($ln == "abstractNum") {
            def info as list of string init ["decimal", "1", ""];
            for (def k in xml.children($c)) {
                def kl as string init xml.localName($k);
                if ($kl == "numStyleLink") {
                    $info[2] = dxAttr($k, "val");
                } elseif ($kl == "lvl" and dxAttr($k, "ilvl") == "0") {
                    def fmt as string init dxChildVal($k, "numFmt");
                    if ($fmt != "") {
                        $info[0] = $fmt;
                    }
                    def start as string init dxChildVal($k, "start");
                    if ($start != "") {
                        $info[1] = $start;
                    }
                }
            }
            $abstract[dxAttr($c, "abstractNumId")] = $info;
        } elseif ($ln == "num") {
            $nums[dxAttr($c, "numId")] = $c;
        }
    }
    def out as map of string to ListDef init {};
    for (def id in $nums) {
        def n as xml.Value init $nums[$id];
        def aid as string init dxChildVal($n, "abstractNumId");
        # A numbering-style link points at a style whose numbering names the real
        # definition; follow it once.
        if (maps.has($abstract, $aid) and $abstract[$aid][2] != "") {
            def link as string init $abstract[$aid][2];
            if (maps.has($styles, $link) and maps.has($nums, $styles[$link].numId)) {
                $aid = dxChildVal($nums[$styles[$link].numId], "abstractNumId");
            }
        }
        if (not maps.has($abstract, $aid)) {
            fail("numbering " + quoted($id) + " refers to no abstract numbering " + quoted($aid));
        }
        def fmt as string init $abstract[$aid][0];
        def start as int init dxInt($abstract[$aid][1], "a list start");
        for (def o in xml.children($n)) {
            if (xml.localName($o) == "lvlOverride" and dxAttr($o, "ilvl") == "0") {
                def so as string init dxChildVal($o, "startOverride");
                if ($so != "") {
                    $start = dxInt($so, "a list start");
                }
            }
        }
        $out[$id] = dxListDef($fmt, $start);
    }
    return $out;
}

/**
 * A list definition from a WordprocessingML number format.
 *
 * @param fmt {string} the level's `w:numFmt`
 * @param start {int} its first number
 * @return {ListDef} the definition
 */
func dxListDef(fmt as string, start as int) {
    if ($fmt == "bullet" or $fmt == "none") {
        return bullets();
    }
    def f as string init "decimal";
    if ($fmt == "lowerLetter" or $fmt == "upperLetter" or $fmt == "lowerRoman" or $fmt ==
        "upperRoman") {
        $f = $fmt;
    }
    return numbering($f, math.max($start, 1));
}

/**
 * The note (or comment) ids of a notes part, mapped to their indexes from
 * `first`, separators left out.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param part {string} the part's path, or `""` for none
 * @param first {int} the index of the first note
 * @return {map of string to int} id to index
 * @throws {Error} kind "docs" for a part the relationships name but the
 *   archive lacks, or an id missing or used twice
 */
func dxNoteIds(parts as map of string to bytes, part as string, first as int) {
    def out as map of string to int init {};
    if ($part == "") {
        return $out;
    }
    if (not maps.has($parts, $part)) {
        fail("not a DOCX file: no " + quoted($part) + " member");
    }
    def src as bytes init $parts[$part];
    def root as Node init rootNode($src);
    dxClosed($root);
    def n as int init $first;
    def child as Node init nextChild($src, $root.openEnd, $root.innerEnd);
    while (isNode($child)) {
        if (dxIsNote($src, $child)) {
            def id as string init nodeAttr($src, $child, "id");
            if ($id == "") {
                fail("a " + localName($child.name) + " without an id in " + quoted($part));
            }
            if (maps.has($out, $id)) {
                fail("the " + localName($child.name) + " id " + quoted($id) + " is used twice in " +
                    quoted($part));
            }
            $out[$id] = $n;
            $n = $n + 1;
        }
        $child = nextChild($src, $child.end, $root.innerEnd);
    }
    return $out;
}

/**
 * Whether an element of a notes part is a note (or comment) and not a separator.
 *
 * @param src {bytes} the part
 * @param node {Node} the element
 * @return {bool} whether it holds content
 */
func dxIsNote(src as bytes, node as Node) {
    def ln as string init localName($node.name);
    if ($ln != "footnote" and $ln != "endnote" and $ln != "comment") {
        return false;
    }
    def t as string init nodeAttr($src, $node, "type");
    return $t == "" or $t == "normal";
}

/**
 * Read the notes of a footnotes or endnotes part, in order.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param part {string} the part's path, or `""` for none
 * @param ctx {DxContext} the read context
 * @param tally {DxTally} the caps used before this part
 * @return {DxNotesOut} the notes, and the caps used after them
 */
func dxReadNotes(
    parts as map of string to bytes,
    part as string,
    ctx as DxContext,
    tally as DxTally) {
    def out as DxNotesOut init DxNotesOut{notes: [], comments: [], tally: $tally};
    if ($part == "") {
        return $out;
    }
    def src as bytes init $parts[$part];
    def root as Node init rootNode($src);
    def c as DxContext init dxPartContext($parts, $part, $src, $root, $ctx);
    $c.inNote = true;
    def child as Node init nextChild($src, $root.openEnd, $root.innerEnd);
    while (isNode($child)) {
        if (dxIsNote($src, $child)) {
            dxClosed($child);
            $c.namespaces = dxNamespaces($src, $root, $child);
            def got as DxBlocksOut init dxBlocks(
                dxNoBlocks($out.tally),
                $src,
                $child.openEnd,
                $child.innerEnd,
                $c,
                0);
            dxFieldsClosed($got);
            $out.tally = $got.tally;
            $out.notes[] = Note{blocks: dxStripMark($got.doc.blocks)};
        }
        $child = nextChild($src, $child.end, $root.innerEnd);
    }
    return $out;
}

/**
 * Read the comments part, in order.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param part {string} the part's path, or `""` for none
 * @param ctx {DxContext} the read context
 * @param tally {DxTally} the caps used before this part
 * @return {DxNotesOut} the comments, and the caps used after them
 */
func dxReadComments(
    parts as map of string to bytes,
    part as string,
    ctx as DxContext,
    tally as DxTally) {
    def out as DxNotesOut init DxNotesOut{notes: [], comments: [], tally: $tally};
    if ($part == "") {
        return $out;
    }
    def src as bytes init $parts[$part];
    def root as Node init rootNode($src);
    def c as DxContext init dxPartContext($parts, $part, $src, $root, $ctx);
    def child as Node init nextChild($src, $root.openEnd, $root.innerEnd);
    while (isNode($child)) {
        if (dxIsNote($src, $child)) {
            dxClosed($child);
            $c.namespaces = dxNamespaces($src, $root, $child);
            def got as DxBlocksOut init dxBlocks(
                dxNoBlocks($out.tally),
                $src,
                $child.openEnd,
                $child.innerEnd,
                $c,
                0);
            dxFieldsClosed($got);
            $out.tally = $got.tally;
            def lines as list of string init blocksText(dxStripMark($got.doc.blocks), 0, []);
            $out.comments[] = Comment{
                author: nodeAttr($src, $child, "author"),
                date: dxDate(nodeAttr($src, $child, "date")),
                text: strings.join($lines, "\n")
            };
        }
        $child = nextChild($src, $child.end, $root.innerEnd);
    }
    return $out;
}

/**
 * The read context of a part other than the main document: its relationships,
 * the prefixes its root declares and its element index.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param part {string} the part's path
 * @param src {bytes} the part
 * @param root {Node} its root element
 * @param ctx {DxContext} the main document's context
 * @return {DxContext} the context for the part
 */
func dxPartContext(
    parts as map of string to bytes,
    part as string,
    src as bytes,
    root as Node,
    ctx as DxContext) {
    def c as DxContext init $ctx;
    $c.rels = dxReadRels($parts, $part);
    $c.namespaces = dxNamespaces($src, $root, $root);
    $c.hides = $ctx.hides or dxNamesVanish($src);
    $c.closes = dxIndex($src);
    $c.scopes = dxScopes($src, $root.openEnd, $c);
    return $c;
}

/**
 * Drop the mark a note or comment draws its own number with, and the space
 * Word puts after it.
 *
 * @param blocks {list of Block} the note's blocks
 * @return {list of Block} the blocks without the mark
 */
func dxStripMark(blocks as list of Block) {
    if (len($blocks) == 0 or $blocks[0].kind != "paragraph") {
        return $blocks;
    }
    def out as list of Block init $blocks;
    def inl as list of Inline init [];
    def afterMark as bool init false;
    for (def x in $blocks[0].inlines) {
        if ($x.kind == "dxmark") {
            $afterMark = true;
            continue;
        }
        if ($afterMark and $x.kind == "text" and strings.startsWith($x.text, " ")) {
            $afterMark = false;
            if (len($x.text) > 1) {
                def t as Inline init $x;
                $t.text = $x.text[1..];
                $inl[] = $t;
            }
            continue;
        }
        $afterMark = false;
        $inl[] = $x;
    }
    $out[0].inlines = $inl;
    return $out;
}

/**
 * Refuse a part that leaves a complex field open.
 *
 * @param acc {DxBlocksOut} what reading the part produced
 * @throws {Error} kind "docs" when a field is still open
 */
func dxFieldsClosed(acc as DxBlocksOut) {
    if ($acc.open > 0) {
        fail("a field (w:fldChar begin) is not ended");
    }
}

/**
 * Read a header or footer part.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param part {string} the part's path
 * @param ctx {DxContext} the read context
 * @param tally {DxTally} the caps used before this part
 * @return {DxBlocksOut} its blocks in `doc.blocks`, and the caps used after them
 * @throws {Error} kind "docs" for a part the archive lacks
 */
func dxReadPart(
    parts as map of string to bytes,
    part as string,
    ctx as DxContext,
    tally as DxTally) {
    if (not maps.has($parts, $part)) {
        fail("not a DOCX file: no " + quoted($part) + " member");
    }
    def src as bytes init $parts[$part];
    def root as Node init rootNode($src);
    dxClosed($root);
    def c as DxContext init dxPartContext($parts, $part, $src, $root, $ctx);
    def got as DxBlocksOut init dxBlocks(
        dxNoBlocks($tally),
        $src,
        $root.openEnd,
        $root.innerEnd,
        $c,
        0);
    dxFieldsClosed($got);
    return $got;
}

/**
 * An empty accumulator for `dxBlocks`.
 *
 * @param tally {DxTally} the caps used so far
 * @return {DxBlocksOut} no blocks, no open fields, no section properties
 */
func dxNoBlocks(tally as DxTally) {
    return DxBlocksOut{doc: newDocument(), fields: [], open: 0, sect: missingNode(), tally: $tally};
}

/**
 * Append a block, counted against `MAX_BLOCKS`.
 *
 * @param acc {DxBlocksOut} the blocks so far, moved in and out
 * @param b {Block} the block
 * @return {DxBlocksOut} the accumulator with the block
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks in the document
 */
func dxAddBlock(acc as DxBlocksOut, b as Block) {
    $acc = dxCountBlock($acc);
    $acc.doc.blocks[] = $b;
    return $acc;
}

/**
 * Count one more block against `MAX_BLOCKS`.
 *
 * @param acc {DxBlocksOut} the accumulator, moved in and out
 * @return {DxBlocksOut} the accumulator with the block counted
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks in the document
 */
func dxCountBlock(acc as DxBlocksOut) {
    $acc.tally.blocks = $acc.tally.blocks + 1;
    if ($acc.tally.blocks > MAX_BLOCKS) {
        failLimit("more than " + convert.toString(MAX_BLOCKS) + " blocks");
    }
    return $acc;
}

/**
 * Count characters of text against `MAX_TEXT`.
 *
 * @param acc {DxBlocksOut} the accumulator, moved in and out
 * @param n {int} how many characters were read
 * @return {DxBlocksOut} the accumulator with them counted
 * @throws {Error} kind "limit" past `MAX_TEXT` characters in the document
 */
func dxCountChars(acc as DxBlocksOut, n as int) {
    $acc.tally.chars = $acc.tally.chars + $n;
    if ($acc.tally.chars > MAX_TEXT) {
        failLimit("more than " + convert.toString(MAX_TEXT) + " characters of text");
    }
    return $acc;
}

/**
 * Count a finished paragraph's inlines against `MAX_DOC_INLINES`.
 *
 * @param acc {DxBlocksOut} the accumulator, moved in and out
 * @param n {int} how many inlines were read
 * @return {DxBlocksOut} the accumulator with them counted
 * @throws {Error} kind "limit" past `MAX_DOC_INLINES` inlines in the document
 */
func dxCountInlines(acc as DxBlocksOut, n as int) {
    $acc.tally.inlines = $acc.tally.inlines + $n;
    if ($acc.tally.inlines > MAX_DOC_INLINES) {
        failLimit("more than " + convert.toString(MAX_DOC_INLINES) + " inlines");
    }
    return $acc;
}

/**
 * Read body content: paragraphs, tables, and the content controls and custom
 * XML around them. The accumulator is moved in and out (`$acc = dxBlocks($acc,
 * ...)`), so a long body is not copied per paragraph.
 *
 * @param acc {DxBlocksOut} the blocks so far, the fields open before this content
 * @param src {bytes} the part
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @param ctx {DxContext} the read context
 * @param depth {int} nesting depth
 * @return {DxBlocksOut} the accumulator with these blocks, the fields open after
 *   them, and the last section properties
 * @throws {Error} kind "limit" past `MAX_BLOCKS` blocks or `MAX_NESTING` levels
 */
func dxBlocks(
    acc as DxBlocksOut,
    src as bytes,
    from as int,
    limit as int,
    ctx as DxContext,
    depth as int) {
    checkDepth($depth, "a table or content control");
    def child as Node init dxNext($src, $from, $limit, $ctx.closes);
    while (isNode($child)) {
        dxClosed($child);
        def ln as string init localName($child.name);
        if ($ln == "p") {
            $acc = dxParagraph($acc, $src, $child, $ctx);
        } elseif ($ln == "tbl") {
            $acc = dxTable($acc, $src, $child, $ctx, $depth + 1);
        } elseif ($ln == "sdt" and $depth == 0 and dxIsContents($src, $child, $ctx)) {
            $acc = dxAddBlock($acc, dxContents($src, $child, $ctx));
        } elseif ($ln == "sdt" or $ln == "customXml" or $ln == "ins" or $ln == "del" or $ln ==
            "moveTo" or
            $ln == "moveFrom" or $ln == "smartTag") {
            checkDepth($depth + 1, "a table or content control");
            def inner as Node init dxContent($src, $child, $ctx.closes);
            $acc = dxBlocks($acc, $src, $inner.openEnd, $inner.innerEnd, $ctx, $depth + 1);
        } elseif ($ln == "sectPr") {
            $acc.sect = $child;
        }
        $child = dxNext($src, $child.end, $limit, $ctx.closes);
    }
    return $acc;
}

/**
 * Whether a content control is a table of contents: its `w:docPartGallery`
 * is "Table of Contents", as Word and LibreOffice write one.
 *
 * @param src {bytes} the part
 * @param node {Node} the `w:sdt` element
 * @param ctx {DxContext} the read context
 * @return {bool} true for a table of contents
 */
func dxIsContents(src as bytes, node as Node, ctx as DxContext) {
    def pr as Node init dxFirst($src, $node, "sdtPr", $ctx.closes);
    if (not isNode($pr)) {
        return false;
    }
    dxClosed($pr);
    def props as xml.Value init decodeLeaf($src, $pr, dxNamesAt($ctx, $pr.start));
    for (def g in dxDescendants($props, "docPartGallery", 0)) {
        if (dxAttr($g, "val") == "Table of Contents") {
            return true;
        }
    }
    return false;
}

/**
 * A table of contents read as one `"toc"` block: its depth from the `TOC`
 * field's `\o "1-N"` switch (3 without one), its title the text of the
 * paragraphs before the field begins. The entries are left out: they are
 * the document's headings, which a writer lists again.
 *
 * @param src {bytes} the part
 * @param node {Node} the `w:sdt` element
 * @param ctx {DxContext} the read context
 * @return {Block} the `"toc"` block
 * @throws {Error} kind "docs" for malformed XML
 */
func dxContents(src as bytes, node as Node, ctx as DxContext) {
    def depth as int init 3;
    def title as list of string init [];
    def content as Node init dxContent($src, $node, $ctx.closes);
    if ($content.innerEnd > $content.openEnd) {
        def body as xml.Value init decodeLeaf($src, $content, dxNamesAt($ctx, $content.start));
        def begun as bool init false;
        for (def p in dxDescendants($body, "p", 0)) {
            def instr as list of string init [];
            for (def t in dxDescendants($p, "instrText", 0)) {
                $instr[] = xml.text($t);
            }
            def found as regex.Match init regex.find('\\o\s*"1-([1-9])"', strings.join($instr, ""));
            if ($found.start >= 0) {
                $depth = math.min(convert.toInt($found.groups[0]), 6);
            }
            if (len(dxDescendants($p, "fldChar", 0)) > 0) {
                $begun = true;
            }
            if (not $begun) {
                def words as list of string init [];
                for (def r in dxDescendants($p, "r", 0)) {
                    if (dxHidden($r, $ctx, false)) {
                        continue;
                    }
                    for (def t in xml.children($r)) {
                        if (xml.localName($t) == "t") {
                            $words[] = xml.text($t);
                        }
                    }
                }
                def line as string init strings.trim(strings.join($words, ""));
                if ($line != "") {
                    $title[] = $line;
                }
            }
        }
    }
    return contents($depth, strings.join($title, " "));
}

/**
 * The descendant elements of a local name, in document order.
 *
 * @param el {xml.Value} the element
 * @param local {string} the local name wanted
 * @param depth {int} how deep the walk is
 * @return {list of xml.Value} the elements
 * @throws {Error} kind "limit" past `MAX_NESTING` levels
 */
func dxDescendants(el as xml.Value, local as string, depth as int) {
    checkDepth($depth, "a table of contents");
    def out as list of xml.Value init [];
    for (def c in xml.children($el)) {
        if (xml.localName($c) == $local) {
            $out[] = $c;
        }
        for (def d in dxDescendants($c, $local, $depth + 1)) {
            $out[] = $d;
        }
    }
    return $out;
}

/**
 * The element holding a wrapper's content: a content control's `w:sdtContent`,
 * else the wrapper itself.
 *
 * @param src {bytes} the part
 * @param node {Node} the wrapper
 * @param closes {map of int to int} the part's element index
 * @return {Node} the content element
 */
func dxContent(src as bytes, node as Node, closes as map of int to int) {
    if (localName($node.name) != "sdt") {
        return $node;
    }
    def c as Node init dxFirst($src, $node, "sdtContent", $closes);
    if (not isNode($c)) {
        # an empty content control
        return Node{
            name: $node.name,
            start: $node.start,
            end: $node.end,
            openEnd: $node.openEnd,
            innerEnd: $node.openEnd,
            closed: true
        };
    }
    dxClosed($c);
    return $c;
}

/**
 * Read one paragraph: its role, list and alignment, and its runs. A page
 * break inside it splits it. Hidden runs (`w:vanish`) are left out, and so is
 * a paragraph whose mark is hidden when nothing else is in it.
 *
 * The inlines are gathered in a local list, and the text of runs that merge
 * into one inline in a list of pieces joined once, so a paragraph of many runs
 * reads in linear time; the finished list is moved into the block.
 *
 * @param acc {DxBlocksOut} the blocks so far and the complex fields open before it
 * @param src {bytes} the part
 * @param node {Node} the `w:p` element
 * @param ctx {DxContext} the read context
 * @return {DxBlocksOut} the accumulator with the paragraph and the fields open after it
 * @throws {Error} kind "docs" for malformed paragraph XML or a field out of order;
 *   kind "limit" past `MAX_INLINES` inlines, `MAX_NESTING` open fields or a
 *   document cap
 */
func dxParagraph(acc as DxBlocksOut, src as bytes, node as Node, ctx as DxContext) {
    def p as xml.Value init decodeLeaf($src, $node, dxNamesAt($ctx, $node.start));
    def proto as Block init blockOf("paragraph");
    def breakBefore as bool init false;
    def styleId as string init $ctx.defaultPara;
    def numId as string init "";
    def ilvl as int init -1;
    def outline as int init -1;
    def ppr as list of xml.Value init dxChild($p, "pPr");
    if (len($ppr) > 0) {
        for (def c in xml.children($ppr[0])) {
            def ln as string init xml.localName($c);
            if ($ln == "pStyle") {
                $styleId = dxAttr($c, "val");
            } elseif ($ln == "numPr") {
                $numId = dxChildVal($c, "numId");
                def il as string init dxChildVal($c, "ilvl");
                if ($il != "") {
                    $ilvl = dxInt($il, "a list level");
                }
            } elseif ($ln == "jc") {
                $proto.align = dxAlign(dxAttr($c, "val"));
            } elseif ($ln == "outlineLvl") {
                $outline = dxInt(dxAttr($c, "val"), "an outline level");
            } elseif ($ln == "pageBreakBefore") {
                $breakBefore = dxOn($c);
            }
        }
    }
    def styleHidden as bool init false;
    if (maps.has($ctx.paraStyles, $styleId)) {
        def ps as DxParaStyle init $ctx.paraStyles[$styleId];
        $styleHidden = $ps.vanish == 1;
        $proto.style = $ps.style;
        $proto.level = $ps.level;
        # A heading's own numbering (outline numbering) is not a list.
        if ($ps.style == "" or $ps.style == "quote" or $ps.style == "definition") {
            if ($numId == "") {
                $numId = $ps.numId;
            }
            if ($ilvl < 0) {
                $ilvl = $ps.ilvl;
            }
        }
    }
    if ($proto.style == "" and $outline >= 0 and $outline <= 5) {
        $proto.style = "heading";
        $proto.level = $outline + 1;
    }
    if ($numId != "" and $numId != "0" and maps.has($ctx.nums, $numId)) {
        $proto.listId = dxInt($numId, "a numbering id");
        $proto.listLevel = math.min(math.max($ilvl, 0), 8);
    }
    def runs as list of DxRun init dxCollect([], $p, "", "", $ctx, 0);
    def markHidden as bool init $styleHidden;
    if ($ctx.hides and len($ppr) > 0) {
        $markHidden = dxHidden($ppr[0], $ctx, $styleHidden);
    }
    # the inlines of the paragraph (or of its part up to a page break) so far
    def cur as list of Inline init [];
    # the text of the last inline of `cur` while runs still merge into it
    def pend as list of string init [];
    # characters read since they were last counted against MAX_TEXT
    def chars as int init 0;
    def split as bool init false;
    for (def run in $runs) {
        def rs as RunStyle init dxRunStyle($run.el, $ctx);
        def hidden as bool init $ctx.hides and dxHidden($run.el, $ctx, $styleHidden);
        for (def c in xml.children($run.el)) {
            def ln as string init xml.localName($c);
            if ($ln == "rPr") {
                continue;
            }
            if ($ln == "fldChar") {
                $acc = dxFieldChar($acc, dxAttr($c, "fldCharType"));
                continue;
            }
            def top as int init $acc.open - 1;
            if ($ln == "instrText" or $ln == "delInstrText") {
                if ($top >= 0 and not $acc.fields[$top].result) {
                    def piece as string init xml.text($c);
                    $acc = dxCountChars($acc, len($piece));
                    $acc.fields[$top].instr[] = $piece;
                }
                continue;
            }
            if ($hidden) {
                if ($ln == "footnoteReference" or $ln == "endnoteReference") {
                    $acc.tally.hidden = true;
                }
                continue;
            }
            def link as string init $run.link;
            if ($top >= 0) {
                if ($acc.fields[$top].pending) {
                    # inside a field's instruction: not text
                    continue;
                }
                if ($link == "") {
                    $link = $acc.fields[$top].within;
                }
            }
            if ($ln == "br" and dxAttr($c, "type") == "page") {
                $cur = dxJoinText($cur, $pend);
                $pend = [];
                $acc = dxCountInlines($acc, len($cur));
                if ($breakBefore) {
                    $acc = dxAddBlock($acc, pageBreak());
                    $breakBefore = false;
                }
                if ($proto.style == "rule") {
                    $cur = [];
                } elseif ($proto.style == "code") {
                    $cur = dxFoldCode($cur);
                }
                if (len($cur) > 0) {
                    # the empty halves of a paragraph that only breaks the page are left out
                    $acc = dxCountBlock($acc);
                    $acc.doc.blocks[] = $proto;
                    $acc.doc.blocks[len($acc.doc.blocks) - 1].inlines = $cur;
                }
                $cur = [];
                $acc = dxAddBlock($acc, pageBreak());
                $split = true;
                continue;
            }
            def text as string init "";
            def got as list of Inline init [];
            if ($ln == "t" or $ln == "delText") {
                $text = xml.text($c);
            } elseif ($ln == "noBreakHyphen") {
                $text = convert.fromCodepoint(0x2011);
            } elseif ($ln == "softHyphen") {
                $text = convert.fromCodepoint(0xAD);
            } elseif ($ln == "sym") {
                $text = convert.fromCodepoint(dxHex(dxAttr($c, "char")));
            } elseif ($ln == "tab" or $ln == "ptab") {
                $got[] = tab();
            } elseif ($ln == "br" or $ln == "cr") {
                $got[] = lineBreak();
            } elseif ($ln == "drawing") {
                $got = dxDrawing($c, $ctx);
            } elseif ($ln == "pict") {
                $got = dxPict($c, $ctx);
            } elseif ($ln == "AlternateContent") {
                $got = dxAlternate($c, $ctx);
            } elseif (($ln == "footnoteReference" or $ln == "endnoteReference") and $ctx.inNote) {
                # a note referring to a note: the reference is dropped, its text kept
                continue;
            } elseif ($ln == "footnoteReference") {
                $got[] = noteRef(dxRef($ctx.notes, dxAttr($c, "id"), "footnote"));
            } elseif ($ln == "endnoteReference") {
                $got[] = noteRef(dxRef($ctx.endnotes, dxAttr($c, "id"), "endnote"));
            } elseif ($ln == "commentReference") {
                def ci as Inline init inlineOf("comment");
                $ci.note = dxRef($ctx.comments, dxAttr($c, "id"), "comment");
                $got[] = $ci;
            } elseif ($ln == "footnoteRef" or $ln == "endnoteRef" or $ln == "annotationRef") {
                $got[] = inlineOf("dxmark");
            }
            if ($text != "") {
                $chars = $chars + len($text);
                def last as int init len($cur) - 1;
                if (len($pend) > 0 and $cur[$last].style == $rs and $cur[$last].link == $link and
                    $cur[$last].change == $run.change) {
                    $pend[] = $text;
                } else {
                    if (len($pend) > 0) {
                        $cur = dxJoinText($cur, $pend);
                    }
                    $pend = [$text];
                    if ($last + 1 >= MAX_INLINES) {
                        dxCheckInlines($last + 1);
                    }
                    $cur[] = Inline{
                        kind: "text",
                        text: "",
                        style: $rs,
                        link: $link,
                        media: "",
                        note: 0,
                        change: $run.change
                    };
                }
            }
            if (len($got) > 0 and len($pend) > 0) {
                $cur = dxJoinText($cur, $pend);
                $pend = [];
            }
            $chars = $chars + len($got);
            for (def x in $got) {
                def y as Inline init $x;
                if ($y.kind == "tab" or $y.kind == "break" or $y.kind == "image") {
                    $y.style = $rs;
                    $y.link = $link;
                }
                $y.change = $run.change;
                dxCheckInlines(len($cur));
                $cur[] = $y;
            }
        }
        if ($chars > 4096) {
            $acc = dxCountChars($acc, $chars);
            $chars = 0;
        }
    }
    $acc = dxCountChars($acc, $chars);
    $cur = dxJoinText($cur, $pend);
    $acc = dxCountInlines($acc, len($cur));
    if ($proto.style == "rule") {
        $cur = [];
    } elseif ($proto.style == "code") {
        $cur = dxFoldCode($cur);
    }
    if (len($cur) == 0 and ($split or $markHidden)) {
        return $acc;
    }
    if ($breakBefore) {
        $acc = dxAddBlock($acc, pageBreak());
    }
    $acc = dxCountBlock($acc);
    $acc.doc.blocks[] = $proto;
    $acc.doc.blocks[len($acc.doc.blocks) - 1].inlines = $cur;
    return $acc;
}

/**
 * Give the last inline the text of its pieces.
 *
 * @param cur {list of Inline} the inlines, moved in and out
 * @param pend {list of string} the pieces of the last inline's text, or none
 * @return {list of Inline} the inlines with the last one's text joined
 */
func dxJoinText(cur as list of Inline, pend as list of string) {
    if (len($pend) > 0) {
        $cur[len($cur) - 1].text = strings.join($pend, "");
    }
    return $cur;
}

/**
 * Refuse a paragraph that would pass `MAX_INLINES`.
 *
 * @param n {int} how many inlines the paragraph holds before one more
 * @throws {Error} kind "limit" when one more would pass the cap
 */
func dxCheckInlines(n as int) {
    if ($n >= MAX_INLINES) {
        failLimit("a paragraph of more than " + convert.toString(MAX_INLINES) + " inlines");
    }
}

/**
 * Apply one `w:fldChar` to the stack of open fields.
 *
 * @param acc {DxBlocksOut} the accumulator holding the stack, moved in and out
 * @param kind {string} its `fldCharType`
 * @return {DxBlocksOut} the accumulator with the stack updated
 * @throws {Error} kind "docs" for a separator or end without its begin, or an
 *   unknown type; kind "limit" past `MAX_NESTING` open fields
 */
func dxFieldChar(acc as DxBlocksOut, kind as string) {
    def top as int init $acc.open - 1;
    if ($kind == "begin") {
        if ($acc.open >= MAX_NESTING) {
            failLimit("more than " + convert.toString(MAX_NESTING) + " fields open at once");
        }
        def f as DxField init DxField{
            instr: [],
            result: false,
            link: "",
            within: "",
            pending: true
        };
        if ($top >= 0) {
            $f.within = $acc.fields[$top].within;
        }
        if ($acc.open < len($acc.fields)) {
            $acc.fields[$acc.open] = $f;
        } else {
            $acc.fields[] = $f;
        }
        $acc.open = $acc.open + 1;
    } elseif ($kind == "separate") {
        if ($top < 0) {
            fail("a field separator without its begin");
        }
        def link as string init dxFieldLink(strings.join($acc.fields[$top].instr, ""));
        def within as string init "";
        def pending as bool init false;
        if ($top > 0) {
            $within = $acc.fields[$top - 1].within;
            $pending = $acc.fields[$top - 1].pending;
        }
        if ($link != "") {
            $within = $link;
        }
        $acc.fields[$top].result = true;
        $acc.fields[$top].link = $link;
        $acc.fields[$top].within = $within;
        $acc.fields[$top].pending = $pending;
    } elseif ($kind == "end") {
        if ($top < 0) {
            fail("a field end without its begin");
        }
        $acc.open = $top;
    } else {
        fail("unknown field character type " + quoted($kind));
    }
    return $acc;
}

/**
 * A code paragraph's line breaks and tabs as `\n` and `\t` in its text, as
 * `fromDoctree` writes a code block.
 *
 * @param inlines {list of Inline} the paragraph's inlines
 * @return {list of Inline} the inlines with breaks and tabs folded into text
 */
func dxFoldCode(inlines as list of Inline) {
    def out as list of Inline init [];
    # The text of the last inline of `out`, joined once.
    def pend as list of string init [];
    for (def x in $inlines) {
        def y as Inline init $x;
        if ($x.kind == "break" or $x.kind == "tab") {
            $y = styled("\n", $x.style);
            if ($x.kind == "tab") {
                $y.text = "\t";
            }
            $y.link = $x.link;
            $y.change = $x.change;
        }
        def last as int init len($out) - 1;
        if ($y.kind == "text" and $last >= 0 and $out[$last].kind == "text" and $out[$last].style ==
            $y.style and
            $out[$last].link == $y.link and $out[$last].change == $y.change) {
            $pend[] = $y.text;
        } else {
            $out = dxJoinText($out, $pend);
            $pend = [$y.text];
            $out[] = $y;
        }
    }
    return dxJoinText($out, $pend);
}

/**
 * A paragraph alignment from `w:jc`.
 *
 * @param v {string} the `val`
 * @return {string} the model's alignment
 * @throws {Error} kind "docs" for an unknown value
 */
func dxAlign(v as string) {
    match ($v) {
        when "left", "start", "" { return ""; }
        when "center" { return "center"; }
        when "right", "end" { return "right"; }
        when "both", "distribute", "lowKashida", "mediumKashida", "highKashida", "thaiDistribute" {
            return "justify";
        }
    }
    fail("unknown paragraph alignment " + quoted($v));
}

/**
 * A hexadecimal code point (`w:sym`'s `char`).
 *
 * @param s {string} the hex digits
 * @return {int} the code point
 * @throws {Error} kind "docs" when it is not a hexadecimal code point
 */
func dxHex(s as string) {
    def out as int init 0;
    try {
        $out = convert.toInt($s, 16);
    } catch (e) {
        fail("a symbol character is not hexadecimal: " + quoted($s));
    }
    return $out;
}

/**
 * Look up a note or comment id.
 *
 * @param ids {map of string to int} id to index
 * @param id {string} the id
 * @param what {string} what it refers to, for the message
 * @return {int} the index
 * @throws {Error} kind "docs" for an id that is not there
 */
func dxRef(ids as map of string to int, id as string, what as string) {
    if (not maps.has($ids, $id)) {
        fail("a reference to " + $what + " " + quoted($id) + ", which the document does not hold");
    }
    return $ids[$id];
}

/**
 * The runs of a paragraph, in order, with the hyperlink and tracked change
 * around each; hyperlinks, simple fields, tracked changes, content controls
 * and smart tags are unwrapped. The runs are appended to `out`, moved in and
 * out, so nested wrappers do not copy what they hold.
 *
 * @param out {list of DxRun} the runs so far
 * @param el {xml.Value} the paragraph or a wrapper in it
 * @param link {string} the enclosing hyperlink's target
 * @param change {string} the enclosing tracked change
 * @param ctx {DxContext} the read context
 * @param depth {int} nesting depth
 * @return {list of DxRun} the runs so far and this element's
 */
func dxCollect(
    out as list of DxRun,
    el as xml.Value,
    link as string,
    change as string,
    ctx as DxContext,
    depth as int) {
    checkDepth($depth, "inline markup");
    for (def c in xml.children($el)) {
        def ln as string init xml.localName($c);
        if ($ln == "r") {
            $out[] = DxRun{el: $c, link: $link, change: $change};
        } elseif ($ln == "hyperlink") {
            $out = dxCollect($out, $c, dxLinkTarget($c, $ctx), $change, $ctx, $depth + 1);
        } elseif ($ln == "fldSimple") {
            def t as string init dxFieldLink(dxAttr($c, "instr"));
            if ($t == "") {
                $t = $link;
            }
            $out = dxCollect($out, $c, $t, $change, $ctx, $depth + 1);
        } elseif ($ln == "ins" or $ln == "moveTo") {
            $out = dxCollect($out, $c, $link, "insert", $ctx, $depth + 1);
        } elseif ($ln == "del" or $ln == "moveFrom") {
            $out = dxCollect($out, $c, $link, "delete", $ctx, $depth + 1);
        } elseif ($ln == "sdt") {
            for (def sc in dxChild($c, "sdtContent")) {
                $out = dxCollect($out, $sc, $link, $change, $ctx, $depth + 1);
            }
        } elseif ($ln == "smartTag" or $ln == "customXml" or $ln == "dir" or $ln == "bdo") {
            $out = dxCollect($out, $c, $link, $change, $ctx, $depth + 1);
        }
    }
    return $out;
}

/**
 * A `w:hyperlink`'s target: its relationship's URL, its anchor as `#name`, or both.
 *
 * @param h {xml.Value} the hyperlink element
 * @param ctx {DxContext} the read context
 * @return {string} the target
 * @throws {Error} kind "docs" for a relationship id the part does not have
 */
func dxLinkTarget(h as xml.Value, ctx as DxContext) {
    def target as string init "";
    def rid as string init dxAttr($h, "id");
    if ($rid != "") {
        if (not maps.has($ctx.rels.targets, $rid)) {
            fail("a hyperlink refers to relationship " + quoted($rid) +
                ", which the part does not have");
        }
        $target = $ctx.rels.targets[$rid];
    }
    def anchor as string init dxAttr($h, "anchor");
    if ($anchor != "") {
        $target = $target + "#" + $anchor;
    }
    return $target;
}

/**
 * The target of a `HYPERLINK` field instruction.
 *
 * @param instr {string} the field instruction
 * @return {string} the URL, with `#anchor` for `\l`, or `""` for another field
 */
func dxFieldLink(instr as string) {
    def toks as list of string init [];
    def quotedTok as list of bool init [];
    def cur as list of string init [];
    def inQuote as bool init false;
    def started as bool init false;
    for (def ch in strings.chars($instr)) {
        if ($inQuote) {
            if ($ch == "\"") {
                $toks[] = strings.join($cur, "");
                $quotedTok[] = true;
                $cur = [];
                $inQuote = false;
            } else {
                $cur[] = $ch;
            }
        } elseif ($ch == "\"") {
            if ($started) {
                $toks[] = strings.join($cur, "");
                $quotedTok[] = false;
                $cur = [];
                $started = false;
            }
            $inQuote = true;
        } elseif ($ch == " " or $ch == "\t" or $ch == "\n" or $ch == "\r") {
            if ($started) {
                $toks[] = strings.join($cur, "");
                $quotedTok[] = false;
                $cur = [];
                $started = false;
            }
        } else {
            $cur[] = $ch;
            $started = true;
        }
    }
    if ($started or $inQuote) {
        $toks[] = strings.join($cur, "");
        $quotedTok[] = $inQuote;
    }
    if (len($toks) == 0 or strings.upper($toks[0]) != "HYPERLINK") {
        return "";
    }
    def url as string init "";
    def anchor as string init "";
    def i as int init 1;
    while ($i < len($toks)) {
        def t as string init $toks[$i];
        if (not $quotedTok[$i] and strings.startsWith($t, "\\")) {
            def sw as string init strings.lower($t);
            if (($sw == "\\l" or $sw == "\\o" or $sw == "\\t") and $i + 1 < len($toks)) {
                if ($sw == "\\l") {
                    $anchor = $toks[$i + 1];
                }
                $i = $i + 2;
                continue;
            }
            $i = $i + 1;
            continue;
        }
        if ($url == "") {
            $url = $t;
        }
        $i = $i + 1;
    }
    if ($anchor != "") {
        return $url + "#" + $anchor;
    }
    return $url;
}

/**
 * A run's formatting: its character style, then its direct properties.
 *
 * @param r {xml.Value} the `w:r` element
 * @param ctx {DxContext} the read context
 * @return {RunStyle} the formatting
 */
func dxRunStyle(r as xml.Value, ctx as DxContext) {
    def rpr as list of xml.Value init dxChild($r, "rPr");
    if (len($rpr) == 0) {
        return plain();
    }
    def st as RunStyle init plain();
    def rs as string init dxChildVal($rpr[0], "rStyle");
    if ($rs != "" and maps.has($ctx.charStyles, $rs)) {
        $st = $ctx.charStyles[$rs];
    }
    $st = dxApplyRpr($st, $rpr[0]);
    return $st;
}

/**
 * A picture key: the media part, and the display size in pixels (0 for the
 * picture's own), until `dxResolve` names the picture.
 *
 * @param target {string} the media part's path
 * @param width {int} display width in pixels, or 0
 * @param height {int} display height in pixels, or 0
 * @return {string} the key
 */
func dxMediaKey(target as string, width as int, height as int) {
    return $target + "\n" + convert.toString($width) + "\n" + convert.toString($height);
}

/**
 * The media part an image relationship points at, or `""` for a linked
 * (external) picture.
 *
 * @param rid {string} the relationship id
 * @param ctx {DxContext} the read context
 * @return {string} the part path, or `""`
 * @throws {Error} kind "docs" for a relationship id the part does not have
 */
func dxImageTarget(rid as string, ctx as DxContext) {
    if (not maps.has($ctx.rels.targets, $rid)) {
        fail("a picture refers to relationship " + quoted($rid) + ", which the part does not have");
    }
    if (maps.has($ctx.rels.external, $rid)) {
        return "";
    }
    return $ctx.rels.targets[$rid];
}

/**
 * A DrawingML picture (`w:drawing`), inline or anchored.
 *
 * @param d {xml.Value} the `w:drawing` element
 * @param ctx {DxContext} the read context
 * @return {list of Inline} the image inline, or nothing for a drawing that is not a picture
 */
func dxDrawing(d as xml.Value, ctx as DxContext) {
    for (def c in xml.children($d)) {
        def ln as string init xml.localName($c);
        if ($ln != "inline" and $ln != "anchor") {
            continue;
        }
        def blip as list of xml.Value init dxFind($c, "blip", 0);
        if (len($blip) == 0 or dxAttr($blip[0], "embed") == "") {
            return [];
        }
        def target as string init dxImageTarget(dxAttr($blip[0], "embed"), $ctx);
        if ($target == "") {
            return [];
        }
        def w as int init 0;
        def h as int init 0;
        for (def ext in dxChild($c, "extent")) {
            $w = (dxInt(dxAttr($ext, "cx"), "a picture width") + DX_EMU_PER_PX // 2) //
                DX_EMU_PER_PX;
            $h = (dxInt(dxAttr($ext, "cy"), "a picture height") + DX_EMU_PER_PX // 2) //
                DX_EMU_PER_PX;
        }
        def alt as string init "";
        for (def pr in dxChild($c, "docPr")) {
            $alt = dxAttr($pr, "descr");
            if ($alt == "") {
                $alt = dxAttr($pr, "title");
            }
        }
        return [image(dxMediaKey($target, $w, $h), $alt)];
    }
    return [];
}

/**
 * A VML picture (`w:pict` with `v:imagedata`).
 *
 * @param p {xml.Value} the `w:pict` element
 * @param ctx {DxContext} the read context
 * @return {list of Inline} the image inline, or nothing for a shape that is not a picture
 */
func dxPict(p as xml.Value, ctx as DxContext) {
    def data as list of xml.Value init dxFind($p, "imagedata", 0);
    if (len($data) == 0 or dxAttr($data[0], "id") == "") {
        return [];
    }
    def target as string init dxImageTarget(dxAttr($data[0], "id"), $ctx);
    if ($target == "") {
        return [];
    }
    return [image(dxMediaKey($target, 0, 0), dxAttr($data[0], "title"))];
}

/**
 * Markup-compatibility content: the pictures of its first choice.
 *
 * @param ac {xml.Value} the `mc:AlternateContent` element
 * @param ctx {DxContext} the read context
 * @return {list of Inline} the image inlines
 */
func dxAlternate(ac as xml.Value, ctx as DxContext) {
    def out as list of Inline init [];
    for (def choice in dxChild($ac, "Choice")) {
        for (def c in xml.children($choice)) {
            def ln as string init xml.localName($c);
            def got as list of Inline init [];
            if ($ln == "drawing") {
                $got = dxDrawing($c, $ctx);
            } elseif ($ln == "pict") {
                $got = dxPict($c, $ctx);
            }
            for (def x in $got) {
                $out[] = $x;
            }
        }
    }
    return $out;
}

/**
 * Read a table: rows, cells with their spans (a cell a vertical merge covers
 * is left out of its row), leading header rows, nested tables. Every cell
 * counts its span against `MAX_CELLS` before it is read, and a row without
 * cells counts as one.
 *
 * @param acc {DxBlocksOut} the blocks so far, moved in and out
 * @param src {bytes} the part
 * @param node {Node} the `w:tbl` element
 * @param ctx {DxContext} the read context
 * @param depth {int} nesting depth
 * @return {DxBlocksOut} the accumulator with the table, or unchanged for a
 *   table without rows
 * @throws {Error} kind "docs" for a merge with nothing to continue or a span
 *   or grid offset below its minimum; kind "limit" for a span or offset past
 *   `MAX_SPAN`, past `MAX_CELLS` cells or a document cap
 */
func dxTable(acc as DxBlocksOut, src as bytes, node as Node, ctx as DxContext, depth as int) {
    checkDepth($depth, "a table");
    def rows as list of Row init [];
    def headerRows as int init 0;
    def inHeader as bool init true;
    # Per grid column: the index (into `spans`) of a vertical merge's first cell, or -1.
    def origin as list of int init [];
    # Per cell read, in order: how many rows it spans.
    def spans as list of int init [];
    for (def tr in dxUnwrap([], $src, $node, "tr", $ctx.closes, 0)) {
        def col as int init 0;
        def header as bool init false;
        def trPr as Node init dxFirst($src, $tr, "trPr", $ctx.closes);
        if (isNode($trPr)) {
            def pr as xml.Value init decodeLeaf($src, $trPr, dxNamesAt($ctx, $trPr.start));
            for (def h in dxChild($pr, "tblHeader")) {
                $header = dxOn($h);
            }
            $col = dxGridCount(dxChildVal($pr, "gridBefore"), "a grid offset (w:gridBefore)", 0);
            dxGridCount(dxChildVal($pr, "gridAfter"), "a grid offset (w:gridAfter)", 0);
        }
        def cells as list of Cell init [];
        if ($col > 0) {
            # the model has no offset: an empty cell keeps the columns after it in place
            $acc = dxCountCells($acc, $col);
            def gap as Cell init cell([]);
            $gap.colspan = $col;
            $cells[] = $gap;
            $spans[] = 1;
            for (def k in 0..$col) {
                if ($k < len($origin)) {
                    $origin[$k] = -1;
                } else {
                    $origin[] = -1;
                }
            }
        }
        for (def tc in dxUnwrap([], $src, $tr, "tc", $ctx.closes, 0)) {
            def span as int init 1;
            def merge as string init "";
            def tcPr as Node init dxFirst($src, $tc, "tcPr", $ctx.closes);
            if (isNode($tcPr)) {
                def pr as xml.Value init decodeLeaf($src, $tcPr, dxNamesAt($ctx, $tcPr.start));
                $span = dxGridCount(dxChildVal($pr, "gridSpan"), "a column span (w:gridSpan)", 1);
                for (def vm in dxChild($pr, "vMerge")) {
                    $merge = dxAttr($vm, "val");
                    if ($merge == "") {
                        $merge = "continue";
                    }
                }
            }
            $acc = dxCountCells($acc, $span);
            while (len($origin) < $col + $span) {
                $origin[] = -1;
            }
            if ($merge == "continue") {
                def o as int init $origin[$col];
                if ($o < 0) {
                    fail("a table cell continues a vertical merge that no cell above starts");
                }
                if ($spans[$o] >= MAX_SPAN) {
                    failLimit("a table cell spans more than " + convert.toString(MAX_SPAN) +
                        " rows");
                }
                $spans[$o] = $spans[$o] + 1;
                $col = $col + $span;
                continue;
            }
            if ($merge != "" and $merge != "restart") {
                fail("unknown vertical merge " + quoted($merge));
            }
            def got as DxBlocksOut init dxBlocks(
                dxNoBlocks($acc.tally),
                $src,
                $tc.openEnd,
                $tc.innerEnd,
                $ctx,
                $depth);
            dxFieldsClosed($got);
            $acc.tally = $got.tally;
            def c as Cell init cell($got.doc.blocks);
            $c.colspan = $span;
            for (def k in $col..$col + $span) {
                if ($merge == "restart") {
                    $origin[$k] = len($spans);
                } else {
                    $origin[$k] = -1;
                }
            }
            $spans[] = 1;
            $cells[] = $c;
            $col = $col + $span;
        }
        if (len($cells) == 0) {
            $acc = dxCountCells($acc, 1);
        }
        if ($header and $inHeader) {
            $headerRows = $headerRows + 1;
        } else {
            $inHeader = false;
        }
        $rows[] = Row{cells: $cells};
    }
    if (len($rows) == 0) {
        return $acc;
    }
    # The row spans counted above, onto the cells they belong to.
    def k as int init 0;
    for (def ri in 0..len($rows)) {
        for (def ci in 0..len($rows[$ri].cells)) {
            if ($spans[$k] > 1) {
                $rows[$ri].cells[$ci].rowspan = $spans[$k];
            }
            $k = $k + 1;
        }
    }
    $acc = dxAddBlock($acc, table($rows, $headerRows));
    return $acc;
}

/**
 * A span or grid offset of a table row or cell, checked against `MAX_SPAN`.
 *
 * @param v {string} the `val` as written, `""` when absent
 * @param what {string} what it is, for the message
 * @param least {int} its smallest valid value, also its value when absent
 * @return {int} the number
 * @throws {Error} kind "docs" for a value that is not an integer or is below
 *   `least`; kind "limit" past `MAX_SPAN`
 */
func dxGridCount(v as string, what as string, least as int) {
    if ($v == "") {
        return $least;
    }
    def n as int init dxInt($v, $what);
    if ($n < $least) {
        fail($what + " of " + quoted($v) + " is below " + convert.toString($least));
    }
    if ($n > MAX_SPAN) {
        failLimit($what + " of " + quoted($v) + " is past " + convert.toString(MAX_SPAN));
    }
    return $n;
}

/**
 * Count table cells against `MAX_CELLS`.
 *
 * @param acc {DxBlocksOut} the accumulator, moved in and out
 * @param n {int} how many grid cells one cell covers
 * @return {DxBlocksOut} the accumulator with them counted
 * @throws {Error} kind "limit" past `MAX_CELLS` cells in the document
 */
func dxCountCells(acc as DxBlocksOut, n as int) {
    $acc.tally.cells = $acc.tally.cells + $n;
    if ($acc.tally.cells > MAX_CELLS) {
        failLimit("more than " + convert.toString(MAX_CELLS) + " table cells");
    }
    return $acc;
}

/**
 * The child elements of a local name, looking through the content controls
 * and custom XML that may wrap them (a table's rows, a row's cells).
 *
 * @param out {list of Node} the elements so far, moved in and out
 * @param src {bytes} the part
 * @param node {Node} the parent
 * @param local {string} the local name wanted
 * @param closes {map of int to int} the part's element index
 * @param depth {int} nesting depth
 * @return {list of Node} the elements so far and these, in order
 */
func dxUnwrap(
    out as list of Node,
    src as bytes,
    node as Node,
    local as string,
    closes as map of int to int,
    depth as int) {
    checkDepth($depth, "a content control");
    def child as Node init dxNext($src, $node.openEnd, $node.innerEnd, $closes);
    while (isNode($child)) {
        dxClosed($child);
        def ln as string init localName($child.name);
        if ($ln == $local) {
            $out[] = $child;
        } elseif ($ln == "sdt" or $ln == "customXml") {
            $out = dxUnwrap(
                $out,
                $src,
                dxContent($src, $child, $closes),
                $local,
                $closes,
                $depth + 1);
        }
        $child = dxNext($src, $child.end, $node.innerEnd, $closes);
    }
    return $out;
}

/**
 * The first child element of a local name.
 *
 * @param src {bytes} the part
 * @param node {Node} the parent
 * @param local {string} the local name wanted
 * @param closes {map of int to int} the part's element index
 * @return {Node} the child, or a missing node
 */
func dxFirst(src as bytes, node as Node, local as string, closes as map of int to int) {
    def child as Node init dxNext($src, $node.openEnd, $node.innerEnd, $closes);
    while (isNode($child)) {
        if (localName($child.name) == $local) {
            return $child;
        }
        $child = dxNext($src, $child.end, $node.innerEnd, $closes);
    }
    return missingNode();
}

/**
 * The next direct child element, as `nextChild` finds it (an open tag
 * without its `>` is an error here), but taking the end
 * of an indexed element (`DX_INDEXED`) from the part's index instead of
 * searching for it: the search walks the element's whole content when it
 * nests its own name, which would make every level of nested tables or
 * content controls cost the size of what it holds.
 *
 * @param src {bytes} the part
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @param closes {map of int to int} the part's element index
 * @return {Node} the next child, or a missing node
 */
func dxNext(src as bytes, from as int, limit as int, closes as map of int to int) {
    def at as int init $from;
    while ($at < $limit) {
        def lt as int init indexOfByte($src, LT_PROBE, $at, $limit);
        if ($lt < 0) {
            return missingNode();
        }
        def skip as int init skipNonElement($src, $lt, $limit);
        if ($skip >= 0) {
            $at = $skip;
            continue;
        }
        if (maps.has($closes, $lt)) {
            return dxIndexedNode($src, $lt, $limit, $closes[$lt]);
        }
        def node as Node init readNode($src, $lt, $limit);
        if ($node.start < 0) {
            fail("the tag " + quoted($node.name) + " is not terminated");
        }
        return $node;
    }
    return missingNode();
}

/**
 * An indexed element as a node.
 *
 * @param src {bytes} the part
 * @param lt {int} the offset of its `<`
 * @param limit {int} the offset the element must end before
 * @param close {int} the offset of its close tag's `<`, -1 when it has none
 * @return {Node} the element; not closed when its close tag is missing or
 *   past `limit`
 */
func dxIndexedNode(src as bytes, lt as int, limit as int, close as int) {
    def nameEnd as int init $lt + 1;
    while ($nameEnd < $limit and not isNameEnd($src[$nameEnd])) {
        $nameEnd = $nameEnd + 1;
    }
    def name as string init byteText($src, $lt + 1, $nameEnd);
    def openEnd as int init endOfOpenTag($src, $nameEnd, $limit);
    if ($openEnd < 0 or $close < 0 or $close >= $limit) {
        return Node{
            name: $name,
            start: $lt,
            end: $limit,
            openEnd: math.max($openEnd, $nameEnd),
            innerEnd: $limit,
            closed: false
        };
    }
    def gt as int init indexOfByte($src, GT_PROBE, $close, $limit);
    if ($gt < 0) {
        $gt = $limit - 1;
    }
    return Node{
        name: $name,
        start: $lt,
        end: $gt + 1,
        openEnd: $openEnd,
        innerEnd: $close,
        closed: true
    };
}

/**
 * Index a part's elements of the names the block walk descends
 * (`DX_INDEXED`, whatever their prefix): for each open tag that is not
 * self-closing, the offset of its close tag. Built from native searches for
 * the names, so it costs one pass over the part per name and one step per
 * tag of those names; tags inside comments, CDATA sections and processing
 * instructions are not counted.
 *
 * @param src {bytes} the part
 * @return {map of int to int} open tag offset to close tag offset, -1 when unclosed
 * @throws {Error} kind "docs" for a close tag without its open tag or an
 *   unterminated tag; kind "limit" when one name nests past `MAX_NESTING`
 */
func dxIndex(src as bytes) {
    def skips as list of int init dxSkipRanges($src);
    def closes as map of int to int init {};
    for (def local in DX_INDEXED) {
        $closes = dxIndexName($closes, $src, $skips, $local);
    }
    return $closes;
}

/**
 * Add one local name's elements to the index.
 *
 * @param closes {map of int to int} the index so far, moved in and out
 * @param src {bytes} the part
 * @param skips {list of int} the ranges to leave out (`dxSkipRanges`)
 * @param local {string} the local name
 * @return {map of int to int} the index with this name's elements
 * @throws {Error} as `dxIndex`
 */
func dxIndexName(closes as map of int to int, src as bytes, skips as list of int, local as string) {
    def n as int init len($src);
    def colonProbe as bytes init probeOf(":" + $local);
    def openProbe as bytes init probeOf("<" + $local);
    def closeProbe as bytes init probeOf("</" + $local);
    def nc as int init indexOfByte($src, $colonProbe, 0, $n);
    def no as int init indexOfByte($src, $openProbe, 0, $n);
    def nx as int init indexOfByte($src, $closeProbe, 0, $n);
    # written tag name to the offsets of its open tags not closed yet
    def stacks as map of string to list of int init {};
    while ($nc >= 0 or $no >= 0 or $nx >= 0) {
        def at as int init -1;
        def isClose as bool init false;
        def nameStart as int init 0;
        def after as int init 0;
        if ($nc >= 0 and ($no < 0 or $nc < $no) and ($nx < 0 or $nc < $nx)) {
            # a prefixed name: the prefix runs back from the colon to `<` or `</`
            def h as int init $nc;
            $nc = indexOfByte($src, $colonProbe, $h + 1, $n);
            $after = $h + len($colonProbe);
            if ($after < $n and not isNameEnd($src[$after])) {
                continue;
            }
            def p as int init $h;
            while ($p > 0 and $h - $p < 64 and dxPrefixByte($src[$p - 1])) {
                $p = $p - 1;
            }
            if ($p == $h or $p == 0) {
                continue;
            }
            $nameStart = $p;
            if ($src[$p - 1] == LT) {
                $at = $p - 1;
            } elseif ($src[$p - 1] == SLASH and $p >= 2 and $src[$p - 2] == LT) {
                $at = $p - 2;
                $isClose = true;
            } else {
                continue;
            }
        } elseif ($no >= 0 and ($nx < 0 or $no < $nx)) {
            $at = $no;
            $no = indexOfByte($src, $openProbe, $at + 1, $n);
            $nameStart = $at + 1;
            $after = $at + len($openProbe);
        } else {
            $at = $nx;
            $nx = indexOfByte($src, $closeProbe, $at + 1, $n);
            $nameStart = $at + 2;
            $after = $at + len($closeProbe);
            $isClose = true;
        }
        if ($after < $n and not isNameEnd($src[$after])) {
            # a longer name (`w:tcPr` for `tc`)
            continue;
        }
        if (dxSkipped($skips, $at)) {
            continue;
        }
        def name as string init byteText($src, $nameStart, $after);
        if ($isClose) {
            if (not isCloseEnd($src, $after, $n)) {
                continue;
            }
            if (not maps.has($stacks, $name) or len($stacks[$name]) == 0) {
                fail("the close tag " + quoted("</" + $name + ">") + " has no open tag");
            }
            def top as int init len($stacks[$name]) - 1;
            $closes[$stacks[$name][$top]] = $at;
            $stacks[$name] = $stacks[$name][..$top];
            continue;
        }
        def openEnd as int init endOfOpenTag($src, $after, $n);
        if ($openEnd < 0) {
            fail("the tag " + quoted("<" + $name) + " is not terminated");
        }
        if ($src[$openEnd - 2] == SLASH) {
            continue;
        }
        if (not maps.has($stacks, $name)) {
            $stacks[$name] = [];
        }
        $stacks[$name][] = $at;
        $closes[$at] = -1;
        if (len($stacks[$name]) > MAX_NESTING) {
            failLimit(quoted($name) + " nested more than " + convert.toString(MAX_NESTING) +
                " deep");
        }
    }
    return $closes;
}

/**
 * Whether a byte may stand in a namespace prefix.
 *
 * @param b {int} the byte
 * @return {bool} whether it is a letter, digit, `-`, `_`, `.` or a non-ASCII byte
 */
func dxPrefixByte(b as int) {
    return ($b >= 0x61 and $b <= 0x7a) or ($b >= 0x41 and $b <= 0x5a) or
        ($b >= 0x30 and $b <=
        0x39) or
        $b == 0x2d or $b == 0x5f or $b == 0x2e or $b >= 0x80;
}

/**
 * The comments, CDATA sections, processing instructions and declarations of
 * a part, whose content holds no tags.
 *
 * @param src {bytes} the part
 * @return {list of int} start and end offsets, two per range, in order
 * @throws {Error} kind "docs" for one that is not terminated
 */
func dxSkipRanges(src as bytes) {
    def out as list of int init [];
    def n as int init len($src);
    def bang as bytes init probeOf("<!");
    def quest as bytes init probeOf("<?");
    def at as int init 0;
    while ($at < $n) {
        def b as int init indexOfByte($src, $bang, $at, $n);
        def q as int init indexOfByte($src, $quest, $at, $n);
        def s as int init $b;
        if ($s < 0 or ($q >= 0 and $q < $s)) {
            $s = $q;
        }
        if ($s < 0) {
            break;
        }
        def open as string init "<?";
        def term as string init "?>";
        if ($s == $b) {
            $open = "<!";
            $term = ">";
            if (matchesAt($src, $s, COMMENT_PROBE)) {
                $open = "<!--";
                $term = "-->";
            } elseif (matchesAt($src, $s, CDATA_PROBE)) {
                $open = "<![CDATA[";
                $term = "]]>";
            }
        }
        def e as int init indexOfByte($src, probeOf($term), $s + len($open), $n);
        if ($e < 0) {
            fail("a " + quoted($open) + " is not terminated");
        }
        $out[] = $s;
        $out[] = $e + len($term);
        $at = $e + len($term);
    }
    return $out;
}

/**
 * Whether an offset lies in one of the ranges `dxSkipRanges` found.
 *
 * @param skips {list of int} start and end offsets, two per range, in order
 * @param at {int} the offset
 * @return {bool} whether it is inside a range
 */
func dxSkipped(skips as list of int, at as int) {
    def lo as int init 0;
    def hi as int init len($skips) // 2;
    while ($lo < $hi) {
        def mid as int init ($lo + $hi) // 2;
        if ($skips[2 * $mid + 1] <= $at) {
            $lo = $mid + 1;
        } else {
            $hi = $mid;
        }
    }
    return $lo < len($skips) // 2 and $skips[2 * $lo] <= $at;
}

/**
 * The page size and margins of the section properties.
 *
 * @param sect {xml.Value} the `w:sectPr` element
 * @param base {Page} the page to start from
 * @return {Page} the page
 * @throws {Error} kind "docs" for a page width or height that is not positive
 */
func dxPage(sect as xml.Value, base as Page) {
    def pg as Page init $base;
    for (def sz in dxChild($sect, "pgSz")) {
        if (dxHasAttr($sz, "w")) {
            $pg.width = dxInt(dxAttr($sz, "w"), "a page width");
        }
        if (dxHasAttr($sz, "h")) {
            $pg.height = dxInt(dxAttr($sz, "h"), "a page height");
        }
        if ($pg.width <= 0 or $pg.height <= 0) {
            fail("a page of " + convert.toString($pg.width) + " by " +
                convert.toString($pg.height) +
                " twips: the size must be positive");
        }
    }
    for (def m in dxChild($sect, "pgMar")) {
        if (dxHasAttr($m, "top")) {
            # Word writes a negative top or bottom margin for "exactly this
            # margin, text may run into the header"; the size is what counts.
            $pg.marginTop = math.abs(dxInt(dxAttr($m, "top"), "a page margin"));
        }
        if (dxHasAttr($m, "bottom")) {
            $pg.marginBottom = math.abs(dxInt(dxAttr($m, "bottom"), "a page margin"));
        }
        if (dxHasAttr($m, "left")) {
            $pg.marginLeft = dxInt(dxAttr($m, "left"), "a page margin");
        }
        if (dxHasAttr($m, "right")) {
            $pg.marginRight = dxInt(dxAttr($m, "right"), "a page margin");
        }
    }
    return $pg;
}

/**
 * The part of the section's default header or footer.
 *
 * @param sect {xml.Value} the `w:sectPr` element
 * @param local {string} `"headerReference"` or `"footerReference"`
 * @param rels {DxRels} the main document's relationships
 * @return {string} the part path, or `""` for none
 * @throws {Error} kind "docs" for a relationship id the document does not have
 */
func dxSectionPart(sect as xml.Value, local as string, rels as DxRels) {
    for (def c in xml.children($sect)) {
        if (xml.localName($c) != $local) {
            continue;
        }
        def t as string init dxAttr($c, "type");
        if ($t != "" and $t != "default") {
            continue;
        }
        def rid as string init dxAttr($c, "id");
        if (not maps.has($rels.targets, $rid) or maps.has($rels.external, $rid)) {
            fail("a " + $local + " refers to relationship " + quoted($rid) +
                ", which the document does not have");
        }
        return $rels.targets[$rid];
    }
    return "";
}

/**
 * A date as the model holds it: an ISO 8601 date unchanged, anything else
 * (a date in a local format, one that does not exist) as `""`, since it is only metadata.
 *
 * @param v {string} the date as written
 * @return {string} the date, or `""`
 */
func dxDate(v as string) {
    if (normalDate($v) != "") {
        return $v;
    }
    return "";
}

/**
 * Document properties from `docProps/core.xml`.
 *
 * @param root {xml.Value} the decoded part
 * @return {Meta} the properties
 */
func dxMeta(root as xml.Value) {
    def m as Meta init emptyMeta();
    for (def c in xml.children($root)) {
        def v as string init strings.trim(xml.text($c));
        match (xml.localName($c)) {
            when "title" { $m.title = $v; }
            when "subject" { $m.subject = $v; }
            when "creator" { $m.author = $v; }
            when "keywords" { $m.keywords = $v; }
            when "description" { $m.description = $v; }
            when "language" { $m.language = $v; }
            when "created" { $m.created = dxDate($v); }
            when "modified" { $m.modified = dxDate($v); }
        }
    }
    return $m;
}

/**
 * The list and picture references in blocks, tables included.
 *
 * @param blocks {list of Block} the blocks
 * @param depth {int} table nesting depth
 * @return {DxRefs} the references, in document order
 */
func dxRefsOf(blocks as list of Block, depth as int) {
    checkDepth($depth, "a table");
    def nums as list of int init [];
    def media as list of string init [];
    for (def b in $blocks) {
        if ($b.listId > 0) {
            $nums[] = $b.listId;
        }
        for (def x in $b.inlines) {
            if ($x.kind == "image") {
                $media[] = $x.media;
            }
        }
        for (def r in $b.rows) {
            for (def c in $r.cells) {
                def sub as DxRefs init dxRefsOf($c.blocks, $depth + 1);
                for (def n in $sub.nums) {
                    $nums[] = $n;
                }
                for (def m in $sub.media) {
                    $media[] = $m;
                }
            }
        }
    }
    return DxRefs{nums: $nums, media: $media};
}

/**
 * Number the lists and name the pictures the walk found, in first-use order
 * (body, header, footer, notes).
 *
 * @param d {Document} the document as walked
 * @param nums {map of string to ListDef} numbering id to its list definition
 * @param parts {map of string to bytes} the archive's members
 * @return {DxFound} the lists and pictures, and how to rewrite the references
 * @throws {Error} kind "docs" for a picture part that is missing or damaged
 */
func dxResolve(d as Document, nums as map of string to ListDef, parts as map of string to bytes) {
    def listMap as map of int to int init {};
    def mediaMap as map of string to string init {};
    def byPath as map of string to string init {};
    def used as map of string to bool init {};
    def held as int init 0;
    # part path to the number its next media tries first
    def next as map of string to int init {};
    def lists as list of ListDef init [];
    def media as list of Media init [];
    def types as list of string init ["image/png", "image/jpeg", "image/gif"];
    for (def g in 0..3 + len($d.notes)) {
        def refs as DxRefs init DxRefs{nums: [], media: []};
        if ($g == 0) {
            $refs = dxRefsOf($d.blocks, 0);
        } elseif ($g == 1) {
            $refs = dxRefsOf($d.header, 0);
        } elseif ($g == 2) {
            $refs = dxRefsOf($d.footer, 0);
        } else {
            $refs = dxRefsOf($d.notes[$g - 3].blocks, 0);
        }
        for (def n in $refs.nums) {
            if (not maps.has($listMap, $n)) {
                $lists[] = $nums[convert.toString($n)];
                $listMap[$n] = len($lists);
            }
        }
        for (def key in $refs.media) {
            if (maps.has($mediaMap, $key)) {
                continue;
            }
            def bits as list of string init strings.split($key, "\n");
            def part as string init $bits[0];
            def unsized as bool init $bits[1] == "0" or $bits[2] == "0";
            if (maps.has($byPath, $part) and ($unsized or $byPath[$part] == "")) {
                $mediaMap[$key] = $byPath[$part];
                continue;
            }
            if (not maps.has($parts, $part)) {
                fail("not a DOCX file: no " + quoted($part) + " member");
            }
            def info as list of int init dxPictureInfo($parts[$part], $part);
            if ($info[0] < 0) {
                $byPath[$part] = "";
                $mediaMap[$key] = "";
                continue;
            }
            def w as int init convert.toInt($bits[1]);
            def h as int init convert.toInt($bits[2]);
            if ($w <= 0 or $h <= 0) {
                $w = $info[1];
                $h = $info[2];
            }
            # one media per size a picture is shown at; a drawing without a size
            # takes the picture as it was first shown
            def shownAs as string init dxMediaKey($part, $w, $h);
            if (maps.has($byPath, $shownAs)) {
                $mediaMap[$key] = $byPath[$shownAs];
                continue;
            }
            $held = countPictures($held, len($parts[$part]));
            def from as int init 2;
            if (maps.has($next, $part)) {
                $from = $next[$part];
                $next[$part] = $from + 1;
            } else {
                $next[$part] = 2;
            }
            def name as string init dxMediaName($part, $used, $from);
            $used[strings.lower($name)] = true;
            $media[] = Media{
                name: $name,
                contentType: $types[$info[0]],
                data: $parts[$part],
                width: math.max($w, 1),
                height: math.max($h, 1)
            };
            $byPath[$shownAs] = $name;
            if (not maps.has($byPath, $part)) {
                $byPath[$part] = $name;
            }
            $mediaMap[$key] = $name;
        }
    }
    return DxFound{lists: $lists, media: $media, listMap: $listMap, mediaMap: $mediaMap};
}

/**
 * A picture's format and size, or format -1 for a format this deck does not
 * hold (EMF, WMF, TIFF, SVG, ...).
 *
 * @param data {bytes} the picture
 * @param name {string} its part path, for the message
 * @return {list of int} `[format, width, height]` as `pictureInfo` gives it, or `[-1, 0, 0]`
 * @throws {Error} kind "docs" for a PNG, JPEG or GIF that is damaged
 */
func dxPictureInfo(data as bytes, name as string) {
    if (len($data) < 4) {
        return [-1, 0, 0];
    }
    def head as string init strings.upper(encoding.toText("hex", $data[..4]));
    if (not strings.startsWith($head, "89504E47") and not strings.startsWith($head, "FFD8FF") and
        not strings.startsWith($head, "47494638")) {
        return [-1, 0, 0];
    }
    def out as list of int init [];
    try {
        $out = pictureInfo($data);
    } catch (e) {
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("the picture " + quoted($name) + " is damaged: " + $e.message);
    }
    return $out;
}

/**
 * A unique media name from a part's file name, percent-decoded.
 *
 * @param part {string} the media part's path
 * @param used {map of string to bool} the names already taken, in lower case
 * @param from {int} the number to try first when the name is taken
 * @return {string} the name
 */
func dxMediaName(part as string, used as map of string to bool, from as int) {
    def slash as int init strings.lastIndexOf($part, "/");
    def base as string init plainPartName($part[$slash + 1..]);
    if (not maps.has($used, strings.lower($base))) {
        return $base;
    }
    def dot as int init strings.lastIndexOf($base, ".");
    def stem as string init $base;
    def ext as string init "";
    if ($dot > 0) {
        $stem = $base[..$dot];
        $ext = $base[$dot..];
    }
    def n as int init $from;
    while (maps.has($used, strings.lower($stem + "-" + convert.toString($n) + $ext))) {
        $n = $n + 1;
    }
    return $stem + "-" + convert.toString($n) + $ext;
}

/**
 * Whether a block refers to a list, a picture or a note mark, or holds a table.
 *
 * @param b {Block} the block
 * @return {bool} whether `dxRemapBlock` has anything to do
 */
func dxNeedsRemap(b as Block) {
    if ($b.listId > 0 or len($b.rows) > 0) {
        return true;
    }
    for (def x in $b.inlines) {
        if ($x.kind == "image" or $x.kind == "dxmark") {
            return true;
        }
    }
    return false;
}

/**
 * Rewrite blocks to the numbered lists and named pictures.
 *
 * @param blocks {list of Block} the blocks
 * @param listMap {map of int to int} numbering id to list number
 * @param mediaMap {map of string to string} picture key to media name, `""` to drop
 * @param depth {int} table nesting depth
 * @return {list of Block} the blocks
 */
func dxRemap(
    blocks as list of Block,
    listMap as map of int to int,
    mediaMap as map of string to string,
    depth as int) {
    checkDepth($depth, "a table");
    def out as list of Block init [];
    for (def b in $blocks) {
        $out[] = dxRemapBlock($b, $listMap, $mediaMap, $depth);
    }
    return $out;
}

/**
 * Rewrite one block to the numbered lists and named pictures, dropping the
 * marks notes draw their numbers with and pictures this deck does not hold.
 *
 * @param b {Block} the block
 * @param listMap {map of int to int} numbering id to list number
 * @param mediaMap {map of string to string} picture key to media name, `""` to drop
 * @param depth {int} table nesting depth
 * @return {Block} the block
 */
func dxRemapBlock(
    b as Block,
    listMap as map of int to int,
    mediaMap as map of string to string,
    depth as int) {
    def nb as Block init $b;
    if ($nb.listId > 0) {
        $nb.listId = $listMap[$nb.listId];
    }
    def inl as list of Inline init [];
    for (def x in $b.inlines) {
        if ($x.kind == "dxmark") {
            continue;
        }
        if ($x.kind == "image") {
            def name as string init $mediaMap[$x.media];
            if ($name == "") {
                continue;
            }
            def y as Inline init $x;
            $y.media = $name;
            $inl[] = $y;
            continue;
        }
        $inl[] = $x;
    }
    $nb.inlines = $inl;
    for (def ri in 0..len($nb.rows)) {
        for (def ci in 0..len($nb.rows[$ri].cells)) {
            $nb.rows[$ri].cells[$ci].blocks = dxRemap(
                $b.rows[$ri].cells[$ci].blocks,
                $listMap,
                $mediaMap,
                $depth + 1);
        }
    }
    return $nb;
}
