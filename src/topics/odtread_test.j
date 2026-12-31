# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the odtread topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j
#
# Fixtures are ODT packages assembled member by member from hand-written XML,
# the way other producers write them, not by writeOdt.

/** The namespace declarations of a fixture part. */
def const ODTT_NS as string init ' ' +
    'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"' +
    ' xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"' +
    ' xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"' +
    ' xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"' +
    ' xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"' +
    ' xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"' +
    ' xmlns:xlink="http://www.w3.org/1999/xlink"' +
    ' xmlns:dc="http://purl.org/dc/elements/1.1/"' +
    ' xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0"' +
    ' xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0"';

/**
 * A `content.xml` with automatic styles and a body.
 *
 * @param fonts {string} the font declarations, or `""`
 * @param auto {string} the automatic styles
 * @param body {string} the content of `office:text`
 * @return {string} the part
 */
func odttContent(fonts as string, auto as string, body as string) {
    return '<?xml version="1.0" encoding="UTF-8"?><office:document-content' + ODTT_NS +
        ' office:version="1.3"><office:font-face-decls>' + $fonts + '</office:font-face-decls>' +
        '<office:automatic-styles>' + $auto +
        '</office:automatic-styles><office:body><office:text>' + $body +
        '</office:text></office:body></office:document-content>';
}

/**
 * A `styles.xml` with named styles, automatic styles and master pages.
 *
 * @param named {string} the content of `office:styles`
 * @param auto {string} the content of `office:automatic-styles`
 * @param masters {string} the content of `office:master-styles`
 * @return {string} the part
 */
func odttStyles(named as string, auto as string, masters as string) {
    return '<?xml version="1.0" encoding="UTF-8"?><office:document-styles' + ODTT_NS +
        ' office:version="1.3"><office:styles>' + $named +
        '</office:styles><office:automatic-styles>' + $auto +
        '</office:automatic-styles><office:master-styles>' + $masters +
        '</office:master-styles></office:document-styles>';
}

/**
 * An ODT package: the stored `mimetype` first, then the manifest and parts.
 *
 * @param content {string} `content.xml`
 * @param styles {string} `styles.xml`, or `""` to leave it out
 * @param extra {map of string to bytes} further members
 * @return {bytes} the package
 */
func odttPack(content as string, styles as string, extra as map of string to bytes) {
    def entries as list of archive.Entry init [
        archive.Entry{
            name: "mimetype",
            data: encoding.encode("utf-8", "application/vnd.oasis.opendocument.text"),
            stored: true
        },
        archive.Entry{
            name: "META-INF/manifest.xml",
            data: encoding.encode(
                "utf-8",
                '<manifest:manifest ' +
                    'xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" ' +
                    'manifest:version="1.3"><manifest:file-entry manifest:full-path="/" ' +
                    'manifest:media-type="application/vnd.oasis.opendocument.text"/>' +
                    '</manifest:manifest>')
        },
        archive.Entry{name: "content.xml", data: encoding.encode("utf-8", $content)}
    ];
    if ($styles != "") {
        $entries[] = archive.Entry{name: "styles.xml", data: encoding.encode("utf-8", $styles)};
    }
    for (def name in $extra) {
        $entries[] = archive.Entry{name: $name, data: $extra[$name]};
    }
    return archive.pack("zip", $entries);
}

/**
 * Read a body with automatic styles and no `styles.xml`.
 *
 * @param auto {string} the automatic styles
 * @param body {string} the content of `office:text`
 * @return {Document} the document read
 */
func odttRead(auto as string, body as string) {
    return readOdt(odttPack(odttContent("", $auto, $body), "", {}));
}

/**
 * A run style with the given flags set, for comparisons.
 *
 * @param flags {list of string} `"bold"`, `"italic"`, `"underline"`, `"strike"`,
 *   `"code"`, `"superscript"`, `"subscript"`, `"highlight"`
 * @return {RunStyle} the style
 */
func odttStyle(flags as list of string) {
    def s as RunStyle init plain();
    for (def f in $flags) {
        if ($f == "bold") {
            $s.bold = true;
        } elseif ($f == "italic") {
            $s.italic = true;
        } elseif ($f == "underline") {
            $s.underline = true;
        } elseif ($f == "strike") {
            $s.strike = true;
        } elseif ($f == "code") {
            $s.code = true;
        } elseif ($f == "superscript") {
            $s.superscript = true;
        } elseif ($f == "subscript") {
            $s.subscript = true;
        } elseif ($f == "highlight") {
            $s.highlight = true;
        }
    }
    return $s;
}

func testReadOdtWalksMixedContentInOrder() {
    def auto as string init '<style:style style:name="T1" style:family="text">' +
        '<style:text-properties fo:font-weight="bold"/></style:style>' +
        '<style:style style:name="T2" style:family="text">' +
        '<style:text-properties fo:font-style="italic"/></style:style>';
    def d as Document init odttRead(
        $auto,
        '<text:p>a<text:span text:style-name="T1">B<text:span text:style-name="T2">c</text:span>' +
            '</text:span>d</text:p>');
    def xs as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual(len($xs), 4);
    testing.assertEqual([$xs[0].text, $xs[1].text, $xs[2].text, $xs[3].text], ["a", "B", "c", "d"]);
    testing.assertEqual($xs[0].style, plain());
    testing.assertEqual($xs[1].style, odttStyle(["bold"]));
    testing.assertEqual($xs[2].style, odttStyle(["bold", "italic"]));
    testing.assertEqual($xs[3].style, plain());
}

func testReadOdtCollapsesWhiteSpaceAsOdfDoes() {
    def auto as string init '<style:style style:name="T1" style:family="text">' +
        '<style:text-properties fo:font-weight="bold"/></style:style>';
    def d as Document init odttRead(
        $auto,
        "<text:p>\n  lead  and\n\tmore<text:s text:c=\"3\"/>x<text:tab/>y<text:line-break/>" +
            "z &amp; &#233;</text:p>" +
            '<text:p>a <text:span text:style-name="T1"> b</text:span><text:s/></text:p>');
    def xs as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual(len($xs), 5);
    testing.assertEqual($xs[0].text, "lead and more   x");
    testing.assertEqual($xs[1].kind, "tab");
    testing.assertEqual($xs[2].text, "y");
    testing.assertEqual($xs[3].kind, "break");
    testing.assertEqual($xs[4].text, "z & é");
    # the space opening the span follows one already written, so it collapses
    def ys as list of Inline init $d.blocks[1].inlines;
    testing.assertEqual(len($ys), 3);
    testing.assertEqual($ys[0].text, "a ");
    testing.assertEqual($ys[1].text, "b");
    testing.assertEqual($ys[1].style.bold, true);
    testing.assertEqual($ys[2].text, " ");
}

