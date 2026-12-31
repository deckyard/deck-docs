# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the docxread topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j
#
# The fixtures are built member by member with archive.pack from hand-written
# XML, as Word and LibreOffice write it, not with writeDocx.

/** The namespace declarations of a fixture part. */
def const DXT_NS as string init ' ' +
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' +
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" ' +
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" ' +
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' +
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" ' +
    'xmlns:v="urn:schemas-microsoft-com:vml" ' +
    'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"';

/** The relationship type prefix. */
def const DXT_REL as string init "http://schemas.openxmlformats.org/officeDocument/2006/" +
    "relationships/";

/** A 4 x 2 red PNG. */
def const DXT_PNG as string init "iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAIAAADwyuo0AAAAJ0lEQVR4" +
    "nAAaAOX/BP8AAAAAAAAAAAAAAAIAAAAAAAAAAAAAAAADABmDAQb3VSgNAAAAAElFTkSuQmCC";

/** A styles part with localized ids, a basedOn chain and character styles. */
def const DXT_STYLES as string init '<w:styles ' +
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">' +
    '<w:style w:type="paragraph" w:default="1" w:styleId="Standard"><w:name w:val="Normal"/>' +
    '</w:style>' +
    '<w:style w:type="paragraph" w:styleId="berschrift1"><w:name w:val="heading 1"/>' +
    '<w:basedOn w:val="Standard"/></w:style>' +
    '<w:style w:type="paragraph" w:styleId="berschrift2"><w:name w:val="Heading 2"/>' +
    '<w:basedOn w:val="Standard"/></w:style>' +
    '<w:style w:type="paragraph" w:styleId="MyHead"><w:name w:val="My Head"/>' +
    '<w:basedOn w:val="berschrift2"/></w:style>' +
    '<w:style w:type="paragraph" w:styleId="Fancy"><w:name w:val="Fancy"/><w:pPr>' +
    '<w:outlineLvl w:val="2"/></w:pPr></w:style>' +
    '<w:style w:type="paragraph" w:styleId="Titel"><w:name w:val="Title"/></w:style>' +
    '<w:style w:type="paragraph" w:styleId="IntensivesZitat"><w:name w:val="Intense Quote"/>' +
    '</w:style>' +
    '<w:style w:type="paragraph" w:styleId="Beschriftung"><w:name w:val="caption"/></w:style>' +
    '<w:style w:type="paragraph" w:styleId="CodeBlock"><w:name w:val="Code Block"/><w:rPr>' +
    '<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/></w:rPr></w:style>' +
    '<w:style w:type="paragraph" w:styleId="HR"><w:name w:val="Horizontal Rule"/></w:style>' +
    '<w:style w:type="paragraph" w:styleId="ListBullet"><w:name w:val="List Bullet"/><w:pPr>' +
    '<w:numPr><w:numId w:val="1"/></w:numPr></w:pPr></w:style>' +
    '<w:style w:type="character" w:styleId="VerbatimChar"><w:name w:val="Verbatim Char"/><w:rPr>' +
    '<w:rFonts w:ascii="Courier New"/><w:sz w:val="20"/></w:rPr></w:style>' +
    '<w:style w:type="character" w:styleId="Fett"><w:name w:val="Strong"/><w:rPr><w:b/></w:rPr>' +
    '</w:style>' +
    '<w:style w:type="character" w:styleId="Link"><w:name w:val="Hyperlink"/><w:rPr>' +
    '<w:color w:val="0563C1"/><w:u w:val="single"/></w:rPr></w:style>' +
    '</w:styles>';

/** A numbering part: numId 1 bullets, 2 decimal, 3 decimal restarted at 4, 4 lower roman. */
def const DXT_NUMBERING as string init '<w:numbering ' +
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">' +
    '<w:abstractNum w:abstractNumId="10"><w:lvl w:ilvl="0"><w:start w:val="1"/>' +
    '<w:numFmt w:val="bullet"/></w:lvl></w:abstractNum>' +
    '<w:abstractNum w:abstractNumId="11"><w:lvl w:ilvl="0"><w:start w:val="1"/>' +
    '<w:numFmt w:val="decimal"/></w:lvl><w:lvl w:ilvl="1"><w:start w:val="1"/>' +
    '<w:numFmt w:val="lowerLetter"/></w:lvl></w:abstractNum>' +
    '<w:abstractNum w:abstractNumId="12"><w:lvl w:ilvl="0"><w:start w:val="1"/>' +
    '<w:numFmt w:val="lowerRoman"/></w:lvl></w:abstractNum>' +
    '<w:num w:numId="1"><w:abstractNumId w:val="10"/></w:num>' +
    '<w:num w:numId="2"><w:abstractNumId w:val="11"/></w:num>' +
    '<w:num w:numId="3"><w:abstractNumId w:val="11"/><w:lvlOverride w:ilvl="0">' +
    '<w:startOverride w:val="4"/></w:lvlOverride></w:num>' +
    '<w:num w:numId="4"><w:abstractNumId w:val="12"/></w:num>' +
    '</w:numbering>';

/**
 * A package from parts given as text and as bytes.
 *
 * @param texts {map of string to string} member path to its XML
 * @param bins {map of string to bytes} member path to its bytes
 * @return {bytes} the ZIP
 */
func dxtPack(texts as map of string to string, bins as map of string to bytes) {
    def entries as list of archive.Entry init [];
    for (def name in $texts) {
        $entries[] = archive.Entry{name: $name, data: encoding.encode("utf-8", $texts[$name])};
    }
    for (def name in $bins) {
        $entries[] = archive.Entry{name: $name, data: $bins[$name]};
    }
    return archive.pack("zip", $entries);
}

/**
 * The parts of a minimal DOCX: content types, package relationships, the main
 * document around `body` and its relationships.
 *
 * @param body {string} the content of `w:body`
 * @param rels {string} the main document's `Relationship` elements
 * @return {map of string to string} the parts
 */
func dxtParts(body as string, rels as string) {
    return {
        "[Content_Types].xml": '<?xml version="1.0" encoding="UTF-8"?>' +
            '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
            '<Default Extension="xml" ContentType="application/xml"/></Types>',
        "_rels/.rels": '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/' +
            'relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/' +
            'officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' +
            '</Relationships>',
        "word/document.xml": "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
            "<w:document" +
            DXT_NS + "><w:body>" + $body + "</w:body></w:document>",
        "word/_rels/document.xml.rels": "<Relationships " +
            "xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
            $rels + "</Relationships>"
    };
}

/**
 * A relationship element.
 *
 * @param id {string} its id
 * @param kind {string} the type after the common prefix (`"styles"`)
 * @param target {string} its target
 * @return {string} the element
 */
func dxtRel(id as string, kind as string, target as string) {
    return "<Relationship Id=\"" + $id + "\" Type=\"" + DXT_REL + $kind + "\" Target=\"" + $target +
        "\"/>";
}

/** The relationships to the styles and numbering fixtures. */
func dxtStyleRels() {
    return dxtRel("rIdS", "styles", "styles.xml") + dxtRel("rIdN", "numbering", "numbering.xml");
}

/**
 * Read a DOCX whose body is given, with the styles and numbering fixtures.
 *
 * @param body {string} the content of `w:body`
 * @return {Document} the document read
 */
func dxtRead(body as string) {
    def parts as map of string to string init dxtParts($body, dxtStyleRels());
    $parts["word/styles.xml"] = DXT_STYLES;
    $parts["word/numbering.xml"] = DXT_NUMBERING;
    return readDocx(dxtPack($parts, {}));
}

/**
 * A paragraph.
 *
 * @param ppr {string} its properties, or `""`
 * @param runs {string} its content
 * @return {string} the `w:p` element
 */
