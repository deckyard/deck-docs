# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# docs - the ZIP container DOCX and ODT are packaged in, over core `archive`.
# Spliced into docs.j via include - not a standalone module.

/**
 * A member to be deflated, dated `mtime` 0 so the same document always gives
 * the same bytes.
 *
 * @param name {string} the member path
 * @param text {string} its contents, written as UTF-8
 * @return {archive.Entry} the member
 */
func member(name as string, text as string) {
    # Bound first: a call's result in a literal field is copied, a local is not.
    def data as bytes init encoding.encode("utf-8", $text);
    return archive.Entry{name: $name, data: $data, stored: false};
}

/**
 * A binary member to be deflated.
 *
 * @param name {string} the member path
 * @param data {bytes} its contents
 * @return {archive.Entry} the member
 */
func binaryMember(name as string, data as bytes) {
    return archive.Entry{name: $name, data: $data, stored: false};
}

/**
 * Build an archive from its members, in the order given. ODT's `mimetype`
 * is one with `stored` set, which must come first.
 *
 * @param members {list of archive.Entry} the members
 * @return {bytes} the archive
 */
func zipOf(members as list of archive.Entry) {
    return archive.pack("zip", $members);
}

/**
 * Read an archive into its members, keyed by path, after checking the sizes
 * and the member count its central directory declares.
 *
 * @param raw {bytes} the archive
 * @param what {string} the format, for messages (`"DOCX"`, `"ODT"`)
 * @return {map of string to bytes} the members
 * @throws {Error} kind "docs" when it is not a ZIP archive; kind "limit" when
 *   it declares more than `MAX_INFLATED` bytes or `MAX_ENTRIES` members
 */
func unzip(raw as bytes, what as string) {
    def entries as list of archive.Entry init unzipEntries($raw, $what);
    def parts as map of string to bytes init {};
    for (def e in $entries) {
        $parts[$e.name] = $e.data;
    }
    return $parts;
}

/**
 * One member as an archive's central directory lists it.
 *
 * @field name {string} the member path
 * @field method {int} the compression method: 0 stored, 8 deflated
 * @field size {int} the stored (compressed) size in bytes
 * @field offset {int} the offset of its local header
 */
def struct ZipDirEntry {
    name as string,
    method as int,
    size as int,
    offset as int
};

/**
 * Refuse an archive whose central directory declares more than this deck
 * inflates, before anything is inflated.
 *
 * @param raw {bytes} the archive
 * @param what {string} the format, for messages
 * @throws {Error} kind "docs" when no end-of-central-directory record is found;
 *   kind "limit" past `MAX_INFLATED` bytes or `MAX_ENTRIES` members
 */
func checkDeclared(raw as bytes, what as string) {
    zipDirectory($raw, $what);
}

/**
 * An archive's central directory, read without inflating anything, after
 * the checks of `checkDeclared`.
 *
 * @param raw {bytes} the archive
 * @param what {string} the format, for messages
 * @return {list of ZipDirEntry} the members, in directory order
 * @throws {Error} kind "docs" for a missing end record, a broken directory or
 *   a name that is not UTF-8; kind "limit" past `MAX_INFLATED` bytes or
 *   `MAX_ENTRIES` members
 */
func zipDirectory(raw as bytes, what as string) {
    def eocd as int init findEndRecord($raw);
    if ($eocd < 0) {
        fail("not a " + $what + " file: no ZIP end record");
    }
    def count as int init binary.readUint("le", $raw, $eocd + 10, 2);
    if ($count > MAX_ENTRIES) {
        failLimit("the " + $what + " container holds " + convert.toString($count) +
            " members, past the " + convert.toString(MAX_ENTRIES) + " this deck reads");
    }
    def at as int init binary.readUint("le", $raw, $eocd + 16, 4);
    def total as int init 0;
    def out as list of ZipDirEntry init [];
    for (def i in 0..$count) {
        if ($at + 46 > len($raw) or binary.readUint("le", $raw, $at, 4) != 0x02014b50) {
            fail("not a " + $what + " file: a broken ZIP central directory");
        }
        $total = $total + binary.readUint("le", $raw, $at + 24, 4);
        if ($total > MAX_INFLATED) {
            failLimit("the " + $what + " container declares more than " +
                convert.toString(MAX_INFLATED) + " bytes of content");
        }
        def n as int init binary.readUint("le", $raw, $at + 28, 2);
        if ($at + 46 + $n > len($raw)) {
            fail("not a " + $what + " file: a broken ZIP central directory");
        }
        def name as string init "";
        try {
            $name = encoding.decode("utf-8", $raw[$at + 46..$at + 46 + $n]);
        } catch (e) {
            fail("not a " + $what + " file: a member name that is not UTF-8");
        }
        $out[] = ZipDirEntry{
            name: $name,
            method: binary.readUint("le", $raw, $at + 10, 2),
            size: binary.readUint("le", $raw, $at + 20, 4),
            offset: binary.readUint("le", $raw, $at + 42, 4)
        };
        $at = $at + 46 + $n + binary.readUint("le", $raw, $at + 30, 2) +
            binary.readUint("le", $raw, $at + 32, 2);
    }
    return $out;
}