func testReadOdtResolvesRunFormatting() {
    def fonts as string init "<style:font-face style:name=\"Courier New\" " +
        "svg:font-family=\"'Courier New'\" style:font-pitch=\"fixed\"/>" +
        "<style:font-face style:name=\"Lib Serif\" svg:font-family=\"'Liberation Serif'\" " +
        "style:font-family-generic=\"roman\"/>";
    def auto as string init '<style:style style:name="T1" style:family="text">' +
        '<style:text-properties style:text-underline-style="solid" ' +
        'style:text-line-through-style="solid" fo:color="#c00000" fo:font-size="10.5pt" ' +
        'fo:background-color="#ffff00"/></style:style>' +
        '<style:style style:name="T2" style:family="text">' +
        '<style:text-properties style:text-position="super 58%"/></style:style>' +
        '<style:style style:name="T3" style:family="text">' +
        '<style:text-properties style:text-position="-33% 58%"/></style:style>' +
        '<style:style style:name="T4" style:family="text">' +
        '<style:text-properties style:font-name="Courier New"/></style:style>' +
        '<style:style style:name="T5" style:family="text" style:parent-style-name="Emphasis">' +
        '<style:text-properties style:font-name="Lib Serif"/></style:style>' +
        '<style:style style:name="T6" style:family="text">' +
        '<style:text-properties fo:font-weight="normal" style:text-underline-style="none"/>' +
        '</style:style>';
    def named as string init '<style:style style:name="Emphasis" style:family="text">' +
        '<style:text-properties fo:font-style="italic" fo:font-weight="700"/></style:style>';
    def body as string init '<text:p><text:span text:style-name="T1">a</text:span>' +
        '<text:span text:style-name="T2">b</text:span>' +
        '<text:span text:style-name="T3">c</text:span><text:span text:style-name="T4">' +
        'd</text:span>' +
        '<text:span text:style-name="T5">e<text:span text:style-name="T6">f</text:span>' +
        '</text:span></text:p>';
    def d as Document init readOdt(odttPack(
        odttContent($fonts, $auto, $body),
        odttStyles($named, "", ""),
        {}));
    def xs as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual(len($xs), 6);
    def a as RunStyle init odttStyle(["underline", "strike", "highlight"]);
    $a.color = "C00000";
    $a.size = 21;
    testing.assertEqual($xs[0].style, $a);
    testing.assertEqual($xs[1].style, odttStyle(["superscript"]));
    testing.assertEqual($xs[2].style, odttStyle(["subscript"]));
    def d4 as RunStyle init odttStyle(["code"]);
    $d4.font = "Courier New";
    testing.assertEqual($xs[3].style, $d4);
    def e as RunStyle init odttStyle(["bold", "italic"]);
    $e.font = "Liberation Serif";
    testing.assertEqual($xs[4].style, $e);
    # a nested span overrides what it inherits
    def f as RunStyle init odttStyle(["italic"]);
    $f.font = "Liberation Serif";
    testing.assertEqual($xs[5].style, $f);
}

func testReadOdtParagraphRolesAndDirectFormatting() {
    def named as string init '<style:style style:name="Standard" style:family="paragraph"/>' +
        '<style:style style:name="Heading" style:family="paragraph" ' +
        'style:parent-style-name="Standard"><style:text-properties fo:font-weight="bold"/>' +
        '</style:style>' +
        '<style:style style:name="Heading_20_2" style:display-name="Heading 2" ' +
        'style:family="paragraph" style:parent-style-name="Heading"/>' +
        '<style:style style:name="Title" style:family="paragraph" ' +
        'style:parent-style-name="Heading"><style:paragraph-properties fo:text-align="center"/>' +
        '</style:style>' +
        '<style:style style:name="Quotations" style:family="paragraph" ' +
        'style:parent-style-name="Standard"/>' +
        '<style:style style:name="Preformatted_20_Text" style:family="paragraph" ' +
        'style:parent-style-name="Standard"/>' +
        '<style:style style:name="Caption" style:family="paragraph" ' +
        'style:parent-style-name="Standard"/>' +
        '<style:style style:name="Figure" style:family="paragraph" ' +
        'style:parent-style-name="Caption"/>' +
        '<style:style style:name="List_20_Heading" style:family="paragraph"/>' +
        '<style:style style:name="Mein_20_Absatz" style:display-name="List Contents" ' +
        'style:family="paragraph"/>' +
        '<style:style style:name="Horizontal_20_Line" style:family="paragraph"/>' +
        '<style:style style:name="Subtitle" style:family="paragraph"/>' +
        '<style:style style:name="Centered" style:family="paragraph" ' +
        'style:parent-style-name="Standard"><style:paragraph-properties fo:text-align="end"/>' +
        '</style:style>';
    def auto as string init '<style:style style:name="P1" style:family="paragraph" ' +
        'style:parent-style-name="Heading_20_2">' +
        '<style:paragraph-properties fo:text-align="center"/></style:style>' +
        '<style:style style:name="P2" style:family="paragraph" ' +
        'style:parent-style-name="Standard"><style:paragraph-properties fo:text-align="justify"/>' +
        '<style:text-properties fo:font-weight="bold"/></style:style>';
    def body as string init '<text:h text:style-name="P1" text:outline-level="3">H</text:h>' +
        '<text:p text:style-name="Heading_20_2">h2</text:p>' +
        '<text:h text:style-name="Title" text:outline-level="1">T</text:h>' +
        '<text:p text:style-name="Subtitle">S</text:p>' +
        '<text:p text:style-name="Quotations">q</text:p>' +
        '<text:p text:style-name="Preformatted_20_Text">code</text:p>' +
        '<text:p text:style-name="Figure">fig</text:p>' +
        '<text:p text:style-name="List_20_Heading">term</text:p>' +
        '<text:p text:style-name="Mein_20_Absatz">def</text:p>' +
        '<text:p text:style-name="Horizontal_20_Line"/>' +
        '<text:p text:style-name="P2">bold body</text:p>' +
        '<text:p text:style-name="Centered">right</text:p>' +
        '<text:p text:style-name="Unknown">plain</text:p>';
    def d as Document init readOdt(odttPack(
        odttContent("", $auto, $body),
        odttStyles($named, "", ""),
        {}));
    def roles as list of string init [];
    for (def b in $d.blocks) {
        $roles[] = $b.style + convert.toString($b.level) + "/" + $b.align;
    }
    testing.assertEqual(
        $roles,
        [
            "heading3/center",
            "heading2/",
            "title0/",
            "subtitle0/",
            "quote0/",
            "code0/",
            "caption0/",
            "term0/",
            "definition0/",
            "rule0/",
            "0/justify",
            "0/right",
            "0/"
        ]);
    # a named role's own formatting is not run formatting; direct formatting is
    testing.assertEqual($d.blocks[0].inlines[0].style, plain());
    testing.assertEqual($d.blocks[10].inlines[0].style, odttStyle(["bold"]));
}

func testReadOdtPageBreaksFromParagraphStyles() {
    def auto as string init '<style:style style:name="PB" style:family="paragraph">' +
        '<style:paragraph-properties fo:break-before="page"/></style:style>' +
        '<style:style style:name="PA" style:family="paragraph">' +
        '<style:paragraph-properties fo:break-after="page"/></style:style>';
    def d as Document init odttRead(
        $auto,
        '<text:p>one</text:p><text:p text:style-name="PB"/><text:p text:style-name="PA">' +
            'two</text:p>' +
            '<text:p text:style-name="PB">three</text:p>');
    def kinds as list of string init [];
    for (def b in $d.blocks) {
        $kinds[] = $b.kind;
    }
    testing.assertEqual(
        $kinds,
        ["paragraph", "pagebreak", "paragraph", "pagebreak", "pagebreak", "paragraph"]);
    testing.assertEqual(plainText($d), "one\ntwo\nthree");
}

