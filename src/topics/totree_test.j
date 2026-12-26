# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the totree topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

/**
 * Markdown through doctree, the model and back to doctree, as HTML, against
 * the HTML of the Markdown's own tree.
 *
 * @param md {string} the Markdown
 */
func ttCheckMarkdown(md as string) {
    def tree as doctree.Node init markdown.parse($md);
    def back as doctree.Node init toDoctree(fromDoctree($tree));
    testing.assertEqual(doctree.render("html", $back), doctree.render("html", $tree));
}

func testToDoctreeReproducesMarkdownTrees() {
    ttCheckMarkdown("# Title\n\n## Sub\n\nSome **bold *both*** and `code` and ~~gone~~.\n");
    ttCheckMarkdown("A [link **x**](https://x.example/) and a hard  \nbreak.\n");
    ttCheckMarkdown("- a\n- b\n  - c\n    - d\n- e\n\n3. x\n4. y\n");
    ttCheckMarkdown("> one\n> two\n\n```\nc1\n\tc2\n```\n\n---\n");
    ttCheckMarkdown("| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n");
    ttCheckMarkdown("Text[^1] and more[^2].\n\n[^1]: One.\n[^2]: Two.\n");
}

func testToDoctreeNestsListsByLevel() {
    def d as Document init newDocument();
    $d = addList($d, numbering("lowerRoman", 2));
    $d = addList($d, bullets());
    $d.blocks = [
        listItem(1, 1, [text("deep first")]),
        listItem(1, 0, [text("one")]),
        listItem(2, 1, [text("sub")]),
        listItem(1, 0, [text("two")]),
        paragraph([text("after")])
    ];
    def t as doctree.Node init toDoctree($d);
    testing.assertEqual(len($t.children), 2);
    def l as doctree.Node init $t.children[0];
    testing.assertEqual(
        [$l.kind, doctree.attr($l, "start"), doctree.attr($l, "enumtype")],
        ["list", "2", "i"]);
    testing.assertTrue($l.ordered);
    # a list that starts deeper gets an empty item to hang from
    testing.assertEqual(len($l.children), 3);
    testing.assertEqual($l.children[0].children[0].kind, "list");
    testing.assertEqual(doctree.text($l.children[1]), "onesub");
    testing.assertFalse($l.children[1].children[1].ordered);
}

func testToDoctreeTables() {
    def tb as Block init textTable([["wide", "x"], ["a", "b", "c"]], 1);
    $tb.rows[0].cells[0].colspan = 2;
    $tb.rows[0].cells[1].rowspan = 2;
    $tb.rows[1].cells = [$tb.rows[1].cells[0], $tb.rows[1].cells[1]];
    $tb.rows[1].cells[1].blocks = [paragraph([text("p1")]), paragraph([text("p2")])];
    $tb.rows[1].cells[0].blocks[0].align = "right";
    def d as Document init newDocument();
    $d.blocks = [$tb];
    def t as doctree.Node init toDoctree($d).children[0];
    testing.assertEqual(doctree.attr($t, "headerRows"), "1");
    testing.assertEqual(doctree.attr($t.children[0].children[0], "colspan"), "2");
    testing.assertEqual(doctree.attr($t.children[0].children[1], "rowspan"), "2");
    testing.assertEqual($t.children[1].children[0].align, "right");
    # one plain paragraph is the cell's inline content; more stay paragraphs
    testing.assertEqual($t.children[1].children[0].children[0].kind, "text");
    testing.assertEqual($t.children[1].children[1].children[0].kind, "paragraph");
}

func testToDoctreeRolesAndInlines() {
    def d as Document init newDocument();
    $d = addNote($d, [paragraph([text("n")])]);
    $d.comments[] = Comment{author: "A", date: "", text: "a remark"};
    def del as Inline init text("deleted");
    $del.change = "delete";
    def cm as Inline init inlineOf("comment");
    def s as RunStyle init plain();
    $s.bold = true;
    $s.superscript = true;
    $d.blocks = [
        styledParagraph("title", [text("T")]),
        styledParagraph("subtitle", [text("S")]),
        styledParagraph("caption", [text("C")]),
        styledParagraph("term", [text("t")]),
        styledParagraph("definition", [text("d1")]),
        styledParagraph("definition", [text("d2")]),
        paragraph([
            styled("a", $s),
            bold("b"),
            $del,
            $cm,
            tab(),
            noteRef(0),
            link("l", "https://l.example/"),
            link("m", "https://l.example/")
        ]),
        pageBreak()
    ];
    def kids as list of doctree.Node init toDoctree($d).children;
    testing.assertEqual([$kids[0].kind, convert.toString($kids[0].level)], ["heading", "1"]);
    testing.assertEqual($kids[1].kind, "rubric");
    testing.assertEqual(doctree.attr($kids[2], "class"), "caption");
    testing.assertEqual($kids[3].kind, "definition_list");
    testing.assertEqual(len($kids[3].children), 2);
    testing.assertEqual(len($kids[3].children[1].children), 2);
    def p as list of doctree.Node init $kids[4].children;
    # bold runs share one strong node; the links to one target share one link
    testing.assertEqual($p[0].kind, "strong");
    testing.assertEqual($p[0].children[0].kind, "superscript");
    testing.assertEqual($p[0].children[1].text, "b");
    testing.assertEqual($p[1].text, "\t");
    testing.assertEqual([$p[2].kind, $p[2].url], ["footnote_ref", "#fn-1"]);
    testing.assertEqual([$p[3].kind, doctree.text($p[3])], ["link", "lm"]);
    testing.assertEqual($kids[5].kind, "page_break");
    testing.assertEqual([$kids[6].kind, doctree.attr($kids[6], "id")], ["footnote", "fn-1"]);
}

