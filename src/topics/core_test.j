# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the core topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

func testXmlUnescapeDecodesEntitiesAndReferences() {
    testing.assertEqual(
        xmlUnescape("a &amp; b &lt;c&gt; &quot;d&quot; &apos;e&apos;"),
        "a & b <c> \"d\" 'e'");
    testing.assertEqual(xmlUnescape("caf&#233; &#x2713;"), "café ✓");
    testing.assertEqual(xmlUnescape("plain"), "plain");
}

# An unknown entity is a malformed document, not text to keep.
func unescapeOf(s as string) {
    xmlUnescape($s);
}
func testXmlUnescapeRefusesWhatXmlDoesNotDefine() {
    testing.assertThrowsArgs("unescapeOf", ["&nbsp;"], "docs");
    testing.assertThrowsArgs("unescapeOf", ["a & b"], "docs");
    testing.assertThrowsArgs("unescapeOf", ["&#xZZ;"], "docs");
    testing.assertThrowsArgs("unescapeOf", ["&#0;"], "docs");
}

func testXmlEscapeWritesAllFive() {
    testing.assertEqual(
        xmlEscape("<a href=\"x\">'&'</a>"),
        "&lt;a href=&quot;x&quot;&gt;&apos;&amp;&apos;&lt;/a&gt;");
}

func testQuotedBoundsLongInput() {
    testing.assertEqual(quoted("w:p"), "\"w:p\"");
    testing.assertTrue(strings.endsWith(quoted(strings.replicate("x", 100)), "(100 characters)"));
}

func rethrowKind(kind as string) {
    rethrowAs(Error{kind: $kind, message: "m", file: "", line: 0, col: 0}, "DOCX");
}
func testRethrowAsPassesGenericKinds() {
    testing.assertThrowsArgs("rethrowKind", ["runtime"], "docs");
    testing.assertThrowsArgs("rethrowKind", ["docs"], "docs");
    testing.assertThrowsArgs("rethrowKind", ["limit"], "limit");
    testing.assertThrowsArgs("rethrowKind", ["cancelled"], "cancelled");
}

func depthOf(n as int) {
    checkDepth($n, "a table");
}
func testCheckDepthIsALimit() {
    depthOf(MAX_NESTING);
    testing.assertThrowsArgs("depthOf", [MAX_NESTING + 1], "limit");
}

func testLocalName() {
    testing.assertEqual(localName("w:p"), "p");
    testing.assertEqual(localName("p"), "p");
}

func testFirstFontTakesTheFirstNameOfAList() {
    testing.assertEqual(firstFont("Arial"), "Arial");
    testing.assertEqual(firstFont("Liberation Serif;Times New Roman"), "Liberation Serif");
    testing.assertEqual(firstFont(";x"), "");
}

func testLineFeeds() {
    testing.assertEqual(lineFeeds("a\r\nb\rc\nd"), "a\nb\nc\nd");
}

func testPictureBytesAreCapped() {
    testing.assertEqual(countPictures(5, MAX_INFLATED - 5), MAX_INFLATED);
    testing.assertThrowsArgs("countPictures", [5, MAX_INFLATED - 4], "limit");
}
