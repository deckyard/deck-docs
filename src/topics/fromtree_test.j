# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the fromtree topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

func testFromMarkdownMapsBlocks() {
    def d as Document init fromMarkdown("# Title\n\nSome **bold** and *it* and `code` and " +
        "[l](https://x).\n\n> quoted\n\n```\nline 1\nline 2\n```\n\n---\n");
    testing.assertEqual($d.blocks[0].style, "heading");
    testing.assertEqual($d.blocks[0].level, 1);
    def p as Block init $d.blocks[1];
    testing.assertTrue($p.inlines[1].style.bold);
    testing.assertTrue($p.inlines[3].style.italic);
    testing.assertTrue($p.inlines[5].style.code);
    testing.assertEqual($p.inlines[7].link, "https://x");
    testing.assertEqual($d.blocks[2].style, "quote");
    testing.assertEqual($d.blocks[3].style, "code");
    testing.assertEqual($d.blocks[3].inlines[0].text, "line 1\nline 2");
    testing.assertEqual($d.blocks[4].style, "rule");
}

func testFromMarkdownLists() {
    def d as Document init fromMarkdown("3. three\n4. four\n   - inner\n\n- [x] done\n");
    testing.assertEqual(len($d.lists), 3);
    testing.assertTrue($d.lists[0].ordered);
    testing.assertEqual($d.lists[0].start, 3);
    testing.assertFalse($d.lists[1].ordered);
    testing.assertEqual($d.blocks[0].listId, 1);
    testing.assertEqual($d.blocks[2].listId, 2);
    testing.assertEqual($d.blocks[2].listLevel, 1);
    testing.assertEqual($d.blocks[3].listId, 3);
    testing.assertEqual($d.blocks[3].inlines[0].text, "☑ ");
}

func testFromMarkdownTable() {
    def d as Document init fromMarkdown("| a | b |\n|---|--:|\n| 1 | 2 |\n");
    def t as Block init $d.blocks[0];
    testing.assertEqual($t.kind, "table");
    testing.assertEqual($t.headerRows, 1);
    testing.assertEqual(len($t.rows), 2);
    testing.assertEqual($t.rows[1].cells[1].blocks[0].align, "right");
}

func testFromDoctreeSpansFootnotesAndDefinitions() {
    def cellNode as doctree.Node init doctree.Node{
        kind: "cell",
        attrs: {"colspan": "2"},
        children: [doctree.Node{kind: "text", text: "wide"}]
    };
    def tree as doctree.Node init doctree.Node{
        kind: "document",
        children: [
            doctree.Node{
                kind: "table",
                attrs: {"headerRows": "0"},
                children: [doctree.Node{kind: "row", children: [$cellNode]}]
            },
            doctree.Node{
                kind: "paragraph",
                children: [
                    doctree.Node{kind: "text", text: "see"},
                    doctree.Node{kind: "footnote_ref", text: "1", url: "#fn1"}
                ]
            },
            doctree.Node{
                kind: "footnote",
                attrs: {"id": "fn1", "label": "1"},
                children: [
                    doctree.Node{
                        kind: "paragraph",
                        children: [doctree.Node{kind: "text", text: "note body"}]
                    }
                ]
            },
            doctree.Node{
                kind: "definition_list",
                children: [
                    doctree.Node{
                        kind: "def_term",
                        children: [doctree.Node{kind: "text", text: "term"}]
                    },
                    doctree.Node{
                        kind: "def_desc",
                        children: [
                            doctree.Node{
                                kind: "paragraph",
                                children: [doctree.Node{kind: "text", text: "meaning"}]
                            }
                        ]
                    }
                ]
            },
            doctree.Node{kind: "page_break"}
        ]
    };
    def d as Document init fromDoctree($tree);
    testing.assertEqual($d.blocks[0].rows[0].cells[0].colspan, 2);
    testing.assertEqual($d.blocks[0].headerRows, 0);
    testing.assertEqual($d.blocks[1].inlines[1].kind, "note");
    testing.assertEqual(len($d.notes), 1);
    testing.assertEqual($d.notes[0].blocks[0].inlines[0].text, "note body");
    testing.assertEqual($d.blocks[2].style, "term");
    testing.assertEqual($d.blocks[3].style, "definition");
    testing.assertEqual($d.blocks[4].kind, "pagebreak");
}

