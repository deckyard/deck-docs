# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the document model as a doctree, and through it HTML and PDF.
# Spliced into docs.j via include - not a standalone module.
#
# The inverse of fromtree.j: runs of list paragraphs become nested lists, runs
# of quote, code and term / definition paragraphs one quote, code block and
# definition list, notes footnotes at the end. Inline formatting becomes
# nested nodes, link outermost, and neighbours under the same node share it.

/**
 * What converting a run of list paragraphs produced.
 *
 * @field node {doctree.Node} the `"list"` node
 * @field next {int} the index of the first block after the list
 */
def struct TtListOut {
    node as doctree.Node,
    next as int
};

/**
 * Convert a document into a doctree.
 *
 * Mapping: headings (`"title"` as a level-1 heading, `"subtitle"` as a
 * rubric), paragraphs, consecutive `"code"` paragraphs as one code block,
 * list paragraphs as nested lists (by `listLevel`; consecutive items of one
 * list), tables with spans and header rows, consecutive `"quote"` paragraphs
 * as one quote, `"term"` / `"definition"` runs as a definition list, rules,
 * page breaks, footnotes (references, and the notes at the end), images (the
 * URL is the media name), links and inline styles. Deleted tracked text,
 * comments and underline are left out.
 *
 * @param d {Document} the document
 * @return {doctree.Node} a `"document"` node
 * @throws {Error} kind "docs" for a document `checkDocument` refuses; kind
 *   "limit" past one of its caps
 * @example
 *   io.printf("%s\n", doctree.render("ansi", docs.toDoctree($d)));
 */
export func toDoctree(d as Document) as doctree.Node {
    checkDocument($d);
    def urls as map of string to string init {};
    for (def m in $d.media) {
        $urls[$m.name] = $m.name;
    }
    return ttDocument($d, $urls);
}

/**
 * Render a document as HTML through `doctree.renderHtml`, pictures embedded
 * as `data:` URIs.
 *
 * @param d {Document} the document
 * @return {string} the HTML fragment
 * @throws {Error} kind "docs" for a document `checkDocument` refuses; kind
 *   "limit" past one of its caps
 * @example
 *   fs.writeString("report.html", docs.toHtml(docs.readDocx(fs.readBytes("report.docx"))));
 */
export func toHtml(d as Document) as string {
    checkDocument($d);
    def urls as map of string to string init {};
    for (def i in 0..len($d.media)) {
        $urls[$d.media[$i].name] = TT_MEDIA_URL + convert.toString($i);
    }
    def html as string init doctree.renderHtml(ttDocument($d, $urls), doctree.HtmlOptions{});
    # The renderer allows only http, https and mailto URLs, so the pictures go in
    # as relative placeholders and become data URIs afterwards, in one pass. The
    # renderer escapes `<` in text, so the placeholder comes only from a picture.
    def pieces as list of string init strings.split($html, TT_IMG + TT_MEDIA_URL);
    def out as list of string init [$pieces[0]];
    def uris as map of int to string init {};
    for (def k in 1..len($pieces)) {
        def quote as int init strings.indexOf($pieces[$k], "\"");
        def i as int init ttMediaIndex($pieces[$k], $quote, len($d.media));
        if ($i < 0) {
            $out[] = TT_IMG + TT_MEDIA_URL + $pieces[$k];
            continue;
        }
        if (not maps.has($uris, $i)) {
            $uris[$i] = "data:" + $d.media[$i].contentType + ";base64," +
                encoding.toText("base64", $d.media[$i].data);
        }
        $out[] = TT_IMG + $uris[$i] + $pieces[$k][$quote..];
    }
    return strings.join($out, "");
}

/** How the renderer opens a picture's element, up to its URL. */
def const TT_IMG as string init "<img src=\"";

/** The relative URL a picture gets while the HTML is rendered, its index appended. */
def const TT_MEDIA_URL as string init "docs-media/";

/**
 * The picture index a placeholder piece starts with.
 *
 * @param piece {string} the HTML after a placeholder's `<img src="docs-media/`
 * @param quote {int} the index of the `"` that ends the URL, or -1
 * @param count {int} how many pictures there are
 * @return {int} the index, or -1 when the piece does not start with one
 */
