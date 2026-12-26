# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the docxwrite topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

# The written part, as text.
func docxPart(d as Document, name as string) {
    return partText(unzip(writeDocx($d), "DOCX"), $name, "DOCX");
}

func testWriteDocxPackage() {
    def d as Document init newDocument();
    $d.meta.title = "T & T";
    $d.blocks[] = heading(1, [text("Head")]);
    def parts as map of string to bytes init unzip(writeDocx($d), "DOCX");
    for (def name in [
        "[Content_Types].xml",
        "_rels/.rels",
        "word/document.xml",
        "word/_rels/document.xml.rels",
        "word/styles.xml",
        "docProps/core.xml"
    ]) {
        testing.assertTrue(maps.has($parts, $name));
    }
    testing.assertFalse(maps.has($parts, "word/numbering.xml"));
    def doc as string init partText($parts, "word/document.xml", "DOCX");
    testing.assertTrue(strings.contains($doc, "<w:pStyle w:val=\"Heading1\"/>"));
    testing.assertTrue(strings.contains(
        partText($parts, "docProps/core.xml", "DOCX"),
        "<dc:title>T &amp; T</dc:title>"));
    # Every part is well-formed XML.
    for (def name in maps.keys($parts)) {
        xml.decode(partText($parts, $name, "DOCX"));
    }
}

func testWriteDocxIsDeterministic() {
    def d as Document init fromMarkdown("# A\n\n- x\n- y\n\n| a | b |\n|---|---|\n| 1 | 2 |\n");
    testing.assertEqual(writeDocx($d), writeDocx($d));
}

func testWriteDocxRuns() {
    def s as RunStyle init plain();
    $s.bold = true;
    $s.italic = true;
    $s.underline = true;
    $s.strike = true;
    $s.superscript = true;
    $s.color = "c00000";
    $s.size = 28;
    $s.font = "Arial";
    $s.highlight = true;
    def d as Document init newDocument();
    $d.blocks[] = paragraph([
        styled("x", $s),
        text(" a\tb\nc"),
        link("L", "https://example.org/?a=1&b=2"),
        link("A", "#top")
    ]);
    def doc as string init docxPart($d, "word/document.xml");
    testing.assertTrue(strings.contains(
        $doc,
        "<w:rPr><w:rFonts w:ascii=\"Arial\" w:hAnsi=\"Arial\" w:cs=\"Arial\"/><w:b/><w:i/>" +
            "<w:strike/><w:color w:val=\"C00000\"/><w:sz w:val=\"28\"/>" +
            "<w:highlight w:val=\"yellow\"/><w:u w:val=\"single\"/>" +
            "<w:vertAlign w:val=\"superscript\"/></w:rPr>"));
    testing.assertTrue(strings.contains(
        $doc,
        "<w:t xml:space=\"preserve\"> a</w:t><w:tab/><w:t xml:space=\"preserve\">b</w:t><w:br/>"));
    testing.assertTrue(strings.contains($doc, "<w:hyperlink r:id=\"rIdLink1\">"));
    testing.assertTrue(strings.contains($doc, "<w:hyperlink w:anchor=\"top\">"));
    testing.assertTrue(strings.contains(
        docxPart($d, "word/_rels/document.xml.rels"),
        "Target=\"https://example.org/?a=1&amp;b=2\" TargetMode=\"External\""));
}

func testWriteDocxListsNotesHeaderFooterAndPictures() {
    def d as Document init newDocument();
    $d = addList($d, numbering("upperRoman", 4));
    $d.blocks[] = listItem(1, 0, [text("one")]);
    $d = addNote($d, [paragraph([text("the note")])]);
    $d.blocks[] = paragraph([text("claim"), noteRef(0)]);
    $d = addMedia($d, "dot.png", encoding.fromText("base64", PNG_DOT), 10, 20);
    $d.blocks[] = paragraph([image("dot.png", "a dot")]);
    $d.header = [paragraph([text("head")])];
    $d.footer = [paragraph([text("foot")])];
    def parts as map of string to bytes init unzip(writeDocx($d), "DOCX");
    testing.assertTrue(strings.contains(
        partText($parts, "word/numbering.xml", "DOCX"),
        "<w:start w:val=\"4\"/><w:numFmt w:val=\"upperRoman\"/>"));
    def doc as string init partText($parts, "word/document.xml", "DOCX");
    testing.assertTrue(strings.contains(
        $doc,
        "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"1\"/></w:numPr>"));
    testing.assertTrue(strings.contains($doc, "<w:footnoteReference w:id=\"1\"/>"));
    testing.assertTrue(strings.contains($doc, "<wp:extent cx=\"95250\" cy=\"190500\"/>"));
    testing.assertTrue(strings.contains($doc, "r:embed=\"rIdImg1\""));
    testing.assertTrue(strings.contains(
        $doc,
        "<w:headerReference w:type=\"default\" r:id=\"rIdHeader\"/>"));
    def notes as string init partText($parts, "word/footnotes.xml", "DOCX");
    testing.assertTrue(strings.contains($notes, "the note"));
    testing.assertTrue(strings.contains(partText($parts, "word/header1.xml", "DOCX"), "head"));
    testing.assertTrue(strings.contains(partText($parts, "word/footer1.xml", "DOCX"), "foot"));
    testing.assertEqual($parts["word/media/dot.png"], encoding.fromText("base64", PNG_DOT));
}