func testReadOdtListsNestingFormatsAndContinuation() {
    def auto as string init '<text:list-style style:name="L1">' +
        '<text:list-level-style-number text:level="1" style:num-format="a" text:start-value="4"/>' +
        '<text:list-level-style-number text:level="2" style:num-format="1"/></text:list-style>' +
        '<text:list-style style:name="L2"><text:list-level-style-bullet text:level="1" ' +
        'text:bullet-char="•"/></text:list-style>' +
        '<text:list-style style:name="L3"><text:list-level-style-number text:level="1" ' +
        'style:num-format="I"/></text:list-style>';
    def body as string init '<text:list text:style-name="L1"><text:list-item><text:p>a</text:p>' +
        '<text:list><text:list-item><text:p>a1</text:p></text:list-item></text:list>' +
        '</text:list-item>' +
        '<text:list-header><text:p>hdr</text:p></text:list-header></text:list>' +
        '<text:p>between</text:p>' +
        '<text:list text:style-name="L1" text:continue-numbering="true"><text:list-item><text:p>' +
        'b</text:p></text:list-item></text:list>' +
        '<text:list text:style-name="L2" xml:id="list9"><text:list-item><text:p>c</text:p>' +
        '</text:list-item></text:list>' +
        '<text:list text:style-name="L1"><text:list-item><text:p>d</text:p></text:list-item>' +
        '</text:list>' +
        '<text:list text:style-name="L2" text:continue-list="list9"><text:list-item>' +
        '<text:h text:outline-level="2">e</text:h></text:list-item></text:list>' +
        '<text:list text:style-name="L3"><text:list-item><text:list><text:list-item><text:p>' +
        'deep</text:p></text:list-item></text:list></text:list-item></text:list>' +
        '<text:list><text:list-item><text:p>nostyle</text:p></text:list-item></text:list>';
    def d as Document init odttRead($auto, $body);
    def got as list of string init [];
    for (def b in $d.blocks) {
        $got[] = inlinesText($b.inlines) + ":" + convert.toString($b.listId) + "/" +
            convert.toString($b.listLevel);
    }
    testing.assertEqual(
        $got,
        [
            "a:1/0",
            "a1:1/1",
            "hdr:1/0",
            "between:0/0",
            "b:1/0",
            "c:2/0",
            "d:3/0",
            "e:2/0",
            "deep:4/1",
            "nostyle:5/0"
        ]);
    testing.assertEqual($d.blocks[7].style, "heading");
    testing.assertEqual(
        $d.lists,
        [
            numbering("lowerLetter", 4),
            bullets(),
            numbering("lowerLetter", 4),
            numbering("upperRoman", 1),
            bullets()
        ]);
}

func testReadOdtTablesWithHeaderSpansAndNesting() {
    def cellOf as string init '<table:table-cell office:value-type="string"><text:p>';
    def body as string init '<table:table table:name="T">' +
        '<table:table-column table:number-columns-repeated="3"/>' +
        '<table:table-header-rows><table:table-row>' + $cellOf + 'A</text:p></table:table-cell>' +
        $cellOf + 'B</text:p></table:table-cell>' +
        $cellOf + 'C</text:p></table:table-cell></table:table-row></table:table-header-rows>' +
        '<table:table-row><table:table-cell table:number-columns-spanned="2"><text:p>' +
        'wide</text:p></table:table-cell><table:covered-table-cell/>' +
        '<table:table-cell table:number-rows-spanned="2"><text:p>tall</text:p></table:table-cell>' +
        '</table:table-row>' +
        '<table:table-rows><table:table-row><table:table-cell table:number-columns-repeated="2">' +
        '<text:p>r</text:p></table:table-cell>' +
        '<table:covered-table-cell/></table:table-row></table:table-rows>' +
        '<table:table-row><table:table-cell table:number-columns-spanned="3"><table:table>' +
        '<table:table-row>' +
        $cellOf +
        'inner</text:p></table:table-cell></table:table-row></table:table></table:table-cell>' +
        '<table:covered-table-cell table:number-columns-repeated="2"/></table:table-row>' +
        '</table:table>';
    def d as Document init odttRead("", $body);
    testing.assertEqual(len($d.blocks), 1);
    def t as Block init $d.blocks[0];
    testing.assertEqual($t.kind, "table");
    testing.assertEqual($t.headerRows, 1);
    testing.assertEqual(len($t.rows), 4);
    testing.assertEqual(len($t.rows[0].cells), 3);
    testing.assertEqual([$t.rows[1].cells[0].colspan, $t.rows[1].cells[0].rowspan], [2, 1]);
    testing.assertEqual([$t.rows[1].cells[1].colspan, $t.rows[1].cells[1].rowspan], [1, 2]);
    testing.assertEqual(len($t.rows[2].cells), 2);
    testing.assertEqual(plainText($d), "A\tB\tC\nwide\ttall\nr\tr\ninner");
    def inner as Block init $t.rows[3].cells[0].blocks[0];
    testing.assertEqual($inner.kind, "table");
    testing.assertEqual($t.rows[3].cells[0].colspan, 3);
}

func testReadOdtNotesAndComments() {
    def body as string init '<text:p>Claim<text:note text:id="ftn1" text:note-class="footnote">' +
        '<text:note-citation>1</text:note-citation>' +
        '<text:note-body><text:p>Source one.</text:p><text:p>More.</text:p></text:note-body>' +
        '</text:note> and' +
        '<text:note text:id="edn1" text:note-class="endnote"><text:note-citation>' +
        'i</text:note-citation><text:note-body><text:p>End.</text:p></text:note-body></text:note>' +
        '<office:annotation office:name="c1"><dc:creator>Ada</dc:creator><dc:date>' +
        '2026-12-01T10:00:00</dc:date>' +
        '<text:p>First</text:p><text:p>second</text:p></office:annotation>' +
        'marked<office:annotation-end office:name="c1"/> text.</text:p>';
    def d as Document init odttRead("", $body);
    def xs as list of Inline init $d.blocks[0].inlines;
    def kinds as list of string init [];
    for (def x in $xs) {
        $kinds[] = $x.kind;
    }
    testing.assertEqual($kinds, ["text", "note", "text", "note", "comment", "text"]);
    testing.assertEqual([$xs[1].note, $xs[3].note, $xs[4].note], [0, 1, 0]);
    testing.assertEqual($xs[2].text, " and");
    testing.assertEqual($xs[5].text, "marked text.");
    testing.assertEqual(len($d.notes), 2);
    testing.assertEqual(
        plainText(Document{
            blocks: $d.notes[0].blocks,
            lists: [],
            notes: [],
            media: [],
            header: [],
            footer: [],
            comments: [],
            meta: emptyMeta(),
            page: a4(),
            fonts: fonts("", "", "")
        }),
        "Source one.\nMore.");
    testing.assertEqual(
        $d.comments,
        [Comment{author: "Ada", date: "2026-12-01T10:00:00", text: "First\nsecond"}]);
}