/**
 * The data of a stored (uncompressed) member, read from its local header
 * without unpacking the archive.
 *
 * @param raw {bytes} the archive
 * @param e {ZipDirEntry} the member, stored
 * @param what {string} the format, for messages
 * @return {bytes} its data
 * @throws {Error} kind "docs" for a broken local header or data past the end
 */
func zipStoredData(raw as bytes, e as ZipDirEntry, what as string) {
    if ($e.offset + 30 > len($raw) or binary.readUint("le", $raw, $e.offset, 4) != 0x04034b50) {
        fail("not a " + $what + " file: a broken ZIP member header for " + quoted($e.name));
    }
    def start as int init $e.offset + 30 + binary.readUint("le", $raw, $e.offset + 26, 2) +
        binary.readUint("le", $raw, $e.offset + 28, 2);
    if ($start + $e.size > len($raw)) {
        fail("not a " + $what + " file: ZIP member " + quoted($e.name) + " runs past the end");
    }
    return $raw[$start..$start + $e.size];
}

/**
 * The offset of the end-of-central-directory record, searched from the end
 * past a comment of up to 65,535 bytes.
 *
 * @param raw {bytes} the archive
 * @return {int} the record's offset, or -1
 */
func findEndRecord(raw as bytes) {
    if (len($raw) < 22) {
        return -1;
    }
    def floor as int init math.max(0, len($raw) - 22 - 65535);
    def at as int init len($raw) - 22;
    while ($at >= $floor) {
        if (binary.readUint("le", $raw, $at, 4) == 0x06054b50) {
            return $at;
        }
        $at = $at - 1;
    }
    return -1;
}

/**
 * A member's text, decoded as UTF-8.
 *
 * @param parts {map of string to bytes} the archive's members
 * @param name {string} the member path
 * @param what {string} the format, for messages
 * @return {string} the member's text
 * @throws {Error} kind "docs" when the member is missing or not UTF-8
 */
func partText(parts as map of string to bytes, name as string, what as string) {
    if (not maps.has($parts, $name)) {
        fail("not a " + $what + " file: no " + quoted($name) + " member");
    }
    def out as string init "";
    try {
        $out = encoding.decode("utf-8", $parts[$name]);
    } catch (e) {
        fail($what + " member " + quoted($name) + " is not UTF-8");
    }
    return $out;
}

/**
 * Read an archive's members in archive order, with their flags, after the
 * same checks as `unzip`: for rewriting a file member by member.
 *
 * @param raw {bytes} the archive
 * @param what {string} the format, for messages
 * @return {list of archive.Entry} the members
 * @throws {Error} kind "docs" when it is not a ZIP archive; kind "limit" past the caps
 */
func unzipEntries(raw as bytes, what as string) {
    checkDeclared($raw, $what);
    def entries as list of archive.Entry init [];
    try {
        $entries = archive.unpackWith(
            "zip",
            $raw,
            archive.UnpackOptions{
                maxTotalBytes: MAX_INFLATED,
                maxEntryBytes: MAX_INFLATED,
                maxEntries: MAX_ENTRIES,
                skipSpecial: true
            });
    } catch (e) {
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("not a " + $what + " file: " + $e.message);
    }
    return $entries;
}