func ttMediaIndex(piece as string, quote as int, count as int) {
    if ($quote < 1 or not regex.matches('^[0-9]{1,9}$', $piece[..$quote])) {
        return -1;
    }
    def i as int init convert.toInt($piece[..$quote]);
    if ($i >= $count) {
        return -1;
    }
    return $i;
}

/**
 * Render a document as PDF through `doctree.renderPdf`: the page size, the
 * left margin as the margin all round, the properties as PDF metadata, and
 * the pictures that stand alone in a paragraph drawn.
 *
 * @param d {Document} the document
 * @return {bytes} the PDF file
 * @throws {Error} kind "docs" for a document `checkDocument` refuses, or one
 *   the PDF renderer cannot draw (a picture it cannot decode, a page too
 *   small for its margins); kind "limit" past a cap of `checkDocument` or of
 *   the renderer (a table too wide for the page). No other kind comes out.
 * @example
 *   fs.writeBytes("report.pdf", docs.toPdf($d));
 */
export func toPdf(d as Document) as bytes {
    checkDocument($d);
    def out as bytes init encoding.encode("utf-8", "");
    try {
        $out = ttPdf($d);
    } catch (e) {
        if ($e.kind == ERROR_KIND or isGeneric($e.kind)) {
            throw $e;
        }
        fail("cannot render as PDF: " + $e.message);
    }
    return $out;
}

/**
 * Render a checked document as PDF.
 *
 * @param d {Document} the document, checked
 * @return {bytes} the PDF file
 * @throws {Error} what `pdf.loadImage` and `doctree.renderPdf` throw
 */
func ttPdf(d as Document) {
    def o as doctree.PdfOptions init doctree.pdfDefaults();
    $o.pageWidth = $d.page.width // 20;
    $o.pageHeight = $d.page.height // 20;
    $o.margin = $d.page.marginLeft // 20;
    $o.title = $d.meta.title;
    $o.author = $d.meta.author;
    $o.subject = $d.meta.subject;
    $o.keywords = $d.meta.keywords;
    def urls as map of string to string init {};
    for (def i in 0..len($d.media)) {
        def m as Media init $d.media[$i];
        $urls[$m.name] = $m.name;
        $o.images[$m.name] = pdf.loadImage("Im" + convert.toString($i + 1), $m.data);
    }
    return doctree.renderPdf(ttDocument($d, $urls), $o);
}

/**
 * The document node: the body, then the notes as footnotes.
 *
 * @param d {Document} the document
 * @param urls {map of string to string} media name to the URL its images get
 * @return {doctree.Node} the `"document"` node
 */
func ttDocument(d as Document, urls as map of string to string) {
    def children as list of doctree.Node init ttBlocks(
        $d.blocks,
        $d.lists,
        $urls,
        len($d.notes),
        0);
    for (def i in 0..len($d.notes)) {
        def label as string init convert.toString($i + 1);
        $children[] = doctree.Node{
            kind: "footnote",
            attrs: {"label": $label, "id": "fn-" + $label, "backref": "fnref-" + $label},
            children: ttBlocks($d.notes[$i].blocks, $d.lists, $urls, len($d.notes), 0)
        };
    }
    if (len($d.notes) > 0) {
        def refs as TtRefs init ttReadRefs($children, TtRefs{numbers: [], seen: {}});
        if (len($refs.seen) < len($refs.numbers)) {
            $children = ttNumberRefs($children, $refs.numbers, 0);
        }
    }
    return doctree.Node{kind: "document", children: $children};
}

/**
 * The note references of a tree, in document order.
 *
 * @field numbers {list of int} for each reference, how many to its note there
 *   are up to it
 * @field seen {map of string to int} how often each reference id occurred
 */
def struct TtRefs {
    numbers as list of int,
    seen as map of string to int
};

/**
 * Count the note references of nodes.
 *
 * @param nodes {list of doctree.Node} the nodes, read in place
 * @param acc {TtRefs} the references before them, moved in and out
 * @return {TtRefs} the references with theirs added
 */