func testReadOdtTrackedChanges() {
    def body as string init '<text:tracked-changes>' +
        '<text:changed-region text:id="ct1"><text:insertion><office:change-info><dc:creator>' +
        'A</dc:creator></office:change-info></text:insertion></text:changed-region>' +
        '<text:changed-region text:id="ct2"><text:deletion><office:change-info><dc:creator>' +
        'A</dc:creator></office:change-info>' +
        '<text:p>gone  text</text:p><text:p>and more</text:p></text:deletion>' +
        '</text:changed-region>' +
        '<text:changed-region text:id="ct3"><text:format-change><office:change-info/>' +
        '</text:format-change></text:changed-region>' +
        '<text:changed-region text:id="ct4"><text:insertion><office:change-info/>' +
        '</text:insertion></text:changed-region>' +
        '</text:tracked-changes>' +
        '<text:p>keep <text:change-start text:change-id="ct1"/>' +
        'new<text:change-end text:change-id="ct1"/> old<text:change text:change-id="ct2"/>' +
        '<text:change-start text:change-id="ct3"/>fmt<text:change-end text:change-id="ct3"/>' +
        '</text:p>' +
        '<text:p><text:change-start text:change-id="ct4"/>across</text:p><text:p>' +
        'paras<text:change-end text:change-id="ct4"/> after</text:p>';
    def d as Document init odttRead("", $body);
    def xs as list of Inline init $d.blocks[0].inlines;
    def got as list of string init [];
    for (def x in $xs) {
        $got[] = $x.text + "|" + $x.change;
    }
    testing.assertEqual(
        $got,
        ["keep |", "new|insert", " old|", "gone text\nand more|delete", "fmt|"]);
    testing.assertEqual($d.blocks[1].inlines[0].change, "insert");
    testing.assertEqual($d.blocks[2].inlines[0].text, "paras");
    testing.assertEqual($d.blocks[2].inlines[0].change, "insert");
    testing.assertEqual($d.blocks[2].inlines[1].change, "");
    testing.assertEqual(plainText($d), "keep new oldfmt\nacross\nparas after");
}

func testReadOdtPictures() {
    def png as bytes init images.encode("png", images.create(4, 3));
    def body as string init '<text:p><draw:frame draw:name="i1" text:anchor-type="as-char" ' +
        'svg:width="2.54cm" svg:height="1in">' +
        '<draw:image xlink:href="Pictures/a.png" xlink:type="simple"/><svg:title>Logo</svg:title>' +
        '</draw:frame>' +
        '<draw:a xlink:type="simple" xlink:href="https://example.org/">' +
        '<draw:frame text:anchor-type="as-char">' +
        '<draw:image xlink:href="Pictures/a.png"/><svg:desc>Again</svg:desc></draw:frame>' +
        '</draw:a>' +
        '<draw:frame svg:width="1cm" svg:height="1cm"><draw:image xlink:href="Pictures/b.svg"/>' +
        '</draw:frame>' +
        '<draw:frame svg:width="1cm" svg:height="1cm"><draw:image xlink:href="Other/a.png"/>' +
        '</draw:frame></text:p>';
    def d as Document init readOdt(odttPack(
        odttContent("", "", $body),
        "",
        {
            "Pictures/a.png": $png,
            "Pictures/b.svg": encoding.encode("utf-8", "<svg/>"),
            "Other/a.png": $png
        }));
    testing.assertEqual(len($d.media), 2);
    testing.assertEqual(
        $d.media[0],
        Media{name: "a.png", contentType: "image/png", data: $png, width: 96, height: 96});
    # a second picture with the same file name gets a name of its own
    testing.assertEqual($d.media[1].name, "2-a.png");
    def xs as list of Inline init $d.blocks[0].inlines;
    testing.assertEqual(len($xs), 3);
    testing.assertEqual(
        [$xs[0].kind, $xs[0].media, $xs[0].text, $xs[0].link],
        ["image", "a.png", "Logo", ""]);
    testing.assertEqual(
        [$xs[1].media, $xs[1].text, $xs[1].link],
        ["a.png", "Again", "https://example.org/"]);
    testing.assertEqual($xs[2].media, "2-a.png");
    testing.assertThrowsArgs("readOdt", [odttPack(odttContent("", "", $body), "", {})], ERROR_KIND);
}

func testReadOdtHeaderFooterPageAndMeta() {
    def named as string init '<style:style style:name="Header" style:family="paragraph"/>';
    def auto as string init '<style:page-layout style:name="pm1">' +
        '<style:page-layout-properties fo:page-width="8.5in" fo:page-height="279.4mm"' +
        ' fo:margin-top="2cm" fo:margin-bottom="72pt" fo:margin-left="1in" ' +
        'fo:margin-right="0.5in"/></style:page-layout>' +
        '<style:style style:name="MP1" style:family="paragraph" style:parent-style-name="Header">' +
        '<style:paragraph-properties fo:text-align="center"/></style:style>';
    def masters as string init '<style:master-page style:name="Other" ' +
        'style:page-layout-name="none"><style:header><text:p>wrong</text:p></style:header>' +
        '</style:master-page>' +
        '<style:master-page style:name="Standard" style:page-layout-name="pm1"><style:header>' +
        '<text:p text:style-name="MP1">Top</text:p>' +
        '<text:list text:style-name="LH"><text:list-item><text:p>item</text:p></text:list-item>' +
        '</text:list></style:header>' +
        '<style:header-left style:display="false"><text:p>left</text:p></style:header-left>' +
        '<style:footer><text:p>Page <text:page-number text:select-page="current">' +
        '3</text:page-number></text:p></style:footer></style:master-page>';
    def meta as string init '<?xml version="1.0" encoding="UTF-8"?><office:document-meta' +
        ODTT_NS + ' office:version="1.3"><office:meta>' +
        '<meta:generator>x</meta:generator><dc:title>The title</dc:title><dc:subject>' +
        'Subj</dc:subject><dc:description>Desc</dc:description>' +
        '<meta:keyword>one</meta:keyword><meta:keyword>two</meta:keyword><meta:initial-creator>' +
        'Ada</meta:initial-creator><dc:creator>Bob</dc:creator>' +
        '<meta:creation-date>2026-01-02T03:04:05</meta:creation-date><dc:date>' +
        '2026-02-03T04:05:06</dc:date><dc:language>de-AT</dc:language>' +
        '</office:meta></office:document-meta>';
    def d as Document init readOdt(odttPack(
        odttContent("", "", "<text:p>body</text:p>"),
        odttStyles($named, $auto, $masters),
        {"meta.xml": encoding.encode("utf-8", $meta)}));
    testing.assertEqual(
        $d.page,
        Page{
            width: 12240,
            height: 15840,
            marginTop: 1134,
            marginBottom: 1440,
            marginLeft: 1440,
            marginRight: 720
        });
    testing.assertEqual(len($d.header), 2);
    testing.assertEqual($d.header[0].align, "center");
    testing.assertEqual($d.header[1].listId, 1);
    testing.assertEqual($d.lists, [bullets()]);
    testing.assertEqual(
        plainText(Document{
            blocks: $d.footer,
            lists: [],
            notes: [],
            media: [],
            header: [],
            footer: [],
            comments: [],
            meta: emptyMeta(),
            page: a4(),
            fonts: fonts("", "", "")
        }),
        "Page 3");
    testing.assertEqual(
        $d.meta,
        Meta{
            title: "The title",
            subject: "Subj",
            author: "Ada",
            keywords: "one, two",
            description: "Desc",
            language: "de-AT",
            created: "2026-01-02T03:04:05",
            modified: "2026-02-03T04:05:06"
        });
}

