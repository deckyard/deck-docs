# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# docs - white-box tests for the model topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

# A one-pixel PNG, for the picture tests.
def const PNG_DOT as string init "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJ" +
    "AAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==";

func testConstructorsFillDefaults() {
    def d as Document init newDocument();
    testing.assertEqual(len($d.blocks), 0);
    testing.assertEqual($d.page.width, 11906);
    def p as Block init paragraph([
        text("a"),
        bold("b"),
        italic("c"),
        link("d", "https://x"),
        lineBreak(),
        tab()
    ]);
    testing.assertEqual($p.kind, "paragraph");
    testing.assertTrue($p.inlines[1].style.bold);
    testing.assertTrue($p.inlines[2].style.italic);
    testing.assertEqual($p.inlines[3].link, "https://x");
    testing.assertEqual($p.inlines[4].kind, "break");
    testing.assertEqual($p.inlines[5].kind, "tab");
    testing.assertEqual(heading(2, [text("H")]).level, 2);
    testing.assertEqual(styledParagraph("quote", []).style, "quote");
    testing.assertEqual(pageBreak().kind, "pagebreak");
    testing.assertEqual(letter().width, 12240);
    testing.assertEqual(emptyMeta().title, "");
    testing.assertEqual(styled("x", plain()).text, "x");
}

func headingOf(n as int) {
    heading($n, []);
}
func styleOf(s as string) {
    styledParagraph($s, []);
}
func itemOf(l as int, lvl as int) {
    listItem($l, $lvl, []);
}
func numberingOf(f as string, s as int) {
    numbering($f, $s);
}
func tableOf(h as int) {
    textTable([["a"]], $h);
}
func testBuildersRefuseWhatTheModelCannotHold() {
    testing.assertThrowsArgs("headingOf", [0], "docs");
    testing.assertThrowsArgs("headingOf", [7], "docs");
    testing.assertThrowsArgs("styleOf", ["fancy"], "docs");
    testing.assertThrowsArgs("itemOf", [0, 0], "docs");
    testing.assertThrowsArgs("itemOf", [1, 9], "docs");
    testing.assertThrowsArgs("numberingOf", ["greek", 1], "docs");
    testing.assertThrowsArgs("numberingOf", ["decimal", 0], "docs");
    testing.assertThrowsArgs("tableOf", [2], "docs");
}

func testListsNotesAndMedia() {
    def d as Document init newDocument();
    $d = addList($d, bullets());
    $d = addList($d, numbering("lowerRoman", 3));
    testing.assertEqual(len($d.lists), 2);
    testing.assertEqual($d.lists[1].start, 3);
    $d.blocks[] = listItem(len($d.lists), 1, [text("item")]);
    testing.assertEqual($d.blocks[0].listId, 2);
    $d = addNote($d, [paragraph([text("note")])]);
    testing.assertEqual(noteRef(0).note, 0);
    $d = addMedia($d, "dot.png", encoding.fromText("base64", PNG_DOT), 0, 0);
    testing.assertEqual($d.media[0].contentType, "image/png");
    testing.assertEqual($d.media[0].width, 1);
    $d = addMedia($d, "big.png", encoding.fromText("base64", PNG_DOT), 40, 0);
    testing.assertEqual($d.media[1].height, 40);
    testing.assertEqual(image("dot.png", "a dot").media, "dot.png");
}

func mediaTwice() {
    def d as Document init addMedia(
        newDocument(),
        "a.png",
        encoding.fromText("base64", PNG_DOT),
        0,
        0);
    addMedia($d, "a.png", encoding.fromText("base64", PNG_DOT), 0, 0);
}
func mediaNotAPicture() {
    addMedia(newDocument(), "a.png", encoding.encode("utf-8", "not a picture"), 0, 0);
}
func testAddMediaRefusesDuplicatesAndNonPictures() {
    testing.assertThrows("mediaTwice", "docs");
    testing.assertThrows("mediaNotAPicture", "docs");
}

func testPlainText() {
    def d as Document init newDocument();
    $d.blocks[] = heading(1, [text("Title")]);
    def gone as Inline init text("deleted");
    $gone.change = "delete";
    $d.blocks[] = paragraph([text("a"), tab(), text("b"), lineBreak(), text("c"), $gone]);
    $d.blocks[] = textTable([["x", "y"], ["1", "2"]], 1);
    testing.assertEqual(plainText($d), "Title\na\tb\nc\nx\ty\n1\t2");
}