func dxtP(ppr as string, runs as string) {
    if ($ppr == "") {
        return "<w:p>" + $runs + "</w:p>";
    }
    return "<w:p><w:pPr>" + $ppr + "</w:pPr>" + $runs + "</w:p>";
}

/**
 * A run of text.
 *
 * @param rpr {string} its properties, or `""`
 * @param text {string} its text
 * @return {string} the `w:r` element
 */
func dxtR(rpr as string, text as string) {
    def props as string init "";
    if ($rpr != "") {
        $props = "<w:rPr>" + $rpr + "</w:rPr>";
    }
    return "<w:r>" + $props + "<w:t xml:space=\"preserve\">" + $text + "</w:t></w:r>";
}

func testReadDocxRunFormatting() {
    def d as Document init dxtRead(dxtP(
        "",
        dxtR("<w:b/><w:i/>", "bi") + dxtR("<w:b w:val=\"0\"/><w:u w:val=\"double\"/>", "u") +
            dxtR("<w:dstrike/><w:vertAlign w:val=\"superscript\"/>", "sup") +
            dxtR(
            "<w:color w:val=\"c00000\"/><w:sz w:val=\"28\"/><w:highlight w:val=\"yellow\"/>" +
                "<w:rFonts w:ascii=\"Arial\"/>",
            "x") +
            dxtR("<w:u w:val=\"none\"/><w:color w:val=\"auto\"/>", " plain ") + dxtR("", "text")));
    def inl as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual(len($inl), 5);
    testing.assertTrue($inl[0].style.bold and $inl[0].style.italic);
    testing.assertFalse($inl[1].style.bold);
    testing.assertTrue($inl[1].style.underline);
    testing.assertTrue($inl[2].style.strike and $inl[2].style.superscript);
    testing.assertEqual($inl[3].style.color, "C00000");
    testing.assertEqual($inl[3].style.size, 28);
    testing.assertTrue($inl[3].style.highlight);
    testing.assertEqual($inl[3].style.font, "Arial");
    # two plain runs merge, spaces kept
    testing.assertEqual($inl[4], text(" plain text"));
}

func testReadDocxParagraphRolesByStyleName() {
    def body as string init dxtP("<w:pStyle w:val=\"berschrift1\"/>", dxtR("", "H1")) +
        dxtP("<w:pStyle w:val=\"MyHead\"/>", dxtR("", "H2 via basedOn")) +
        dxtP("<w:pStyle w:val=\"Fancy\"/>", dxtR("", "outline 2")) +
        dxtP("<w:outlineLvl w:val=\"4\"/>", dxtR("", "direct outline")) +
        dxtP("<w:pStyle w:val=\"Titel\"/><w:jc w:val=\"center\"/>", dxtR("", "T")) +
        dxtP("<w:pStyle w:val=\"IntensivesZitat\"/><w:jc w:val=\"both\"/>", dxtR("", "Q")) +
        dxtP("<w:pStyle w:val=\"Beschriftung\"/><w:jc w:val=\"end\"/>", dxtR("", "C")) +
        dxtP(
        "<w:pStyle w:val=\"CodeBlock\"/>",
        dxtR("", "x = 1") + "<w:r><w:br/><w:tab/><w:t>y</w:t></w:r>") +
        dxtP("<w:pStyle w:val=\"HR\"/>", "") +
        dxtP("<w:pStyle w:val=\"Unknown\"/>", dxtR("", "body"));
    def d as Document init dxtRead($body);
    def b as list of Block init $d.blocks;
    testing.assertEqual([$b[0].style, convert.toString($b[0].level)], ["heading", "1"]);
    testing.assertEqual([$b[1].style, convert.toString($b[1].level)], ["heading", "2"]);
    testing.assertEqual([$b[2].style, convert.toString($b[2].level)], ["heading", "3"]);
    testing.assertEqual([$b[3].style, convert.toString($b[3].level)], ["heading", "5"]);
    testing.assertEqual([$b[4].style, $b[4].align], ["title", "center"]);
    testing.assertEqual([$b[5].style, $b[5].align], ["quote", "justify"]);
    testing.assertEqual([$b[6].style, $b[6].align], ["caption", "right"]);
    testing.assertEqual($b[7].style, "code");
    # a code paragraph keeps its breaks and tabs as text, as fromDoctree writes it
    testing.assertEqual($b[7].inlines, [text("x = 1\n\ty")]);
    testing.assertEqual($b[8].style, "rule");
    testing.assertEqual($b[9].style, "");
}

func testReadDocxCharacterStyles() {
    def d as Document init dxtRead(dxtP(
        "",
        dxtR("<w:rStyle w:val=\"VerbatimChar\"/>", "code") +
            dxtR("<w:rStyle w:val=\"Fett\"/>", "strong") +
            dxtR("<w:rStyle w:val=\"Fett\"/><w:b w:val=\"false\"/>", "off") +
            "<w:hyperlink w:anchor=\"top\"><w:r><w:rPr><w:rStyle w:val=\"Link\"/></w:rPr><w:t>" +
            "up</w:t></w:r></w:hyperlink>"));
    def inl as list of Inline init $d.blocks[0].inlines;
    def code as RunStyle init plain();
    $code.code = true;
    testing.assertEqual($inl[0].style, $code);
    testing.assertTrue($inl[1].style.bold);
    testing.assertFalse($inl[2].style.bold);
    # the hyperlink style's colour and underline are the link's, not the text's
    testing.assertEqual($inl[3], link("up", "#top"));
}

func testReadDocxBreaksAndSpecialCharacters() {
    def d as Document init dxtRead(dxtP(
        "",
        "<w:r><w:t>a</w:t><w:tab/><w:t>b</w:t><w:br/><w:t>c</w:t><w:cr/>" +
            "<w:noBreakHyphen/><w:softHyphen/><w:sym w:font=\"Symbol\" w:char=\"03A9\"/></w:r>"));
    def inl as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual(
        $inl,
        [
            text("a"),
            tab(),
            text("b"),
            lineBreak(),
            text("c"),
            lineBreak(),
            text(convert.fromCodepoint(0x2011) + convert.fromCodepoint(0xAD) + "Ω")
        ]);
}

func testReadDocxPageBreakSplitsTheParagraph() {
    def d as Document init dxtRead(dxtP(
        "",
        dxtR("", "before") + "<w:r><w:br w:type=\"page\"/></w:r>" + dxtR("", "after")) +
        dxtP("", "<w:r><w:br w:type=\"page\"/></w:r>") +
        dxtP("<w:pageBreakBefore/>", dxtR("", "next")));
    def kinds as list of string init [];
    for (def b in $d.blocks) {
        $kinds[] = $b.kind;
    }
    testing.assertEqual(
        $kinds,
        ["paragraph", "pagebreak", "paragraph", "pagebreak", "pagebreak", "paragraph"]);
    testing.assertEqual($d.blocks[2].inlines, [text("after")]);
}

