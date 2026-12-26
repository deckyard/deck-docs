# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the rtfwrite topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

/** A document written as RTF, as text. */
func rtfWritten(d as Document) {
    return encoding.decode("utf-8", writeRtf($d));
}

/** A document holding one paragraph. */
func rtfOnePara(inlines as list of Inline) {
    def d as Document init newDocument();
    $d.blocks[] = paragraph($inlines);
    return $d;
}

/** A small PNG or GIF picture. */
func rtfTestPicture(format as string) {
    return images.encode($format, images.create(2, 1, images.rgb(255, 0, 0)));
}

/** Write a document, for assertThrowsArgs. */
func rtfWriteOnly(d as Document) {
    writeRtf($d);
}

func testRtfWriteIsSevenBitWithTheHeader() {
    def d as Document init rtfOnePara([text("Grüße, € and 😀")]);
    def b as bytes init writeRtf($d);
    for (def x in $b) {
        testing.assertTrue($x < 0x80);
    }
    def s as string init encoding.decode("utf-8", $b);
    testing.assertTrue(strings.startsWith($s, '{\rtf1\ansi\ansicpg1252\deff0\uc1'));
    testing.assertTrue(strings.endsWith($s, '}' + "\n"));
}

func testRtfWriteEscapesNonAsciiAsSignedUnicode() {
    testing.assertEqual(rtfText("é"), '\' + "u233?");
    testing.assertEqual(rtfText("€"), '\' + "u8364?");
    # Above 32767 the parameter is negative; above U+FFFF a surrogate pair.
    testing.assertEqual(rtfText("�"), '\' + "u-3?");
    testing.assertEqual(rtfText("😀"), '\' + "u-10179?" + '\' + "u-8704?");
}

func testRtfWriteEscapesBracesAndBackslashes() {
    testing.assertEqual(rtfText('a{b}c\d'), 'a\{b\}c\\d');
    testing.assertEqual(rtfText("a\tb\r\nc\rd"), 'a\tab b\line c\line d');
    testing.assertEqual(rtfText("plain text"), "plain text");
}

func testRtfWriteRefusesAControlCharacter() {
    testing.assertThrowsArgs("rtfWriteOnly", [rtfOnePara([text("bell\u0007")])], ERROR_KIND);
}

func testRtfWriteIsDeterministic() {
    def d as Document init rtfOnePara([bold("same"), link("x", "https://example.org/")]);
    testing.assertEqual(writeRtf($d), writeRtf($d));
}

func testRtfWriteNamesTheStylesWordMaps() {
    def d as Document init newDocument();
    $d.blocks[] = heading(2, [text("Part")]);
    $d.blocks[] = styledParagraph("quote", [text("Said.")]);
    def s as string init rtfWritten($d);
    testing.assertContains(
        $s,
        '{\s2\keepn\sb240\sa80\outlinelevel1\f0\b\fs28\sbasedon0\snext0 heading 2;}');
    testing.assertContains($s, ' Title;}');
    testing.assertContains($s, ' Source Code;}');
    testing.assertContains($s, '\brdrb\brdrs');
    testing.assertContains($s, '\pard\plain\s2\keepn\sb240\sa80\outlinelevel1\f0\b\fs28 Part\par');
    testing.assertContains($s, '\pard\plain\s9\li720\ri720\sa120\f0\fs22\i Said.\par');
}

func testRtfWriteRefusesAnUnknownRole() {
    def d as Document init rtfOnePara([text("x")]);
    $d.blocks[0].style = "aside";
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
}

func testRtfWriteRunFormatting() {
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
    def out as string init rtfWritten(rtfOnePara([styled("x", $s)]));
    testing.assertContains($out, '{\f2\b\i\ul\strike\super\cf1\fs28\highlight2 x}');
    testing.assertContains($out, '{\f2\fnil\fcharset0 Arial;}');
    testing.assertContains($out, '{\colortbl;\red192\green0\blue0;\red255\green255\blue0;}');
}

func testRtfWriteCodeRunsUseTheMonospaceFont() {
    def s as RunStyle init plain();
    $s.code = true;
    def out as string init rtfWritten(rtfOnePara([styled("x()", $s)]));
    testing.assertContains($out, '{\f1 x()}');
    testing.assertContains($out, '{\f1\fmodern\fprq1\fcharset0 Courier New;}');
}

func testRtfWriteRefusesABadColour() {
    def s as RunStyle init plain();
    $s.color = "red";
    testing.assertThrowsArgs("rtfWriteOnly", [rtfOnePara([styled("x", $s)])], ERROR_KIND);
}

func testRtfWriteTabsBreaksAndHyperlinks() {
    def out as string init rtfWritten(rtfOnePara([
        tab(),
        lineBreak(),
        link("site", "https://example.org/a\"b"),
        link("top", "#intro")
    ]));
    testing.assertContains($out, '{\tab}{\line}');
    testing.assertContains(
        $out,
        '{\field{\*\fldinst{HYPERLINK "https://example.org/a%22b"}}{\fldrslt{site}}}');
    testing.assertContains($out, '{\field{\*\fldinst{HYPERLINK \\l "intro"}}{\fldrslt{top}}}');
}

func testRtfWriteLists() {
    def d as Document init newDocument();
    $d = addList($d, bullets());
    $d = addList($d, numbering("upperLetter", 3));
    $d.blocks[] = listItem(2, 1, [text("b")]);
    def out as string init rtfWritten($d);
    testing.assertContains($out, '\levelnfc23\levelnfcn23');
    testing.assertContains(
        $out,
        '\levelnfc3\levelnfcn3\leveljc0\leveljcn0\levelfollow0\levelstartat3');
    testing.assertContains($out, '{\listoverride\listid2\listoverridecount0\ls2}');
    testing.assertContains($out, '\ls2\ilvl1\fi-360\li1440');
}

func testRtfWriteRefusesAMissingList() {
    def d as Document init newDocument();
    $d.blocks[] = listItem(1, 0, [text("x")]);
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
}

func testRtfWriteFootnotes() {
    def d as Document init newDocument();
    $d = addNote($d, [paragraph([text("Source.")])]);
    $d.blocks[] = paragraph([text("Claim"), noteRef(0)]);
    def out as string init rtfWritten($d);
    testing.assertContains($out, 'Claim{\super\chftn}{\footnote');
    testing.assertContains($out, '{\super\chftn} Source.\par');
}

func testRtfWriteRefusesBadNoteReferences() {
    def d as Document init rtfOnePara([noteRef(0)]);
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
    $d = addNote($d, [paragraph([noteRef(0)])]);
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
}

func testRtfWriteMergedCells() {
    def t as Block init textTable([["A", "B"], ["C", "D", "E"]], 1);
    $t.rows[0].cells[0].rowspan = 2;
    $t.rows[0].cells[1].colspan = 2;
    $t.rows[1].cells = [$t.rows[1].cells[0], $t.rows[1].cells[1]];
    def d as Document init newDocument();
    $d.blocks[] = $t;
    def out as string init rtfWritten($d);
    testing.assertContains($out, '\trowd\trgaph108\trleft0\trhdr\clvmgf');
    testing.assertContains($out, '\clmgf\clbrdrt');
    testing.assertContains($out, '\clmrg\clbrdrt');
    testing.assertContains($out, '\clvmrg\clbrdrt');
    testing.assertEqual(strings.count($out, '\cell' + "\n"), 6);
    testing.assertEqual(strings.count($out, '\row'), 2);
}

func testRtfWriteNestedTables() {
    def inner as Block init textTable([["x", "y"]], 0);
    def t as Block init textTable([["outer"]], 0);
    $t.rows[0].cells[0].blocks[] = $inner;
    def d as Document init newDocument();
    $d.blocks[] = $t;
    def out as string init rtfWritten($d);
    testing.assertContains($out, '\intbl\itap2\s0\sa120\f0\fs22 x\nestcell');
    testing.assertContains($out, '{\*\nesttableprops\trowd');
    testing.assertContains($out, '\nestrow}{\nonesttables\par}');
}

func testRtfWriteRefusesABadSpan() {
    def t as Block init textTable([["A"]], 0);
    $t.rows[0].cells[0].colspan = 0;
    def d as Document init newDocument();
    $d.blocks[] = $t;
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
}

func testRtfWritePictures() {
    def d as Document init newDocument();
    $d = addMedia($d, "dot.png", rtfTestPicture("png"), 20, 10);
    $d.blocks[] = paragraph([image("dot.png", "A dot")]);
    def out as string init rtfWritten($d);
    testing.assertContains(
        $out,
        '{\pict\pngblip\picw2\pich1\picwgoal300\pichgoal150{\*\picprop{\sp{\sn ' +
            'wzDescription}{\sv A dot}}}');
    testing.assertContains($out, encoding.toText("hex", rtfTestPicture("png"))[..32]);
}

func testRtfWriteRefusesGifAndMissingPictures() {
    def d as Document init newDocument();
    $d = addMedia($d, "dot.gif", rtfTestPicture("gif"), 0, 0);
    $d.blocks[] = paragraph([image("dot.gif", "")]);
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
    testing.assertThrowsArgs("rtfWriteOnly", [rtfOnePara([image("none.png", "")])], ERROR_KIND);
}

func testRtfWriteInfoPageHeaderAndFooter() {
    def d as Document init newDocument();
    $d.meta.title = "Report";
    $d.meta.author = "Ada";
    $d.meta.description = "About \{it\}";
    $d.meta.created = "2026-12-03T10:05:09+01:00";
    $d.meta.modified = "2026-12-04";
    $d.page = letter();
    $d.header = [paragraph([text("Top")])];
    $d.footer = [paragraph([text("Bottom")])];
    def out as string init rtfWritten($d);
    testing.assertContains($out, '{\info{\title Report}{\author Ada}{\doccomm About \{it\}}');
    testing.assertContains($out, '{\creatim\yr2026\mo12\dy3\hr10\min5\sec9}');
    testing.assertContains($out, '{\revtim\yr2026\mo12\dy4\hr0\min0\sec0}');
    testing.assertContains(
        $out,
        '\paperw12240\paperh15840\margl1440\margr1440\margt1440\margb1440');
    testing.assertContains($out, '{\header' + "\n" + '\pard\plain\s0\sa120\f0\fs22 Top\par');
    testing.assertContains($out, '{\footer' + "\n");
}

func testRtfWriteRefusesABadDate() {
    def d as Document init newDocument();
    $d.meta.created = "3 December 2026";
    testing.assertThrowsArgs("rtfWriteOnly", [$d], ERROR_KIND);
}

func testRtfWritePageBreaks() {
    def d as Document init newDocument();
    $d.blocks[] = pageBreak();
    testing.assertContains(rtfWritten($d), '\pard\plain\page\par');
}

func testRtfWriteKeepsANewlineInTheProperties() {
    def d as Document init newDocument();
    $d.meta.description = "line1\nline2";
    $d.meta.title = "A 😀 title";
    $d.blocks[] = paragraph([text("x")]);
    def back as Document init readRtf(writeRtf($d));
    testing.assertEqual($back.meta.description, "line1\nline2");
    testing.assertEqual($back.meta.title, "A 😀 title");
}

func testRtfWriteDeleteCharacter() {
    def d as Document init newDocument();
    $d.blocks[] = paragraph([text("a" + "\u007f" + "b")]);
    def out as string init encoding.decode("utf-8", writeRtf($d));
    testing.assertTrue(strings.contains($out, 'a\' + "'7fb"));
    testing.assertEqual(readRtf(writeRtf($d)).blocks, $d.blocks);
}

func testRtfWriteChecksTheDocument() {
    def d as Document init newDocument();
    $d.page.width = 0;
    $d.blocks[] = paragraph([text("x")]);
    testing.assertThrowsArgs("writeRtf", [$d], ERROR_KIND);
}

func testWriteRtfDocumentFonts() {
    def d as Document init newDocument();
    $d.fonts = fonts("Arial", "Times New Roman", "Fira Code");
    def code as RunStyle init plain();
    $code.code = true;
    $d.blocks[] = heading(1, [text("H")]);
    $d.blocks[] = paragraph([styled("x", $code)]);
    def out as string init encoding.decode("utf-8", writeRtf($d));
    testing.assertContains(
        $out,
        '{\fonttbl{\f0\fswiss\fcharset0 Arial;}{\f1\fmodern\fprq1\fcharset0 Fira Code;}' +
            '{\f2\fnil\fcharset0 Times New Roman;}}');
    testing.assertContains($out, '\f2\b\fs32');
    testing.assertContains($out, '{\f1 x}');
    def back as Document init readRtf(writeRtf($d));
    testing.assertEqual($back.fonts, $d.fonts);
    testing.assertEqual($back.blocks[1].inlines[0].style, $code);
    testing.assertEqual(
        readRtf(writeRtf(newDocument())).fonts,
        fonts("Calibri", "", "Courier New"));
}

# One font for body and code is one font table entry.
func testWriteRtfSharesAFontNamedTwice() {
    def d as Document init newDocument();
    $d.fonts = fonts("Courier New", "", "Courier New");
    def out as string init encoding.decode("utf-8", writeRtf($d));
    testing.assertContains($out, '{\fonttbl{\f0\fmodern\fprq1\fcharset0 Courier New;}}');
}

func testRtfContentsRoundTrip() {
    def rtf as string init encoding.decode("utf-8", writeRtf(tocDocument()));
    testing.assertContains($rtf, '{\field{\*\fldinst TOC \\o "1-2" \\h}{\fldrslt ');
    testing.assertContains($rtf, '\li220 Deeper\par');
    def back as Document init readRtf(writeRtf(tocDocument()));
    # The title stays a paragraph of its own; the listed headings are left out.
    testing.assertEqual(inlinesText($back.blocks[0].inlines), "Contents");
    testing.assertEqual($back.blocks[1].kind, "toc");
    testing.assertEqual($back.blocks[1].level, 2);
    testing.assertEqual(len($back.blocks), 6);
}
