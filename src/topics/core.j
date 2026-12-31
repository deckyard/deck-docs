# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - errors, caps, and the XML text helpers every codec shares.
# Spliced into docs.j via include - not a standalone module.

/** The `kind` of every error this deck raises for a malformed document or a bad argument. */
export def const ERROR_KIND as string init "docs";

/**
 * How deep a document may nest (tables in tables, lists in lists, RTF groups)
 * before a reader gives up with kind "limit".
 */
export def const MAX_NESTING as int init 100;

/**
 * The most a container may inflate to: 256 MiB, summed from the sizes its
 * central directory declares before anything is inflated.
 */
export def const MAX_INFLATED as int init 268435456;

/** The most members one ZIP container may hold. */
export def const MAX_ENTRIES as int init 4096;

/**
 * The most blocks (paragraphs, tables, breaks) one document may hold, counted
 * over the whole document: the body, every table cell, note and comment.
 */
export def const MAX_BLOCKS as int init 200000;

/** The most columns or rows one table cell may span. */
export def const MAX_SPAN as int init 1000;

/**
 * The most table cells one document may hold, all tables together, counted
 * before a repeated or spanned row is built.
 */
export def const MAX_CELLS as int init 200000;

/** The most inlines (runs of text, breaks, tabs, pictures, note marks) one paragraph may hold. */
export def const MAX_INLINES as int init 100000;

/**
 * The most inlines one document may hold, the body, every table cell, note,
 * header and footer together. What a file states once and a document holds
 * many times is counted every time: a repeated table cell or row, and a note at
 * each reference to it.
 */
export def const MAX_DOC_INLINES as int init 300000;

/**
 * The most characters of text one document may hold, counted as a reader
 * expands it (repeated spaces, tabs, line breaks included) and a writer
 * repeats it (a note at each reference, a heading in each table of contents):
 * 64 Mi. Link targets, font names and picture names count too.
 */
export def const MAX_TEXT as int init 67108864;

/**
 * The most tags (comments and processing instructions included) the parts of
 * one template may hold, before and after its rows are repeated.
 */
export def const MAX_TAGS as int init 2000000;

/**
 * Raise this deck's error.
 *
 * @param message {string} what went wrong, already bounded by `quoted` if it
 *   quotes any input
 * @throws {Error} kind "docs" always
 */
func fail(message as string) {
    throw Error{kind: ERROR_KIND, message: "docs: " + $message, file: "", line: 0, col: 0};
}

/**
 * Raise a reached cap: kind "limit".
 *
 * @param message {string} what passed the cap
 * @throws {Error} kind "limit", always
 */
func failLimit(message as string) {
    throw Error{kind: "limit", message: "docs: " + $message, file: "", line: 0, col: 0};
}

/**
 * Quote a snippet of input for an error message, bounded to 48 characters.
 *
 * @param text {string} the input to quote
 * @return {string} the text in double quotes, cut with its length when long
 * @example
 *   quoted("w:p");   # "\"w:p\""
 */
func quoted(text as string) {
    if (len($text) <= 48) {
        return "\"" + $text + "\"";
    }
    return "\"" + $text[..48] + "\"... (" + convert.toString(len($text)) + " characters)";
}

/**
 * Whether an error kind is one every library shares, which a wrapper passes on
 * unchanged instead of rewrapping.
 *
 * @param kind {string} the caught error's kind
 * @return {bool} true for "limit", "timeout", "closed", "net", "cancelled"
 */
func isGeneric(kind as string) {
    return $kind == "limit" or $kind == "timeout" or $kind == "closed" or $kind == "net" or
        $kind == "cancelled";
}

/**
 * Rethrow an error caught while reading a document: this deck's own kind and
 * the generic kinds pass unchanged, anything else (an index fault, a decode
 * error from a library) becomes kind "docs" naming the format.
 *
 * @param e {Error} the caught error
 * @param what {string} the format or part being read, for the message
 * @throws {Error} always
 */
func rethrowAs(e as Error, what as string) {
    if ($e.kind == ERROR_KIND or isGeneric($e.kind)) {
        throw $e;
    }
    fail("malformed " + $what + ": " + $e.message);
}

/**
 * Refuse a document that nests past `MAX_NESTING`.
 *
 * @param depth {int} how deep the reader currently is
 * @param what {string} the construct being descended, for the message
 * @throws {Error} kind "limit" when `depth` is past `MAX_NESTING`
 */
func checkDepth(depth as int, what as string) {
    if ($depth > MAX_NESTING) {
        failLimit($what + " nested more than " + convert.toString(MAX_NESTING) + " deep");
    }
}

/**
 * The local part of an XML tag or attribute name: everything after the first
 * colon, or the whole name.
 *
 * @param name {string} a tag or attribute name, with or without a prefix
 * @return {string} the local part
 * @example
 *   localName("w:p");   # "p"
 */
func localName(name as string) {
    def colon as int init strings.indexOf($name, ":");
    if ($colon < 0) {
        return $name;
    }
    return $name[$colon + 1..len($name)];
}