func testReadOdtUnwrapsSectionsAndSkipsMarkers() {
    def body as string init '<text:sequence-decls>' +
        '<text:sequence-decl text:display-outline-level="0" text:name="Table"/>' +
        '</text:sequence-decls>' +
        '<text:section text:name="S1"><text:p>in<text:bookmark text:name="b"/>' +
        ' section<text:soft-page-break/></text:p>' +
        '<text:section text:name="S2"><text:p>deeper <text:bookmark-start text:name="x"/>' +
        'still<text:bookmark-end text:name="x"/></text:p></text:section></text:section>' +
        '<text:soft-page-break/><text:p>after <text:a xlink:type="simple" xlink:href="#b">' +
        'jump</text:a><!-- note --></text:p>' +
        '<text:table-of-content><text:table-of-content-source/><text:index-body>' +
        '<text:index-title><text:p>Contents</text:p></text:index-title>' +
        '<text:p>entry</text:p></text:index-body></text:table-of-content>';
    def d as Document init odttRead("", $body);
    testing.assertEqual(plainText($d), "in section\ndeeper still\nafter jump");
    testing.assertEqual($d.blocks[2].inlines[1].link, "#b");
    testing.assertEqual($d.blocks[3].kind, "toc");
    testing.assertEqual($d.blocks[3].level, 3);
    testing.assertEqual(inlinesText($d.blocks[3].inlines), "Contents");
}

func testReadOdtContentsInASectionStaysItsText() {
    def body as string init '<text:section text:name="S"><text:table-of-content>' +
        '<text:table-of-content-source text:outline-level="2"/><text:index-body>' +
        '<text:p>entry</text:p></text:index-body></text:table-of-content></text:section>';
    def d as Document init odttRead("", $body);
    testing.assertEqual(plainText($d), "entry");
}

func testReadOdtRefusesWhatIsNotAnOdt() {
    def content as string init odttContent("", "", "<text:p>x</text:p>");
    testing.assertThrowsArgs("readOdt", [encoding.encode("utf-8", "plain text")], ERROR_KIND);
    testing.assertThrowsArgs("readOdt", [encoding.encode("utf-8", $content)], ERROR_KIND);
    def wrongType as bytes init archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", "application/vnd.oasis.opendocument.spreadsheet"),
                stored: true
            },
            archive.Entry{name: "content.xml", data: encoding.encode("utf-8", $content)}
        ]);
    testing.assertThrowsArgs("readOdt", [$wrongType], ERROR_KIND);
    def noType as bytes init archive.pack(
        "zip",
        [archive.Entry{name: "content.xml", data: encoding.encode("utf-8", $content)}]);
    testing.assertThrowsArgs("readOdt", [$noType], ERROR_KIND);
    def noContent as bytes init archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", "application/vnd.oasis.opendocument.text"),
                stored: true
            }
        ]);
    testing.assertThrowsArgs("readOdt", [$noContent], ERROR_KIND);
}

func testReadOdtRefusesMalformedContent() {
    def bad as list of string init [
        odttContent("", "", "<text:p>unclosed <text:span>x</text:p>"),
        odttContent("", "", "<text:p>a &nbsp; b</text:p>"),
        odttContent("", "", '<text:p>a<text:s text:c="x"/></text:p>'),
        odttContent("", "", '<text:h text:outline-level="0">h</text:h>'),
        odttContent(
            "",
            "",
            '<table:table><table:table-row><table:table-cell table:number-columns-spanned="0">' +
                '<text:p/></table:table-cell></table:table-row></table:table>'),
        odttContent(
            "",
            '<style:style style:name="P1" style:family="paragraph">' +
                '<style:paragraph-properties fo:text-align="middle"/></style:style>',
            "<text:p/>"),
        '<office:document-content ' +
            'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" ' +
            'xmlns:t="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><office:body><office:text>' +
            '<t:p>' +
            'x</t:p></office:text></office:body></office:document-content>',
        '<office:document-styles' + ODTT_NS + '/>',
        odttContent("", "", "") + "x",
        '<office:document-content' + ODTT_NS +
            '><office:body><office:spreadsheet/></office:body></office:document-content>'
    ];
    for (def content in $bad) {
        testing.assertThrowsArgs("readOdt", [odttPack($content, "", {})], ERROR_KIND);
    }
    def badStyles as string init odttStyles(
        "",
        '<style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="wide"/>' +
            '</style:page-layout>',
        '<style:master-page style:name="Standard" style:page-layout-name="pm1"/>');
    testing.assertThrowsArgs(
        "readOdt",
        [odttPack(odttContent("", "", "<text:p/>"), $badStyles, {})],
        ERROR_KIND);
}

func testReadOdtCapsAreLimits() {
    def deepSpans as string init "<text:p>" + strings.replicate("<text:span>", MAX_NESTING + 5) +
        "x" +
        strings.replicate("</text:span>", MAX_NESTING + 5) + "</text:p>";
    testing.assertThrowsArgs(
        "readOdt",
        [odttPack(odttContent("", "", $deepSpans), "", {})],
        "limit");
    def deepSections as string init strings.replicate("<text:section>", MAX_NESTING + 5) +
        "<text:p>x</text:p>" +
        strings.replicate("</text:section>", MAX_NESTING + 5);
    testing.assertThrowsArgs(
        "readOdt",
        [odttPack(odttContent("", "", $deepSections), "", {})],
        "limit");
    def spaces as string init '<text:p>a<text:s text:c="' + convert.toString(ODT_MAX_SPACES + 1) +
        '"/></text:p>';
    testing.assertThrowsArgs("readOdt", [odttPack(odttContent("", "", $spaces), "", {})], "limit");
    def cycle as string init '<style:style style:name="A" style:family="paragraph" ' +
        'style:parent-style-name="B"/>' +
        '<style:style style:name="B" style:family="paragraph" style:parent-style-name="A"/>';
    testing.assertThrowsArgs(
        "readOdt",
        [odttPack(odttContent("", $cycle, "<text:p/>"), "", {})],
        "limit");
    def wideRow as string init '<table:table><table:table-row>' +
        '<table:table-cell table:number-columns-repeated="' +
        convert.toString(ODT_MAX_CELLS + 1) +
        '"><text:p/></table:table-cell></table:table-row></table:table>';
    testing.assertThrowsArgs("readOdt", [odttPack(odttContent("", "", $wideRow), "", {})], "limit");
}

func testReadOdtLengths() {
    testing.assertEqual(odtLengthUm("2.54cm"), 25400);
    testing.assertEqual(odtLengthUm("1in"), 25400);
    testing.assertEqual(odtLengthUm("72pt"), 25400);
    testing.assertEqual(odtLengthUm("6pc"), 25400);
    testing.assertEqual(odtLengthUm("96px"), 25400);
    testing.assertEqual(odtLengthUm(".5mm"), 500);
    testing.assertEqual(odtUmTwips(25400), 1440);
    testing.assertEqual(odtUmPx(25400), 96);
    testing.assertThrowsArgs("odtLengthUm", ["12"], ERROR_KIND);
    testing.assertThrowsArgs("odtLengthUm", ["1.2.3cm"], ERROR_KIND);
    testing.assertThrowsArgs("odtLengthUm", ["10%"], ERROR_KIND);
}