func ttReadRefs(nodes as list of doctree.Node, acc as TtRefs) {
    for (def i in 0..len($nodes)) {
        if ($nodes[$i].kind == "footnote_ref") {
            def id as string init $nodes[$i].attrs["id"];
            def n as int init 1;
            if (maps.has($acc.seen, $id)) {
                $n = $acc.seen[$id] + 1;
            }
            $acc.seen[$id] = $n;
            $acc.numbers[] = $n;
        } elseif (len($nodes[$i].children) > 0) {
            $acc = ttReadRefs($nodes[$i].children, $acc);
        }
    }
    return $acc;
}

/**
 * Give every reference to a note an id of its own, in document order: the
 * first to note 1 is `fnref-1`, which the note links back to, the next
 * `fnref-1-2`, as `markdown.parse` names them.
 *
 * @param nodes {list of doctree.Node} the nodes
 * @param numbers {list of int} the number of every reference in the tree
 * @param first {int} how many references come before the nodes
 * @return {list of doctree.Node} the nodes
 */
func ttNumberRefs(nodes as list of doctree.Node, numbers as list of int, first as int) {
    def out as list of doctree.Node init $nodes;
    def at as int init $first;
    for (def i in 0..len($nodes)) {
        if ($nodes[$i].kind == "footnote_ref") {
            if ($numbers[$at] > 1) {
                $out[$i].attrs["id"] = $nodes[$i].attrs["id"] + "-" +
                    convert.toString($numbers[$at]);
            }
            $at = $at + 1;
        } elseif (len($nodes[$i].children) > 0) {
            def held as int init ttCountRefs($nodes[$i].children);
            if ($held > 0) {
                $out[$i].children = ttNumberRefs($nodes[$i].children, $numbers, $at);
                $at = $at + $held;
            }
        }
    }
    return $out;
}

/**
 * How many note references nodes hold.
 *
 * @param nodes {list of doctree.Node} the nodes
 * @return {int} the count
 */
func ttCountRefs(nodes as list of doctree.Node) {
    def n as int init 0;
    for (def i in 0..len($nodes)) {
        if ($nodes[$i].kind == "footnote_ref") {
            $n = $n + 1;
        } elseif (len($nodes[$i].children) > 0) {
            $n = $n + ttCountRefs($nodes[$i].children);
        }
    }
    return $n;
}

/**
 * Convert blocks, grouping runs of list, quote, code and definition paragraphs.
 *
 * @param blocks {list of Block} the blocks
 * @param lists {list of ListDef} the document's list definitions
 * @param urls {map of string to string} media name to image URL
 * @param notes {int} how many notes the document has
 * @param depth {int} nesting depth
 * @return {list of doctree.Node} the block nodes
 */
func ttBlocks(
    blocks as list of Block,
    lists as list of ListDef,
    urls as map of string to string,
    notes as int,
    depth as int) {
    checkDepth($depth, "a table");
    def out as list of doctree.Node init [];
    def i as int init 0;
    while ($i < len($blocks)) {
        def b as Block init $blocks[$i];
        if ($b.kind == "pagebreak") {
            $out[] = doctree.Node{kind: "page_break"};
            $i = $i + 1;
            continue;
        }
        if ($b.kind == "table") {
            $out[] = ttTable($b, $lists, $urls, $notes, $depth + 1);
            $i = $i + 1;
            continue;
        }
        if ($b.kind == "toc") {
            $out[] = doctree.Node{
                kind: "toc",
                title: inlinesText($b.inlines),
                attrs: {"depth": convert.toString($b.level)}
            };
            $i = $i + 1;
            continue;
        }
        if ($b.listId > 0) {
            def lo as TtListOut init ttList($blocks, $i, 0, $lists, $urls, $notes);
            $out[] = $lo.node;
            $i = $lo.next;
            continue;
        }
        def j as int init $i + 1;
        if ($b.style == "quote" or $b.style == "code") {
            while ($j < len($blocks) and ttPlainRole($blocks[$j], $b.style)) {
                $j = $j + 1;
            }
        } elseif ($b.style == "term" or $b.style == "definition") {
            while ($j < len($blocks) and
                (ttPlainRole($blocks[$j], "term") or ttPlainRole($blocks[$j], "definition"))) {
                $j = $j + 1;
            }
        }
        def run as list of Block init $blocks[$i..$j];
        if ($b.style == "quote") {
            def kids as list of doctree.Node init [];
            for (def q in $run) {
                $kids[] = doctree.Node{
                    kind: "paragraph",
                    children: ttInlines($q.inlines, $urls, $notes)
                };
            }
            $out[] = doctree.Node{kind: "quote", children: $kids};
        } elseif ($b.style == "code") {
            def lines as list of string init [];
            for (def q in $run) {
                $lines[] = inlinesText($q.inlines);
            }
            $out[] = doctree.Node{kind: "code", text: strings.join($lines, "\n")};
        } elseif ($b.style == "term" or $b.style == "definition") {
            $out[] = ttDefinitions($run, $urls, $notes);
        } else {
            $out[] = ttParagraph($b, $urls, $notes);
        }
        $i = $j;
    }
    return $out;
}

