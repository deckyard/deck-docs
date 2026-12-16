# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# docs - any format: detection, reading, writing, and the two calls that touch
# the disk. Spliced into docs.j via include - not a standalone module.

/** The ODT media type, the content of its `mimetype` member. */
def const ODT_MEDIA_TYPE as string init "application/vnd.oasis.opendocument.text";

/**
 * The format of a document's bytes, from their content, not a file name:
 * `"docx"`, `"odt"` or `"rtf"`.
 *
 * @param b {bytes} the file contents
 * @return {string} the format
 * @throws {Error} kind "docs" for anything else (a ZIP without a word-processing
 *   document, an ODF file of another kind, the binary `.doc`)
 * @example
 *   docs.formatOf(fs.readBytes("letter.docx"));   # "docx"
 */
export func formatOf(b as bytes) as string {
    if (binary.startsWith($b, encoding.encode("utf-8", '{\rtf'))) {
        return "rtf";
    }
    if (binary.startsWith($b, encoding.fromText("hex", "d0cf11e0a1b11ae1"))) {
        fail("a binary Word .doc (OLE) file is not read; save it as DOCX");
    }
    if (not binary.startsWith($b, encoding.encode("utf-8", "PK"))) {
        fail("not a DOCX, ODT or RTF file");
    }
    # Only the central directory and a stored `mimetype` are read: reading
    # the document inflates it, so detecting must not inflate it first.
    def hasDocument as bool init false;
    def mimetype as string init "";
    for (def e in zipDirectory($b, "document")) {
        if ($e.name == "word/document.xml") {
            $hasDocument = true;
        }
        if ($e.name == "mimetype") {
            $mimetype = strings.trim(odfMimetype($b, $e));
        }
    }
    if ($mimetype == ODT_MEDIA_TYPE) {
        return "odt";
    }
    if ($mimetype != "") {
        fail("an OpenDocument file of type " + quoted($mimetype) + ", not text");
    }
    if ($hasDocument) {
        return "docx";
    }
    fail("a ZIP archive that holds no word-processing document");
}

/**
 * The text of an ODF `mimetype` member. ODF stores it uncompressed; a
 * deflated one is read by unpacking the archive.
 *
 * @param b {bytes} the archive
 * @param e {ZipDirEntry} the `mimetype` member
 * @return {string} its text
 * @throws {Error} kind "docs" for a broken archive, a `mimetype` past 1024
 *   bytes or one that is not UTF-8
 */
func odfMimetype(b as bytes, e as ZipDirEntry) {
    if ($e.size > 1024) {
        fail("not a DOCX, ODT or RTF file: a mimetype member of " + convert.toString($e.size) +
            " bytes");
    }
    if ($e.method == 0) {
        return entryText(
            archive.Entry{name: "mimetype", data: zipStoredData($b, $e, "ODF"), stored: true},
            "ODF");
    }
    for (def x in unzipEntries($b, "ODF")) {
        if ($x.name == "mimetype") {
            return entryText($x, "ODF");
        }
    }
    return "";
}

/**
 * Read a document in any format this deck reads, detected from its content.
 *
 * @param b {bytes} the file contents
 * @return {Document} the document
 * @throws {Error} kind "docs" for an unknown format or a malformed document; kind "limit" past
 *   a cap
 * @example
 *   def d as docs.Document init docs.read(fs.readBytes("in.odt"));
 */
export func read(b as bytes) as Document {
    def fmt as string init formatOf($b);
    if ($fmt == "docx") {
        return readDocx($b);
    }
    if ($fmt == "odt") {
        return readOdt($b);
    }
    return readRtf($b);
}

/**
 * Write a document in a format: `"docx"`, `"odt"` or `"rtf"`.
 *
 * @param d {Document} the document
 * @param format {string} the format
 * @return {bytes} the file contents
 * @throws {Error} kind "docs" for an unknown format or a document the format cannot hold
 * @example
 *   fs.writeBytes("out.odt", docs.write($d, "odt"));
 */
export func write(d as Document, format as string) as bytes {
    if ($format == "docx") {
        return writeDocx($d);
    }
    if ($format == "odt") {
        return writeOdt($d);
    }
    if ($format == "rtf") {
        return writeRtf($d);
    }
    fail("unknown format " + quoted($format) + "; use \"docx\", \"odt\" or \"rtf\"");
}

/**
 * Read a document file; the format comes from the content, not the name.
 *
 * @param file {string} the path
 * @return {Document} the document
 * @throws {Error} what `fs.readBytes` throws; kind "docs" for an unknown format or a malformed
 *   document
 * @example
 *   def d as docs.Document init docs.open("report.docx");
 */
export func open(file as string) as Document {
    return read(fs.readBytes($file));
}

/**
 * Write a document file in the format its extension names (`.docx`, `.odt`,
 * `.rtf`, any case).
 *
 * @param d {Document} the document
 * @param file {string} the path
 * @throws {Error} kind "docs" for another extension or a document the format
 *   cannot hold; what `fs.writeBytes` throws
 * @example
 *   docs.save($d, "report.odt");
 */
export func save(d as Document, file as string) as null {
    def ext as string init strings.lower(path.ext($file));
    if ($ext != ".docx" and $ext != ".odt" and $ext != ".rtf") {
        fail("cannot tell the format of " + quoted($file) +
            " from its extension; use .docx, .odt or .rtf");
    }
    fs.writeBytes($file, write($d, $ext[1..]));
}
