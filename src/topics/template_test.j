# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the template topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

# A DOCX template built by hand: a placeholder split across two runs (the
# first bold), a repeated table row, and a header placeholder.
func docxTemplate() {
    def w as string init "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"";
    def doc as string init "<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:document " + $w +
        "><w:body>" +
        "<w:p><w:r><w:t xml:space=\"preserve\">Dear </w:t></w:r><w:r><w:rPr><w:b/></w:rPr><w:t>" +
        "\{\{na</w:t></w:r>" +
        "<w:r><w:t>me\}\}, &amp; \{\{ total \}\}</w:t></w:r></w:p>" +
        "<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Item</w:t></w:r></w:p></w:tc></w:tr>" +
        "<w:tr><w:tc><w:p><w:r><w:t>\{\{items.name\}\}</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r>" +
        "<w:t>\{\{items.qty\}\}</w:t></w:r></w:p></w:tc></w:tr></w:tbl>" +
        "<w:p><w:r><w:t>\{\{notes\}\}</w:t></w:r></w:p></w:body></w:document>";
    return archive.pack(
        "zip",
        [
            archive.Entry{name: "[Content_Types].xml", data: encoding.encode("utf-8", "<Types/>")},
            archive.Entry{name: "word/document.xml", data: encoding.encode("utf-8", $doc)},
            archive.Entry{
                name: "word/header1.xml",
                data: encoding.encode(
                    "utf-8",
                    "<w:hdr " + $w + "><w:p><w:r><w:t>No. \{\{number\}\}</w:t></w:r></w:p></w:hdr>")
            },
            archive.Entry{name: "word/media/keep.bin", data: encoding.fromText("hex", "0001fffe")}
        ]);
}

func filledPart(b as bytes, name as string) {
    return partText(unzip($b, "DOCX"), $name, "DOCX");
}

func testPlaceholdersListsEveryName() {
    testing.assertEqual(
        placeholders(docxTemplate()),
        ["name", "total", "items.name", "items.qty", "notes", "number"]);
}

func testFillDocxAcrossRunsAndRows() {
    def out as bytes init fillDocx(
        docxTemplate(),
        {"name": "Ada <L>", "total": "12.50", "notes": "one\ntwo", "number": "7"},
        FillOptions{rows: {"items": [{"name": "Pen", "qty": "2"}, {"name": "Ink", "qty": "1"}]}});
    def doc as string init filledPart($out, "word/document.xml");
    # The value takes the placeholder's first run (bold); the rest of the
    # placeholder is removed from the next run.
    testing.assertTrue(strings.contains(
        $doc,
        "<w:rPr><w:b/></w:rPr><w:t xml:space=\"preserve\">Ada &lt;L&gt;</w:t>"));
    testing.assertTrue(strings.contains($doc, "<w:t xml:space=\"preserve\">, &amp; 12.50</w:t>"));
    testing.assertEqual(strings.count($doc, "<w:tr>"), 3);
    testing.assertTrue(strings.contains($doc, ">Pen<") and strings.contains($doc, ">Ink<"));
    testing.assertTrue(strings.contains($doc, "one</w:t><w:br/><w:t xml:space=\"preserve\">two"));
    testing.assertTrue(strings.contains(filledPart($out, "word/header1.xml"), "No. 7"));
    testing.assertEqual(
        unzip($out, "DOCX")["word/media/keep.bin"],
        encoding.fromText("hex", "0001fffe"));
    xml.decode($doc);
}

func testFillDocxEmptyRowsRemoveTheRow() {
    def out as bytes init fillDocx(
        docxTemplate(),
        {"name": "", "total": "", "notes": "", "number": ""},
        FillOptions{rows: {"items": []}});
    def doc as string init filledPart($out, "word/document.xml");
    testing.assertEqual(strings.count($doc, "<w:tr>"), 1);
    xml.decode($doc);
}

func fillMissing() {
    fillDocx(docxTemplate(), {"name": "x"});
}
func testFillDocxRefusesMissingValues() {
    testing.assertThrows("fillMissing", "docs");
}

func testFillOdt() {
    def content as string init "<office:document-content " +
        "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" " +
        "xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\"><office:body><office:text>" +
        "<text:h text:outline-level=\"1\">\{\{title\}\}</text:h>" +
        "<text:p>Hi <text:span>\{\{who</text:span>\}\}, see \{\{  note \}\}.</text:p>" +
        "</office:text></office:body></office:document-content>";
    def odt as bytes init archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", ODT_MEDIA_TYPE),
                stored: true
            },
            archive.Entry{name: "content.xml", data: encoding.encode("utf-8", $content)}
        ]);
    testing.assertEqual(placeholders($odt), ["title", "who", "note"]);
    def out as bytes init fillOdt($odt, {"title": "T", "who": "Ada", "note": "a  b\tc"});
    def entries as list of archive.Entry init unzipEntries($out, "ODT");
    testing.assertTrue($entries[0].stored);
    def c as string init encoding.decode("utf-8", $entries[1].data);
    testing.assertTrue(strings.contains($c, "<text:h text:outline-level=\"1\">T</text:h>"));
    testing.assertTrue(strings.contains(
        $c,
        "Hi <text:span>Ada</text:span>, see a <text:s/>b<text:tab/>c."));
    xml.decode($c);
}