/**
 * Whether a block is a paragraph of a role outside any list.
 *
 * @param b {Block} the block
 * @param style {string} the role
 * @return {bool} whether it is one
 */
func ttPlainRole(b as Block, style as string) {
    return $b.kind == "paragraph" and $b.listId == 0 and $b.style == $style;
}

/**
 * One paragraph by its role.
 *
 * @param b {Block} the paragraph
 * @param urls {map of string to string} media name to image URL
 * @param notes {int} how many notes the document has
 * @return {doctree.Node} the node
 */
func ttParagraph(b as Block, urls as map of string to string, notes as int) {
    if ($b.style == "rule") {
        return doctree.Node{kind: "thematic_break"};
    }
    def kids as list of doctree.Node init ttInlines($b.inlines, $urls, $notes);
    if ($b.style == "heading") {
        return doctree.Node{kind: "heading", level: $b.level, children: $kids};
    }
    if ($b.style == "title") {
        return doctree.Node{kind: "heading", level: 1, attrs: {"class": "title"}, children: $kids};
    }
    if ($b.style == "subtitle") {
        return doctree.Node{kind: "rubric", children: $kids};
    }
    if ($b.style == "caption") {
        return doctree.Node{kind: "paragraph", attrs: {"class": "caption"}, children: $kids};
    }
    return doctree.Node{kind: "paragraph", children: $kids};
}

/**
 * A run of term and definition paragraphs as a definition list; consecutive
 * definitions share one description.
 *
 * @param run {list of Block} the paragraphs
 * @param urls {map of string to string} media name to image URL
 * @param notes {int} how many notes the document has
 * @return {doctree.Node} the `"definition_list"` node
 */
func ttDefinitions(run as list of Block, urls as map of string to string, notes as int) {
    def kids as list of doctree.Node init [];
    def desc as list of doctree.Node init [];
    for (def b in $run) {
        if ($b.style == "term") {
            if (len($desc) > 0) {
                $kids[] = ttDesc($desc);
                $desc = [];
            }
            $kids[] = doctree.Node{
                kind: "def_term",
                children: ttInlines($b.inlines, $urls, $notes)
            };
        } else {
            $desc[] = doctree.Node{
                kind: "paragraph",
                children: ttInlines($b.inlines, $urls, $notes)
            };
        }
    }
    if (len($desc) > 0) {
        $kids[] = ttDesc($desc);
    }
    return doctree.Node{kind: "definition_list", children: $kids};
}

/**
 * A description: one paragraph's inlines directly, several as paragraphs.
 *
 * @param paras {list of doctree.Node} the description's paragraphs
 * @return {doctree.Node} the `"def_desc"` node
 */
func ttDesc(paras as list of doctree.Node) {
    if (len($paras) == 1) {
        return doctree.Node{kind: "def_desc", children: $paras[0].children};
    }
    return doctree.Node{kind: "def_desc", children: $paras};
}

/**
 * A run of list paragraphs from `start` as a list: items of its list at its
 * level, deeper paragraphs as a list nested in the item before them. The nine
 * list levels bound the recursion.
 *
 * @param blocks {list of Block} the blocks
 * @param start {int} the index of the list's first paragraph
 * @param level {int} the list's level; a first paragraph deeper hangs from an empty item
 * @param lists {list of ListDef} the document's list definitions
 * @param urls {map of string to string} media name to image URL
 * @param notes {int} how many notes the document has
 * @return {TtListOut} the list and the index after it
 * @throws {Error} kind "docs" for a list that does not exist
 */