func testReadOdtRoundTripsWhatItWrites() {
    def d as Document init newDocument();
    $d.meta = Meta{
        title: "Round",
        subject: "trip",
        author: "Ada",
        keywords: "a, b",
        description: "all of it",
        language: "en-GB",
        created: "2026-12-01T00:00:00Z",
        modified: "2026-12-02T00:00:00Z"
    };
    $d.page = letter();
    $d.page.width = 15840;
    $d.page.height = 12240;
    $d.blocks[] = styledParagraph("title", [text("The title")]);
    $d.blocks[] = styledParagraph("subtitle", [text("sub")]);
    $d.blocks[] = heading(2, [text("Head")]);
    def rs as RunStyle init odttStyle(["bold", "italic", "underline", "strike", "highlight"]);
    $rs.color = "1F4E79";
    $rs.size = 21;
    $rs.font = "DejaVu Serif";
    def sup as RunStyle init odttStyle(["superscript"]);
    def code as RunStyle init odttStyle(["code"]);
    def lead as Block init paragraph([
        text("  two  spaces "),
        styled("styled", $rs),
        styled("2", $sup),
        tab(),
        styled("x = 1", $code),
        lineBreak(),
        link("a link", "https://example.org/?q=1&r=2")
    ]);
    $lead.align = "justify";
    $d.blocks[] = $lead;
    for (def role in ["quote", "code", "caption", "term", "definition", "rule"]) {
        $d.blocks[] = styledParagraph($role, [text($role)]);
    }
    # a code block keeps its line ends, tabs and indentation in the text
    $d.blocks[] = styledParagraph("code", [text("  if x:\n\treturn  1")]);
    $d = addList($d, numbering("upperLetter", 3));
    $d = addList($d, bullets());
    $d.blocks[] = listItem(1, 0, [text("one")]);
    $d.blocks[] = listItem(1, 1, [text("one.one")]);
    $d.blocks[] = listItem(1, 3, [text("deep")]);
    $d.blocks[] = listItem(2, 0, [text("other")]);
    $d.blocks[] = listItem(1, 0, [text("two")]);
    $d.blocks[] = pageBreak();
    $d = addNote($d, [paragraph([text("A note.")])]);
    $d = addMedia($d, "pic.png", images.encode("png", images.create(8, 4)), 16, 0);
    $d.blocks[] = paragraph([
        text("Claim"),
        noteRef(0),
        text(" and "),
        image("pic.png", "A picture")
    ]);
    def t as Block init textTable([["H1", "H2", "H3"], ["a", "b", "c"], ["d", "e", "f"]], 1);
    $t.rows[1].cells = [cell([paragraph([text("ab")])]), $t.rows[1].cells[2]];
    $t.rows[1].cells[0].colspan = 2;
    $t.rows[1].cells[1].rowspan = 2;
    $t.rows[2].cells = [$t.rows[2].cells[0], $t.rows[2].cells[1]];
    $t.rows[2].cells[1].blocks[] = textTable([["in"]], 0);
    $t.rows[2].cells[1].blocks[] = paragraph([text("after")]);
    $d.blocks[] = $t;
    $d.header = [paragraph([text("Header")])];
    def foot as Block init paragraph([text("Footer")]);
    $foot.align = "right";
    $d.footer = [$foot];
    def back as Document init readOdt(writeOdt($d));
    testing.assertEqual($back.meta, $d.meta);
    testing.assertEqual($back.page, $d.page);
    testing.assertEqual($back.lists, $d.lists);
    testing.assertEqual($back.notes, $d.notes);
    testing.assertEqual($back.media, $d.media);
    testing.assertEqual($back.header, $d.header);
    testing.assertEqual($back.footer, $d.footer);
    testing.assertEqual(len($back.blocks), len($d.blocks));
    for (def i in 0..len($d.blocks)) {
        testing.assertEqual($back.blocks[$i], $d.blocks[$i]);
    }
}

/**
 * The kind reading a body throws, or `""` when it reads.
 *
 * @param auto {string} the automatic styles
 * @param body {string} the content of `office:text`
 * @return {string} the error kind, or `""`
 */
func odttKind(auto as string, body as string) {
    try {
        odttRead($auto, $body);
    } catch (e) {
        return $e.kind;
    }
    return "";
}

# B1: malformed content is refused, not read up to the damage.
func testReadOdtRefusesTruncatedAndStrayMarkup() {
    testing.assertEqual(
        odttKind("", '<text:p>A</text:p><text:p text:style-name="x>B C</text:p>'),
        ERROR_KIND);
    testing.assertEqual(odttKind("", "<text:p>A</text:p></text:p><text:p>B</text:p>"), ERROR_KIND);
    testing.assertEqual(odttKind("", "stray<text:p>A</text:p>"), ERROR_KIND);
    testing.assertEqual(odttKind("", "<text:p>A</text:p>stray"), ERROR_KIND);
    testing.assertEqual(odttKind("", "<text:list>stray<text:list-item/></text:list>"), ERROR_KIND);
    testing.assertEqual(odttKind("", "<text:p>a￿b</text:p>"), ERROR_KIND);
    testing.assertEqual(odttKind("", "<text:p>a\u0001b</text:p>"), ERROR_KIND);
    testing.assertEqual(odttKind("", '<text:p text:style-name=P1>a</text:p>'), ERROR_KIND);
    testing.assertEqual(odttKind("", '<text:p text:style-name="a<b">a</text:p>'), ERROR_KIND);
}

# B2: comments and CDATA inside a paragraph.
func testReadOdtCommentsAndCdataInAParagraph() {
    def d as Document init odttRead(
        "",
        "<text:p>a<!-- </text:p> -->b<![CDATA[ <c> & ]]>d</text:p>");
    testing.assertEqual(plainText($d), "ab <c> & d");
    testing.assertEqual(len($d.blocks), 1);
}

# S7: deep nesting is refused at once, before any pre-scan walks it.
func testReadOdtDeepNestingIsALimitAtOnce() {
    def deep as string init strings.replicate("<text:list><text:list-item>", 2000) +
        strings.replicate("</text:list-item></text:list>", 2000);
    def t0 as int init time.unixMilliseconds(time.now());
    testing.assertEqual(odttKind("", $deep), "limit");
    testing.assertTrue(time.unixMilliseconds(time.now()) - $t0 < 5000);
}

func odttTable(rows as string) {
    return "<table:table>" + $rows + "</table:table>";
}

# S1: a span past MAX_SPAN is refused.
func testReadOdtSpansPastTheCap() {
    def wide as string init odttTable('<table:table-row>' +
        '<table:table-cell table:number-columns-spanned="' +
        convert.toString(MAX_SPAN + 1) + '"><text:p/></table:table-cell></table:table-row>');
    testing.assertEqual(odttKind("", $wide), "limit");
    def tall as string init odttTable('<table:table-row>' +
        '<table:table-cell table:number-rows-spanned="999999999"><text:p/></table:table-cell>' +
        '</table:table-row>');
    testing.assertEqual(odttKind("", $tall), "limit");
}

