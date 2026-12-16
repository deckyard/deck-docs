# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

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
    def d as Document init fromMarkdownWith(
        "![alt](pic.png)\n",
        {"pic.png": encoding.fromText("base64", PNG_DOT)});
    testing.assertEqual($d.media[0].name, "image1.png");
    testing.assertEqual($d.blocks[0].inlines[0].kind, "image");
    testing.assertEqual($d.blocks[0].inlines[0].text, "alt");
}

func testFromDoctreeWithTakesPictureData() {
    def tree as doctree.Node init doctree.Node{
        kind: "document",
        children: [
            doctree.Node{
                kind: "paragraph",
                children: [doctree.Node{kind: "image", url: "u", text: "t"}]
            }
        ]
    };
    def d as Document init fromDoctreeWith($tree, {"u": encoding.fromText("base64", PNG_DOT)});
    testing.assertEqual($d.media[0].width, 1);
    testing.assertEqual($d.blocks[0].inlines[0].media, "image1.png");
}