func ttList(
    blocks as list of Block,
    start as int,
    level as int,
    lists as list of ListDef,
    urls as map of string to string,
    notes as int) {
    def id as int init $blocks[$start].listId;
    if ($id > len($lists)) {
        fail("a paragraph refers to list " + convert.toString($id) + " of " +
            convert.toString(len($lists)));
    }
    def ld as ListDef init $lists[$id - 1];
    def attrs as map of string to string init {};
    if ($ld.ordered) {
        if ($ld.start != 1) {
            $attrs["start"] = convert.toString($ld.start);
        }
        def types as map of string to string init {
            "lowerLetter": "a",
            "upperLetter": "A",
            "lowerRoman": "i",
            "upperRoman": "I"
        };
        if (maps.has($types, $ld.format)) {
            $attrs["enumtype"] = $types[$ld.format];
        }
    }
    def items as list of doctree.Node init [];
    def i as int init $start;
    while ($i < len($blocks)) {
        def b as Block init $blocks[$i];
        if ($b.kind != "paragraph" or $b.listId == 0 or $b.listLevel < $level) {
            break;
        }
        if ($b.listLevel == $level) {
            if ($b.listId != $id) {
                break;
            }
            $items[] = doctree.Node{kind: "item", children: ttInlines($b.inlines, $urls, $notes)};
            $i = $i + 1;
            continue;
        }
        if (len($items) == 0) {
            $items[] = doctree.Node{kind: "item", children: []};
        }
        def sub as TtListOut init ttList($blocks, $i, $b.listLevel, $lists, $urls, $notes);
        $items[len($items) - 1].children[] = $sub.node;
        $i = $sub.next;
    }
    return TtListOut{
        node: doctree.Node{kind: "list", ordered: $ld.ordered, attrs: $attrs, children: $items},
        next: $i
    };
}

/**
 * A table: rows, cells with their spans and alignment, the header row count.
 *
 * @param b {Block} the table
 * @param lists {list of ListDef} the document's list definitions
 * @param urls {map of string to string} media name to image URL
 * @param notes {int} how many notes the document has
 * @param depth {int} nesting depth
 * @return {doctree.Node} the `"table"` node
 */
func ttTable(
    b as Block,
    lists as list of ListDef,
    urls as map of string to string,
    notes as int,
    depth as int) {
    checkDepth($depth, "a table");
    def rows as list of doctree.Node init [];
    for (def r in $b.rows) {
        def cells as list of doctree.Node init [];
        for (def c in $r.cells) {
            def attrs as map of string to string init {};
            if ($c.colspan > 1) {
                $attrs["colspan"] = convert.toString($c.colspan);
            }
            if ($c.rowspan > 1) {
                $attrs["rowspan"] = convert.toString($c.rowspan);
            }
            def align as string init "";
            def kids as list of doctree.Node init [];
            if (len($c.blocks) == 1 and $c.blocks[0].kind == "paragraph" and $c.blocks[0].style ==
                "" and
                $c.blocks[0].listId == 0) {
                $kids = ttInlines($c.blocks[0].inlines, $urls, $notes);
            } else {
                $kids = ttBlocks($c.blocks, $lists, $urls, $notes, $depth);
            }
            if (len($c.blocks) > 0 and
                ($c.blocks[0].align == "center" or $c.blocks[0].align == "right")) {
                $align = $c.blocks[0].align;
            }
            $cells[] = doctree.Node{kind: "cell", align: $align, attrs: $attrs, children: $kids};
        }
        $rows[] = doctree.Node{kind: "row", children: $cells};
    }
    return doctree.Node{
        kind: "table",
        attrs: {"headerRows": convert.toString($b.headerRows)},
        children: $rows
    };
}