# S2: rows times cells, repeats multiplied, over every table of the document,
# counted before a row is built.
func testReadOdtRepeatedRowsAndCellsAreCountedFirst() {
    def grid as string init odttTable('<table:table-row table:number-rows-repeated="20000">' +
        '<table:table-cell table:number-columns-repeated="1000"/></table:table-row>');
    testing.assertEqual(odttKind("", $grid), "limit");
    def half as string init odttTable('<table:table-row table:number-rows-repeated="' +
        convert.toString(MAX_CELLS // 2 + 1) + '"><table:table-cell/></table:table-row>');
    testing.assertEqual(odttKind("", $half + $half), "limit");
    def columns as string init odttTable('<table:table-column ' +
        'table:number-columns-repeated="999999999"/><table:table-row><table:table-cell/>' +
        '</table:table-row>');
    testing.assertEqual(odttKind("", $columns), "limit");
}

# S3: expanded spaces count against MAX_TEXT over the whole document.
func testReadOdtExpandedTextIsCapped() {
    def many as string init "<text:p>" +
        strings.replicate('<text:s text:c="10000"/>', MAX_TEXT // 10000 + 1) + "</text:p>";
    testing.assertEqual(odttKind("", $many), "limit");
}

# S8: blocks count over the whole document, repeated cells and rows included.
func testReadOdtBlocksAreCountedOverTheDocument() {
    def rows as string init odttTable('<table:table-row table:number-rows-repeated="' +
        convert.toString(MAX_BLOCKS // 2 + 1) +
        '"><table:table-cell><text:p/></table:table-cell></table:table-row>');
    testing.assertEqual(odttKind("", $rows + $rows), "limit");
}

# B5: what the model cannot hold is refused at read time; what a real file
# may legitimately write differently is normalised.
func testReadOdtRefusesValuesNoWriterTakes() {
    def big as string init '<style:style style:name="T1" style:family="text">' +
        '<style:text-properties fo:font-size="2000pt"/></style:style>';
    testing.assertEqual(
        odttKind($big, '<text:p><text:span text:style-name="T1">x</text:span></text:p>'),
        ERROR_KIND);
    def styles as string init odttStyles(
        "",
        '<style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="0cm"/>' +
            '</style:page-layout>',
        '<style:master-page style:name="Standard" style:page-layout-name="pm1"/>');
    testing.assertThrowsArgs(
        "readOdt",
        [odttPack(odttContent("", "", "<text:p/>"), $styles, {})],
        ERROR_KIND);
}

func testReadOdtNormalisesWhatFilesWriteDifferently() {
    def auto as string init '<style:style style:name="T1" style:family="text">' +
        '<style:text-properties style:font-name="A;B" fo:font-size="0.5pt"/></style:style>';
    def body as string init '<text:p><text:span text:style-name="T1">f</text:span>' +
        '<text:a xlink:href="#a&quot;b">l</text:a>' +
        '<text:note><text:note-body><text:p>outer<text:note><text:note-body><text:p>' +
        'inner</text:p></text:note-body></text:note></text:p></text:note-body></text:note>' +
        '</text:p>' +
        odttTable('<table:table-row><table:table-cell table:number-rows-spanned="3"><text:p>' +
        'a</text:p></table:table-cell></table:table-row>' +
        '<table:table-row/><table:table-row><table:table-cell><text:p>b</text:p>' +
        '</table:table-cell></table:table-row>');
    def d as Document init odttRead($auto, $body);
    testing.assertEqual($d.blocks[0].inlines[0].style.font, "A");
    testing.assertEqual($d.blocks[0].inlines[0].style.size, 2);
    testing.assertEqual($d.blocks[0].inlines[1].link, "#ab");
    # notes do not nest: the inner one is text of the outer
    testing.assertEqual(len($d.notes), 1);
    def nd as Document init newDocument();
    $nd.blocks = $d.notes[0].blocks;
    testing.assertEqual(plainText($nd), "outerinner");
    # the empty row is covered by the span, the span is cut at the last row
    def t as Block init $d.blocks[1];
    testing.assertEqual(len($t.rows), 3);
    testing.assertEqual($t.rows[0].cells[0].rowspan, 3);
    def short as string init odttTable('<table:table-row>' +
        '<table:table-cell table:number-rows-spanned="5"><text:p/></table:table-cell>' +
        '</table:table-row><table:table-row/>');
    def e as Document init odttRead("", $short + odttTable("<table:table-row/>"));
    testing.assertEqual($e.blocks[0].rows[0].cells[0].rowspan, 2);
    testing.assertEqual(len($e.blocks[0].rows[1].cells), 0);
    # an uncovered row with no cell gets an empty one
    testing.assertEqual(len($e.blocks[1].rows[0].cells), 1);
    checkDocument($d);
    checkDocument($e);
}

func testReadOdtPageMarginsAndDates() {
    def styles as string init odttStyles(
        "",
        '<style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="10cm" ' +
            'fo:page-height="10cm" fo:margin-left="-1cm"/></style:page-layout>',
        '<style:master-page style:name="Standard" style:page-layout-name="pm1"/>');
    def meta as bytes init encoding.encode(
        "utf-8",
        '<office:document-meta' + ODTT_NS +
            '><office:meta><meta:creation-date>yesterday</meta:creation-date><dc:date>' +
            '2026-12-01T10:00:00</dc:date></office:meta></office:document-meta>');
    def d as Document init readOdt(odttPack(
        odttContent("", "", "<text:p/>"),
        $styles,
        {"meta.xml": $meta}));
    testing.assertEqual($d.page.marginLeft, odtUmTwips(10000));
    testing.assertEqual($d.meta.created, "");
    testing.assertEqual($d.meta.modified, "2026-12-01T10:00:00");
    def tight as string init odttStyles(
        "",
        '<style:page-layout style:name="pm1"><style:page-layout-properties fo:page-width="2cm" ' +
            'fo:margin-left="1cm" fo:margin-right="1cm"/></style:page-layout>',
        '<style:master-page style:name="Standard" style:page-layout-name="pm1"/>');
    testing.assertThrowsArgs(
        "readOdt",
        [odttPack(odttContent("", "", "<text:p/>"), $tight, {})],
        ERROR_KIND);
}

func testReadOdtHelpers() {
    testing.assertEqual(odtLink("#a\"b"), "#ab");
    testing.assertEqual(odtLink("https://x/?a=\"b\""), "https://x/?a=\"b\"");
    testing.assertEqual(odtDate("2026-01-02"), "2026-01-02");
    testing.assertEqual(odtDate("Jan 2"), "");
    testing.assertEqual(odtSpanCount("3", "x"), 3);
    testing.assertThrowsArgs("odtSpanCount", [convert.toString(MAX_SPAN + 1), "x"], "limit");
    testing.assertThrowsArgs("odtLengthUm", ["99999999999cm"], ERROR_KIND);
    def u as OdtUse init odtCharge(
        OdtUse{blocks: 0, cells: 0, text: 0, inlines: 0, hidden: false},
        1,
        2,
        3);
    testing.assertEqual(
        odtChargeCopies($u, OdtUse{blocks: 0, cells: 0, text: 0, inlines: 0, hidden: false}, 2),
        OdtUse{blocks: 3, cells: 6, text: 9, inlines: 0, hidden: false});
    testing.assertThrowsArgs("odtCharge", [$u, MAX_BLOCKS, 0, 0], "limit");
    testing.assertEqual(len(odtOutermost([missingNode()])), 1);
}

func testReadOdtKeepsTheSpacesOfSpansInAComment() {
    def d as Document init odttRead(
        "",
        '<text:p>a<office:annotation><text:p> Hello<text:span> big</text:span> world </text:p>' +
            '</office:annotation></text:p>');
    testing.assertEqual($d.comments[0].text, "Hello big world");
}

func testReadOdtSpacesBesideTrackedChanges() {
    def tracked as string init '<text:tracked-changes><text:changed-region text:id="d1">' +
        '<text:deletion><text:p>gone</text:p></text:deletion></text:changed-region>' +
        '<text:changed-region text:id="i1"><text:insertion/></text:changed-region>' +
        '</text:tracked-changes>';
    def d as Document init odttRead(
        "",
        $tracked + '<text:p>a<text:change text:change-id="d1"/><text:s text:c="2"/>b</text:p>' +
            '<text:p>a<text:change-start text:change-id="i1"/><text:s/><text:tab/>' +
            '<text:line-break/><text:change-end text:change-id="i1"/>b</text:p>');
    testing.assertEqual(plainText($d), "a  b\na \t\nb");
    testing.assertEqual($d.blocks[0].inlines[1].text, "gone");
    def changes as list of string init [];
    for (def x in $d.blocks[1].inlines) {
        $changes[] = $x.change;
    }
    testing.assertEqual($changes, ["", "insert", "insert", "insert", ""]);
}

func testReadOdtPictureNamedByAnIri() {
    def png as bytes init encoding.fromText("base64", PNG_DOT);
    def frame as string init '<text:p><draw:frame><draw:image xlink:href="Pictures/a%20b.png"/>' +
        '</draw:frame></text:p>';
    def content as string init odttContent("", "", $frame);
    for (def member in ["Pictures/a b.png", "Pictures/a%20b.png"]) {
        testing.assertEqual(len(readOdt(odttPack($content, "", {$member: $png})).media), 1);
    }
}

func testReadOdtKeepsEachSizeOfAPicture() {
    def body as string init "";
    for (def size in ["1in", "2in", "2.54cm"]) {
        $body = $body + '<draw:frame svg:width="' + $size + '" svg:height="1in">' +
            '<draw:image xlink:href="Pictures/a.png"/></draw:frame>';
    }
    def content as string init odttContent("", "", "<text:p>" + $body + "</text:p>");
    def d as Document init readOdt(odttPack(
        $content,
        "",
        {"Pictures/a.png": encoding.fromText("base64", PNG_DOT)}));
    def got as list of string init [];
    for (def x in $d.blocks[0].inlines) {
        $got[] = $x.media;
    }
    testing.assertEqual($got, ["a.png", "2-a.png", "a.png"]);
    testing.assertEqual([$d.media[0].width, $d.media[1].width], [96, 192]);
}

# A repeated row of a cell full of tabs costs little text but an inline per tab.
func testReadOdtChargesTheInlinesOfRepeats() {
    def cellXml as string init "<table:table-cell><text:p>" +
        strings.replicate("<text:tab/>", 1000) +
        "</text:p></table:table-cell>";
    def few as string init "<table:table><table:table-row table:number-rows-repeated=\"3\">" +
        $cellXml + "</table:table-row></table:table>";
    def many as string init strings.replace(
        $few,
        "\"3\"",
        "\"" + convert.toString(MAX_DOC_INLINES // 1000 + 1) + "\"");
    testing.assertEqual(len(odttRead("", $few).blocks[0].rows), 3);
    testing.assertThrowsArgs("odttRead", ["", $many], "limit");
}

func testReadOdtDropsHiddenText() {
    def auto as string init '<style:style style:name="H" style:family="text">' +
        '<style:text-properties text:display="none"/></style:style>' +
        '<style:style style:name="S" style:family="text">' +
        '<style:text-properties text:display="true"/></style:style>' +
        '<style:style style:name="P" style:family="paragraph" style:parent-style-name="Q">' +
        '<style:text-properties fo:font-weight="bold"/></style:style>' +
        '<style:style style:name="Q" style:family="paragraph">' +
        '<style:text-properties text:display="none"/></style:style>' +
        '<style:style style:name="Title" style:family="paragraph" style:parent-style-name="Q"/>';
    def body as string init '<text:p>a<text:span text:style-name="H">X<text:s/><text:tab/>' +
        '<text:span text:style-name="S">b</text:span>X</text:span>c' +
        '<text:hidden-text text:is-hidden="true">X</text:hidden-text>' +
        '<text:hidden-text text:is-hidden="false">d</text:hidden-text></text:p>' +
        '<text:p text:style-name="P">X</text:p><text:p text:style-name="Title">X</text:p>' +
        '<text:p>X<text:hidden-paragraph text:is-hidden="true"/>X</text:p>' +
        '<text:p>e<text:hidden-paragraph text:is-hidden="false"/></text:p>' +
        '<text:section text:name="s" text:display="none"><text:p>X</text:p></text:section>' +
        '<text:section text:name="t" text:display="condition" text:is-hidden="true">' +
        '<text:p>X</text:p></text:section>' +
        '<text:section text:name="u" text:display="condition"><text:p>f</text:p></text:section>';
    testing.assertEqual(plainText(odttRead($auto, $body)), "abcd\ne\nf");
}

func testReadOdtDropsHiddenNotesAndPictures() {
    def note as string init '<text:note text:note-class="footnote"><text:note-citation>1' +
        '</text:note-citation><text:note-body><text:p>';
    def shut as string init '</text:p></text:note-body></text:note>';
    def frame as string init '<draw:frame svg:width="1cm" svg:height="1cm"><draw:image ' +
        'xlink:href="Pictures/a.png"/></draw:frame>';
    def body as string init '<text:section text:name="s" text:display="none"><text:p>' + $note +
        'X' + $shut + $frame + '</text:p></text:section><text:p>a' + $note + 'shown' + $shut +
        '</text:p>';
    def d as Document init readOdt(odttPack(
        odttContent("", "", $body),
        "",
        {"Pictures/a.png": encoding.fromText("base64", PNG_DOT)}));
    testing.assertEqual(len($d.notes), 1);
    testing.assertEqual(inlinesText($d.notes[0].blocks[0].inlines), "shown");
    testing.assertEqual($d.blocks[0].inlines[1].note, 0);
    testing.assertEqual(len($d.media), 0);
}

func testReadOdtIsStrictAboutTrackedChanges() {
    def one as string init '<text:tracked-changes><text:changed-region text:id="c1">' +
        '<text:deletion><text:p>gone</text:p></text:deletion></text:changed-region>' +
        '</text:tracked-changes>';
    def two as string init strings.replace($one, "c1", "c2");
    testing.assertEqual(odttKind("", $one + '<text:p>a</text:p>'), "");
    testing.assertEqual(odttKind("", $one + $two + '<text:p>a</text:p>'), "docs");
    for (def mark in ["change", "change-start", "change-end"]) {
        testing.assertEqual(
            odttKind("", $one + '<text:p>a<text:' + $mark + ' text:change-id="c9"/></text:p>'),
            "docs");
        testing.assertEqual(
            odttKind("", '<text:p>a<text:' + $mark + ' text:change-id="c9"/></text:p>'),
            "docs");
    }
}

func testReadOdtNumbersAListFromAnyStart() {
    def auto as string init '<text:list-style style:name="L"><text:list-level-style-number ' +
        'text:level="1" style:num-format="1" text:start-value="@"/></text:list-style>';
    def body as string init '<text:list text:style-name="L"><text:list-item><text:p>a</text:p>' +
        '</text:list-item></text:list>';
    def d as Document init odttRead(strings.replace($auto, "@", "2147483647"), $body);
    testing.assertEqual($d.lists[0].start, 2147483647);
    testing.assertEqual(
        odttKind(strings.replace($auto, "@", "99999999999999999999"), $body),
        "docs");
}