func testReadDocxHyperlinks() {
    def body as string init dxtP(
        "",
        "<w:hyperlink r:id=\"rIdL\"><w:r><w:t>site</w:t></w:r></w:hyperlink>" +
            "<w:hyperlink r:id=\"rIdL\" w:anchor=\"part\"><w:r><w:t>deep</w:t></w:r>" +
            "</w:hyperlink>" +
            "<w:fldSimple w:instr=\" HYPERLINK &quot;https://b.example/&quot; \"><w:r><w:t>" +
            "simple</w:t></w:r></w:fldSimple>" +
            "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r>" +
            "<w:instrText xml:space=\"preserve\"> HYPERLINK \\l \"sec\" </w:instrText></w:r>" +
            "<w:r><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:t>complex</w:t></w:r><w:r>" +
            "<w:fldChar w:fldCharType=\"end\"/></w:r>" +
            "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:instrText>PAGE</w:instrText>" +
            "</w:r>" +
            "<w:r><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:t>7</w:t></w:r><w:r>" +
            "<w:fldChar w:fldCharType=\"end\"/></w:r>");
    def rels as string init dxtStyleRels() +
        "<Relationship Id=\"rIdL\" Type=\"" + DXT_REL +
        "hyperlink\" Target=\"https://a.example/x?y=1&amp;z=2\" TargetMode=\"External\"/>";
    def parts as map of string to string init dxtParts($body, $rels);
    $parts["word/styles.xml"] = DXT_STYLES;
    $parts["word/numbering.xml"] = DXT_NUMBERING;
    def d as Document init readDocx(dxtPack($parts, {}));
    testing.assertEqual(
        $d.blocks[0].inlines,
        [
            link("site", "https://a.example/x?y=1&z=2"),
            link("deep", "https://a.example/x?y=1&z=2#part"),
            link("simple", "https://b.example/"),
            link("complex", "#sec"),
            text("7")
        ]);
}

func testDxFieldLinkParsesTheInstruction() {
    testing.assertEqual(dxFieldLink(" HYPERLINK \"http://x/\" \\o \"tip\" "), "http://x/");
    testing.assertEqual(dxFieldLink("hyperlink http://y/ \\l \"a b\""), "http://y/#a b");
    testing.assertEqual(dxFieldLink("PAGEREF _Toc1 \\h"), "");
    testing.assertEqual(dxFieldLink(""), "");
}

func testReadDocxLists() {
    def body as string init dxtP(
        "<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"2\"/></w:numPr>",
        dxtR("", "one")) +
        dxtP("<w:numPr><w:ilvl w:val=\"1\"/><w:numId w:val=\"2\"/></w:numPr>", dxtR("", "one.a")) +
        dxtP("<w:pStyle w:val=\"ListBullet\"/>", dxtR("", "bullet")) +
        dxtP(
        "<w:pStyle w:val=\"ListBullet\"/><w:numPr><w:numId w:val=\"0\"/></w:numPr>",
        dxtR("", "not a list")) +
        dxtP("<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"3\"/></w:numPr>", dxtR("", "four")) +
        dxtP("<w:numPr><w:ilvl w:val=\"0\"/><w:numId w:val=\"2\"/></w:numPr>", dxtR("", "two"));
    def d as Document init dxtRead($body);
    # one ListDef per numbering used, numbered in first-use order
    testing.assertEqual($d.lists, [numbering("decimal", 1), bullets(), numbering("decimal", 4)]);
    def ids as list of int init [];
    def levels as list of int init [];
    for (def b in $d.blocks) {
        $ids[] = $b.listId;
        $levels[] = $b.listLevel;
    }
    testing.assertEqual($ids, [1, 1, 2, 0, 3, 1]);
    testing.assertEqual($levels, [0, 1, 0, 0, 0, 0]);
}

func testReadDocxTableSpansAndHeader() {
    def body as string init "<w:tbl><w:tblPr/><w:tblGrid><w:gridCol/><w:gridCol/><w:gridCol/>" +
        "</w:tblGrid>" +
        "<w:tr><w:trPr><w:tblHeader/></w:trPr><w:tc><w:tcPr><w:gridSpan w:val=\"2\"/></w:tcPr>" +
        "<w:p><w:r><w:t>AB</w:t></w:r></w:p></w:tc>" +
        "<w:tc><w:p><w:r><w:t>C</w:t></w:r></w:p></w:tc></w:tr>" +
        "<w:tr><w:tc><w:tcPr><w:vMerge w:val=\"restart\"/></w:tcPr><w:p><w:r><w:t>tall</w:t>" +
        "</w:r></w:p></w:tc>" +
        "<w:tc><w:p><w:r><w:t>b</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>c</w:t></w:r></w:p>" +
        "</w:tc></w:tr>" +
        "<w:tr><w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc>" +
        "<w:tc><w:p><w:r><w:t>b2</w:t></w:r></w:p></w:tc>" +
        "<w:tc><w:tbl><w:tr><w:tc><w:p><w:r><w:t>inner</w:t></w:r></w:p></w:tc></w:tr></w:tbl>" +
        "<w:p/></w:tc></w:tr></w:tbl>";
    def d as Document init dxtRead($body);
    def t as Block init $d.blocks[0];
    testing.assertEqual($t.kind, "table");
    testing.assertEqual($t.headerRows, 1);
    testing.assertEqual($t.rows[0].cells[0].colspan, 2);
    testing.assertEqual($t.rows[1].cells[0].rowspan, 2);
    # the covered cell is left out of its row
    testing.assertEqual(len($t.rows[2].cells), 2);
    testing.assertEqual($t.rows[2].cells[0].blocks[0].inlines, [text("b2")]);
    def inner as Block init $t.rows[2].cells[1].blocks[0];
    testing.assertEqual($inner.kind, "table");
    testing.assertEqual($inner.rows[0].cells[0].blocks[0].inlines, [text("inner")]);
}

func testReadDocxFootnotesEndnotesAndComments() {
    def body as string init dxtP(
        "",
        dxtR("", "Claim") +
            "<w:r><w:rPr><w:rStyle w:val=\"FootnoteReference\"/></w:rPr>" +
            "<w:footnoteReference w:id=\"1\"/></w:r>" +
            "<w:r><w:endnoteReference w:id=\"2\"/></w:r><w:commentRangeStart w:id=\"0\"/>" +
            dxtR("", " more") +
            "<w:commentRangeEnd w:id=\"0\"/><w:r><w:commentReference w:id=\"0\"/></w:r>");
    def rels as string init dxtRel("rF", "footnotes", "footnotes.xml") +
        dxtRel("rE", "endnotes", "endnotes.xml") +
        dxtRel("rC", "comments", "comments.xml");
    def parts as map of string to string init dxtParts($body, $rels);
    $parts["word/footnotes.xml"] = "<w:footnotes" + DXT_NS + ">" +
        "<w:footnote w:type=\"separator\" w:id=\"-1\"><w:p><w:r><w:separator/></w:r></w:p>" +
        "</w:footnote>" +
        "<w:footnote w:type=\"continuationSeparator\" w:id=\"0\"><w:p><w:r>" +
        "<w:continuationSeparator/></w:r></w:p></w:footnote>" +
        "<w:footnote w:id=\"1\"><w:p><w:r><w:footnoteRef/></w:r><w:r><w:t xml:space=\"preserve\">" +
        " A source.</w:t></w:r></w:p></w:footnote></w:footnotes>";
    $parts["word/endnotes.xml"] = "<w:endnotes" + DXT_NS +
        "><w:endnote w:type=\"separator\" w:id=\"0\"><w:p/></w:endnote>" +
        "<w:endnote w:id=\"2\"><w:p><w:r><w:endnoteRef/></w:r><w:r><w:t>End.</w:t></w:r></w:p>" +
        "</w:endnote></w:endnotes>";
    $parts["word/comments.xml"] = "<w:comments" + DXT_NS +
        "><w:comment w:id=\"0\" w:author=\"Ada\" w:date=\"2026-01-02T03:04:05Z\">" +
        "<w:p><w:r><w:annotationRef/></w:r><w:r><w:t>Check</w:t></w:r></w:p><w:p><w:r><w:t>" +
        "this.</w:t></w:r></w:p></w:comment></w:comments>";
    def d as Document init readDocx(dxtPack($parts, {}));
    testing.assertEqual(len($d.notes), 2);
    testing.assertEqual($d.notes[0].blocks[0].inlines, [text("A source.")]);
    testing.assertEqual($d.notes[1].blocks[0].inlines, [text("End.")]);
    def inl as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual($inl[1], noteRef(0));
    testing.assertEqual($inl[2], noteRef(1));
    testing.assertEqual($inl[4].kind, "comment");
    testing.assertEqual($inl[4].note, 0);
    testing.assertEqual(
        $d.comments,
        [Comment{author: "Ada", date: "2026-01-02T03:04:05Z", text: "Check\nthis."}]);
    testing.assertEqual(plainText($d), "Claim more");
}