/**
 * Convert inlines: each to a leaf wrapped in its styles and link, then
 * neighbours under the same wrapper merged.
 *
 * @param inlines {list of Inline} the inlines
 * @param urls {map of string to string} media name to image URL
 * @param notes {int} how many notes the document has
 * @return {list of doctree.Node} the inline nodes
 * @throws {Error} kind "docs" for a note reference that does not exist
 */
func ttInlines(inlines as list of Inline, urls as map of string to string, notes as int) {
    def nodes as list of doctree.Node init [];
    for (def x in $inlines) {
        if ($x.change == "delete" or $x.kind == "comment") {
            continue;
        }
        def n as doctree.Node init doctree.Node{kind: "text", text: $x.text};
        if ($x.kind == "text" and $x.style.code) {
            $n = doctree.Node{kind: "codespan", text: $x.text};
        } elseif ($x.kind == "tab") {
            $n.text = "\t";
        } elseif ($x.kind == "break") {
            $n = doctree.Node{kind: "line_break"};
        } elseif ($x.kind == "image") {
            def url as string init $x.media;
            if (maps.has($urls, $x.media)) {
                $url = $urls[$x.media];
            }
            $n = doctree.Node{kind: "image", url: $url, text: $x.text};
        } elseif ($x.kind == "note") {
            if ($x.note < 0 or $x.note >= $notes) {
                fail("a note reference to note " + convert.toString($x.note) + " of " +
                    convert.toString($notes));
            }
            def label as string init convert.toString($x.note + 1);
            $n = doctree.Node{
                kind: "footnote_ref",
                text: $label,
                url: "#fn-" + $label,
                attrs: {"id": "fnref-" + $label}
            };
        } elseif ($x.kind != "text") {
            continue;
        }
        def s as RunStyle init $x.style;
        def wraps as list of string init [];
        if ($s.subscript) {
            $wraps[] = "subscript";
        }
        if ($s.superscript) {
            $wraps[] = "superscript";
        }
        if ($s.highlight) {
            $wraps[] = "highlight";
        }
        if ($s.strike) {
            $wraps[] = "strikethrough";
        }
        if ($s.italic) {
            $wraps[] = "emphasis";
        }
        if ($s.bold) {
            $wraps[] = "strong";
        }
        if ($x.kind == "note") {
            $wraps = [];
        }
        for (def w in $wraps) {
            $n = doctree.Node{kind: $w, children: [$n]};
        }
        if ($x.link != "") {
            $n = doctree.Node{kind: "link", url: $x.link, children: [$n]};
        }
        $nodes[] = $n;
    }
    return ttMerge($nodes, 0);
}

/**
 * Merge neighbouring nodes: wrappers of the same kind (links to the same
 * target) share one node, and neighbouring text joins.
 *
 * @param nodes {list of doctree.Node} the inline nodes
 * @param depth {int} nesting depth
 * @return {list of doctree.Node} the merged nodes
 */
func ttMerge(nodes as list of doctree.Node, depth as int) {
    checkDepth($depth, "inline markup");
    def out as list of doctree.Node init [];
    def i as int init 0;
    while ($i < len($nodes)) {
        def n as doctree.Node init $nodes[$i];
        def j as int init $i + 1;
        if (ttWrapper($n.kind)) {
            def kids as list of doctree.Node init $n.children;
            while ($j < len($nodes) and $nodes[$j].kind == $n.kind and $nodes[$j].url == $n.url) {
                for (def k in $nodes[$j].children) {
                    $kids[] = $k;
                }
                $j = $j + 1;
            }
            $n.children = ttMerge($kids, $depth + 1);
        } elseif ($n.kind == "text") {
            def parts as list of string init [$n.text];
            while ($j < len($nodes) and $nodes[$j].kind == "text") {
                $parts[] = $nodes[$j].text;
                $j = $j + 1;
            }
            $n.text = strings.join($parts, "");
        }
        $out[] = $n;
        $i = $j;
    }
    return $out;
}

/**
 * Whether an inline kind wraps others.
 *
 * @param kind {string} the doctree kind
 * @return {bool} true for the style kinds and links
 */
func ttWrapper(kind as string) {
    return $kind == "strong" or $kind == "emphasis" or $kind == "strikethrough" or $kind ==
        "highlight" or
        $kind == "subscript" or $kind == "superscript" or $kind == "link";
}
