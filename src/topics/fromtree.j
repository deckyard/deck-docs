# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - a doctree (Markdown, reStructuredText, MyST) into the document model.
# Spliced into docs.j via include - not a standalone module.
#
# The walk returns what it built instead of threading the document through
# the recursion: each step returns its blocks and the list definitions it
# opened, and its caller appends them. Pictures and footnotes are collected
# in a first pass, so the walk only looks them up.

/**
 * What converting a run of doctree blocks produced.
 *
 * @field blocks {list of Block} the blocks
 * @field lists {list of ListDef} the list definitions opened, in order
 */
def struct TreeOut {
    blocks as list of Block,
    lists as list of ListDef
};

/**
 * The conversion context: what the walk looks up.
 *
 * @field images {map of string to string} image URL to media name
 * @field notes {map of string to int} footnote id or label to note index
 * @field firstList {int} how many lists were opened before this walk
 */
def struct TreeContext {
    images as map of string to string,
    notes as map of string to int,
    firstList as int
};

/**
 * What converting a doctree or Markdown takes beside the source.
 *
 * @field images {map of string to bytes} picture data by image URL, as the source writes it
 */
export def struct TreeOptions {
    images as map of string to bytes init {}
};

/**
 * Convert a doctree into a document. A tree with images needs their data in
 * the options.
 *
 * Mapping: headings, paragraphs, code blocks (one `"code"` paragraph, lines
 * as breaks), lists (one `ListDef` each; an item's later paragraphs follow it
 * as body text), tables with spans and header rows, quotes and admonitions
 * (`"quote"` paragraphs, an admonition's title in bold), definition lists
 * (`"term"` / `"definition"`), thematic breaks (`"rule"`), page breaks,
 * footnotes, figures (the image and a `"caption"`), and every inline style.
 * Raw HTML is kept as text: a block as a `"code"` paragraph, inline as text.
 *
 * @param tree {doctree.Node} a `"document"` node (or any block node)
 * @param opts? {TreeOptions} the picture data (optional)
 * @return {Document} the document
 * @throws {Error} kind "docs" for an image whose URL `opts.images` lacks, picture
 *   data that is not a PNG, JPEG or GIF, a node kind this deck cannot hold,
 *   or a result `checkDocument` refuses (a span past a table's end); kind
 *   "limit" past one of its caps
 * @example
 *   def tree as doctree.Node init markdown.parse(fs.readString("README.md"));
 *   def d as docs.Document init docs.fromDoctree($tree,
 *       docs.TreeOptions{images: {"logo.png": fs.readBytes("logo.png")}});
 */
export func fromDoctree(tree as doctree.Node, opts? as TreeOptions) as Document {
    def d as Document init newDocument();
    def names as map of string to string init {};
    for (def img in nodesOfKind($tree, "image")) {
        if (maps.has($names, $img.url)) {
            continue;
        }
        if (not maps.has($opts.images, $img.url)) {
            fail("no picture data for image " + quoted($img.url) +
                "; pass it in TreeOptions.images");
        }
        def data as bytes init $opts.images[$img.url];
        def ext as list of string init ["png", "jpeg", "gif"];
        def name as string init "image" + convert.toString(len($d.media) + 1) + "." +
            $ext[pictureInfo($data)[0]];
        $d = addMedia($d, $name, $data, 0, 0);
        $names[$img.url] = $name;
    }
    def footnotes as list of doctree.Node init nodesOfKind($tree, "footnote");
    def noteIds as map of string to int init {};
    for (def i in 0..len($footnotes)) {
        def id as string init doctree.attr($footnotes[$i], "id");
        def label as string init doctree.attr($footnotes[$i], "label");
        if ($id != "") {
            $noteIds["#" + $id] = $i;
        }
        if ($label != "") {
            $noteIds[$label] = $i;
        }
    }
    def ctx as TreeContext init TreeContext{images: $names, notes: $noteIds, firstList: 0};
    def body as list of doctree.Node init [$tree];
    if ($tree.kind == "document") {
        $body = $tree.children;
    }
    def out as TreeOut init treeBlocks($body, $ctx, 0);
    $d.blocks = $out.blocks;
    $d.lists = $out.lists;
    for (def fn in $footnotes) {
        $ctx.firstList = len($d.lists);
        def note as TreeOut init treeBlocks($fn.children, $ctx, 0);
        $d.notes[] = Note{blocks: $note.blocks};
        for (def l in $note.lists) {
            $d.lists[] = $l;
        }
    }
    checkDocument($d);
    return $d;
}

