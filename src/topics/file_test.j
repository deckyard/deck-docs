# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# docs - white-box tests for the file topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j

func testFormatOf() {
    testing.assertEqual(formatOf(encoding.encode("utf-8", '{\rtf1\ansi hi}')), "rtf");
    testing.assertEqual(formatOf(docxTemplate()), "docx");
    testing.assertEqual(formatOf(writeDocx(newDocument())), "docx");
    def odt as bytes init archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", ODT_MEDIA_TYPE),
                stored: true
            },
            archive.Entry{name: "content.xml", data: encoding.encode("utf-8", "<x/>")}
        ]);
    testing.assertEqual(formatOf($odt), "odt");
}

func formatOfHex(hex as string) {
    formatOf(encoding.fromText("hex", $hex));
}
func formatOfOds() {
    formatOf(archive.pack(
        "zip",
        [
            archive.Entry{
                name: "mimetype",
                data: encoding.encode("utf-8", "application/vnd.oasis.opendocument.spreadsheet"),
                stored: true
            }
        ]));
}
func formatOfOtherZip() {
    formatOf(archive.pack(
        "zip",
        [archive.Entry{name: "a.txt", data: encoding.encode("utf-8", "a")}]));
}
func testFormatOfRefusesOtherFiles() {
    testing.assertThrowsArgs("formatOfHex", ["d0cf11e0a1b11ae10000"], "docs");
    testing.assertThrowsArgs("formatOfHex", ["00010203"], "docs");
    testing.assertThrows("formatOfOds", "docs");
    testing.assertThrows("formatOfOtherZip", "docs");
}

func saveAs(name as string) {
    save(newDocument(), $name);
}
func writeAs(format as string) {
    write(newDocument(), $format);
}
func testSaveAndWriteRefuseUnknownFormats() {
    testing.assertThrowsArgs("saveAs", ["report.pdf"], "docs");
    testing.assertThrowsArgs("writeAs", ["doc"], "docs");
}

# read and open dispatch on the content, whatever the file is called.
func testReadAndOpenDetectTheFormat() {
    def d as Document init newDocument();
    $d.blocks[] = heading(1, [text("Same")]);
    for (def fmt in ["docx", "odt", "rtf"]) {
        def back as Document init read(write($d, $fmt));
        testing.assertEqual(plainText($back), "Same");
    }
    def dir as string init fs.makeTempDir(os.tempDir(), "docs-open");
    defer fs.removeAll($dir);
    def file as string init path.join($dir, "named-like-text.txt");
    fs.writeBytes($file, writeOdt($d));
    testing.assertEqual(open($file).blocks[0].level, 1);
    save($d, path.join($dir, "out.RTF"));
    testing.assertEqual(formatOf(fs.readBytes(path.join($dir, "out.RTF"))), "rtf");
}

# A DOCX whose document member does not inflate: detection reads the central
# directory only, so it still names the format; reading it fails.
func brokenDocx() {
    def raw as bytes init docxTemplate();
    for (def e in zipDirectory($raw, "DOCX")) {
        if ($e.name == "word/document.xml") {
            def start as int init $e.offset + 30 + binary.readUint("le", $raw, $e.offset + 26, 2) +
                binary.readUint("le", $raw, $e.offset + 28, 2);
            # BFINAL with the reserved block type 3: no inflater takes it.
            def head as bytes init binary.concat($raw[..$start], encoding.fromText("hex", "ff"));
            $raw = binary.concat($head, $raw[$start + 1..]);
        }
    }
    return $raw;
}
func readBrokenDocx() {
    read(brokenDocx());
}

func testFormatOfDoesNotInflate() {
    testing.assertEqual(formatOf(brokenDocx()), "docx");
    testing.assertThrows("readBrokenDocx", "docs");
    # A deflated mimetype, against ODF's rule, is still found.
    def odt as bytes init archive.pack(
        "zip",
        [
            archive.Entry{name: "mimetype", data: encoding.encode("utf-8", ODT_MEDIA_TYPE)},
            archive.Entry{name: "content.xml", data: encoding.encode("utf-8", "<x/>")}
        ]);
    testing.assertEqual(formatOf($odt), "odt");
}