# A document breaking one rule of checkDocument, by name; the limit cases
# are named in limitDocument.
func badDocument(which as string) {
    def d as Document init newDocument();
    def s as RunStyle init plain();
    def c as Cell init cell([paragraph([text("x")])]);
    def png as bytes init encoding.fromText("base64", PNG_DOT);
    if ($which == "pageWidth") {
        $d.page.width = -5;
    } elseif ($which == "pageHuge") {
        $d.page.height = 288001;
    } elseif ($which == "margin") {
        $d.page.marginTop = -1;
    } elseif ($which == "margins") {
        $d.page.marginLeft = 6000;
        $d.page.marginRight = 6000;
    } elseif ($which == "headerRows") {
        def t as Block init textTable([["a"]], 1);
        $t.headerRows = 2;
        $d.blocks[] = $t;
    } elseif ($which == "noRows") {
        $d.blocks[] = table([], 0);
    } elseif ($which == "emptyRow") {
        $d.blocks[] = table([Row{cells: [$c]}, Row{cells: []}], 0);
    } elseif ($which == "rowspanPast") {
        $c.rowspan = 2;
        $d.blocks[] = table([Row{cells: [$c]}], 0);
    } elseif ($which == "spanZero") {
        $c.colspan = 0;
        $d.blocks[] = table([Row{cells: [$c]}], 0);
    } elseif ($which == "size") {
        $s.size = 1;
    } elseif ($which == "color") {
        $s.color = "C0000G";
    } elseif ($which == "fontSemicolon") {
        $s.font = "A;B";
    } elseif ($which == "fontControl") {
        $s.font = "A\u0002rial";
    } elseif ($which == "textFFFF") {
        $d.blocks[] = paragraph([text("x￿")]);
    } elseif ($which == "textFFFE") {
        $d.blocks[] = paragraph([text("x￾")]);
    } elseif ($which == "linkControl") {
        $d.blocks[] = paragraph([link("x", "http://a/\u0001")]);
    } elseif ($which == "altControl") {
        $d = addMedia($d, "a.png", $png, 0, 0);
        $d.blocks[] = paragraph([image("a.png", "a\u0003")]);
    } elseif ($which == "titleControl") {
        $d.meta.title = "a\u0001b";
    } elseif ($which == "bookmarkQuote") {
        $d.blocks[] = paragraph([link("x", "#a\"b")]);
    } elseif ($which == "noteInNote") {
        $d = addNote($d, [paragraph([noteRef(0)])]);
    } elseif ($which == "noteInNoteTable") {
        $d = addNote($d, [textTable([["a"]], 0)]);
        $d.notes[0].blocks[0].rows[0].cells[0].blocks[0].inlines[] = noteRef(0);
    } elseif ($which == "comment") {
        $d.blocks[] = paragraph([inlineOf("comment")]);
    } elseif ($which == "change") {
        def x as Inline init text("x");
        $x.change = "moved";
        $d.blocks[] = paragraph([$x]);
    } elseif ($which == "date") {
        $d.meta.created = "yesterday";
    } elseif ($which == "mediaName") {
        $d.media[] = Media{
            name: "a/b.png",
            contentType: "image/png",
            data: $png,
            width: 1,
            height: 1
        };
    } elseif ($which == "mediaType") {
        $d.media[] = Media{
            name: "a.png",
            contentType: "image/gif",
            data: $png,
            width: 1,
            height: 1
        };
    } elseif ($which == "mediaSize") {
        $d.media[] = Media{
            name: "a.png",
            contentType: "image/png",
            data: $png,
            width: 0,
            height: 1
        };
    } elseif ($which == "mediaTwice") {
        $d = addMedia($d, "a.png", $png, 0, 0);
        $d.media[] = $d.media[0];
    } elseif ($which == "bulletFormat") {
        $d.lists[] = ListDef{ordered: false, start: 1, format: "decimal"};
    } elseif ($which == "numberBullet") {
        $d.lists[] = ListDef{ordered: true, start: 1, format: "bullet"};
    } elseif ($which == "align") {
        def p as Block init paragraph([]);
        $p.align = "middle";
        $d.blocks[] = $p;
    } elseif ($which == "blockKind") {
        $d.blocks[] = blockOf("figure");
    } elseif ($which == "inlineKind") {
        $d.blocks[] = paragraph([inlineOf("sticker")]);
    }
    if ($s != plain()) {
        $d.blocks[] = paragraph([styled("x", $s)]);
    }
    return $d;
}
func checkBad(which as string) {
    checkDocument(badDocument($which));
}

# Every rule checkDocument applies for all writers.
def const BAD_DOCUMENTS as list of string init [
    "pageWidth",
    "pageHuge",
    "margin",
    "margins",
    "headerRows",
    "noRows",
    "emptyRow",
    "rowspanPast",
    "spanZero",
    "size",
    "color",
    "fontSemicolon",
    "fontControl",
    "textFFFF",
    "textFFFE",
    "linkControl",
    "altControl",
    "titleControl",
    "bookmarkQuote",
    "noteInNote",
    "noteInNoteTable",
    "comment",
    "change",
    "date",
    "mediaName",
    "mediaType",
    "mediaSize",
    "mediaTwice",
    "bulletFormat",
    "numberBullet",
    "align",
    "blockKind",
    "inlineKind"
];

