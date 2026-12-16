# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# docs - white-box tests for the scan topic. The fixtures are spreadsheet
# markup, kept for its boundary cases (<c> against <cols>).
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

/** A string as the byte buffer the scanner works on. */
func buffer(text as string) {
    return encoding.encode("utf-8", $text);
}

/** The direct children of a document's root element. */
func rootChildren(text as string) {
    def src as bytes init buffer($text);
    def root as Node init rootNode($src);
    return childNodes($src, $root.openEnd, $root.innerEnd);
}

func testRootNodeFindsTheRootPastThePrologue() {
    def src as bytes init buffer("<?xml version=\"1.0\"?>\n<!-- note -->\n<worksheet></worksheet>");
    testing.assertEqual(rootNode($src).name, "worksheet");
}

func failOnNoElement() {
    rootNode(buffer("<?xml version=\"1.0\"?><!-- nothing here -->"));
}

func testRootNodeOfADocumentWithNoElement() {
    testing.assertThrows("failOnNoElement", ERROR_KIND);
}

func testChildNodesFindsDirectChildrenOnly() {
    def doc as string init "<sheetData><row><c>A</c></row><row /><cols></cols></sheetData>";
    def kids as list of Node init rootChildren($doc);
    testing.assertEqual(len($kids), 3);
    testing.assertEqual($kids[0].name, "row");
    testing.assertEqual($kids[1].name, "row");
    testing.assertEqual($kids[2].name, "cols");
}

func testChildNodesTellsATagFromAPrefixOfIt() {
    # <row> and <rowBreaks> share four characters; a scanner that matched on the
    # prefix would see the wrong boundaries
    def kids as list of Node init rootChildren("<worksheet><rowBreaks /><row /></worksheet>");
    testing.assertEqual($kids[0].name, "rowBreaks");
    testing.assertEqual($kids[1].name, "row");
}

func testChildNodesCountsNestingOfTheSameName() {
    def doc as string init "<body><table><table><row /></table>" +
        "</table><table /></body>";
    def src as bytes init buffer($doc);
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    # two outer tables, not four: the nested one does not close the outer one
    testing.assertEqual(len($kids), 2);
    def inner as list of Node init childNodes($src, $kids[0].openEnd, $kids[0].innerEnd);
    testing.assertEqual(len($inner), 1);
    testing.assertEqual($inner[0].name, "table");
}

func testChildNodesSkipsCommentsAndInstructions() {
    def doc as string init "<sheetData><!-- <row /> --><?php echo 1; ?><row /></sheetData>";
    def kids as list of Node init rootChildren($doc);
    # the commented-out row is not an element
    testing.assertEqual(len($kids), 1);
}

func testChildNodesSkipsCdata() {
    def kids as list of Node init rootChildren("<sheetData><![CDATA[<row />]]><cols />" +
        "</sheetData>");
    testing.assertEqual(len($kids), 1);
    testing.assertEqual($kids[0].name, "cols");
}

func testChildNodesIsNotFooledByAGreaterThanInAnAttribute() {
    def kids as list of Node init rootChildren("<sheetData><row desc=\"a > b\" /><cols />" +
        "</sheetData>");
    testing.assertEqual(len($kids), 2);
    testing.assertEqual($kids[0].name, "row");
    testing.assertEqual($kids[1].name, "cols");
}

func testNodeTextReadsCharacterData() {
    def src as bytes init buffer("<si><t>  Widget and Co  </t></si>");
    def kids as list of Node init childNodes($src, rootNode($src).openEnd, rootNode($src).innerEnd);
    testing.assertEqual(nodeText($src, $kids[0]), "Widget and Co");
}