/**
 * Convert a doctree into a document, with the picture data for its images.
 *
 * @param tree {doctree.Node} a `"document"` node (or any block node)
 * @param images {map of string to bytes} picture data by image URL, as the tree writes it
 * @return {Document} the document
 * @throws {Error} what `fromDoctree` throws
 * @deprecated use `docs.fromDoctree` with `docs.TreeOptions`; removed in 0.4.0
 */
export func fromDoctreeWith(tree as doctree.Node, images as map of string to bytes) as Document {
    return fromDoctree($tree, TreeOptions{images: $images});
}

/**
 * Every node of a kind in a tree, in document order (pre-order), walked with
 * an explicit stack.
 *
 * @param tree {doctree.Node} the tree
 * @param kind {string} the kind
 * @return {list of doctree.Node} the nodes
 */
func nodesOfKind(tree as doctree.Node, kind as string) {
    def out as list of doctree.Node init [];
    # Popping moves `top` instead of slicing, which would copy the stack.
    def stack as list of doctree.Node init [$tree];
    def top as int init 1;
    while ($top > 0) {
        $top = $top - 1;
        def n as doctree.Node init $stack[$top];
        if ($n.kind == $kind) {
            $out[] = $n;
        }
        for (def i as int init len($n.children) - 1; $i >= 0; $i = $i - 1) {
            if ($top < len($stack)) {
                $stack[$top] = $n.children[$i];
            } else {
                $stack[] = $n.children[$i];
            }
            $top = $top + 1;
        }
    }
    return $out;
}

/**
 * Convert Markdown (CommonMark and GFM, through the bundled `markdown` module)
 * into a document. Markdown with images needs their data in the options.
 *
 * @param md {string} the Markdown source
 * @param opts? {TreeOptions} the picture data (optional)
 * @return {Document} the document
 * @throws {Error} what `markdown.parse` and `fromDoctree` throw
 * @example
 *   fs.writeBytes("notes.docx", docs.writeDocx(docs.fromMarkdown("# Notes\n\n- one\n- two\n")));
 */
export func fromMarkdown(md as string, opts? as TreeOptions) as Document {
    return fromDoctree(markdown.parse($md), $opts);
}

/**
 * Convert Markdown into a document, with the picture data for its images.
 *
 * @param md {string} the Markdown source
 * @param images {map of string to bytes} picture data by image URL
 * @return {Document} the document
 * @throws {Error} what `fromMarkdown` throws
 * @deprecated use `docs.fromMarkdown` with `docs.TreeOptions`; removed in 0.4.0
 */
export func fromMarkdownWith(md as string, images as map of string to bytes) as Document {
    return fromMarkdown($md, TreeOptions{images: $images});
}

/**
 * Convert block nodes.
 *
 * @param nodes {list of doctree.Node} the nodes
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @return {TreeOut} the blocks and the lists they opened
 */
func treeBlocks(nodes as list of doctree.Node, ctx as TreeContext, depth as int) {
    checkDepth($depth, "a doctree block");
    def blocks as list of Block init [];
    def lists as list of ListDef init [];
    def inlineRun as list of doctree.Node init [];
    for (def n in $nodes) {
        if (isInlineKind($n.kind)) {
            # Inline nodes among blocks (a tight list item, a cell) form a paragraph.
            $inlineRun[] = $n;
            continue;
        }
        if (len($inlineRun) > 0) {
            $blocks[] = paragraph(treeInlines($inlineRun, plain(), "", $ctx, $depth + 1));
            $inlineRun = [];
        }
        def sub as TreeContext init $ctx;
        $sub.firstList = $ctx.firstList + len($lists);
        def out as TreeOut init treeBlock($n, $sub, $depth);
        for (def b in $out.blocks) {
            $blocks[] = $b;
        }
        for (def l in $out.lists) {
            $lists[] = $l;
        }
    }
    if (len($inlineRun) > 0) {
        $blocks[] = paragraph(treeInlines($inlineRun, plain(), "", $ctx, $depth + 1));
    }
    return TreeOut{blocks: $blocks, lists: $lists};
}