func testCheckDocumentRefusesWhatNoWriterCanHold() {
    for (def which in BAD_DOCUMENTS) {
        testing.assertThrowsArgs("checkBad", [$which], "docs");
    }
}

# A document passing one of checkDocument's caps, by name.
func limitDocument(which as string) {
    def d as Document init newDocument();
    if ($which == "span") {
        def c as Cell init cell([]);
        $c.colspan = MAX_SPAN + 1;
        $d.blocks[] = table([Row{cells: [$c]}], 0);
    } elseif ($which == "cells") {
        # Two tables of one cell spanning 1000 x 1000: 2 million grid slots.
        def big as Cell init cell([]);
        $big.colspan = MAX_SPAN;
        $big.rowspan = MAX_SPAN;
        def rows as list of Row init [Row{cells: [$big]}];
        for (def i in 1..MAX_SPAN) {
            $rows[] = Row{cells: []};
        }
        $d.blocks[] = table($rows, 0);
        $d.blocks[] = table($rows, 0);
    } elseif ($which == "inlines") {
        def xs as list of Inline init [];
        def t as Inline init tab();
        for (def i in 0..MAX_INLINES + 1) {
            $xs[] = $t;
        }
        $d.blocks[] = paragraph($xs);
    } elseif ($which == "blocks") {
        # A comment counts one block per paragraph.
        $d.comments[] = Comment{author: "", date: "", text: strings.replicate("\n", MAX_BLOCKS)};
    } elseif ($which == "nesting") {
        def t as Block init textTable([["x"]], 0);
        for (def i in 0..MAX_NESTING) {
            $t = table([Row{cells: [cell([$t])]}], 0);
        }
        $d.blocks[] = $t;
    }
    return $d;
}
func checkLimit(which as string) {
    checkDocument(limitDocument($which));
}

func testCheckDocumentEnforcesTheCaps() {
    for (def which in ["span", "cells", "inlines", "blocks", "nesting"]) {
        testing.assertThrowsArgs("checkLimit", [$which], "limit");
    }
}

func testCheckDocumentAcceptsAWellFormedDocument() {
    def d as Document init newDocument();
    $d = addList($d, bullets());
    $d = addList($d, numbering("upperRoman", 4));
    $d = addMedia($d, "a.png", encoding.fromText("base64", PNG_DOT), 0, 0);
    $d = addNote($d, [paragraph([text("a note")])]);
    $d.comments[] = Comment{author: "A", date: "2026-12-03T10:00:00Z", text: "one\ntwo"};
    $d.meta.created = "2026-12-03";
    $d.meta.modified = "2026-12-03T10:00:00.5+01:00";
    def s as RunStyle init plain();
    $s.color = "c00000";
    $s.size = 2;
    $s.font = "DejaVu Sans";
    def anchor as Inline init inlineOf("comment");
    # A row covered by a span from above holds no cells.
    def tall as Cell init cell([paragraph([text("tall")])]);
    $tall.rowspan = 2;
    $tall.colspan = 2;
    $d.blocks = [
        heading(6, [styled("x\t\r\n", $s), link("y", "#top"), noteRef(0), $anchor]),
        listItem(2, 8, [image("a.png", "dot")]),
        table([Row{cells: [$tall]}, Row{cells: []}], 2),
        pageBreak()
    ];
    $d.header = [paragraph([link("h", "https://example.com/?a=1&b='2'")])];
    checkDocument($d);
    testing.assertEqual(len($d.blocks), 4);
}

func testColoursAreWrittenUpperCase() {
    def s as RunStyle init plain();
    $s.color = "c0ffee";
    def d as Document init newDocument();
    $d.blocks = [paragraph([styled("a", $s)])];
    testing.assertContains(
        partText(unzip(writeDocx($d), "DOCX"), "word/document.xml", "DOCX"),
        "<w:color w:val=\"C0FFEE\"/>");
    testing.assertContains(
        partText(unzip(writeOdt($d), "ODT"), "content.xml", "ODT"),
        "fo:color=\"#C0FFEE\"");
}

/** Check a document whose body font is the one given. */
func checkBodyFont(font as string) {
    def d as Document init newDocument();
    $d.fonts = fonts($font, "", "");
    checkDocument($d);
}

func testDocumentFontsDefaultToTheWritersAndRefuseASemicolon() {
    testing.assertEqual(newDocument().fonts, Fonts{body: "", heading: "", code: ""});
    def f as Fonts init fonts("Arial", "Times New Roman", "Courier New");
    testing.assertEqual(
        [$f.body, $f.heading, $f.code],
        ["Arial", "Times New Roman", "Courier New"]);
    checkBodyFont("Arial");
    testing.assertThrowsArgs("checkBodyFont", ["A;B"], "docs");
}