func testXmlTokensRoundTrip() {
    def s as string init "<?xml version=\"1.0\"?><a x=\"1>2\"><!-- c<d --><b/>t&amp;<c>u</c></a>";
    def t as list of string init xmlTokens($s);
    testing.assertEqual(strings.join($t, ""), $s);
    testing.assertEqual($t[3], "<a x=\"1>2\">");
    testing.assertEqual(tagName("<w:t xml:space=\"preserve\">"), "w:t");
    testing.assertEqual(tagName("</w:p>"), "w:p");
    testing.assertTrue(isOpenTag("<w:p>"));
    testing.assertFalse(isOpenTag("<w:p/>"));
}

func testFindPlaceholders() {
    testing.assertEqual(
        findPlaceholders("a \{\{x\}\} b \{\{ y.z \}\} \{\{ no! \}\} \{\{"),
        [["2", "7", "x"], ["10", "19", "y.z"]]);
}

func testFillOdtRepeatsRows() {
    def content as string init "<office:document-content " +
        "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" " +
        "xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\" " +
        "xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\">" +
        "<office:body><office:text><table:table><table:table-row><table:table-cell><text:p>" +
        "\{\{r.v\}\}</text:p></table:table-cell></table:table-row></table:table>" +
        "</office:text></office:body></office:document-content>";
    def odt as bytes init archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", ODT_MEDIA_TYPE),
                stored: true
            },
            archive.Entry{name: "content.xml", data: encoding.encode("utf-8", $content)}
        ]);
    def out as bytes init fillOdt(
        $odt,
        {},
        FillOptions{rows: {"r": [{"v": "a"}, {"v": "b"}, {"v": "c"}]}});
    def c as string init encoding.decode("utf-8", unzipEntries($out, "ODT")[1].data);
    testing.assertEqual(strings.count($c, "<table:table-row>"), 3);
    testing.assertTrue(strings.contains($c, "<text:p>a</text:p>") and
        strings.contains($c, "<text:p>c</text:p>"));
    xml.decode($c);
}

func testTagEndTracksTheOpenQuote() {
    def apos as string init "<w:alias w:val=\"Client's name\"/>";
    testing.assertEqual(tagEnd($apos), len($apos) - 1);
    def odt as string init "<text:p text:style-name=\"Author's\">";
    testing.assertEqual(tagEnd($odt + "text"), len($odt) - 1);
    def single as string init "<a x='say \"hi\" > there'>";
    testing.assertEqual(tagEnd($single), len($single) - 1);
    testing.assertEqual(tagEnd("<a x=\"1>2\">"), 10);
    testing.assertEqual(tagEnd("<a x=\"never closed>"), -1);
}

func testTemplatesKeepCdataCommentsAndInstructions() {
    def w as string init "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"";
    def body as string init "<!-- <w:p> --><w:p><w:r><w:t><![CDATA[a<b>'c]]></w:t></w:r></w:p>" +
        "<?pi <w:p> ?><w:p><w:sdt><w:sdtPr><w:alias w:val=\"Client's name\"/></w:sdtPr></w:sdt>" +
        "<w:r><w:t>Dear \{\{name\}\}</w:t></w:r></w:p>";
    def doc as string init "<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:document " + $w +
        "><w:body>" + $body + "</w:body></w:document>";
    def t as list of string init xmlTokens($doc);
    testing.assertEqual(strings.join($t, ""), $doc);
    testing.assertTrue(lists.contains($t, "<![CDATA[a<b>'c]]>"));
    testing.assertTrue(lists.contains($t, "<?pi <w:p> ?>"));
    def tpl as bytes init archive.pack(
        "zip",
        [archive.Entry{name: "word/document.xml", data: encoding.encode("utf-8", $doc)}]);
    testing.assertEqual(placeholders($tpl), ["name"]);
    def out as string init filledPart(fillDocx($tpl, {"name": "O'Brien"}), "word/document.xml");
    testing.assertContains($out, "Dear O&apos;Brien");
    testing.assertContains($out, "<![CDATA[a<b>'c]]><");
    testing.assertContains($out, "<!-- <w:p> -->");
    xml.decode($out);
}

func fillOdtApostrophe() {
    def content as string init "<office:document-content " +
        "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" " +
        "xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\"><office:body><office:text>" +
        "<text:p text:style-name=\"Author's\">\{\{x\}\}</text:p></office:text></office:body>" +
        "</office:document-content>";
    def odt as bytes init archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", ODT_MEDIA_TYPE),
                stored: true
            },
            archive.Entry{name: "content.xml", data: encoding.encode("utf-8", $content)}
        ]);
    return encoding.decode("utf-8", unzipEntries(fillOdt($odt, {"x": "X1"}), "ODT")[1].data);
}