/**
 * Whether a doctree kind is inline.
 *
 * @param kind {string} the kind
 * @return {bool} true for inline kinds
 */
func isInlineKind(kind as string) {
    return $kind == "text" or $kind == "codespan" or $kind == "strong" or $kind == "emphasis" or
        $kind == "strikethrough" or $kind == "highlight" or $kind == "subscript" or $kind ==
        "superscript" or
        $kind == "link" or $kind == "image" or $kind == "line_break" or $kind == "html_inline" or
        $kind == "footnote_ref" or $kind == "citation_ref" or $kind == "span" or $kind == "cite" or
        $kind == "abbr";
}

/**
 * A role paragraph from a node's inline children.
 *
 * @param style {string} the role
 * @param n {doctree.Node} the node
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @return {TreeOut} one paragraph
 */
func roleOf(style as string, n as doctree.Node, ctx as TreeContext, depth as int) {
    def b as Block init paragraph(treeInlines($n.children, plain(), "", $ctx, $depth + 1));
    $b.style = $style;
    return TreeOut{blocks: [$b], lists: []};
}

/**
 * Convert one block node.
 *
 * @param n {doctree.Node} the node
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @return {TreeOut} the blocks and the lists they opened
 * @throws {Error} kind "docs" for a node kind this deck cannot hold
 */
