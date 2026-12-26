# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the odtwrite topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

/**
 * The members of a written ODT, by name.
 *
 * @param d {Document} the document to write
 * @return {map of string to string} each member's text, `""` for a picture
 */
func owtParts(d as Document) {
    def out as map of string to string init {};
    for (def e in archive.unpack("zip", writeOdt($d))) {
        $out[$e.name] = "";
        if (not strings.startsWith($e.name, "Pictures/")) {
            $out[$e.name] = encoding.decode("utf-8", $e.data);
        }
    }
    return $out;
}

/**
 * The body of a written ODT's `content.xml`: what `office:text` holds.
 *
 * @param d {Document} the document to write
 * @return {string} the body
 */
func owtBody(d as Document) {
    def c as string init owtParts($d)["content.xml"];
    def from as int init strings.indexOf($c, "<office:text>") + len("<office:text>");
    return $c[$from..strings.indexOf($c, "</office:text>")];
}

/**
 * A document holding blocks.
 *
 * @param blocks {list of Block} the body
 * @return {Document} the document
 */
func owtDoc(blocks as list of Block) {
    def d as Document init newDocument();
    $d.blocks = $blocks;
    return $d;
}

func testWriteOdtPackagesMimetypeFirstAndStored() {
    def raw as bytes init writeOdt(owtDoc([paragraph([text("x")])]));
    # the stored mimetype is readable at a fixed offset of the first local header
    testing.assertEqual(binary.readUint("le", $raw, 0, 4), 0x04034b50);
    testing.assertEqual(binary.readUint("le", $raw, 8, 2), 0);
    testing.assertEqual(encoding.decode("utf-8", $raw[30..38]), "mimetype");
    testing.assertEqual(encoding.decode("utf-8", $raw[38..38 + len(ODT_MIMETYPE)]), ODT_MIMETYPE);
    def names as list of string init [];
    for (def e in archive.unpack("zip", $raw)) {
        $names[] = $e.name;
    }
    testing.assertEqual(
        $names,
        ["mimetype", "META-INF/manifest.xml", "content.xml", "styles.xml", "meta.xml"]);
    def parts as map of string to string init owtParts(owtDoc([]));
    for (def name in ["META-INF/manifest.xml", "content.xml", "styles.xml", "meta.xml"]) {
        xml.decode($parts[$name]);
    }
}

func testWriteOdtIsByteStable() {
    def d as Document init owtDoc([heading(1, [text("A")]), textTable([["1", "2"]], 0)]);
    $d = addNote($d, [paragraph([text("n")])]);
    $d.blocks[] = paragraph([text("x"), noteRef(0)]);
    testing.assertEqual(writeOdt($d), writeOdt($d));
}

func testWriteOdtParagraphsAndRuns() {
    def b as RunStyle init plain();
    $b.bold = true;
    def c as RunStyle init plain();
    $c.code = true;
    def p as Block init paragraph([
        text("a"),
        styled("B", $b),
        styled("C", $c),
        styled("D", $b),
        link("L", "https://x.org/?a=1&b=2"),
        link("M", "https://x.org/?a=1&b=2"),
        tab(),
        lineBreak()
    ]);
    $p.align = "center";
    def body as string init owtBody(owtDoc([heading(2, [text("H")]), $p]));
    testing.assertEqual(
        $body,
        '<text:h text:style-name="Heading_20_2" text:outline-level="2">H</text:h>' +
            '<text:p text:style-name="P1">a<text:span text:style-name="T1">B</text:span>' +
            '<text:span text:style-name="T2">C</text:span><text:span text:style-name="T1">' +
            'D</text:span>' +
            '<text:a xlink:type="simple" xlink:href="https://x.org/?a=1&amp;b=2" ' +
            'text:style-name="Internet_20_link">LM</text:a>' +
            '<text:tab/><text:line-break/></text:p>');
    def content as string init owtParts(owtDoc([$p]))["content.xml"];
    testing.assertTrue(strings.contains(
        $content,
        '<style:style style:name="P1" style:family="paragraph" ' +
            'style:parent-style-name="Text_20_body">' +
            '<style:paragraph-properties fo:text-align="center"/></style:style>'));
    testing.assertTrue(strings.contains(
        $content,
        '<style:style style:name="T2" style:family="text">' +
            '<style:text-properties style:font-name="Liberation Mono"/></style:style>'));
}