func testReadDocxTrackedChangesAndWrappers() {
    def body as string init "<w:sdt><w:sdtPr/><w:sdtContent>" +
        dxtP(
        "",
        "<w:ins w:id=\"1\" w:author=\"A\"><w:r><w:t>new</w:t></w:r></w:ins>" +
            "<w:del w:id=\"2\" w:author=\"A\"><w:r><w:delText>old</w:delText></w:r></w:del>" +
            "<w:smartTag w:uri=\"u\" w:element=\"e\"><w:r><w:t> tag</w:t></w:r></w:smartTag>" +
            "<w:sdt><w:sdtContent><w:r><w:t> ctl</w:t></w:r></w:sdtContent></w:sdt>" +
            "<w:moveFrom w:id=\"3\"><w:r><w:delText>gone</w:delText></w:r></w:moveFrom>") +
        "</w:sdtContent></w:sdt>";
    def d as Document init dxtRead($body);
    def inl as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual($inl[0].change, "insert");
    testing.assertEqual([$inl[1].text, $inl[1].change], ["old", "delete"]);
    testing.assertEqual($inl[2], text(" tag ctl"));
    testing.assertEqual([$inl[3].text, $inl[3].change], ["gone", "delete"]);
    testing.assertEqual(plainText($d), "new tag ctl");
}

func testReadDocxPictures() {
    def drawing as string init "<w:r><w:drawing><wp:inline>" +
        "<wp:extent cx=\"381000\" cy=\"190500\"/><wp:docPr id=\"1\" name=\"P\" descr=\"A red " +
        "box\"/>" +
        "<a:graphic>" +
        "<a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\">" +
        "<pic:pic><pic:blipFill>" +
        "<a:blip r:embed=\"rImg\"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>" +
        "</wp:inline></w:drawing></w:r>";
    def vml as string init "<w:r><w:pict><v:shape><v:imagedata r:id=\"rImg2\" o:title=\"old\" " +
        "xmlns:o=\"urn:schemas-microsoft-com:office:office\"/></v:shape></w:pict></w:r>";
    def emf as string init "<w:r><w:drawing><wp:anchor><wp:extent cx=\"9525\" cy=\"9525\"/>" +
        "<wp:docPr id=\"2\" name=\"E\"/><a:graphic><a:graphicData><pic:pic><pic:blipFill>" +
        "<a:blip r:embed=\"rEmf\"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>" +
        "</wp:anchor></w:drawing></w:r>";
    def body as string init dxtP("", $drawing + $vml + $emf + $drawing);
    def rels as string init dxtRel("rImg", "image", "media/image1.png") +
        dxtRel("rImg2", "image", "/word/other/image1.png") +
        dxtRel("rEmf", "image", "media/image3.emf");
    def png as bytes init encoding.fromText("base64", DXT_PNG);
    def d as Document init readDocx(dxtPack(
        dxtParts($body, $rels),
        {
            "word/media/image1.png": $png,
            "word/other/image1.png": $png,
            "word/media/image3.emf": encoding.encode("utf-8", "not a picture this deck holds")
        }));
    testing.assertEqual(len($d.media), 2);
    testing.assertEqual(
        $d.media[0],
        Media{name: "image1.png", contentType: "image/png", data: $png, width: 40, height: 20});
    # a second part with the same file name gets a name of its own; VML takes the picture's size
    testing.assertEqual(
        [$d.media[1].name, convert.toString($d.media[1].width)],
        ["image1-2.png", "4"]);
    def inl as list of Inline init $d.blocks[0].inlines;
    # the EMF is left out; the repeated picture refers to the same media
    testing.assertEqual(len($inl), 3);
    testing.assertEqual($inl[0], image("image1.png", "A red box"));
    testing.assertEqual($inl[1], image("image1-2.png", "old"));
    testing.assertEqual($inl[2].media, "image1.png");
}

func testReadDocxSectionHeaderFooterAndProperties() {
    def body as string init dxtP("", dxtR("", "Body")) +
        "<w:sectPr><w:headerReference w:type=\"first\" r:id=\"rH0\"/>" +
        "<w:headerReference w:type=\"default\" r:id=\"rH\"/>" +
        "<w:footerReference w:type=\"default\" r:id=\"rFt\"/>" +
        "<w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1440\" w:right=\"1080\" " +
        "w:bottom=\"1440\" w:left=\"1080\" w:header=\"720\" w:footer=\"720\" w:gutter=\"0\"/>" +
        "</w:sectPr>";
    def rels as string init dxtRel("rH0", "header", "header2.xml") +
        dxtRel("rH", "header", "header1.xml") +
        dxtRel("rFt", "footer", "footer1.xml");
    def parts as map of string to string init dxtParts($body, $rels);
    $parts["_rels/.rels"] = '<Relationships xmlns="http://schemas.openxmlformats.org/package/' +
        '2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/' +
        'officeDocument/2006/relationships/officeDocument" Target="/word/document.xml"/>' +
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/' +
        'relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>';
    $parts["word/header1.xml"] = "<w:hdr" + DXT_NS + ">" + dxtP("", dxtR("", "Head")) + "</w:hdr>";
    $parts["word/header2.xml"] = "<w:hdr" + DXT_NS + ">" + dxtP("", dxtR("", "First")) + "</w:hdr>";
    $parts["word/footer1.xml"] = "<w:ftr" + DXT_NS + ">" +
        dxtP("", "<w:hyperlink r:id=\"rX\"><w:r><w:t>Foot</w:t></w:r></w:hyperlink>") + "</w:ftr>";
    $parts["word/_rels/footer1.xml.rels"] = "<Relationships " +
        "xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
        "<Relationship Id=\"rX\" Type=\"" + DXT_REL +
        "hyperlink\" Target=\"https://f.example/\" TargetMode=\"External\"/></Relationships>";
    $parts["docProps/core.xml"] = '<cp:coreProperties ' +
        'xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" ' +
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" ' +
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">' +
        '<dc:title>Report</dc:title><dc:subject>Sub</dc:subject><dc:creator>Ada</dc:creator>' +
        '<cp:keywords>a, b</cp:keywords>' +
        '<dc:description>Desc</dc:description><dc:language>en-GB</dc:language>' +
        '<dcterms:created xsi:type="dcterms:W3CDTF">2026-01-01T00:00:00Z</dcterms:created>' +
        '<dcterms:modified xsi:type="dcterms:W3CDTF">2026-02-01T00:00:00Z</dcterms:modified>' +
        '</cp:coreProperties>';
    def d as Document init readDocx(dxtPack($parts, {}));
    testing.assertEqual(
        $d.page,
        Page{
            width: 12240,
            height: 15840,
            marginTop: 1440,
            marginBottom: 1440,
            marginLeft: 1080,
            marginRight: 1080
        });
    testing.assertEqual($d.header, [paragraph([text("Head")])]);
    testing.assertEqual($d.footer, [paragraph([link("Foot", "https://f.example/")])]);
    testing.assertEqual(
        $d.meta,
        Meta{
            title: "Report",
            subject: "Sub",
            author: "Ada",
            keywords: "a, b",
            description: "Desc",
            language: "en-GB",
            created: "2026-01-01T00:00:00Z",
            modified: "2026-02-01T00:00:00Z"
        });
}