/**
 * Escape a string for XML character data (all five predefined entities); for
 * an attribute value `xmlAttribute`.
 *
 * @param s {string} the text to escape
 * @return {string} the text with `& < > " '` replaced by entities
 * @example
 *   xmlEscape("A & B");   # "A &amp; B"
 */
func xmlEscape(s as string) {
    def out as string init strings.replace($s, "&", "&amp;");
    $out = strings.replace($out, "<", "&lt;");
    $out = strings.replace($out, ">", "&gt;");
    $out = strings.replace($out, "\"", "&quot;");
    return strings.replace($out, "'", "&apos;");
}

/**
 * Escape a string for an XML attribute value: as `xmlEscape`, and tab, line
 * feed and carriage return as character references, as a parser reads each of
 * them as a space where it stands literally.
 *
 * @param s {string} the text to escape
 * @return {string} the attribute value
 */
func xmlAttribute(s as string) {
    def out as string init xmlEscape($s);
    if (not regex.matches('[\t\n\r]', $out)) {
        return $out;
    }
    $out = strings.replace($out, "\t", "&#9;");
    $out = strings.replace($out, "\n", "&#10;");
    return strings.replace($out, "\r", "&#13;");
}

/**
 * Decode the entity references in XML character data: the five predefined
 * entities and numeric character references. Anything else after an `&` is a
 * malformed document.
 *
 * @param s {string} text that may carry entity references
 * @return {string} the decoded text
 * @throws {Error} kind "docs" for an unknown entity or a bad character reference
 * @example
 *   xmlUnescape("caf&#233; &amp; bar");   # "café & bar"
 */
func xmlUnescape(s as string) {
    if (strings.indexOf($s, "&") < 0) {
        return $s;
    }
    def parts as list of string init strings.split($s, "&");
    def out as list of string init [$parts[0]];
    for (def i as int init 1; $i < len($parts); $i = $i + 1) {
        def part as string init $parts[$i];
        def semi as int init strings.indexOf($part, ";");
        if ($semi < 0) {
            fail("an `&` without `;` in " + quoted($s));
        }
        $out[] = entityBody($part[..$semi]);
        $out[] = $part[$semi + 1..len($part)];
    }
    return strings.join($out, "");
}

/**
 * Resolve one entity reference body, without its `&` and `;`.
 *
 * @param body {string} what stood between the `&` and the `;`
 * @return {string} the replacement character
 * @throws {Error} kind "docs" when the reference is not a predefined entity
 *   or a valid character reference
 */
func entityBody(body as string) {
    if ($body == "amp") {
        return "&";
    }
    if ($body == "lt") {
        return "<";
    }
    if ($body == "gt") {
        return ">";
    }
    if ($body == "quot") {
        return "\"";
    }
    if ($body == "apos") {
        return "'";
    }
    if (len($body) < 2 or $body[..1] != "#") {
        fail("unknown XML entity " + quoted("&" + $body + ";"));
    }
    def digits as string init $body[1..len($body)];
    def radix as int init 10;
    if (len($digits) > 1 and strings.lower($digits[..1]) == "x") {
        $radix = 16;
        $digits = $digits[1..len($digits)];
    }
    def code as int init -1;
    try {
        $code = convert.toInt($digits, $radix);
    } catch (e) {
        fail("bad character reference " + quoted("&" + $body + ";"));
    }
    # XML 1.0 Char: tab, line feed, carriage return, and from U+0020 on,
    # without the surrogates and U+FFFE / U+FFFF.
    if (not ($code == 9 or $code == 10 or $code == 13 or ($code >= 0x20 and $code <= 0xD7FF) or
        ($code >= 0xE000 and $code <= 0xFFFD) or ($code >= 0x10000 and $code <= 0x10FFFF))) {
        fail("character reference " + quoted("&" + $body + ";") + " is not an XML character");
    }
    return convert.fromCodepoint($code);
}

/**
 * The first name of a font list. LibreOffice writes a font and its
 * substitutes as one name, `Liberation Serif;Times New Roman`.
 *
 * @param s {string} a font name, or several joined by `;`
 * @return {string} the first name, without `;`
 */
func firstFont(s as string) {
    def semi as int init strings.indexOf($s, ";");
    if ($semi < 0) {
        return $s;
    }
    return strings.trim($s[..$semi]);
}

/**
 * Text with every line end (CRLF or a lone CR) as a line feed.
 *
 * @param s {string} the text
 * @return {string} the text without carriage returns
 */
func lineFeeds(s as string) {
    if (not strings.contains($s, "\r")) {
        return $s;
    }
    return strings.replace(strings.replace($s, "\r\n", "\n"), "\r", "\n");
}

/**
 * Count a picture's bytes against `MAX_INFLATED`: a package may show one
 * picture at many sizes, each a `Media` holding the data, and RTF and HTML
 * hold a picture once per inline that shows it.
 *
 * @param total {int} the bytes so far
 * @param size {int} the picture's bytes
 * @return {int} the new total
 * @throws {Error} kind "limit" past the cap
 */
func countPictures(total as int, size as int) {
    if ($total + $size > MAX_INFLATED) {
        failLimit("the pictures hold more than " + convert.toString(MAX_INFLATED) + " bytes");
    }
    return $total + $size;
}