func testWriteOdtTextPropertiesCoverTheRunStyle() {
    def s as RunStyle init plain();
    $s.bold = true;
    $s.italic = true;
    $s.underline = true;
    $s.strike = true;
    $s.subscript = true;
    $s.highlight = true;
    $s.color = "c00000";
    $s.size = 21;
    $s.font = "A|B";
    testing.assertEqual(odtRunOfKey(odtRunKey($s)).font, "A|B");
    def props as string init odtTextProps($s, ODT_CODE_FONT);
    for (def want in [
        'style:font-name="A|B"',
        'fo:font-size="10.5pt"',
        'fo:font-weight="bold"',
        'fo:font-style="italic"',
        'style:text-underline-style="solid"',
        'style:text-line-through-style="solid"',
        'style:text-position="sub 58%"',
        'fo:color="#C00000"',
        'fo:background-color="#FFFF00"'
    ]) {
        testing.assertTrue(strings.contains($props, $want));
    }
    testing.assertEqual(odtRunKey(plain()), "");
}

func testWriteOdtKeepsSpacesWithTextS() {
    testing.assertEqual(odtTextRun("a b"), "a b");
    testing.assertEqual(odtTextRun("a  b"), "a <text:s/>b");
    testing.assertEqual(odtTextRun("a    b"), 'a <text:s text:c="3"/>b');
    testing.assertEqual(odtTextRun(" a"), "<text:s/>a");
    testing.assertEqual(odtTextRun("  a "), '<text:s text:c="2"/>a ');
    testing.assertEqual(odtTextRun("a  "), "a <text:s/>");
    testing.assertEqual(odtTextRun("   "), '<text:s text:c="3"/>');
    testing.assertEqual(odtTextRun("x<y"), "x&lt;y");
    testing.assertEqual(
        owtBody(owtDoc([paragraph([text(" a\tb\r\nc ")])])),
        '<text:p text:style-name="Text_20_body"><text:s/>a<text:tab/>b<text:line-break/>' +
            'c<text:s/></text:p>');
}

func testWriteOdtNestsListsByLevel() {
    def d as Document init owtDoc([]);
    $d = addList($d, numbering("lowerRoman", 3));
    $d = addList($d, bullets());
    $d.blocks = [
        listItem(1, 0, [text("a")]),
        listItem(1, 2, [text("b")]),
        listItem(1, 1, [text("c")]),
        listItem(2, 0, [text("d")]),
        paragraph([text("p")]),
        listItem(1, 0, [text("e")])
    ];
    def item as string init '<text:list-item><text:p text:style-name="Text_20_body">';
    testing.assertEqual(
        owtBody($d),
        '<text:list text:style-name="L1" xml:id="list1">' + $item + 'a</text:p>' +
            '<text:list><text:list-item><text:list>' + $item +
            'b</text:p></text:list-item></text:list></text:list-item>' +
            '<text:list-item><text:p text:style-name="Text_20_body">c</text:p></text:list-item>' +
            '</text:list></text:list-item></text:list>' +
            '<text:list text:style-name="L2" xml:id="list2">' + $item +
            'd</text:p></text:list-item></text:list>' +
            '<text:p text:style-name="Text_20_body">p</text:p>' +
            '<text:list text:style-name="L1" text:continue-list="list1">' + $item +
            'e</text:p></text:list-item></text:list>');
    def styles as string init owtParts($d)["content.xml"];
    testing.assertTrue(strings.contains(
        $styles,
        '<text:list-level-style-number text:level="1" style:num-suffix="." style:num-format="i" ' +
            'text:start-value="3">'));
    testing.assertTrue(strings.contains(
        $styles,
        '<text:list-level-style-number text:level="2" style:num-suffix="." style:num-format="i">'));
    testing.assertTrue(strings.contains(
        $styles,
        '<text:list-level-style-bullet text:level="1" text:bullet-char="•">'));
}