func testDxPartPathResolvesTargets() {
    testing.assertEqual(dxPartPath("word/document.xml", "media/a.png"), "word/media/a.png");
    testing.assertEqual(dxPartPath("word/document.xml", "../customXml/x.xml"), "customXml/x.xml");
    testing.assertEqual(dxPartPath("word/document.xml", "/word/./b.xml"), "word/b.xml");
    testing.assertEqual(dxPartPath("", "word/document.xml"), "word/document.xml");
    testing.assertEqual(dxRelsPath("word/document.xml"), "word/_rels/document.xml.rels");
    testing.assertEqual(dxRelsPath(""), "_rels/.rels");
    testing.assertThrowsArgs("dxPartPath", ["word/document.xml", "../../x"], ERROR_KIND);
}

func testReadDocxRefusesWhatIsNotADocx() {
    testing.assertThrowsArgs("readDocx", [encoding.encode("utf-8", "plain text")], ERROR_KIND);
    def parts as map of string to string init dxtParts(dxtP("", dxtR("", "x")), "");
    def noTypes as map of string to string init maps.without($parts, ["[Content_Types].xml"]);
    testing.assertThrowsArgs("readDocx", [dxtPack($noTypes, {})], ERROR_KIND);
    def noMain as map of string to string init maps.without($parts, ["word/document.xml"]);
    testing.assertThrowsArgs("readDocx", [dxtPack($noMain, {})], ERROR_KIND);
    def noRels as map of string to string init maps.without($parts, ["_rels/.rels"]);
    testing.assertThrowsArgs("readDocx", [dxtPack($noRels, {})], ERROR_KIND);
}

func testReadDocxRefusesMalformedContent() {
    def bad as list of string init [
        dxtP("", "<w:r><w:t>unclosed</w:r>"),
        dxtP("", "<w:r><w:t>&nbsp;</w:t></w:r>"),
        dxtP("", "<w:r><w:rPr><w:b w:val=\"maybe\"/></w:rPr></w:r>"),
        dxtP("", "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r>"),
        dxtP("", "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"),
        dxtP("", "<w:r><w:footnoteReference w:id=\"9\"/></w:r>"),
        dxtP("", "<w:hyperlink r:id=\"nope\"><w:r><w:t>x</w:t></w:r></w:hyperlink>"),
        dxtP("<w:jc w:val=\"sideways\"/>", ""),
        "<w:tbl><w:tr><w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc></w:tr></w:tbl>",
        "<w:p><w:r><w:t>never closed</w:t></w:r>"
    ];
    for (def body in $bad) {
        testing.assertThrowsArgs("dxtRead", [$body], ERROR_KIND);
    }
}

func testReadDocxRefusesDeepNesting() {
    def body as string init "";
    for (def i in 0..MAX_NESTING + 2) {
        $body = $body + "<w:tbl><w:tr><w:tc>";
    }
    $body = $body + "<w:p/>";
    for (def i in 0..MAX_NESTING + 2) {
        $body = $body + "</w:tc></w:tr></w:tbl>";
    }
    testing.assertThrowsArgs("dxtRead", [$body], "limit");
}

func testReadDocxReadsWhatWriteDocxWrites() {
    def d as Document init newDocument();
    $d.meta.title = "Round trip";
    $d.meta.author = "Ada";
    $d.page = letter();
    $d = addList($d, bullets());
    $d = addList($d, numbering("upperRoman", 3));
    $d = addMedia($d, "pic.png", encoding.fromText("base64", DXT_PNG), 8, 4);
    def n as int init len($d.notes);
    $d = addNote($d, [paragraph([text("A note.")])]);
    def st as RunStyle init plain();
    $st.underline = true;
    $st.color = "1F4E79";
    $st.size = 30;
    $st.font = "Georgia";
    def code as RunStyle init plain();
    $code.code = true;
    $d.blocks = [
        heading(1, [text("Report")]),
        styledParagraph("subtitle", [text("Sub")]),
        paragraph([
            bold("b"),
            italic("i"),
            styled("u", $st),
            styled("x()", $code),
            noteRef($n),
            tab(),
            lineBreak()
        ]),
        paragraph([
            link("site", "https://example.org/"),
            link("there", "#anchor"),
            image("pic.png", "alt")
        ]),
        listItem(1, 0, [text("a")]),
        listItem(1, 1, [text("b")]),
        listItem(2, 0, [text("c")]),
        styledParagraph("quote", [text("q")]),
        styledParagraph("code", [text("line 1\nline 2")]),
        styledParagraph("rule", []),
        pageBreak(),
        styledParagraph("term", [text("t")]),
        styledParagraph("definition", [text("d")]),
        styledParagraph("caption", [text("c")]),
        textTable([["1", "2"], ["3", "4"]], 0)
    ];
    $d.blocks[2].align = "center";
    def spanned as Block init textTable([["wide", "x"], ["y"]], 0);
    $spanned.rows[0].cells[0].colspan = 2;
    $spanned.rows[0].cells = [$spanned.rows[0].cells[0]];
    $spanned.rows[0].cells[0].rowspan = 2;
    $spanned.rows[1].cells = [cell([paragraph([text("y")])])];
    $d.blocks[] = $spanned;
    $d.header = [paragraph([text("H")])];
    $d.footer = [paragraph([text("F")])];
    def r as Document init readDocx(writeDocx($d));
    testing.assertEqual($r.blocks, $d.blocks);
    testing.assertEqual($r.lists, $d.lists);
    testing.assertEqual($r.notes, $d.notes);
    testing.assertEqual($r.media, $d.media);
    testing.assertEqual($r.header, $d.header);
    testing.assertEqual($r.footer, $d.footer);
    testing.assertEqual($r.page, $d.page);
    testing.assertEqual($r.meta, $d.meta);
}

func testReadDocxRoundTripsAMarkdownDocument() {
    def d as Document init fromMarkdown("# Title\n\nSome **bold** and *it* with [a " +
        "link](https://x.example/).\n\n" +
        "- a\n- b\n  - c\n\n1. one\n2. two\n\n> quoted\n\n```\ncode\n```\n\n---\n\nText[^1].\n\n" +
        "[^1]: The note.\n");
    def r as Document init readDocx(writeDocx($d));
    testing.assertEqual($r.blocks, $d.blocks);
    testing.assertEqual($r.lists, $d.lists);
    testing.assertEqual($r.notes, $d.notes);
}

/**
 * A one-row table of one cell.
 *
 * @param trPr {string} the row's properties, or `""`
 * @param tcPr {string} the cell's properties, or `""`
 * @return {string} the `w:tbl` element
 */
func dxtCellTable(trPr as string, tcPr as string) {
    def rp as string init "";
    if ($trPr != "") {
        $rp = "<w:trPr>" + $trPr + "</w:trPr>";
    }
    return "<w:tbl><w:tr>" + $rp + "<w:tc><w:tcPr>" + $tcPr +
        "</w:tcPr><w:p/></w:tc></w:tr></w:tbl>";
}

/**
 * A string repeated.
 *
 * @param s {string} the string
 * @param n {int} how many times
 * @return {string} `s` n times over
 */
func dxtTimes(s as string, n as int) {
    def parts as list of string init [];
    for (def i in 0..$n) {
        $parts[] = $s;
    }
    return strings.join($parts, "");
}