func testToDoctreeRefusesBadReferences() {
    def d as Document init newDocument();
    $d.blocks = [listItem(3, 0, [text("x")])];
    testing.assertThrowsArgs("toDoctree", [$d], ERROR_KIND);
    $d.blocks = [paragraph([noteRef(0)])];
    testing.assertThrowsArgs("toDoctree", [$d], ERROR_KIND);
}

func testToHtmlEmbedsPictures() {
    def d as Document init newDocument();
    def png as bytes init encoding.fromText("base64", DXT_PNG);
    $d = addMedia($d, "a.png", $png, 0, 0);
    $d.blocks = [paragraph([image("a.png", "red")]), paragraph([text("<b> & \"q\"")])];
    def html as string init toHtml($d);
    testing.assertContains(
        $html,
        "<img src=\"data:image/png;base64," + DXT_PNG + "\" alt=\"red\">");
    testing.assertContains($html, "&lt;b&gt; &amp;");
}

func testToPdfDrawsTheDocument() {
    def d as Document init newDocument();
    $d.meta.title = "PDF";
    $d = addMedia($d, "a.png", encoding.fromText("base64", DXT_PNG), 0, 0);
    $d.blocks = [
        heading(1, [text("Hello")]),
        paragraph([image("a.png", "red")]),
        textTable([["a", "b"]], 1)
    ];
    def out as bytes init toPdf($d);
    testing.assertEqual(encoding.decode("ascii", $out[..5]), "%PDF-");
    testing.assertTrue(binary.contains($out, encoding.encode("utf-8", "/Subtype /Image")));
}

func testToHtmlOfAReadDocx() {
    def d as Document init readDocx(writeDocx(fromMarkdown("# Doc\n\n- one\n- two\n\n> q\n")));
    testing.assertEqual(
        toHtml($d),
        "<h1>Doc</h1><ul><li>one</li><li>two</li></ul><blockquote><p>q</p></blockquote>");
}

func testToHtmlEmbedsEachPictureWherever() {
    def d as Document init newDocument();
    def png as bytes init encoding.fromText("base64", DXT_PNG);
    $d = addMedia($d, "a.png", $png, 0, 0);
    $d = addMedia($d, "b.png", encoding.fromText("base64", PNG_DOT), 0, 0);
    $d.blocks = [
        paragraph([image("b.png", "b"), image("a.png", "a")]),
        paragraph([text("src=\"docs-media/0\"")]),
        paragraph([image("a.png", "again")])
    ];
    def html as string init toHtml($d);
    testing.assertEqual(strings.count($html, "src=\"data:image/png;base64," + DXT_PNG + "\""), 2);
    testing.assertEqual(strings.count($html, "src=\"data:image/png;base64," + PNG_DOT + "\""), 1);
    # Text that looks like a placeholder stays text.
    testing.assertEqual(strings.count($html, "docs-media/"), 1);
}

# A PNG whose header images.info reads but whose data the PDF renderer cannot.
func pdfOfBrokenPicture() {
    def d as Document init newDocument();
    def png as bytes init encoding.fromText("base64", DXT_PNG);
    $d = addMedia($d, "a.png", $png[..40], 0, 0);
    $d.blocks = [paragraph([image("a.png", "cut")])];
    toPdf($d);
}
func pdfOfTinyPage() {
    def d as Document init newDocument();
    $d.page = Page{
        width: 10,
        height: 10,
        marginTop: 0,
        marginBottom: 0,
        marginLeft: 0,
        marginRight: 0
    };
    $d.blocks = [paragraph([text("x")])];
    toPdf($d);
}
func pdfOfBadDocument() {
    toPdf(badDocument("rowspanPast"));
}

func testToPdfThrowsOnlyDocsAndLimit() {
    testing.assertThrows("pdfOfBrokenPicture", "docs");
    testing.assertThrows("pdfOfTinyPage", "docs");
    testing.assertThrows("pdfOfBadDocument", "docs");
}

func testToDoctreeContents() {
    def d as Document init newDocument();
    $d.blocks = [contents(2, "Contents")];
    def t as doctree.Node init toDoctree($d);
    testing.assertEqual($t.children[0].kind, "toc");
    testing.assertEqual($t.children[0].title, "Contents");
    testing.assertEqual($t.children[0].attrs["depth"], "2");
}

func testRepeatedNoteReferencesHaveIdsOfTheirOwn() {
    def d as Document init newDocument();
    $d.notes[] = Note{blocks: [paragraph([text("n1")])]};
    $d.notes[] = Note{blocks: [paragraph([text("n2")])]};
    def twice as Block init paragraph([noteRef(0), noteRef(1)]);
    $d.blocks = [$twice, table([Row{cells: [cell([$twice])]}], 0), $twice];
    def ids as list of string init [];
    def html as string init toHtml($d);
    for (def m in regex.findAll(' id="([^"]*)"', $html)) {
        $ids[] = $m.groups[0];
    }
    testing.assertEqual(
        $ids,
        ["fnref-1", "fnref-2", "fnref-1-2", "fnref-2-2", "fnref-1-3", "fnref-2-3", "fn-1", "fn-2"]);
    testing.assertEqual(strings.count($html, 'href="#fnref-1"'), 1);
}