func testWriteOdtTablesWithCoveredCells() {
    def t as Block init textTable([["A", "B", "C"], ["wide", "tall"], ["x", "y"]], 1);
    $t.rows[1].cells[0].colspan = 2;
    $t.rows[1].cells[1].rowspan = 2;
    def body as string init owtBody(owtDoc([$t]));
    def cellOf as string init '<table:table-cell table:style-name="TC" office:value-type="string"';
    testing.assertEqual(
        $body,
        '<table:table table:name="Table1" table:style-name="TB">' +
            '<table:table-column table:number-columns-repeated="3"/>' +
            '<table:table-header-rows><table:table-row>' + $cellOf +
            '><text:p text:style-name="Table_20_Heading">A</text:p></table:table-cell>' +
            $cellOf + '><text:p text:style-name="Table_20_Heading">B</text:p></table:table-cell>' +
            $cellOf +
            '><text:p text:style-name="Table_20_Heading">C</text:p></table:table-cell>' +
            '</table:table-row></table:table-header-rows>' +
            '<table:table-row>' + $cellOf +
            ' table:number-columns-spanned="2"><text:p text:style-name="Table_20_Contents">' +
            'wide</text:p></table:table-cell>' +
            '<table:covered-table-cell/>' + $cellOf +
            ' table:number-rows-spanned="2"><text:p text:style-name="Table_20_Contents">' +
            'tall</text:p></table:table-cell></table:table-row>' +
            '<table:table-row>' + $cellOf +
            '><text:p text:style-name="Table_20_Contents">x</text:p></table:table-cell>' +
            $cellOf +
            '><text:p text:style-name="Table_20_Contents">y</text:p></table:table-cell>' +
            '<table:covered-table-cell/></table:table-row></table:table>');
    def two as string init owtBody(owtDoc([textTable([["1"]], 0), textTable([["2"]], 0)]));
    testing.assertTrue(strings.contains($two, 'table:name="Table2"'));
}

func testWriteOdtNotesPicturesAndBreaks() {
    def d as Document init owtDoc([]);
    $d = addNote($d, [paragraph([text("first")])]);
    $d = addNote($d, []);
    $d = addMedia($d, "p.png", images.encode("png", images.create(2, 2)), 96, 48);
    $d.blocks = [
        paragraph([text("x"), noteRef(1), noteRef(0)]),
        pageBreak(),
        paragraph([image("p.png", "Alt & text"), link("img", "")])
    ];
    $d.blocks[2].inlines[0].link = "https://x.org/";
    def body as string init owtBody($d);
    testing.assertTrue(strings.contains(
        $body,
        '<text:note text:id="ftn1" text:note-class="footnote"><text:note-citation>' +
            '1</text:note-citation><text:note-body><text:p text:style-name="Footnote"/>' +
            '</text:note-body></text:note>' +
            '<text:note text:id="ftn2" text:note-class="footnote"><text:note-citation>' +
            '2</text:note-citation><text:note-body><text:p text:style-name="Footnote">' +
            'first</text:p></text:note-body></text:note>'));
    testing.assertTrue(strings.contains($body, '<text:p text:style-name="PB"/>'));
    testing.assertTrue(strings.contains(
        $body,
        '<draw:a xlink:type="simple" xlink:href="https://x.org/">' +
            '<draw:frame draw:style-name="fr1" draw:name="Image1" text:anchor-type="as-char" ' +
            'svg:width="2.54cm" svg:height="1.27cm"'));
    testing.assertTrue(strings.contains($body, '<svg:desc>Alt &amp; text</svg:desc>'));
    def parts as map of string to string init owtParts($d);
    testing.assertTrue(strings.contains(
        $parts["META-INF/manifest.xml"],
        '<manifest:file-entry manifest:full-path="Pictures/p.png" ' +
            'manifest:media-type="image/png"/>'));
    testing.assertTrue(maps.has($parts, "Pictures/p.png"));
}

func testWriteOdtStylesPageAndMeta() {
    def d as Document init owtDoc([paragraph([text("x")])]);
    $d.page = letter();
    $d.header = [paragraph([text("Top")])];
    $d.footer = [paragraph([text("Bottom")])];
    $d.meta.title = "T & U";
    $d.meta.author = "Ada";
    $d.meta.language = "en-US";
    def parts as map of string to string init owtParts($d);
    def styles as string init $parts["styles.xml"];
    testing.assertTrue(strings.contains(
        $styles,
        '<style:page-layout-properties fo:page-width="21.59cm" fo:page-height="27.94cm" ' +
            'style:print-orientation="portrait" fo:margin-top="2.54cm"'));
    testing.assertTrue(strings.contains(
        $styles,
        '<style:master-page style:name="Standard" style:page-layout-name="pm1"><style:header>' +
            '<text:p text:style-name="Header">Top</text:p></style:header>' +
            '<style:footer><text:p text:style-name="Footer">Bottom</text:p></style:footer>' +
            '</style:master-page>'));
    def meta as string init $parts["meta.xml"];
    testing.assertTrue(strings.contains($meta, "<dc:title>T &amp; U</dc:title>"));
    testing.assertTrue(strings.contains(
        $meta,
        "<meta:initial-creator>Ada</meta:initial-creator><dc:creator>Ada</dc:creator>"));
    testing.assertTrue(strings.contains($meta, "<dc:language>en-US</dc:language>"));
    testing.assertFalse(strings.contains($meta, "dc:subject"));
}