func treeBlock(n as doctree.Node, ctx as TreeContext, depth as int) {
    def k as string init $n.kind;
    if ($k == "heading") {
        def lvl as int init math.min(math.max($n.level, 1), 6);
        return TreeOut{
            blocks: [heading($lvl, treeInlines($n.children, plain(), "", $ctx, $depth + 1))],
            lists: []
        };
    }
    if ($k == "paragraph" or $k == "line") {
        return TreeOut{
            blocks: [paragraph(treeInlines($n.children, plain(), "", $ctx, $depth + 1))],
            lists: []
        };
    }
    if ($k == "rubric") {
        return roleOf("subtitle", $n, $ctx, $depth);
    }
    if ($k == "code" or $k == "html_block") {
        def code as string init $n.text;
        while (strings.endsWith($code, "\n")) {
            $code = $code[..len($code) - 1];
        }
        def b as Block init paragraph([text($code)]);
        $b.style = "code";
        return TreeOut{blocks: [$b], lists: []};
    }
    if ($k == "thematic_break") {
        def b as Block init paragraph([]);
        $b.style = "rule";
        return TreeOut{blocks: [$b], lists: []};
    }
    if ($k == "page_break") {
        return TreeOut{blocks: [pageBreak()], lists: []};
    }
    if ($k == "toc") {
        def tocDepth as int init 6;
        if (maps.has($n.attrs, "depth") and regex.matches('^[1-6]$', $n.attrs["depth"])) {
            $tocDepth = convert.toInt($n.attrs["depth"]);
        }
        return TreeOut{blocks: [contents($tocDepth, $n.title)], lists: []};
    }
    if ($k == "list") {
        return treeList($n, $ctx, $depth, 0);
    }
    if ($k == "table") {
        return treeTable($n, $ctx, $depth);
    }
    if ($k == "quote" or $k == "admonition" or $k == "topic") {
        return treeQuote($n, $ctx, $depth);
    }
    if ($k == "definition_list") {
        def blocks as list of Block init [];
        def lists as list of ListDef init [];
        for (def c in $n.children) {
            if ($c.kind == "def_term") {
                $blocks[] = roleOf("term", $c, $ctx, $depth).blocks[0];
            } else {
                def sub as TreeContext init $ctx;
                $sub.firstList = $ctx.firstList + len($lists);
                def out as TreeOut init treeBlocks($c.children, $sub, $depth + 1);
                for (def b in $out.blocks) {
                    if ($b.kind == "paragraph" and $b.style == "" and $b.listId == 0) {
                        $b.style = "definition";
                    }
                    $blocks[] = $b;
                }
                for (def l in $out.lists) {
                    $lists[] = $l;
                }
            }
        }
        return TreeOut{blocks: $blocks, lists: $lists};
    }
    if ($k == "figure") {
        def blocks as list of Block init [];
        def lists as list of ListDef init [];
        for (def c in $n.children) {
            if ($c.kind == "image") {
                $blocks[] = paragraph(treeInlines([$c], plain(), "", $ctx, $depth + 1));
            } elseif ($c.kind == "caption") {
                $blocks[] = roleOf("caption", $c, $ctx, $depth).blocks[0];
            } else {
                def sub as TreeContext init $ctx;
                $sub.firstList = $ctx.firstList + len($lists);
                def body as list of doctree.Node init [$c];
                if ($c.kind == "legend") {
                    $body = $c.children;
                }
                def out as TreeOut init treeBlocks($body, $sub, $depth + 1);
                for (def b in $out.blocks) {
                    $blocks[] = $b;
                }
                for (def l in $out.lists) {
                    $lists[] = $l;
                }
            }
        }
        return TreeOut{blocks: $blocks, lists: $lists};
    }
    if ($k == "footnote" or $k == "citation") {
        # Footnotes are converted into Document.notes; a citation has no place in
        # a footnote-only model and is kept as a body paragraph.
        if ($k == "footnote") {
            return TreeOut{blocks: [], lists: []};
        }
        return treeBlocks($n.children, $ctx, $depth + 1);
    }
    if ($k == "container" or $k == "line_block" or $k == "document" or $k == "item" or
        $k == "def_desc") {
        return treeBlocks($n.children, $ctx, $depth + 1);
    }
    fail("a doctree " + quoted($k) + " node cannot be converted");
}

/**
 * A quote, admonition or topic: its blocks as `"quote"` paragraphs, an
 * admonition's or topic's title first, in bold.
 *
 * @param n {doctree.Node} the node
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @return {TreeOut} the blocks and the lists they opened
 */
func treeQuote(n as doctree.Node, ctx as TreeContext, depth as int) {
    def blocks as list of Block init [];
    def title as string init $n.title;
    if ($n.kind == "admonition" and $title == "" and $n.lang != "") {
        $title = strings.upper($n.lang[..1]) + $n.lang[1..];
    }
    if ($title != "") {
        def t as Block init paragraph([bold($title)]);
        $t.style = "quote";
        $blocks[] = $t;
    }
    def out as TreeOut init treeBlocks($n.children, $ctx, $depth + 1);
    for (def b in $out.blocks) {
        if ($b.kind == "paragraph" and $b.style == "" and $b.listId == 0) {
            $b.style = "quote";
        }
        $blocks[] = $b;
    }
    return TreeOut{blocks: $blocks, lists: $out.lists};
}

/**
 * A node's numeric attribute.
 *
 * @param n {doctree.Node} the node
 * @param name {string} the attribute
 * @param missing {int} the value of a node without it
 * @return {int} the number
 * @throws {Error} kind "docs" for a value that is not a number
 */
func treeNumber(n as doctree.Node, name as string, missing as int) {
    def raw as string init doctree.attr($n, $name);
    if ($raw == "") {
        return $missing;
    }
    if (not regex.matches('^-?[0-9]{1,18}$', $raw)) {
        fail("a doctree " + quoted($n.kind) + " node has the " + $name + " " + quoted($raw) +
            ", not a number");
    }
    return convert.toInt($raw);
}