# A cell spanning two rows is written as vMerge restart, and the cell it covers
# in the next row as a continuation.
func testWriteDocxTableSpans() {
    def top as Cell init cell([paragraph([text("tall")])]);
    $top.rowspan = 2;
    def wide as Cell init cell([paragraph([text("wide")])]);
    $wide.colspan = 2;
    def rows as list of Row init [
        Row{cells: [$top, cell([paragraph([text("b")])])]},
        Row{cells: [cell([paragraph([text("c")])])]},
        Row{cells: [$wide]}
    ];
    def d as Document init newDocument();
    $d.blocks[] = table($rows, 1);
    def doc as string init docxPart($d, "word/document.xml");
    testing.assertTrue(strings.contains($doc, "<w:vMerge w:val=\"restart\"/>"));
    testing.assertTrue(strings.contains($doc, "<w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc>"));
    testing.assertTrue(strings.contains($doc, "<w:gridSpan w:val=\"2\"/>"));
    testing.assertTrue(strings.contains($doc, "<w:tblHeader/>"));
    testing.assertEqual(strings.count($doc, "<w:gridCol "), 2);
}

func writeBad(which as string) {
    def d as Document init newDocument();
    if ($which == "list") {
        $d.blocks[] = listItem(1, 0, []);
    } elseif ($which == "note") {
        $d.blocks[] = paragraph([noteRef(0)]);
    } elseif ($which == "media") {
        $d.blocks[] = paragraph([image("none.png", "")]);
    } elseif ($which == "control") {
        $d.blocks[] = paragraph([text("bell\u0007")]);
    } elseif ($which == "color") {
        def s as RunStyle init plain();
        $s.color = "red";
        $d.blocks[] = paragraph([styled("x", $s)]);
    } elseif ($which == "span") {
        def c as Cell init cell([]);
        $c.colspan = 0;
        $d.blocks[] = table([Row{cells: [$c]}], 0);
    }
    writeDocx($d);
}
func testWriteDocxRefusesWhatItCannotWrite() {
    for (def which in ["list", "note", "media", "control", "color", "span"]) {
        testing.assertThrowsArgs("writeBad", [$which], "docs");
    }
}

func testWriteDocxDocumentFonts() {
    def d as Document init newDocument();
    def plainStyles as string init docxPart($d, "word/styles.xml");
    testing.assertContains($plainStyles, '<w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri"');
    testing.assertContains($plainStyles, '<w:rFonts w:ascii="Courier New"');
    $d.fonts = fonts("Arial", "Times New Roman", "Fira Code");
    def styles as string init docxPart($d, "word/styles.xml");
    testing.assertContains($styles, '<w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial"');
    testing.assertContains(
        $styles,
        '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/>');
    testing.assertContains($styles, '<w:rFonts w:ascii="Times New Roman"');
    testing.assertContains($styles, '<w:rFonts w:ascii="Fira Code"');
    testing.assertFalse(strings.contains($styles, "Calibri"));
    testing.assertFalse(strings.contains($styles, "Courier New"));
}

# The fonts come back as written; a code run keeps none of its own, and the
# writer's defaults read back as the fonts they are.
func testDocxDocumentFontsRoundTrip() {
    def d as Document init newDocument();
    $d.fonts = fonts("Arial", "Times New Roman", "Fira Code");
    def code as RunStyle init plain();
    $code.code = true;
    $d.blocks[] = heading(1, [text("Head")]);
    $d.blocks[] = paragraph([styled("x()", $code)]);
    def back as Document init readDocx(writeDocx($d));
    testing.assertEqual($back.fonts, $d.fonts);
    testing.assertEqual($back.blocks[1].inlines[0].style, $code);
    testing.assertEqual(
        readDocx(writeDocx(newDocument())).fonts,
        fonts("Calibri", "", "Courier New"));
    $d.fonts = fonts("Arial", "Arial", "");
    testing.assertEqual(readDocx(writeDocx($d)).fonts, fonts("Arial", "", "Courier New"));
}