func testReadDocxRefusesSpansPastTheCaps() {
    def over as string init convert.toString(MAX_SPAN + 1);
    testing.assertThrowsArgs(
        "dxtRead",
        [dxtCellTable("", "<w:gridSpan w:val=\"" + $over + "\"/>")],
        "limit");
    testing.assertThrowsArgs(
        "dxtRead",
        [dxtCellTable("", "<w:gridSpan w:val=\"0\"/>")],
        ERROR_KIND);
    testing.assertThrowsArgs(
        "dxtRead",
        [dxtCellTable("<w:gridBefore w:val=\"" + $over + "\"/>", "")],
        "limit");
    testing.assertThrowsArgs(
        "dxtRead",
        [dxtCellTable("<w:gridBefore w:val=\"-1\"/>", "")],
        ERROR_KIND);
    testing.assertThrowsArgs(
        "dxtRead",
        [dxtCellTable("<w:gridAfter w:val=\"" + $over + "\"/>", "")],
        "limit");
    # a vertical merge over MAX_SPAN rows reads, one row more does not
    def first as string init "<w:tr><w:tc><w:tcPr><w:vMerge w:val=\"restart\"/></w:tcPr><w:p/>" +
        "</w:tc></w:tr>";
    def more as string init "<w:tr><w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc></w:tr>";
    def d as Document init dxtRead("<w:tbl>" + $first + dxtTimes($more, MAX_SPAN - 1) + "</w:tbl>");
    testing.assertEqual($d.blocks[0].rows[0].cells[0].rowspan, MAX_SPAN);
    testing.assertThrowsArgs(
        "dxtRead",
        ["<w:tbl>" + $first + dxtTimes($more, MAX_SPAN) + "</w:tbl>"],
        "limit");
}