func markdownWithImage() {
    fromMarkdown("![alt](pic.png)\n");
}
func testFromMarkdownImages() {
    testing.assertThrows("markdownWithImage", "docs");
    def d as Document init fromMarkdown(
        "![alt](pic.png)\n",
        TreeOptions{images: {"pic.png": encoding.fromText("base64", PNG_DOT)}});
    testing.assertEqual($d.media[0].name, "image1.png");
    testing.assertEqual($d.blocks[0].inlines[0].kind, "image");
    testing.assertEqual($d.blocks[0].inlines[0].text, "alt");
}

func testFromDoctreeTakesPictureData() {
    def tree as doctree.Node init doctree.Node{
        kind: "document",
        children: [
            doctree.Node{
                kind: "paragraph",
                children: [doctree.Node{kind: "image", url: "u", text: "t"}]
            }
        ]
    };
    def d as Document init fromDoctree(
        $tree,
        TreeOptions{images: {"u": encoding.fromText("base64", PNG_DOT)}});
    testing.assertEqual($d.media[0].width, 1);
    testing.assertEqual($d.blocks[0].inlines[0].media, "image1.png");
}

func testFromDoctreeContents() {
    def toc as doctree.Node init doctree.Node{
        kind: "toc",
        title: "Contents",
        attrs: {"depth": "2"}
    };
    def d as Document init fromDoctree(doctree.Node{kind: "document", children: [$toc]});
    testing.assertEqual($d.blocks[0].kind, "toc");
    testing.assertEqual($d.blocks[0].level, 2);
    testing.assertEqual(inlinesText($d.blocks[0].inlines), "Contents");
    def all as Document init fromDoctree(doctree.Node{
        kind: "document",
        children: [doctree.Node{kind: "toc"}]
    });
    testing.assertEqual($all.blocks[0].level, 6);
}

func testAFiguresLegendKeepsItsLists() {
    def para as doctree.Node init doctree.Node{
        kind: "paragraph",
        children: [doctree.Node{kind: "text", text: "x"}]
    };
    def bullets as doctree.Node init doctree.Node{
        kind: "list",
        children: [doctree.Node{kind: "item", children: [$para]}]
    };
    def d as Document init fromDoctree(doctree.Node{
        kind: "document",
        children: [
            doctree.Node{
                kind: "figure",
                children: [doctree.Node{kind: "legend", children: [$para, $bullets]}, $bullets]
            },
            $bullets
        ]
    });
    testing.assertEqual(len($d.lists), 3);
    def ids as list of int init [];
    for (def b in $d.blocks) {
        $ids[] = $b.listId;
    }
    testing.assertEqual($ids, [0, 1, 2, 3]);
}

func listStartingAt(start as string) {
    fromDoctree(doctree.Node{kind: "list", ordered: true, attrs: {"start": $start}});
}

func testABadNumberInATreeIsADocsError() {
    testing.assertThrowsArgs("listStartingAt", ["x"], ERROR_KIND);
    testing.assertThrowsArgs("listStartingAt", ["99999999999999999999"], ERROR_KIND);
}

func testAnAdmonitionWithoutANameHasNoTitle() {
    def d as Document init fromDoctree(doctree.Node{
        kind: "admonition",
        children: [
            doctree.Node{kind: "paragraph", children: [doctree.Node{kind: "text", text: "x"}]}
        ]
    });
    testing.assertEqual(plainText($d), "x");
}

func testAnItemWithoutAnOpeningParagraphKeepsItsBullet() {
    def d as Document init fromMarkdown("- a\n- ```\n  code\n  ```\n- - x\n");
    def got as list of string init [];
    for (def b in $d.blocks) {
        $got[] = $b.style + convert.toString($b.listId) + "/" + convert.toString($b.listLevel) +
            " " + inlinesText($b.inlines);
    }
    testing.assertEqual($got, ["1/0 a", "1/0 ", "code0/0 code", "1/0 ", "2/1 x"]);
    def item as doctree.Node init doctree.Node{
        kind: "item",
        attrs: {"task": "true", "checked": "true"},
        children: [doctree.Node{kind: "code", text: "c"}]
    };
    def tree as doctree.Node init doctree.Node{
        kind: "document",
        children: [doctree.Node{kind: "list", children: [$item]}]
    };
    testing.assertEqual(inlinesText(fromDoctree($tree).blocks[0].inlines), "\u2611 ");
}

