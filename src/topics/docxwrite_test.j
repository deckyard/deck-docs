# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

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