func testNodeTextResolvesEntities() {
    def src as bytes init buffer("<si><t>Ca&#241;on &amp; Rim</t></si>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeText($src, $kids[0]), "Cañon & Rim");
}

func testNodeTextReadsCdata() {
    def src as bytes init buffer("<si><t><![CDATA[a < b & c]]></t></si>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    # a CDATA section is verbatim: the entities inside it are not entities
    testing.assertEqual(nodeText($src, $kids[0]), "a < b & c");
}

func testNodeTextDropsMarkupItDoesNotModel() {
    def src as bytes init buffer("<si><t>a <b>bold</b> word</t></si>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeText($src, $kids[0]), "a bold word");
}

func testNodeTextOfAnEmptyElement() {
    def src as bytes init buffer("<si><t /><t></t></si>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeText($src, $kids[0]), "");
    testing.assertEqual(nodeText($src, $kids[1]), "");
}

func testNodeAttrReadsEitherQuote() {
    def src as bytes init buffer("<row><c r=\"A1\" t='s' /></row>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeAttr($src, $kids[0], "r"), "A1");
    testing.assertEqual(nodeAttr($src, $kids[0], "t"), "s");
}

func testNodeAttrIsEmptyWhenAbsent() {
    def src as bytes init buffer("<row><c r=\"A1\" /></row>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeAttr($src, $kids[0], "t"), "");
}

func testNodeAttrIgnoresAPrefixAndResolvesEntities() {
    def src as bytes init buffer("<row xmlns:office=\"o\"><c office:value=\"47.2692\" desc=\"a " +
        "&amp; b\" /></row>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    # ODS prefixes everything, so a lookup for "value" has to find
    # "office:value".
    testing.assertEqual(nodeAttr($src, $kids[0], "value"), "47.2692");
    testing.assertEqual(nodeAttr($src, $kids[0], "desc"), "a & b");
}

func testNodeAttrSurvivesAwkwardSpacing() {
    def src as bytes init buffer("<row><c\n   r = \"A1\"\n   t=\"s\"\n/></row>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeAttr($src, $kids[0], "r"), "A1");
    testing.assertEqual(nodeAttr($src, $kids[0], "t"), "s");
}

func testNodeAttrDoesNotReadTheChildrensAttributes() {
    def src as bytes init buffer("<sheetData><row><c r=\"A1\" /></row></sheetData>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeAttr($src, $kids[0], "lat"), "");
}

func testFindChildAndFindChildren() {
    def src as bytes init buffer("<sheetData><row /><cols /><row /></sheetData>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertTrue(isNode(findChild($kids, "cols")));
    testing.assertFalse(isNode(findChild($kids, "nope")));
    testing.assertEqual(len(findChildren($kids, "row")), 2);
    testing.assertEqual(len(findChildren($kids, "nope")), 0);
}

func testFindChildMatchesOnTheLocalName() {
    def src as bytes init buffer("<table:table xmlns:table=\"t\"><table:table-row />" +
        "</table:table>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertTrue(isNode(findChild($kids, "table-row")));
}

func testChildTextIsEmptyForAMissingChild() {
    def src as bytes init buffer("<si><t>A</t></si>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(childText($src, $kids, "t"), "A");
    testing.assertEqual(childText($src, $kids, "v"), "");
}

func testNodeBytesCutsOutAWholeElement() {
    def src as bytes init buffer("<row><c r=\"A1\"><v>A</v></c></row>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeBytes($src, $kids[0]), "<c r=\"A1\"><v>A</v></c>");
}

func testMatchesAtAndIndexOfByte() {
    def src as bytes init buffer("<sheetData><row /></sheetData>");
    testing.assertTrue(matchesAt($src, 0, probeOf("<sheetData")));
    testing.assertFalse(matchesAt($src, 1, probeOf("<sheetData")));
    testing.assertFalse(matchesAt($src, -1, probeOf("<")));
    testing.assertFalse(matchesAt($src, 16, probeOf("</nope>")));
    testing.assertEqual(indexOfByte($src, LT_PROBE, 0, len($src)), 0);
    # "<sheetData>" is 11 bytes, so the next "<" opens <row at 11
    testing.assertEqual(indexOfByte($src, LT_PROBE, 1, len($src)), 11);
    # the limit is applied to the answer, not just to where the search starts
    testing.assertEqual(indexOfByte($src, LT_PROBE, 1, 3), -1);
    testing.assertEqual(indexOfByte($src, LT_PROBE, 0, 0), -1);
}

func testProbeOf() {
    testing.assertEqual(probeOf("<"), LT_PROBE);
    testing.assertEqual(len(probeOf("<![CDATA[")), 9);
}

func testIsNameEndAndIsSpace() {
    testing.assertTrue(isNameEnd(GT));
    testing.assertTrue(isNameEnd(SLASH));
    testing.assertTrue(isNameEnd(0x20));
    testing.assertFalse(isNameEnd(0x61));
    testing.assertTrue(isSpace(" "));
    testing.assertTrue(isSpace("\n"));
    testing.assertFalse(isSpace("a"));
}

func testNodeAttrDoesNotMatchANameInsideAnother() {
    # "spans" ends in "s"; a search for the attribute "s" must not find it.
    def src as bytes init buffer("<row><c spans=\"1:3\" s=\"7\" /></row>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeAttr($src, $kids[0], "s"), "7");
}

func testSkipSpaceBytesAndIsSpaceByte() {
    def src as bytes init buffer("a   b");
    testing.assertEqual(skipSpaceBytes($src, 1, len($src)), 4);
    testing.assertEqual(skipSpaceBytes($src, 0, len($src)), 0);
    testing.assertEqual(skipSpaceBytes($src, 1, 2), 2);
    testing.assertTrue(isSpaceByte(0x20));
    testing.assertFalse(isSpaceByte(0x61));
}

func testTextOnlyAndCdataText() {
    testing.assertEqual(textOnly("a <b>c</b> d"), "a c d");
    testing.assertEqual(textOnly("plain"), "plain");
    testing.assertEqual(cdataText("<![CDATA[one]]> and <![CDATA[two]]>"), "onetwo");
    # an unterminated section keeps what is left of it
    testing.assertEqual(cdataText("<![CDATA[tail"), "tail");
}

func testSkipPastStopsAtTheLimit() {
    def src as bytes init buffer("<!-- comment --><row />");
    testing.assertEqual(skipPast($src, 0, "-->", len($src)), 16);
    # the literal is past the limit, so the limit is the answer
    testing.assertEqual(skipPast($src, 0, "-->", 5), 5);
    testing.assertEqual(skipPast($src, 0, "nowhere", len($src)), len($src));
}

func testByteTextOfAnEmptyRange() {
    def src as bytes init buffer("<row />");
    testing.assertEqual(byteText($src, 3, 3), "");
    testing.assertEqual(byteText($src, 5, 3), "");
    testing.assertEqual(byteText($src, 1, 4), "row");
}

# A leaf past the XML decoder's nesting cap is a reached cap, kind "limit".
func testDecodeLeafPassesTheDecoderCapOn() {
    def text as string init "<row>" + strings.replicate("<a>", 1001) +
        strings.replicate("</a>", 1001) +
        "</row>";
    def src as bytes init encoding.encode("utf-8", $text);
    def node as Node init Node{
        name: "row",
        start: 0,
        end: len($src),
        openEnd: 5,
        innerEnd: len($src) - 6,
        closed: true
    };
    try {
        decodeLeaf($src, $node, {});
        testing.assertTrue(false);
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
}

/** The kind `rootNode` throws for a document, or `""` when it reads. */
func rootKind(text as string) {
    try {
        rootNode(buffer($text));
    } catch (e) {
        return $e.kind;
    }
    return "";
}

# B1: malformed XML is refused before anything is walked, instead of the walk
# stopping silently at the damage.
func testRootNodeRefusesMalformedXml() {
    def bad as list of string init [
        "<body>A <p x=\"1>B C</p></body>",
        "<body><row /><cols",
        "<body><row /><cols><col></cols></body>",
        "<body><p>a</p></q></body>",
        "<body><p x=1>a</p></body>",
        "<body><p x=\"a<b\">a</p></body>",
        "<body><p>a￿b</p></body>",
        "<body><p>a\u0001b</p></body>",
        "<body/>trailing text",
        "<body/><second/>",
        "<!DOCTYPE x><body/>",
        "<body><!-- never closed </body>",
        "<body><![CDATA[never closed</body>"
    ];
    for (def text in $bad) {
        testing.assertEqual(rootKind($text), ERROR_KIND);
    }
    testing.assertEqual(rootKind("<?xml version=\"1.0\"?>\n<!-- note -->\n<body/>\n"), "");
}

func testRootNodeCapsTheNestingDepth() {
    def deep as string init strings.replicate("<a>", XML_MAX_DEPTH + 1) +
        strings.replicate("</a>", XML_MAX_DEPTH + 1);
    testing.assertEqual(rootKind($deep), "limit");
    def fits as string init strings.replicate("<a>", XML_MAX_DEPTH) +
        strings.replicate("</a>", XML_MAX_DEPTH);
    testing.assertEqual(rootKind($fits), "");
}

# The walk functions are strict on their own, on a buffer rootNode never saw.
func failOnStrayClose() {
    def src as bytes init buffer("<a></b><c/></a>");
    childNodes($src, 3, len($src) - 4);
}

func failOnUnterminatedTag() {
    def src as bytes init buffer("<a><b x=\"1>");
    childNodes($src, 3, len($src));
}

func failOnUnclosedElement() {
    def src as bytes init buffer("<a><b>text");
    childNodes($src, 3, len($src));
}

func testTheWalkRefusesWhatIsNotClosed() {
    testing.assertThrows("failOnStrayClose", ERROR_KIND);
    testing.assertThrows("failOnUnterminatedTag", ERROR_KIND);
    testing.assertThrows("failOnUnclosedElement", ERROR_KIND);
}

# B2: a close tag inside a comment, CDATA section or processing instruction
# does not close the element.
func testMatchingCloseSkipsCommentsCdataAndInstructions() {
    def src as bytes init buffer("<r><p>a<!-- </p> -->b<![CDATA[</p>]]>c<?pi </p> ?>d</p><q/></r>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(len($kids), 2);
    testing.assertEqual(nodeText($src, $kids[0]), "ab</p>cd");
    testing.assertEqual($kids[1].name, "q");
}

func testReadNodeEndsPastACloseTagWithSpace() {
    def src as bytes init buffer("<r><p>a</p ><q/></r>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(len($kids), 2);
    testing.assertEqual($kids[1].name, "q");
}

func testCharDataKeepsCdataAndDropsComments() {
    def src as bytes init buffer("a &amp; <!-- x -->b<![CDATA[ &amp; <c>]]><?pi?>d");
    testing.assertEqual(charData($src, 0, len($src)), "a & b &amp; <c>d");
}

# S7: one pass pairs the open and close tags of a name, nested ones included.
func testElementsNamedPairsNestedTags() {
    def src as bytes init buffer("<r><l><i><l><i/></l></i></l><!-- <l> --><l/><list/></r>");
    def found as list of Node init elementsNamed($src, 0, len($src), "l");
    testing.assertEqual(len($found), 3);
    testing.assertEqual(nodeBytes($src, $found[0]), "<l><i><l><i/></l></i></l>");
    testing.assertEqual(nodeBytes($src, $found[1]), "<l><i/></l>");
    testing.assertEqual(nodeBytes($src, $found[2]), "<l/>");
}

func failOnSameNameTooDeep() {
    def text as string init strings.replicate("<a>", XML_MAX_DEPTH + 2) +
        strings.replicate("</a>", XML_MAX_DEPTH + 2);
    def src as bytes init buffer($text);
    readNode($src, 0, len($src));
}

func testMatchingCloseCapsSameNameNesting() {
    testing.assertThrows("failOnSameNameTooDeep", "limit");
}

func failOnTextAmongElements() {
    def src as bytes init buffer("<body><p/>stray<p/></body>");
    elementNodes($src, 6, len($src) - 7);
}

func testNextElementRefusesText() {
    testing.assertThrows("failOnTextAmongElements", ERROR_KIND);
    def src as bytes init buffer("<body> <p/><!-- c -->\n<p/> </body>");
    testing.assertEqual(len(elementNodes($src, 6, len($src) - 7)), 2);
}

func testNodeAttrIsNotFooledByAValue() {
    def src as bytes init buffer("<r><c a=\"x name='y'\" b='name=\"z\"' name=\"w\" /></r>");
    def root as Node init rootNode($src);
    def kids as list of Node init childNodes($src, $root.openEnd, $root.innerEnd);
    testing.assertEqual(nodeAttr($src, $kids[0], "name"), "w");
    testing.assertEqual(nodeAttr($src, $kids[0], "a"), "x name='y'");
}

func failOnUnquotedValue() {
    def src as bytes init buffer("<c r=A1 />");
    attrValueAt($src, 5, len($src));
}

func testAttrValueAtRefusesAnUnquotedValue() {
    testing.assertThrows("failOnUnquotedValue", ERROR_KIND);
}

func testEndOfOpenTagStepsOverQuotedGreaterThan() {
    def src as bytes init buffer("<c a=\"x>y\" b='>' >rest");
    testing.assertEqual(endOfOpenTag($src, 2, len($src)), 18);
    testing.assertEqual(endOfOpenTag(buffer("<c a=\"x>"), 2, 8), -1);
    testing.assertEqual(openTagName(buffer("<w:p\n a=\"1\">"), 0, 12), "w:p");
}

func testSpecialAtAndSnippet() {
    def src as bytes init buffer("<a><?x?><!-- -->");
    testing.assertEqual(specialAt($src, 0, len($src)), 3);
    testing.assertEqual(specialAt($src, 4, len($src)), 8);
    testing.assertEqual(specialAt($src, 0, 3), -1);
    testing.assertEqual(snippet(buffer("éé"), 0, 3), "\"é\"");
    testing.assertEqual(skipTo($src, 3, PI_END_PROBE, len($src), "x"), 8);
    testing.assertEqual(nextQuote(buffer("a'b\"c"), 0, 5), 1);
}