/**
 * A document node around one table cell or block.
 *
 * @param kind {string} `"cell"`, `"table"`, `"list"` or `"toc"`
 * @param name {string} an attribute's name
 * @param value {string} its value
 * @return {Document} the converted document
 */
func withAttr(kind as string, name as string, value as string) {
    def attrs as map of string to string init {$name: $value};
    if ($kind == "toc") {
        return fromDoctree(doctree.Node{
            kind: "document",
            children: [doctree.Node{kind: "toc", attrs: $attrs}]
        });
    }
    if ($kind == "list") {
        def item as doctree.Node init doctree.Node{
            kind: "list_item",
            children: [doctree.Node{kind: "text", text: "x"}]
        };
        return fromDoctree(doctree.Node{
            kind: "document",
            children: [doctree.Node{kind: "list", ordered: true, attrs: $attrs, children: [$item]}]
        });
    }
    def c as doctree.Node init doctree.Node{kind: "cell"};
    def t as doctree.Node init doctree.Node{kind: "table"};
    if ($kind == "cell") {
        $c.attrs = $attrs;
    } else {
        $t.attrs = $attrs;
    }
    $t.children = [doctree.Node{kind: "row", children: [$c]}];
    return fromDoctree(doctree.Node{kind: "document", children: [$t]});
}

func testFromDoctreeRefusesAttributesOutOfRange() {
    for (def bad in [
        ["cell", "colspan", "0"],
        ["cell", "colspan", "-2"],
        ["cell", "rowspan", "0"],
        ["cell", "colspan", "two"],
        ["table", "headerRows", "-1"],
        ["table", "headerRows", "2"],
        ["list", "start", "-1"],
        ["list", "start", "2147483648"],
        ["toc", "depth", "0"],
        ["toc", "depth", "7"]
    ]) {
        testing.assertThrowsArgs("withAttr", $bad, "docs");
    }
    testing.assertThrowsArgs("withAttr", ["cell", "colspan", "1001"], "limit");
    testing.assertEqual(withAttr("cell", "colspan", "3").blocks[0].rows[0].cells[0].colspan, 3);
    testing.assertEqual(withAttr("list", "start", "7").lists[0].start, 7);
    # Markdown's `0.`: a list of the model starts at 1
    testing.assertEqual(withAttr("list", "start", "0").lists[0].start, 1);
}

func testAReferenceInsideAFootnoteBecomesText() {
    def d as Document init fromMarkdown("a[^x] b[^y]\n\n[^x]: see [^y]\n\n[^y]: end\n");
    testing.assertEqual(len($d.notes), 2);
    testing.assertEqual(inlinesText($d.notes[0].blocks[0].inlines), "see [2]");
    testing.assertEqual(plainText(readDocx(writeDocx($d))), plainText($d));
}

/**
 * How long a document of notes takes to convert each way.
 *
 * @param n {int} how many paragraphs, each with its own note
 * @return {list of int} milliseconds for `toDoctree` and `fromDoctree`
 */
func notesTime(n as int) {
    def d as Document init newDocument();
    def notes as list of Note init [];
    def blocks as list of Block init [];
    for (def i in 0..$n) {
        $notes[] = Note{blocks: [paragraph([text("note")])]};
        $blocks[] = paragraph([text("para"), noteRef($i)]);
    }
    $d.notes = $notes;
    $d.blocks = $blocks;
    def t0 as int init time.unixMilliseconds(time.now());
    def tree as doctree.Node init toDoctree($d);
    def t1 as int init time.unixMilliseconds(time.now());
    testing.assertEqual(len(fromDoctree($tree).notes), $n);
    return [$t1 - $t0, time.unixMilliseconds(time.now()) - $t1];
}

func testNotesConvertInLinearTime() {
    def small as list of int init notesTime(500);
    def large as list of int init notesTime(4000);
    # 8 times the notes; quadratic work takes far more than 16 times as long
    testing.assertTrue($large[0] < 16 * math.max($small[0], 20));
    testing.assertTrue($large[1] < 16 * math.max($small[1], 20));
}