/**
 * A list: one definition for it, its items as list paragraphs at `level`, a
 * nested list one level deeper with its own definition.
 *
 * @param n {doctree.Node} the `"list"` node
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @param level {int} the list level, 0 to 8
 * @return {TreeOut} the blocks and the lists they opened (this one first)
 */
func treeList(n as doctree.Node, ctx as TreeContext, depth as int, level as int) {
    checkDepth($depth, "a list");
    def ld as ListDef init bullets();
    if ($n.ordered) {
        def start as int init math.max(treeNumber($n, "start", 1), 1);
        def formats as map of string to string init {
            "1": "decimal",
            "a": "lowerLetter",
            "A": "upperLetter",
            "i": "lowerRoman",
            "I": "upperRoman"
        };
        def fmt as string init "decimal";
        def et as string init doctree.attr($n, "enumtype");
        if (maps.has($formats, $et)) {
            $fmt = $formats[$et];
        }
        $ld = numbering($fmt, $start);
    }
    def id as int init $ctx.firstList + 1;
    def lists as list of ListDef init [$ld];
    def blocks as list of Block init [];
    for (def item in $n.children) {
        def first as bool init true;
        def prefix as list of Inline init [];
        def isTask as string init doctree.attr($item, "task");
        if ($isTask == "true") {
            if (doctree.attr($item, "checked") == "true") {
                $prefix = [text("☑ ")];
            } else {
                $prefix = [text("☐ ")];
            }
        }
        def inlineRun as list of doctree.Node init [];
        def parts as list of doctree.Node init [];
        # Group the item's leading inline children into one paragraph.
        for (def c in $item.children) {
            if (isInlineKind($c.kind)) {
                $inlineRun[] = $c;
            } else {
                if (len($inlineRun) > 0) {
                    $parts[] = doctree.Node{kind: "paragraph", children: $inlineRun};
                    $inlineRun = [];
                }
                $parts[] = $c;
            }
        }
        if (len($inlineRun) > 0) {
            $parts[] = doctree.Node{kind: "paragraph", children: $inlineRun};
        }
        if (len($parts) == 0) {
            $parts = [doctree.Node{kind: "paragraph", children: []}];
        }
        for (def c in $parts) {
            if ($c.kind == "list") {
                # an item that opens with no paragraph keeps its bullet on an empty one
                if ($first) {
                    $blocks[] = listItem($id, $level, $prefix);
                    $first = false;
                }
                def sub as TreeContext init $ctx;
                $sub.firstList = $ctx.firstList + len($lists);
                def nested as TreeOut init treeList($c, $sub, $depth + 1, math.min($level + 1, 8));
                for (def b in $nested.blocks) {
                    $blocks[] = $b;
                }
                for (def l in $nested.lists) {
                    $lists[] = $l;
                }
                continue;
            }
            if ($first and $c.kind == "paragraph") {
                def inl as list of Inline init $prefix;
                for (def x in treeInlines($c.children, plain(), "", $ctx, $depth + 1)) {
                    $inl[] = $x;
                }
                $blocks[] = listItem($id, $level, $inl);
                $first = false;
                continue;
            }
            if ($first) {
                $blocks[] = listItem($id, $level, $prefix);
            }
            def sub as TreeContext init $ctx;
            $sub.firstList = $ctx.firstList + len($lists);
            def out as TreeOut init treeBlock($c, $sub, $depth + 1);
            for (def b in $out.blocks) {
                $blocks[] = $b;
            }
            for (def l in $out.lists) {
                $lists[] = $l;
            }
            $first = false;
        }
    }
    return TreeOut{blocks: $blocks, lists: $lists};
}

/**
 * A table: rows of cells with their spans, alignment and header rows.
 *
 * @param n {doctree.Node} the `"table"` node
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @return {TreeOut} the table, and any lists its cells opened
 */