func tocDocument() {
    def d as Document init newDocument();
    $d.blocks = [
        contents(2, "Contents"),
        heading(1, [text("One & two")]),
        paragraph([text("Body")]),
        heading(2, [text("Deeper")]),
        heading(3, [text("Too deep")])
    ];
    return $d;
}

func testWriteDocxContents() {
    def xml as string init docxPart(tocDocument(), "word/document.xml");
    testing.assertContains($xml, "<w:docPartGallery w:val=\"Table of Contents\"/>");
    testing.assertContains($xml, "TOC \\o \"1-2\" \\h \\z \\u");
    testing.assertContains($xml, "<w:pStyle w:val=\"TOCHeading\"/>");
    testing.assertContains($xml, "<w:pStyle w:val=\"TOC1\"/></w:pPr><w:r><w:fldChar");
    testing.assertContains($xml, "One &amp; two");
    testing.assertContains(
        $xml,
        "<w:pStyle w:val=\"TOC2\"/></w:pPr><w:r><w:t xml:space=\"preserve\">Deeper</w:t></w:r>" +
            "<w:r><w:fldChar w:fldCharType=\"end\"/>");
    testing.assertFalse(strings.contains($xml, "TOC3"));
    testing.assertContains(
        docxPart(tocDocument(), "word/settings.xml"),
        "<w:updateFields w:val=\"true\"/>");
    testing.assertContains(docxPart(tocDocument(), "word/styles.xml"), "w:styleId=\"TOC6\"");
    testing.assertFalse(strings.contains(
        docxPart(newDocument(), "word/settings.xml"),
        "updateFields"));
}

func testWriteDocxContentsWithoutHeadings() {
    def d as Document init newDocument();
    $d.blocks = [contents(3, "")];
    def back as Document init readDocx(writeDocx($d));
    testing.assertEqual(len($back.blocks), 1);
    testing.assertEqual($back.blocks[0].kind, "toc");
    testing.assertEqual($back.blocks[0].level, 3);
    testing.assertEqual(len($back.blocks[0].inlines), 0);
}

func testDocxContentsRoundTrip() {
    def back as Document init readDocx(writeDocx(tocDocument()));
    testing.assertEqual(len($back.blocks), 5);
    testing.assertEqual($back.blocks[0].kind, "toc");
    testing.assertEqual($back.blocks[0].level, 2);
    testing.assertEqual(inlinesText($back.blocks[0].inlines), "Contents");
    testing.assertEqual(inlinesText($back.blocks[1].inlines), "One & two");
}

func testWriteDocxNamesTheTypeOfEveryPicture() {
    def png as bytes init encoding.fromText("base64", PNG_DOT);
    def d as Document init newDocument();
    for (def n in ["a.png", "B.PNG", "photo", "my pic", "c.gif"]) {
        $d = addMedia($d, $n, $png, 0, 0);
    }
    def types as string init docxPart($d, "[Content_Types].xml");
    testing.assertEqual(strings.count($types, "<Override PartName=\"/word/media/"), 3);
    testing.assertContains($types, 'PartName="/word/media/photo" ContentType="image/png"');
    testing.assertContains($types, 'PartName="/word/media/my%20pic" ContentType="image/png"');
    # a PNG named .gif has a Default of another type
    testing.assertContains($types, 'PartName="/word/media/c.gif" ContentType="image/png"');
}

func testEachDrawingHasAnIdOfItsOwn() {
    def d as Document init addMedia(
        newDocument(),
        "a.png",
        encoding.fromText("base64", PNG_DOT),
        0,
        0);
    def p as Block init paragraph([image("a.png", "")]);
    $d.blocks = [paragraph([image("a.png", ""), image("a.png", ""), noteRef(0)])];
    $d.notes[] = Note{blocks: [$p]};
    $d.header = [$p];
    $d.footer = [$p];
    def b as map of string to bytes init unzip(writeDocx($d), "DOCX");
    def ids as list of string init [];
    for (def part in ["document", "footnotes", "header1", "footer1"]) {
        def x as string init partText($b, "word/" + $part + ".xml", "DOCX");
        for (def m in regex.findAll('<(?:wp:docPr|pic:cNvPr) id="([^"]*)" name="([^"]*)"', $x)) {
            $ids[] = $m.groups[0] + " " + $m.groups[1];
        }
    }
    testing.assertEqual(
        $ids,
        [
            "1 Picture 1",
            "1 a.png",
            "2 Picture 2",
            "2 a.png",
            "3 Picture 3",
            "3 a.png",
            "4 Picture 4",
            "4 a.png",
            "5 Picture 5",
            "5 a.png"
        ]);
}