func testReadDocxCountsCellsOverTheDocument() {
    # 1001 cells of MAX_SPAN columns: two tables, neither past MAX_CELLS alone
    def wide as string init "<w:tc><w:tcPr><w:gridSpan w:val=\"" + convert.toString(MAX_SPAN) +
        "\"/></w:tcPr><w:p/></w:tc>";
    def n as int init MAX_CELLS // MAX_SPAN + 1;
    def body as string init "<w:tbl><w:tr>" + dxtTimes($wide, $n // 2) + "</w:tr></w:tbl>" +
        "<w:tbl><w:tr>" + dxtTimes($wide, $n - $n // 2) + "</w:tr></w:tbl>";
    testing.assertThrowsArgs("dxtRead", [$body], "limit");
}

func testReadDocxCapsInlinesPerParagraph() {
    def body as string init dxtP("", "<w:r>" + dxtTimes("<w:tab/>", MAX_INLINES + 1) + "</w:r>");
    testing.assertThrowsArgs("dxtRead", [$body], "limit");
}

func testReadDocxMergesManyRunsIntoOneInline() {
    def d as Document init dxtRead(dxtP("", dxtTimes(dxtR("", "ab"), 2000)));
    testing.assertEqual(len($d.blocks[0].inlines), 1);
    testing.assertEqual(len($d.blocks[0].inlines[0].text), 4000);
}

func testReadDocxCapsOpenFields() {
    def begin as string init "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r>";
    testing.assertThrowsArgs("dxtRead", [dxtP("", dxtTimes($begin, MAX_NESTING + 1))], "limit");
}

func testReadDocxNestedFieldsKeepTheOuterLink() {
    def fc as string init "<w:r><w:fldChar w:fldCharType=\"%s\"/></w:r>";
    def body as string init dxtP(
        "",
        strings.replace($fc, "%s", "begin") + "<w:r><w:instrText>HYPER</w:instrText></w:r>" +
            "<w:r><w:instrText xml:space=\"preserve\">LINK \"http://o/\"</w:instrText></w:r>" +
            strings.replace($fc, "%s", "separate") + dxtR("", "a") +
            strings.replace($fc, "%s", "begin") + "<w:r><w:instrText>PAGE</w:instrText></w:r>" +
            dxtR("", "hidden") + strings.replace($fc, "%s", "separate") + dxtR("", "1") +
            strings.replace($fc, "%s", "end") + dxtR("", "b") +
            strings.replace($fc, "%s", "end") + dxtR("", "c"));
    def d as Document init dxtRead($body);
    testing.assertEqual($d.blocks[0].inlines, [link("a1b", "http://o/"), text("c")]);
}

func testReadDocxCountsBlocksOverTheDocument() {
    # each cell alone holds fewer than MAX_BLOCKS page breaks, both together more
    def half as int init MAX_BLOCKS // 2 + 1;
    def cellBody as string init "<w:p><w:r>" + dxtTimes("<w:br w:type=\"page\"/>", $half) +
        "</w:r></w:p>";
    def body as string init "<w:tbl><w:tr><w:tc>" + $cellBody + "</w:tc><w:tc>" + $cellBody +
        "</w:tc></w:tr></w:tbl>";
    testing.assertThrowsArgs("dxtRead", [$body], "limit");
}

func testDxCountCharsCapsTheText() {
    def acc as DxBlocksOut init dxNoBlocks(DxTally{
        blocks: 0,
        cells: 0,
        chars: MAX_TEXT - 1,
        inlines: 0,
        hidden: false
    });
    testing.assertEqual(dxCountChars($acc, 1).tally.chars, MAX_TEXT);
    testing.assertThrowsArgs("dxCountChars", [$acc, 2], "limit");
}

func testReadDocxRefusesValuesTheModelCannotHold() {
    def bad as list of string init [
        dxtP("", dxtR("<w:sz w:val=\"99999999999\"/>", "x")),
        dxtP("", dxtR("<w:sz w:val=\"1\"/>", "x")),
        dxtP("", dxtR("<w:sz w:val=\"3277\"/>", "x")),
        "<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"-1\"/></w:sectPr>",
        "<w:sectPr><w:pgSz w:w=\"0\" w:h=\"15840\"/></w:sectPr>"
    ];
    for (def body in $bad) {
        testing.assertThrowsArgs("dxtRead", [$body], ERROR_KIND);
    }
    def d as Document init dxtRead(dxtP(
        "",
        dxtR("<w:sz w:val=\"2\"/>", "a") +
            dxtR("<w:sz w:val=\"3276\"/>", "b")));
    testing.assertEqual($d.blocks[0].inlines[1].style.size, 3276);
}

func testReadDocxNormalisesWhatWordWrites() {
    # a negative top or bottom margin, a date in a local format
    def body as string init dxtP("", dxtR("", "x")) +
        "<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/>" +
        "<w:pgMar w:top=\"-1440\" w:right=\"1080\" w:bottom=\"-720\" w:left=\"1080\"/></w:sectPr>";
    def parts as map of string to string init dxtParts($body, "");
    $parts["_rels/.rels"] = '<Relationships xmlns="http://schemas.openxmlformats.org/package/' +
        '2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/' +
        'officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' +
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/' +
        'relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>';
    $parts["docProps/core.xml"] = '<cp:coreProperties ' +
        'xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" ' +
        'xmlns:dcterms="http://purl.org/dc/terms/">' +
        '<dcterms:created>3.12.2026 10:00</dcterms:created><dcterms:modified>' +
        '2026-12-03T10:00:00Z</dcterms:modified></cp:coreProperties>';
    def d as Document init readDocx(dxtPack($parts, {}));
    testing.assertEqual($d.page.marginTop, 1440);
    testing.assertEqual($d.page.marginBottom, 720);
    testing.assertEqual($d.meta.created, "");
    testing.assertEqual($d.meta.modified, "2026-12-03T10:00:00Z");
}

func testReadDocxDropsANoteReferenceInANote() {
    def body as string init dxtP(
        "",
        dxtR("", "Claim") + "<w:r><w:footnoteReference w:id=\"1\"/></w:r>");
    def parts as map of string to string init dxtParts(
        $body,
        dxtRel("rF", "footnotes", "footnotes.xml") + dxtRel("rC", "comments", "comments.xml"));
    $parts["word/footnotes.xml"] = "<w:footnotes" + DXT_NS + ">" +
        "<w:footnote w:id=\"1\"><w:p><w:r><w:footnoteRef/></w:r>" + dxtR("", " See") +
        "<w:r><w:footnoteReference w:id=\"1\"/></w:r>" + dxtR("", " too.") +
        "</w:p></w:footnote></w:footnotes>";
    $parts["word/comments.xml"] = "<w:comments" + DXT_NS +
        "><w:comment w:id=\"0\" w:author=\"Ada\" w:date=\"yesterday\"><w:p>" + dxtR("", "Hm") +
        "</w:p></w:comment></w:comments>";
    def d as Document init readDocx(dxtPack($parts, {}));
    testing.assertEqual($d.notes[0].blocks[0].inlines, [text("See too.")]);
    testing.assertEqual($d.comments[0].date, "");
}

func testDxIndexFindsCloseTagsOutsideComments() {
    def xmlText as string init "<w:body><w:tbl><w:tr><w:tc><w:tbl/><!-- <w:tbl> --></w:tc></w:tr>" +
        "</w:tbl></w:body>";
    def src as bytes init encoding.encode("utf-8", $xmlText);
    def closes as map of int to int init dxIndex($src);
    def tbl as int init strings.indexOf($xmlText, "<w:tbl>");
    testing.assertEqual($closes[$tbl], strings.indexOf($xmlText, "</w:tbl>"));
    testing.assertEqual(
        $closes[strings.indexOf($xmlText, "<w:tc>")],
        strings.indexOf($xmlText, "</w:tc>"));
    # neither the self-closing table nor the one in the comment is indexed
    testing.assertEqual(len($closes), 3);
    testing.assertThrowsArgs(
        "dxIndex",
        [encoding.encode("utf-8", "<w:body></w:tc></w:body>")],
        ERROR_KIND);
    def deep as string init dxtTimes("<w:sdt><w:sdtContent>", MAX_NESTING + 1) + "<w:p/>" +
        dxtTimes("</w:sdtContent></w:sdt>", MAX_NESTING + 1);
    testing.assertThrowsArgs("dxIndex", [encoding.encode("utf-8", $deep)], "limit");
    # a comment holding a table tag in the body reads
    testing.assertEqual(plainText(dxtRead("<!-- <w:tbl> -->" + dxtP("", dxtR("", "x")))), "x");
}

# A theme font (`w:asciiTheme`) names no font the model can hold.
func testReadDocxDocumentFontsSkipThemeFonts() {
    def parts as map of string to string init dxtParts(
        "<w:p><w:r><w:t>x</w:t></w:r></w:p>",
        dxtRel("rIdS", "styles", "styles.xml"));
    $parts["word/styles.xml"] = "<w:styles" + DXT_NS + "><w:docDefaults><w:rPrDefault><w:rPr>" +
        '<w:rFonts w:asciiTheme="minorHAnsi"/></w:rPr></w:rPrDefault></w:docDefaults>' +
        '<w:style w:type="paragraph" w:styleId="H1"><w:name w:val="Heading 1"/>' +
        '<w:rPr><w:rFonts w:ascii="Georgia"/></w:rPr></w:style></w:styles>';
    testing.assertEqual(readDocx(dxtPack($parts, {})).fonts, fonts("", "Georgia", ""));
}

func testReadDocxWordContents() {
    def body as string init '<w:sdt><w:sdtPr><w:id w:val="1"/><w:docPartObj>' +
        '<w:docPartGallery w:val="Table of Contents"/><w:docPartUnique/></w:docPartObj>' +
        '</w:sdtPr><w:sdtContent>' +
        dxtP('<w:pPr><w:pStyle w:val="TOCHeading"/></w:pPr>', dxtR("", "Inhalt")) +
        '<w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r>' +
        '<w:r><w:instrText xml:space="preserve">' +
        ' TOC \o "1-4" \h \z \u </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/>' +
        '</w:r><w:hyperlink w:anchor="_Toc1"><w:r><w:t>Intro</w:t></w:r></w:hyperlink></w:p>' +
        '<w:p><w:r><w:t>More</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>' +
        '</w:sdtContent></w:sdt>' + dxtP("", dxtR("", "after"));
    def d as Document init dxtRead($body);
    testing.assertEqual(len($d.blocks), 2);
    testing.assertEqual($d.blocks[0].kind, "toc");
    testing.assertEqual($d.blocks[0].level, 4);
    testing.assertEqual(inlinesText($d.blocks[0].inlines), "Inhalt");
    testing.assertEqual(plainText($d), "after");
}

func testReadDocxOtherContentControlKeepsItsText() {
    def body as string init '<w:sdt><w:sdtPr><w:docPartObj>' +
        '<w:docPartGallery w:val="Cover Pages"/>' +
        '</w:docPartObj></w:sdtPr><w:sdtContent>' + dxtP("", dxtR("", "cover")) +
        '</w:sdtContent></w:sdt>';
    testing.assertEqual(plainText(dxtRead($body)), "cover");
}

func testReadDocxTakesTheFirstFontOfAList() {
    def run as string init dxtR('<w:rFonts w:ascii="Liberation Serif;Times New Roman"/>', "x");
    def d as Document init dxtRead(dxtP("", $run));
    testing.assertEqual($d.blocks[0].inlines[0].style.font, "Liberation Serif");
}

func testReadDocxKeepsTheColumnsAfterAGridOffset() {
    def row as string init dxtP("", dxtR("", "x"));
    def d as Document init dxtRead(
        "<w:tbl><w:tr>" + dxtTimes("<w:tc>" + $row + "</w:tc>", 3) + "</w:tr>" +
            "<w:tr><w:trPr><w:gridBefore w:val=\"2\"/></w:trPr><w:tc>" + $row +
            "</w:tc></w:tr></w:tbl>");
    def cells as list of Cell init $d.blocks[0].rows[1].cells;
    testing.assertEqual(len($cells), 2);
    testing.assertEqual([$cells[0].colspan, len($cells[0].blocks)], [2, 0]);
    testing.assertEqual(readDocx(writeDocx($d)).blocks[0].rows[1].cells[0].colspan, 2);
}

# A picture shown at 40x20, at 80x40 and at 40x20 again.
func testReadDocxKeepsEachSizeOfAPicture() {
    def body as string init "";
    for (def size in ["cx=\"381000\" cy=\"190500\"", "cx=\"762000\" cy=\"381000\""]) {
        $body = $body + "<w:r><w:drawing><wp:inline><wp:extent " + $size + "/><wp:docPr id=\"1\" " +
            "name=\"P\"/><a:graphic><a:graphicData><pic:pic><pic:blipFill>" +
            "<a:blip r:embed=\"rImg\"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>" +
            "</wp:inline></w:drawing></w:r>";
    }
    def d as Document init readDocx(dxtPack(
        dxtParts(dxtP("", $body + $body), dxtRel("rImg", "image", "media/i.png")),
        {"word/media/i.png": encoding.fromText("base64", DXT_PNG)}));
    def got as list of string init [];
    for (def x in $d.blocks[0].inlines) {
        $got[] = $x.media;
    }
    testing.assertEqual($got, ["i.png", "i-2.png", "i.png", "i-2.png"]);
    testing.assertEqual([$d.media[0].width, $d.media[1].width], [40, 80]);
}

func testReadDocxCountsInlinesOverTheDocument() {
    def acc as DxBlocksOut init dxNoBlocks(
        DxTally{blocks: 0, cells: 0, chars: 0, inlines: MAX_DOC_INLINES - 50, hidden: false});
    testing.assertEqual(dxCountInlines($acc, 50).tally.inlines, MAX_DOC_INLINES);
    testing.assertThrowsArgs("dxCountInlines", [$acc, 51], "limit");
    # Twenty paragraphs, each below MAX_INLINES.
    def many as string init dxtP(
        "",
        "<w:r>" + dxtTimes("<w:tab/>", MAX_DOC_INLINES // 20 + 1) + "</w:r>");
    testing.assertThrowsArgs("dxtRead", [dxtTimes($many, 20)], "limit");
}

# A code paragraph's text grows line by line; it is joined once.
func codeParagraph(lines as int) {
    def out as list of Inline init [];
    def line as string init strings.replicate("x", 1000);
    for (def i in 0..$lines) {
        $out[] = text($line);
        $out[] = lineBreak();
    }
    return $out;
}

func testDxFoldCodeIsLinear() {
    def folded as list of Inline init dxFoldCode([
        text("a"),
        tab(),
        text("b"),
        lineBreak(),
        noteRef(0),
        text("c")
    ]);
    testing.assertEqual($folded, [text("a\tb\n"), noteRef(0), text("c")]);
    def small as list of Inline init codeParagraph(500);
    def large as list of Inline init codeParagraph(4000);
    def t0 as int init time.unixMilliseconds(time.now());
    dxFoldCode($small);
    def t1 as int init time.unixMilliseconds(time.now());
    def out as list of Inline init dxFoldCode($large);
    def t2 as int init time.unixMilliseconds(time.now());
    testing.assertEqual(len($out[0].text), 4000 * 1001);
    testing.assertTrue($t2 - $t1 < 24 * ($t1 - $t0) + 500);
}

/**
 * The fixture's styles with a hidden paragraph and character style.
 *
 * @return {string} the part
 */
func hidingStyles() {
    return strings.replace(
        DXT_STYLES,
        '</w:styles>',
        '<w:style w:type="paragraph" w:styleId="HidePara"><w:name w:val="Hide Para"/>' +
            '<w:rPr><w:vanish/></w:rPr></w:style>' +
            '<w:style w:type="paragraph" w:styleId="HideSub"><w:name w:val="Hide Sub"/>' +
            '<w:basedOn w:val="HidePara"/></w:style>' +
            '<w:style w:type="character" w:styleId="HideChar"><w:name w:val="Hide Char"/>' +
            '<w:rPr><w:vanish/></w:rPr></w:style></w:styles>');
}

/**
 * The plain text of a body read with `hidingStyles`.
 *
 * @param body {string} the content of `w:body`
 * @return {string} the text
 */
func hidingText(body as string) {
    def parts as map of string to string init dxtParts($body, dxtStyleRels());
    $parts["word/styles.xml"] = hidingStyles();
    $parts["word/numbering.xml"] = DXT_NUMBERING;
    return plainText(readDocx(dxtPack($parts, {})));
}

func testReadDocxDropsHiddenRuns() {
    def body as string init dxtP(
        "",
        dxtR("", "a") + dxtR("<w:vanish/>", "H") +
            dxtR('<w:vanish w:val="1"/>', "H") + dxtR('<w:vanish w:val="0"/>', "b") +
            dxtR('<w:rStyle w:val="HideChar"/>', "H") +
            dxtR('<w:rStyle w:val="HideChar"/><w:vanish w:val="false"/>', "c"));
    testing.assertEqual(hidingText($body), "abc");
}

func testReadDocxDropsHiddenParagraphs() {
    def body as string init dxtP('<w:pStyle w:val="HidePara"/>', dxtR("", "H")) +
        dxtP('<w:pStyle w:val="HideSub"/>', dxtR("", "H")) +
        dxtP('<w:rPr><w:vanish/></w:rPr>', dxtR("<w:vanish/>", "H")) +
        dxtP('<w:pageBreakBefore/><w:pStyle w:val="HidePara"/>', dxtR("", "H")) +
        dxtP('<w:pStyle w:val="HidePara"/>', dxtR('<w:vanish w:val="0"/>', "shown")) +
        dxtP('<w:rPr><w:vanish/></w:rPr>', dxtR("", "mark only"));
    testing.assertEqual(hidingText($body), "shown\nmark only");
}

func testReadDocxDropsHiddenPicturesAndNotes() {
    def rels as string init dxtRel("rF", "footnotes", "footnotes.xml");
    def ref as string init '<w:footnoteReference w:id="';
    def body as string init dxtP(
        "",
        '<w:r><w:rPr><w:vanish/></w:rPr>' + $ref + '1"/></w:r><w:r>' +
            $ref + '2"/></w:r>');
    def parts as map of string to string init dxtParts($body, $rels);
    $parts["word/footnotes.xml"] = '<w:footnotes' + DXT_NS + '><w:footnote w:id="1">' +
        dxtP("", dxtR("", "HIDDEN")) + '</w:footnote><w:footnote w:id="2">' +
        dxtP("", dxtR("", "shown")) + '</w:footnote></w:footnotes>';
    def d as Document init readDocx(dxtPack($parts, {}));
    testing.assertEqual(len($d.notes), 1);
    testing.assertEqual(inlinesText($d.notes[0].blocks[0].inlines), "shown");
    testing.assertEqual($d.blocks[0].inlines[0].note, 0);
}

func testReadDocxRefusesARepeatedOrMissingNoteId() {
    def rels as string init dxtRel("rF", "footnotes", "footnotes.xml") +
        dxtRel("rE", "endnotes", "endnotes.xml") + dxtRel("rC", "comments", "comments.xml");
    def note as string init dxtP("", dxtR("", "n"));
    for (def part in ["footnote", "endnote", "comment"]) {
        for (def ids in [[' w:id="2"', ' w:id="2"'], [' w:id="2"', ""]]) {
            def parts as map of string to string init dxtParts(dxtP("", dxtR("", "x")), $rels);
            for (def p in ["footnote", "endnote", "comment"]) {
                def inner as string init "<w:" + $p + ' w:id="7">' + $note + "</w:" + $p + ">";
                if ($p == $part) {
                    $inner = "";
                    for (def id in $ids) {
                        $inner = $inner + "<w:" + $p + $id + ">" + $note + "</w:" + $p + ">";
                    }
                }
                $parts["word/" + $p + "s.xml"] = "<w:" + $p + "s" + DXT_NS + ">" + $inner +
                    "</w:" + $p + "s>";
            }
            testing.assertThrowsArgs("readDocx", [dxtPack($parts, {})], "docs");
        }
    }
}

func testReadDocxTakesNamespacesDeclaredOnContainers() {
    def marked as string init '<w:p q:mark="1"><w:r><w:t>cell</w:t></w:r></w:p>';
    # on a cell, and again with another URI on a cell inside it
    def body as string init '<w:tbl><w:tr><w:tc xmlns:q="urn:q">' + $marked +
        '<w:tbl><w:tr><w:tc xmlns:q="urn:r" xmlns:s="urn:s"><w:p s:a="1" q:mark="1"/></w:tc>' +
        '</w:tr></w:tbl>' + $marked + '</w:tc><w:tc><w:p/></w:tc></w:tr></w:tbl>' +
        '<w:sdt xmlns:q="urn:q"><w:sdtContent>' + $marked + '</w:sdtContent></w:sdt>';
    testing.assertEqual(plainText(dxtRead($body)), "cell  cell\t\ncell");
    # past the container the prefix is unknown again; the whole part says so first
    testing.assertThrowsArgs("dxtRead", [$body + $marked], "docs");
}

func testReadDocxTakesNamespacesDeclaredOnANote() {
    def parts as map of string to string init dxtParts(
        dxtP("", '<w:r><w:footnoteReference w:id="1"/></w:r>'),
        dxtRel("rF", "footnotes", "footnotes.xml"));
    $parts["word/footnotes.xml"] = '<w:footnotes' + DXT_NS +
        '><w:footnote w:id="1" xmlns:q="urn:q"><w:p q:mark="1"><w:r><w:t>n</w:t></w:r></w:p>' +
        '</w:footnote></w:footnotes>';
    testing.assertEqual(len(readDocx(dxtPack($parts, {})).notes), 1);
}