func treeTable(n as doctree.Node, ctx as TreeContext, depth as int) {
    checkDepth($depth, "a table");
    def rows as list of Row init [];
    def lists as list of ListDef init [];
    for (def r in $n.children) {
        def cells as list of Cell init [];
        for (def c in $r.children) {
            def sub as TreeContext init $ctx;
            $sub.firstList = $ctx.firstList + len($lists);
            def out as TreeOut init treeBlocks($c.children, $sub, $depth + 1);
            def blocks as list of Block init $out.blocks;
            if ($c.align == "center" or $c.align == "right" or $c.align == "justify") {
                for (def i in 0..len($blocks)) {
                    $blocks[$i].align = $c.align;
                }
            }
            def cl as Cell init cell($blocks);
            $cl.colspan = math.max(treeNumber($c, "colspan", 1), 1);
            $cl.rowspan = math.max(treeNumber($c, "rowspan", 1), 1);
            $cells[] = $cl;
            for (def l in $out.lists) {
                $lists[] = $l;
            }
        }
        $rows[] = Row{cells: $cells};
    }
    def header as int init math.min(math.max(treeNumber($n, "headerRows", 1), 0), len($rows));
    def blocks as list of Block init [];
    if ($n.title != "") {
        $blocks[] = styledParagraph("caption", [text($n.title)]);
    }
    if (len($rows) > 0) {
        $blocks[] = table($rows, $header);
    }
    return TreeOut{blocks: $blocks, lists: $lists};
}

/**
 * Convert inline nodes under an inherited style and link.
 *
 * @param nodes {list of doctree.Node} the nodes
 * @param style {RunStyle} the style the enclosing nodes set
 * @param target {string} the enclosing link's target, or `""`
 * @param ctx {TreeContext} the conversion context
 * @param depth {int} nesting depth
 * @return {list of Inline} the inlines
 * @throws {Error} kind "docs" for a footnote reference to no footnote
 */
func treeInlines(
    nodes as list of doctree.Node,
    style as RunStyle,
    target as string,
    ctx as TreeContext,
    depth as int) {
    checkDepth($depth, "inline markup");
    def out as list of Inline init [];
    for (def n in $nodes) {
        def k as string init $n.kind;
        def s as RunStyle init $style;
        if ($k == "text" or $k == "html_inline") {
            def i as Inline init styled($n.text, $style);
            $i.link = $target;
            $out[] = $i;
            continue;
        }
        if ($k == "codespan") {
            $s.code = true;
            def i as Inline init styled($n.text, $s);
            $i.link = $target;
            $out[] = $i;
            continue;
        }
        if ($k == "line_break") {
            $out[] = lineBreak();
            continue;
        }
        if ($k == "image") {
            def i as Inline init image($ctx.images[$n.url], $n.text);
            $i.link = $target;
            $out[] = $i;
            continue;
        }
        if ($k == "footnote_ref") {
            def key as string init $n.url;
            if (not maps.has($ctx.notes, $key)) {
                $key = $n.text;
            }
            if (not maps.has($ctx.notes, $key)) {
                fail("a footnote reference to " + quoted($n.text) +
                    ", which the document does not define");
            }
            $out[] = noteRef($ctx.notes[$key]);
            continue;
        }
        if ($k == "citation_ref") {
            def i as Inline init styled("[" + $n.text + "]", $style);
            $i.link = $n.url;
            $out[] = $i;
            continue;
        }
        def t as string init $target;
        if ($k == "strong") {
            $s.bold = true;
        } elseif ($k == "emphasis" or $k == "cite") {
            $s.italic = true;
        } elseif ($k == "strikethrough") {
            $s.strike = true;
        } elseif ($k == "highlight") {
            $s.highlight = true;
        } elseif ($k == "subscript") {
            $s.subscript = true;
        } elseif ($k == "superscript") {
            $s.superscript = true;
        } elseif ($k == "link") {
            $t = $n.url;
        } elseif ($k != "span" and $k != "abbr") {
            fail("a doctree " + quoted($k) + " node cannot be converted inline");
        }
        for (def x in treeInlines($n.children, $s, $t, $ctx, $depth + 1)) {
            $out[] = $x;
        }
    }
    return $out;
}
