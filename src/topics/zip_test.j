# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the zip topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

func testZipRoundTripKeepsOrderAndStoredFlag() {
    def raw as bytes init zipOf([
        archive.Entry{
            name: "mimetype",
            data: encoding.encode("utf-8", "application/vnd.oasis.opendocument.text"),
            stored: true
        },
        member("content.xml", "<x/>"),
        binaryMember("Pictures/a.bin", encoding.fromText("hex", "00ff"))
    ]);
    # The stored mimetype sits in the clear at byte 38, as ODF requires.
    testing.assertEqual(
        encoding.decode("utf-8", $raw[38..38 + 39]),
        "application/vnd.oasis.opendocument.text");
    def parts as map of string to bytes init unzip($raw, "ODT");
    testing.assertEqual(partText($parts, "content.xml", "ODT"), "<x/>");
    def entries as list of archive.Entry init unzipEntries($raw, "ODT");
    testing.assertEqual($entries[0].name, "mimetype");
    testing.assertTrue($entries[0].stored);
    testing.assertFalse($entries[1].stored);
}

func unzipOf(raw as bytes) {
    unzip($raw, "DOCX");
}
func partOf(name as string) {
    partText(unzip(zipOf([member("a.xml", "<a/>")]), "DOCX"), $name, "DOCX");
}
func testUnzipRefusesWhatIsNotAContainer() {
    testing.assertThrowsArgs(
        "unzipOf",
        [encoding.encode("utf-8", "not a zip file at all, just text")],
        "docs");
    testing.assertThrowsArgs("partOf", ["missing.xml"], "docs");
}

# A central directory that declares more than the cap is refused before
# anything is inflated.
func bombOf() {
    def raw as bytes init zipOf([member("a.xml", "<a/>")]);
    def eocd as int init findEndRecord($raw);
    def at as int init binary.readUint("le", $raw, $eocd + 16, 4);
    unzip(binary.setUint("le", $raw, $at + 24, MAX_INFLATED + 1, 4), "DOCX");
}
func testUnzipRefusesADeclaredBomb() {
    testing.assertThrows("bombOf", "limit");
}

func testFindEndRecord() {
    testing.assertEqual(findEndRecord(encoding.encode("utf-8", "short")), -1);
    def raw as bytes init zipOf([member("a.xml", "<a/>")]);
    testing.assertEqual(binary.readUint("le", $raw, findEndRecord($raw), 4), 0x06054b50);
}

func testPartSegmentsAreUriSegments() {
    testing.assertEqual(partSegment("a-b_1.png", false), "a-b_1.png");
    testing.assertEqual(partSegment("my 50%.png", false), "my%2050%25.png");
    testing.assertEqual(partSegment("ä#?.png", false), "%C3%A4%23%3F.png");
    testing.assertEqual(partSegment("ä#?.png", true), "ä%23%3F.png");
}

func testPercentDecoded() {
    testing.assertEqual(percentDecoded("my%2050%25.png"), "my 50%.png");
    testing.assertEqual(percentDecoded("%c3%A4"), "ä");
    # malformed: the text as it is
    testing.assertEqual(percentDecoded("50%.png"), "50%.png");
    testing.assertEqual(percentDecoded("%FF"), "%FF");
    testing.assertEqual(plainPartName("a%2Fb.png"), "a%2Fb.png");
    testing.assertEqual(plainPartName("a%20b.png"), "a b.png");
}
