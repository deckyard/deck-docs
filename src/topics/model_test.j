# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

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
    } elseif ($which == "spanOverlap") {
        def tall as Cell init $c;
        $tall.rowspan = 2;
        def wide as Cell init $c;
        $wide.colspan = 2;
        $d.blocks[] = table([Row{cells: [$c, $tall]}, Row{cells: [$wide]}], 0);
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
    "spanOverlap",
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

func testContentsBlock() {
    def b as Block init contents(2, "Contents");
    testing.assertEqual($b.kind, "toc");
    testing.assertEqual($b.level, 2);
    testing.assertEqual(inlinesText($b.inlines), "Contents");
    testing.assertEqual(len(contents(3, "").inlines), 0);
    testing.assertThrowsArgs("contentsOf", [0], "docs");
    testing.assertThrowsArgs("contentsOf", [7], "docs");
    def d as Document init newDocument();
    $d.blocks = [$b, heading(1, [text("One")]), paragraph([text("Body")])];
    checkDocument($d);
    testing.assertEqual(plainText($d), "One\nBody");
}

func testCheckDocumentRefusesContentsInATable() {
    def d as Document init newDocument();
    $d.blocks = [table([Row{cells: [cell([contents(3, "")])]}], 0)];
    testing.assertThrowsArgs("checkDocument", [$d], "docs");
    def linked as Block init contents(3, "");
    $linked.inlines = [link("x", "https://example.org/")];
    $d.blocks = [$linked];
    testing.assertThrowsArgs("checkDocument", [$d], "docs");
}

func contentsOf(n as int) {
    contents($n, "");
}

/**
 * A cell of one word with spans, for the grid tests.
 *
 * @param s {string} the word
 * @param colspan {int} the columns it spans
 * @param rowspan {int} the rows it spans
 * @return {Cell} the cell
 */
func gridCell(s as string, colspan as int, rowspan as int) {
    def c as Cell init cell([paragraph([text($s)])]);
    $c.colspan = $colspan;
    $c.rowspan = $rowspan;
    return $c;
}

func testAShortRowKeepsTheColumnsCoveredAfterIt() {
    def d as Document init newDocument();
    $d.blocks[] = table(
        [
            Row{cells: [gridCell("a", 1, 1), gridCell("b", 1, 1), gridCell("x", 2, 3)]},
            Row{cells: [gridCell("c", 1, 1)]},
            Row{cells: [gridCell("d", 1, 1), gridCell("e", 1, 1)]}
        ],
        0);
    $d.blocks[] = paragraph([text("between")]);
    $d.blocks[] = table(
        [
            Row{cells: [gridCell("a", 1, 1), gridCell("x", 1, 2)]},
            Row{cells: []},
            Row{cells: [gridCell("d", 1, 1), gridCell("e", 1, 1)]}
        ],
        0);
    for (def format in ["docx", "odt", "rtf"]) {
        def r as Document init read(write($d, $format));
        def t as Block init $r.blocks[0];
        testing.assertEqual($t.rows[0].cells[2].rowspan, 3);
        testing.assertEqual($t.rows[0].cells[2].colspan, 2);
        # the gap before the covered columns reads back as an empty cell
        testing.assertEqual(len($t.rows[1].cells), 2);
        testing.assertEqual(len($t.rows[2].cells), 2);
        def u as Block init $r.blocks[2];
        testing.assertEqual(len($u.rows), 3);
        testing.assertEqual($u.rows[0].cells[1].rowspan, 2);
    }
}

func testGapsCountAgainstTheCellCap() {
    # one column spanning 1000 rows past 199 more: each row under it has a gap
    def first as list of Cell init [];
    for (def i in 0..199) {
        $first[] = gridCell("", 1, 1);
    }
    $first[] = gridCell("", 1, 1000);
    def rows as list of Row init [Row{cells: $first}];
    for (def i in 1..1000) {
        $rows[] = Row{cells: []};
    }
    def d as Document init newDocument();
    $d.blocks[] = table($rows, 0);
    checkDocument($d);
    $d.blocks[] = $d.blocks[0];
    testing.assertThrowsArgs("checkDocument", [$d], "limit");
}

func testPictureNamesSurviveEveryPackage() {
    def png as bytes init encoding.fromText("base64", PNG_DOT);
    def names as list of string init [
        "photo",
        "a:b.png",
        "my photo.png",
        "my%20photo.png",
        "x.jpe",
        "50%.png",
        "a#b?.png",
        "ä&'.png"
    ];
    def d as Document init newDocument();
    for (def n in $names) {
        $d = addMedia($d, $n, $png, 0, 0);
        $d.blocks[] = paragraph([image($n, $n)]);
    }
    for (def format in ["docx", "odt"]) {
        def r as Document init read(write($d, $format));
        def got as list of string init [];
        for (def b in $r.blocks) {
            $got[] = $b.inlines[0].media;
        }
        testing.assertEqual($got, $names);
    }
}

func testALoneCarriageReturnIsALineEnd() {
    def d as Document init newDocument();
    $d.blocks[] = paragraph([text("one\rtwo\r\nthree")]);
    for (def format in ["docx", "odt", "rtf"]) {
        testing.assertEqual(plainText(read(write($d, $format))), "one\ntwo\nthree");
    }
}

# A tracked document: a deletion in plain text, one in a link of its own and
# one inside a kept link.
func deletedDocument() {
    def gone as Inline init text("SECRET ");
    $gone.change = "delete";
    def goneLink as Inline init link("GONE", "https://gone.example/");
    $goneLink.change = "delete";
    def inLink as Inline init link("HIDDEN", "https://kept.example/");
    $inLink.change = "delete";
    def added as Inline init text("new ");
    $added.change = "insert";
    def d as Document init newDocument();
    $d.blocks[] = paragraph([
        $gone,
        text("The "),
        $added,
        $goneLink,
        link("li", "https://kept.example/"),
        $inLink,
        link("nk", "https://kept.example/")
    ]);
    return $d;
}

func testEveryWriterLeavesDeletedTextOut() {
    def d as Document init deletedDocument();
    for (def f in ["docx", "odt", "rtf"]) {
        def b as bytes init write($d, $f);
        def back as Document init read($b);
        testing.assertEqual(plainText($back), "The new link");
        testing.assertEqual(len($back.blocks[0].inlines), 2);
        testing.assertEqual($back.blocks[0].inlines[1].link, "https://kept.example/");
    }
    testing.assertFalse(strings.contains(
        partText(unzip(writeDocx($d), "DOCX"), "word/_rels/document.xml.rels", "DOCX"),
        "gone.example"));
    testing.assertFalse(strings.contains(encoding.decode("utf-8", writeRtf($d)), "gone.example"));
    testing.assertFalse(strings.contains(
        partText(unzip(writeOdt($d), "ODT"), "content.xml", "ODT"),
        "gone.example"));
}

# Only a paragraph's links are written; the inlines of another block are not.
func testDocxLinksComeFromParagraphs() {
    def b as Block init pageBreak();
    $b.inlines = [link("x", "https://stray.example/")];
    def d as Document init newDocument();
    $d.blocks = [$b];
    testing.assertFalse(strings.contains(
        partText(unzip(writeDocx($d), "DOCX"), "word/_rels/document.xml.rels", "DOCX"),
        "stray.example"));
}

# What a writer repeats counts at every place against the caps on the whole
# document: a note's content at each reference, a picture at each inline that
# shows it, the headings in each table of contents.
func testCheckDocumentChargesNotesPerReference() {
    def tabs as list of Inline init [];
    for (def i in 0..1000) {
        $tabs[] = tab();
    }
    def d as Document init newDocument();
    $d = addNote($d, [paragraph($tabs)]);
    for (def i in 0..100) {
        $d.blocks[] = paragraph([noteRef(0)]);
    }
    checkDocument($d);
    def deleted as Inline init noteRef(0);
    $deleted.change = "delete";
    def refs as list of Inline init [];
    def gone as list of Inline init [];
    for (def i in 0..MAX_DOC_INLINES // 1000) {
        $refs[] = noteRef(0);
        $gone[] = $deleted;
    }
    $d.blocks = [paragraph($gone)];
    checkDocument($d);
    $d.blocks = [paragraph($refs)];
    testing.assertThrowsArgs("checkDocument", [$d], "limit");
    # Blocks and characters are charged like inlines.
    def blocks as list of Block init [];
    for (def i in 0..MAX_BLOCKS // 100) {
        $blocks[] = pageBreak();
    }
    $d.notes[0].blocks = $blocks;
    testing.assertThrowsArgs("checkDocument", [$d], "limit");
    $d.notes[0].blocks = [paragraph([text(strings.replicate("x", MAX_TEXT // 100))])];
    testing.assertThrowsArgs("checkDocument", [$d], "limit");
}

func testCheckDocumentChargesPicturesPerReference() {
    def d as Document init newDocument();
    def png as bytes init binary.concat(
        encoding.fromText("base64", PNG_DOT),
        binary.make(MAX_INFLATED // 200));
    $d = addMedia($d, "a.png", $png, 1, 1);
    def shown as list of Inline init [];
    for (def i in 0..100) {
        $shown[] = image("a.png", "");
    }
    $d.blocks = [paragraph($shown)];
    checkDocument($d);
    $d.blocks = [paragraph($shown), paragraph($shown)];
    testing.assertThrowsArgs("checkDocument", [$d], "limit");
}

func testCheckDocumentChargesContentsPerTable() {
    def d as Document init newDocument();
    for (def i in 0..450) {
        $d.blocks[] = heading(2, [text("h")]);
    }
    for (def i in 0..100) {
        $d.blocks[] = contents(2, "");
    }
    checkDocument($d);
    for (def i in 0..400) {
        $d.blocks[] = contents(2, "");
    }
    testing.assertThrowsArgs("checkDocument", [$d], "limit");
    # A depth above every heading lists nothing.
    for (def i in 0..len($d.blocks)) {
        if ($d.blocks[$i].kind == "toc") {
            $d.blocks[$i].level = 1;
        }
    }
    checkDocument($d);
}

func testEveryWriterListsTheBodysHeadingsInAHeader() {
    def d as Document init newDocument();
    $d.blocks = [heading(1, [text("Chapter")])];
    $d.header = [contents(2, "")];
    testing.assertContains(docxPart($d, "word/header1.xml"), "Chapter");
    testing.assertContains(
        partText(unzip(writeOdt($d), "ODT"), "styles.xml", "ODT"),
        ">Chapter</text:p>");
    testing.assertEqual(strings.count(encoding.decode("utf-8", writeRtf($d)), "Chapter"), 2);
}

func testListStartsAreBounded() {
    testing.assertEqual(numbering("decimal", 2147483647).start, 2147483647);
    testing.assertThrowsArgs("numberingOf", ["decimal", 2147483648], "docs");
    def d as Document init newDocument();
    def l as ListDef init numbering("decimal", 1);
    $l.start = 2147483648;
    $d.lists = [$l];
    testing.assertThrowsArgs("checkDocument", [$d], "docs");
}

func testPicturesTakePossibleSizes() {
    def png as bytes init encoding.fromText("base64", PNG_DOT);
    for (def side in [-1, math.MAX_INT]) {
        testing.assertThrowsArgs("addMedia", [newDocument(), "a.png", $png, $side, 1], "docs");
        testing.assertThrowsArgs("addMedia", [newDocument(), "a.png", $png, 1, $side], "docs");
        testing.assertThrowsArgs("addMedia", [newDocument(), "a.png", $png, $side, 0], "docs");
    }
    def d as Document init newDocument();
    $d.page.marginLeft = math.MAX_INT;
    $d.page.marginRight = math.MAX_INT;
    testing.assertThrowsArgs("checkDocument", [$d], "docs");
}

func testDatesMustExist() {
    for (def bad in [
        "2026-02-30",
        "2026-13-01",
        "2026-00-10",
        "2025-02-29",
        "2026-01-01T24:00:01",
        "2026-01-01T10:61:00"
    ]) {
        def d as Document init newDocument();
        $d.meta.created = $bad;
        testing.assertThrowsArgs("checkDocument", [$d], "docs");
    }
    def d as Document init newDocument();
    $d.meta.created = "2024-02-29T10:11:12Z";
    for (def got in [readDocx(writeDocx($d)), readOdt(writeOdt($d)), readRtf(writeRtf($d))]) {
        testing.assertContains($got.meta.created, "2024-02-29T10:11");
    }
}

func testPictureNamesAreSafeToWrite() {
    def png as bytes init encoding.fromText("base64", PNG_DOT);
    testing.assertThrowsArgs(
        "checkDocument",
        [addMedia(newDocument(), "a\n.png", $png, 1, 1)],
        "docs");
    def d as Document init addMedia(newDocument(), "a.png", $png, 1, 1);
    # names differing in case alone are one file on some systems
    testing.assertThrowsArgs("addMedia", [$d, "A.PNG", $png, 1, 1], "docs");
    $d.media[] = $d.media[0];
    $d.media[1].name = "A.png";
    testing.assertThrowsArgs("checkDocument", [$d], "docs");
}

func testAltTextKeepsItsWhiteSpace() {
    def d as Document init addMedia(
        newDocument(),
        "a.png",
        encoding.fromText("base64", PNG_DOT),
        1,
        1);
    $d.blocks = [paragraph([image("a.png", "one\ttwo\nthree")])];
    testing.assertEqual(readDocx(writeDocx($d)).blocks[0].inlines[0].text, "one\ttwo\nthree");
}

/**
 * Tables nested in each other, a paragraph in the innermost.
 *
 * @param n {int} how many
 * @return {Document} the document
 */
func tablesInTables(n as int) {
    def d as Document init newDocument();
    $d.blocks = [paragraph([text("deep")])];
    for (def i in 0..$n) {
        $d.blocks = [table([Row{cells: [cell($d.blocks)]}], 0)];
    }
    return $d;
}

func testTablesNestAsDeepInEveryFormat() {
    def d as Document init tablesInTables(MAX_NESTING);
    checkDocument($d);
    for (def got in [readDocx(writeDocx($d)), readOdt(writeOdt($d)), readRtf(writeRtf($d))]) {
        testing.assertEqual(strings.trim(plainText($got)), "deep");
    }
    testing.assertThrowsArgs("checkDocument", [tablesInTables(MAX_NESTING + 1)], "limit");
}