func testWriteOdtLengths() {
    testing.assertEqual(odtCm(odtTwipsUm(1440)), "2.54cm");
    testing.assertEqual(odtCm(odtTwipsUm(11906)), "21.0009cm");
    testing.assertEqual(odtCm(odtPxUm(96)), "2.54cm");
    testing.assertEqual(odtCm(10000), "1cm");
    testing.assertEqual(odtCm(-500), "-0.05cm");
}

func testWriteOdtSkipsCommentsAndDeletedText() {
    def gone as Inline init text("gone");
    $gone.change = "delete";
    def kept as Inline init text("kept");
    $kept.change = "insert";
    def mark as Inline init inlineOf("comment");
    def d as Document init owtDoc([paragraph([$gone, $kept, $mark])]);
    $d.comments[] = Comment{author: "A", date: "", text: "a remark"};
    testing.assertEqual(owtBody($d), '<text:p text:style-name="Text_20_body">kept</text:p>');
}

func testWriteOdtRefusesWhatOdtCannotHold() {
    def d as Document init owtDoc([listItem(1, 0, [text("x")])]);
    testing.assertThrowsArgs("writeOdt", [$d], ERROR_KIND);
    testing.assertThrowsArgs("writeOdt", [owtDoc([paragraph([noteRef(0)])])], ERROR_KIND);
    def nested as Document init owtDoc([paragraph([noteRef(0)])]);
    $nested = addNote($nested, [paragraph([noteRef(0)])]);
    testing.assertThrowsArgs("writeOdt", [$nested], ERROR_KIND);
    testing.assertThrowsArgs(
        "writeOdt",
        [owtDoc([paragraph([image("none.png", "")])])],
        ERROR_KIND);
    def t as Block init textTable([["a"]], 0);
    $t.rows[0].cells[0].colspan = 0;
    testing.assertThrowsArgs("writeOdt", [owtDoc([$t])], ERROR_KIND);
    testing.assertThrowsArgs("writeOdt", [owtDoc([table([], 0)])], ERROR_KIND);
    testing.assertThrowsArgs("writeOdt", [owtDoc([paragraph([text("bell\u0007")])])], ERROR_KIND);
    def red as RunStyle init plain();
    $red.color = "red";
    testing.assertThrowsArgs("writeOdt", [owtDoc([paragraph([styled("x", $red)])])], ERROR_KIND);
    def p as Block init paragraph([]);
    $p.align = "middle";
    testing.assertThrowsArgs("writeOdt", [owtDoc([$p])], ERROR_KIND);
    $p.align = "";
    $p.style = "fancy";
    testing.assertThrowsArgs("writeOdt", [owtDoc([$p])], ERROR_KIND);
    def bad as Block init blockOf("figure");
    testing.assertThrowsArgs("writeOdt", [owtDoc([$bad])], ERROR_KIND);
    def media as Document init owtDoc([]);
    $media.media = [
        Media{
            name: "a/b.png",
            contentType: "image/png",
            data: encoding.encode("utf-8", "x"),
            width: 1,
            height: 1
        }
    ];
    testing.assertThrowsArgs("writeOdt", [$media], ERROR_KIND);
    $media.media[0].name = "b.bmp";
    $media.media[0].contentType = "image/bmp";
    testing.assertThrowsArgs("writeOdt", [$media], ERROR_KIND);
    def odd as Inline init text("x");
    $odd.kind = "sticker";
    testing.assertThrowsArgs("writeOdt", [owtDoc([paragraph([$odd])])], ERROR_KIND);
}

func writeBadAs(which as string, format as string) {
    if ($format == "docx") {
        writeDocx(badDocument($which));
    } else {
        writeOdt(badDocument($which));
    }
}