func testFillOdtWithAnApostropheInAnAttribute() {
    testing.assertContains(fillOdtApostrophe(), "<text:p text:style-name=\"Author's\">X1</text:p>");
}

func fillDocxValue(v as string) {
    fillDocx(
        docxTemplate(),
        {"name": $v, "total": "1", "notes": "", "number": "2"},
        FillOptions{rows: {"items": []}});
}

func testFillRefusesAValueXmlCannotCarry() {
    fillDocxValue("fine");
    testing.assertThrowsArgs("fillDocxValue", ["x￿"], "docs");
    testing.assertThrowsArgs("fillDocxValue", ["x\u0001"], "docs");
}

func testFillWithStillFills() {
    def rows as map of string to list of map of string to string init {"items": [{"name": "Pen"}]};
    def d as Document init newDocument();
    $d.blocks[] = textTable([["\{\{items.name\}\}"]], 0);
    def opts as FillOptions init FillOptions{rows: $rows};
    testing.assertEqual(
        fillDocxWith(writeDocx($d), {}, $rows), # lint-disable: L301
        fillDocx(writeDocx($d), {}, $opts));
    testing.assertEqual(
        fillOdtWith(writeOdt($d), {}, $rows), # lint-disable: L301
        fillOdt(writeOdt($d), {}, $opts));
}

func testBracesInAValueAreText() {
    def d as Document init newDocument();
    $d.blocks[] = textTable([["\{\{items.name\}\}"]], 0);
    $d.blocks[] = paragraph([text("No \{\{number\}\}")]);
    def opts as FillOptions init FillOptions{
        rows: {"items": [{"name": "\{\{number\}\}"}, {"name": "\{\{other\}\}"}]}
    };
    for (def format in ["docx", "odt"]) {
        def out as bytes init binary.make(0);
        if ($format == "docx") {
            $out = fillDocx(writeDocx($d), {"number": "7"}, $opts);
        } else {
            $out = fillOdt(writeOdt($d), {"number": "7"}, $opts);
        }
        testing.assertEqual(plainText(read($out)), "\{\{number\}\}\n\{\{other\}\}\nNo 7");
    }
}

func testARowPlaceholderRepeatsItsInnermostRow() {
    def d as Document init newDocument();
    def lines as Block init textTable([["Item"], ["\{\{items.name\}\} for \{\{who\}\}"]], 1);
    $d.blocks[] = table([Row{cells: [cell([paragraph([text("Layout")]), $lines])]}], 0);
    def out as Document init readDocx(fillDocx(
        writeDocx($d),
        {"who": "Ada"},
        FillOptions{rows: {"items": [{"name": "Pen"}, {"name": "Ink"}]}}));
    testing.assertEqual(len($out.blocks[0].rows), 1);
    def inner as Block init $out.blocks[0].rows[0].cells[0].blocks[1];
    testing.assertEqual(len($inner.rows), 3);
    testing.assertEqual(inlinesText($inner.rows[2].cells[0].blocks[0].inlines), "Ink for Ada");
}

func testARepeatedRowRepeatsTheRowsInsideIt() {
    def d as Document init newDocument();
    def lines as Block init textTable([["\{\{part.name\}\} of \{\{box.id\}\}"]], 0);
    $d.blocks[] = table([Row{cells: [cell([paragraph([text("\{\{box.id\}\}")]), $lines])]}], 0);
    def out as Document init readDocx(fillDocx(
        writeDocx($d),
        {},
        FillOptions{
            rows: {"box": [{"id": "1"}, {"id": "2"}], "part": [{"name": "a"}, {"name": "b"}]}
        }));
    testing.assertEqual(len($out.blocks[0].rows), 2);
    def inner as Block init $out.blocks[0].rows[1].cells[0].blocks[1];
    testing.assertEqual(len($inner.rows), 2);
    testing.assertEqual(inlinesText($inner.rows[1].cells[0].blocks[0].inlines), "b of 2");
}

func testFillOdtKeepsTheSpacesOfAValue() {
    def d as Document init newDocument();
    $d.blocks[] = paragraph([text("\{\{a\}\}")]);
    $d.blocks[] = paragraph([text("x \{\{a\}\} y")]);
    def out as Document init readOdt(fillOdt(writeOdt($d), {"a": " v "}));
    testing.assertEqual($out.blocks[0].inlines[0].text, " v ");
    testing.assertEqual($out.blocks[1].inlines[0].text, "x  v  y");
}

func testFillOdtLeavesTheWhiteSpaceAroundAValue() {
    def content as string init odttContent("", "", "<text:p>\n  \{\{a\}\}\n  b</text:p>");
    def out as list of archive.Entry init unzipEntries(
        fillOdt(odttPack($content, "", {}), {"a": "v"}),
        "ODT");
    def filled as string init "";
    for (def e in $out) {
        if ($e.name == "content.xml") {
            $filled = encoding.decode("utf-8", $e.data);
        }
    }
    testing.assertContains($filled, "<text:p>\n  v\n  b</text:p>");
}