# The writers refuse the same documents: each calls checkDocument first.
func testWritersAgreeOnWhatTheyRefuse() {
    for (def which in BAD_DOCUMENTS) {
        testing.assertThrowsArgs("writeBadAs", [$which, "docx"], "docs");
        testing.assertThrowsArgs("writeBadAs", [$which, "odt"], "docs");
    }
}

func testWriteOdtDocumentFonts() {
    def d as Document init newDocument();
    $d.fonts = fonts("Arial", "Times New Roman", "Fira Code");
    def styles as string init owtParts($d)["styles.xml"];
    testing.assertContains(
        $styles,
        '<style:text-properties style:font-name="Arial" fo:font-size="12pt"/>' +
            '</style:default-style>');
    testing.assertContains($styles, 'style:font-name="Times New Roman" fo:font-size="14pt"');
    testing.assertContains($styles, 'style:font-name="Fira Code" fo:font-size="10pt"');
    testing.assertContains(
        $styles,
        '<style:font-face style:name="Fira Code" svg:font-family="&apos;Fira Code&apos;" ' +
            'style:font-family-generic="modern" style:font-pitch="fixed"/>');
    testing.assertContains(
        $styles,
        '<style:font-face style:name="Arial" svg:font-family="Arial"/>');
    testing.assertFalse(strings.contains($styles, "Liberation Mono"));
}

func testOdtDocumentFontsRoundTrip() {
    def d as Document init newDocument();
    $d.fonts = fonts("Arial", "Times New Roman", "Fira Code");
    def code as RunStyle init plain();
    $code.code = true;
    $d.blocks[] = paragraph([text("a "), styled("x()", $code)]);
    def back as Document init readOdt(writeOdt($d));
    testing.assertEqual($back.fonts, $d.fonts);
    testing.assertEqual($back.blocks[0].inlines[1].style, $code);
    testing.assertEqual(readOdt(writeOdt(newDocument())).fonts, fonts("", "", "Liberation Mono"));
}

func testOdtContentsRoundTrip() {
    def b as bytes init writeOdt(tocDocument());
    def xml as string init partText(unzip($b, "ODT"), "content.xml", "ODT");
    testing.assertContains($xml, "<text:table-of-content-source text:outline-level=\"2\">");
    testing.assertContains(
        $xml,
        "<text:p text:style-name=\"Contents_20_1\">One &amp; two</text:p>");
    testing.assertContains($xml, "<text:p text:style-name=\"Contents_20_2\">Deeper</text:p>");
    testing.assertFalse(strings.contains($xml, "Too deep</text:p></text:index-body>"));
    testing.assertContains(partText(unzip($b, "ODT"), "styles.xml", "ODT"), "Contents_20_6");
    def back as Document init readOdt($b);
    testing.assertEqual(len($back.blocks), 5);
    testing.assertEqual($back.blocks[0].kind, "toc");
    testing.assertEqual($back.blocks[0].level, 2);
    testing.assertEqual(inlinesText($back.blocks[0].inlines), "Contents");
}

func testWriteOdtKeepsASpaceAtTheEndOfAParagraph() {
    def b as Inline init bold("b ");
    testing.assertContains(
        owtBody(owtDoc([paragraph([text("a "), $b])])),
        "b<text:s/></text:span></text:p>");
    testing.assertContains(owtBody(owtDoc([paragraph([text("a "), bold("b")])])), ">a <text:span");
    testing.assertContains(
        owtBody(owtDoc([paragraph([link("l ", "http://x/")])])),
        "l<text:s/></text:a></text:p>");
}

func testEachTableOfContentsHasANameOfItsOwn() {
    def d as Document init newDocument();
    $d.blocks = [
        contents(2, "One"),
        heading(1, [text("H")]),
        contents(1, ""),
        contents(1, "Three")
    ];
    def names as list of string init [];
    for (def m in regex.findAll(
        'text:name="([^"]*)"',
        partText(unzip(writeOdt($d), "ODT"), "content.xml", "ODT"))) {
        $names[] = $m.groups[0];
    }
    testing.assertEqual(
        $names,
        [
            "Table of Contents1",
            "Table of Contents1_Head",
            "Table of Contents2",
            "Table of Contents3",
            "Table of Contents3_Head"
        ]);
}
