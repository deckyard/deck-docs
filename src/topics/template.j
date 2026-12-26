# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - templates: `{{name}}` placeholders filled in an existing DOCX or ODT.
# Spliced into docs.j via include - not a standalone module.
#
# A template is patched, not read into the model and written again, so a file
# from Word or LibreOffice keeps everything the model cannot hold. Each XML part
# is split into tokens, alternately text and tags; a paragraph's text is the
# concatenation of its text tokens, which is where a placeholder is found even
# when an editor split it across runs (`{{na` `me}}`, a spell-check boundary).
# Only the text tokens a placeholder touches change.

/** A placeholder's name: a letter or `_`, then letters, digits, `_`, `.` or `-`. */
def const PLACEHOLDER_NAME as string init "^[A-Za-z_][A-Za-z0-9_.-]*$";

/** The DOCX parts placeholders are filled in. */
def const DOCX_TEMPLATE_PARTS as string init "^word/" +
    "(document|header[0-9]*|footer[0-9]*|footnotes|endnotes)\\.xml$";

/** The ODT parts placeholders are filled in. */
def const ODT_TEMPLATE_PARTS as string init "^(content|styles)\\.xml$";

/**
 * Where a format keeps its paragraphs, rows and text.
 *
 * @field paragraphs {list of string} the tag names that bound a paragraph
 * @field row {string} the tag name of a table row
 * @field textTag {string} the tag whose text is content, or `""` when all text in a paragraph is
 * @field odt {bool} whether the format is ODT (how line ends, tabs and spaces are written)
 */
def struct Dialect {
    paragraphs as list of string,
    row as string,
    textTag as string,
    odt as bool
};

/**
 * What filling a template takes beside the values.
 *
 * @field rows {map of string to list of map of string to string} records by row key: a table
 *   row holding `{{key.field}}` is written once per record of `key`
 */
export def struct FillOptions {
    rows as map of string to list of map of string to string init {}
};

/**
 * A part's tokens with the repeated rows written.
 *
 * @field tokens {list of string} the tokens, text first
 * @field done {map of int to bool} the indices of the text a repeated row already filled
 */
def struct FilledRows {
    tokens as list of string,
    done as map of int to bool
};

/**
 * The DOCX dialect.
 *
 * @return {Dialect} WordprocessingML's paragraphs, rows and text runs
 */
func docxDialect() {
    return Dialect{paragraphs: ["w:p"], row: "w:tr", textTag: "w:t", odt: false};
}

/**
 * The ODT dialect.
 *
 * @return {Dialect} OpenDocument's paragraphs, headings, rows and text
 */
func odtDialect() {
    return Dialect{
        paragraphs: ["text:p", "text:h"],
        row: "table:table-row",
        textTag: "",
        odt: true
    };
}

/**
 * Fill the `{{name}}` placeholders of a DOCX template.
 *
 * Placeholders are found in the body, headers, footers, footnotes and
 * endnotes, also when split across runs; the value takes the formatting of the
 * placeholder's first character. A line end in a value becomes a line break, a
 * tab a tab. Everything else in the file is kept as it was.
 *
 * With `rows`, a table row holding `{{key.field}}` for a `key` of `rows` is
 * written once per record, its placeholders filled from the record (`field`)
 * and from `values`; with tables in tables that is the innermost such row. A
 * key with no records removes the row. A value is written as it is: braces in
 * it are text.
 *
 * @param b {bytes} the `.docx` template
 * @param values {map of string to string} the value of each placeholder name
 * @param opts? {FillOptions} the records of repeated rows (optional)
 * @return {bytes} the filled `.docx`
 * @throws {Error} kind "docs" for a placeholder without a value (all such names
 *   listed), or a file that is not a DOCX; kind "limit" past the container caps
 * @example
 *   def items as list of map of string to string init [{"name": "Pen", "qty": "2"},
 *       {"name": "Ink", "qty": "1"}];
 *   def out as bytes init docs.fillDocx(fs.readBytes("invoice.docx"), {"customer": "Ada"},
 *       docs.FillOptions{rows: {"items": $items}});
 */
export func fillDocx(b as bytes, values as map of string to string, opts? as FillOptions) as bytes {
    return fillPackage(
        $b,
        "DOCX",
        "word/document.xml",
        DOCX_TEMPLATE_PARTS,
        docxDialect(),
        $values,
        $opts.rows);
}

/**
 * Fill a DOCX template, repeating table rows.
 *
 * @param b {bytes} the `.docx` template
 * @param values {map of string to string} the value of each placeholder name
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {bytes} the filled `.docx`
 * @throws {Error} what `fillDocx` throws
 * @deprecated use `docs.fillDocx` with `docs.FillOptions`; removed in 0.4.0
 */
export func fillDocxWith(
    b as bytes,
    values as map of string to string,
    rows as map of string to list of map of string to string) as bytes {
    return fillDocx($b, $values, FillOptions{rows: $rows});
}

/**
 * Fill the `{{name}}` placeholders of an ODT template, in the body and in the
 * styles part (headers and footers). See `fillDocx`.
 *
 * @param b {bytes} the `.odt` template
 * @param values {map of string to string} the value of each placeholder name
 * @param opts? {FillOptions} the records of repeated rows (optional)
 * @return {bytes} the filled `.odt`
 * @throws {Error} kind "docs" for a placeholder without a value, or a file that
 *   is not an ODT; kind "limit" past the container caps
 */
export func fillOdt(b as bytes, values as map of string to string, opts? as FillOptions) as bytes {
    return fillPackage(
        $b,
        "ODT",
        "content.xml",
        ODT_TEMPLATE_PARTS,
        odtDialect(),
        $values,
        $opts.rows);
}

/**
 * Fill an ODT template, repeating table rows.
 *
 * @param b {bytes} the `.odt` template
 * @param values {map of string to string} the value of each placeholder name
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {bytes} the filled `.odt`
 * @throws {Error} what `fillOdt` throws
 * @deprecated use `docs.fillOdt` with `docs.FillOptions`; removed in 0.4.0
 */
export func fillOdtWith(
    b as bytes,
    values as map of string to string,
    rows as map of string to list of map of string to string) as bytes {
    return fillOdt($b, $values, FillOptions{rows: $rows});
}

/**
 * Fill the template parts of a package and pack it again, every other member
 * (and every member's order, flags and date) as it was.
 *
 * @param b {bytes} the package
 * @param what {string} the format, for messages
 * @param main {string} the member every such package has
 * @param pattern {string} a regex matching the parts to fill
 * @param d {Dialect} the format's dialect
 * @param values {map of string to string} the values
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {bytes} the filled package
 * @throws {Error} kind "docs" for a placeholder without a value, or a file of another format
 */
func fillPackage(
    b as bytes,
    what as string,
    main as string,
    pattern as string,
    d as Dialect,
    values as map of string to string,
    rows as map of string to list of map of string to string) {
    def entries as list of archive.Entry init unzipEntries($b, $what);
    def found as bool init false;
    def out as list of archive.Entry init [];
    for (def e in $entries) {
        if ($e.name == $main) {
            $found = true;
        }
        if (regex.matches($pattern, $e.name)) {
            $e.data = encoding.encode("utf-8", fillXml(entryText($e, $what), $d, $values, $rows));
        }
        $out[] = $e;
    }
    if (not $found) {
        fail("not a " + $what + " file: no " + quoted($main) + " member");
    }
    return archive.pack("zip", $out);
}

/**
 * The placeholder names a DOCX or ODT template holds, in order of first use,
 * each once (a row placeholder as `key.field`).
 *
 * @param b {bytes} the template
 * @return {list of string} the names
 * @throws {Error} kind "docs" for a file that is neither a DOCX nor an ODT
 * @example
 *   docs.placeholders(fs.readBytes("letter.docx"));   # ["name", "date"]
 */
export func placeholders(b as bytes) as list of string {
    def fmt as string init formatOf($b);
    def dialect as Dialect init docxDialect();
    def pattern as string init DOCX_TEMPLATE_PARTS;
    def what as string init "DOCX";
    if ($fmt == "odt") {
        $dialect = odtDialect();
        $pattern = ODT_TEMPLATE_PARTS;
        $what = "ODT";
    } elseif ($fmt != "docx") {
        fail("placeholders are read from a DOCX or an ODT, not " + quoted($fmt));
    }
    def names as list of string init [];
    def seen as map of string to bool init {};
    for (def e in unzipEntries($b, $what)) {
        if (not regex.matches($pattern, $e.name)) {
            continue;
        }
        def tokens as list of string init xmlTokens(entryText($e, $what));
        for (def seg in paragraphSegments($tokens, $dialect)) {
            for (def p in findPlaceholders(segmentText($tokens, $seg))) {
                if (not maps.has($seen, $p[2])) {
                    $seen[$p[2]] = true;
                    $names[] = $p[2];
                }
            }
        }
    }
    return $names;
}

/**
 * A member's text as UTF-8.
 *
 * @param e {archive.Entry} the member
 * @param what {string} the format, for messages
 * @return {string} its text
 * @throws {Error} kind "docs" when it is not UTF-8
 */
func entryText(e as archive.Entry, what as string) {
    def out as string init "";
    try {
        $out = encoding.decode("utf-8", $e.data);
    } catch (err) {
        fail($what + " member " + quoted($e.name) + " is not UTF-8");
    }
    return $out;
}

/**
 * Split XML into tokens: text at even indices, a tag (or a comment, CDATA
 * section, declaration or processing instruction) at odd ones. Joining the
 * tokens gives the input back.
 *
 * @param s {string} the XML
 * @return {list of string} the tokens
 * @throws {Error} kind "docs" for a `<` without its `>`
 */
func xmlTokens(s as string) {
    def pieces as list of string init strings.split($s, "<");
    def out as list of string init [$pieces[0]];
    def i as int init 1;
    while ($i < len($pieces)) {
        def tag as string init "<" + $pieces[$i];
        $i = $i + 1;
        # A comment, CDATA section or processing instruction may hold `<`:
        # rejoin pieces until its end.
        def close as string init specialEnd($tag);
        if ($close != "") {
            while (strings.indexOf($tag, $close) < 0 and $i < len($pieces)) {
                $tag = $tag + "<" + $pieces[$i];
                $i = $i + 1;
            }
        }
        def end as int init tagEnd($tag);
        if ($end < 0) {
            fail("malformed XML: a tag without `>` near " + quoted($tag));
        }
        $out[] = $tag[..$end + 1];
        $out[] = $tag[$end + 1..];
    }
    return $out;
}

/**
 * What ends a markup token that is not a tag: `-->` for a comment, `]]>` for
 * a CDATA section, `?>` for a processing instruction.
 *
 * @param tag {string} text starting with `<`
 * @return {string} the terminator, or `""` for a tag or declaration
 */
func specialEnd(tag as string) {
    if (strings.startsWith($tag, "<!--")) {
        return "-->";
    }
    if (strings.startsWith($tag, "<![CDATA[")) {
        return "]]>";
    }
    if (strings.startsWith($tag, "<?")) {
        return "?>";
    }
    return "";
}

/**
 * The index of the `>` that ends a markup token. In a tag, a `>` inside a
 * quoted attribute value does not count; the scan runs left to right, so
 * the other quote character inside a value (`"Client's name"`) is text.
 *
 * @param tag {string} text starting with `<`
 * @return {int} the index, or -1
 */
func tagEnd(tag as string) {
    def close as string init specialEnd($tag);
    if ($close != "") {
        def c as int init strings.indexOf($tag, $close);
        if ($c < 0) {
            return -1;
        }
        return $c + len($close) - 1;
    }
    def from as int init 1;
    repeat {
        def gt as int init strings.indexOf($tag, ">", $from);
        if ($gt < 0) {
            return -1;
        }
        def dq as int init strings.indexOf($tag, "\"", $from);
        def sq as int init strings.indexOf($tag, "'", $from);
        if ($dq > $gt) {
            $dq = -1;
        }
        if ($sq > $gt) {
            $sq = -1;
        }
        if ($dq < 0 and $sq < 0) {
            return $gt;
        }
        # The first quote opens a value; skip to the same quote that closes it.
        def open as int init $dq;
        def q as string init "\"";
        if ($dq < 0 or ($sq >= 0 and $sq < $dq)) {
            $open = $sq;
            $q = "'";
        }
        def shut as int init strings.indexOf($tag, $q, $open + 1);
        if ($shut < 0) {
            return -1;
        }
        $from = $shut + 1;
    } until (false);
}

/**
 * A tag token's name, without `<`, `/` and attributes.
 *
 * @param tag {string} the tag token
 * @return {string} the name
 */
func tagName(tag as string) {
    def m as regex.Match init regex.find("^</?([^\\s/>]+)", $tag);
    if ($m.start < 0) {
        return "";
    }
    return $m.groups[0];
}

/**
 * Whether a tag token opens an element (not a closing, empty or special tag).
 *
 * @param tag {string} the tag token
 * @return {bool} whether it opens
 */
func isOpenTag(tag as string) {
    return not strings.startsWith($tag, "</") and not strings.startsWith($tag, "<!") and
        not strings.startsWith($tag, "<?") and not strings.endsWith($tag, "/>");
}

/**
 * The paragraph segments of a token list: for each run of content text
 * between two paragraph boundaries, the indices of its text tokens.
 *
 * @param tokens {list of string} the tokens, text first
 * @param d {Dialect} the format's dialect
 * @return {list of list of int} the segments
 */
func paragraphSegments(tokens as list of string, d as Dialect) {
    def out as list of list of int init [];
    def cur as list of int init [];
    def inPara as int init 0;
    for (def i as int init 1; $i < len($tokens); $i = $i + 2) {
        def name as string init tagName($tokens[$i]);
        if (lists.contains($d.paragraphs, $name)) {
            if (len($cur) > 0) {
                $out[] = $cur;
                $cur = [];
            }
            if (strings.startsWith($tokens[$i], "</")) {
                $inPara = $inPara - 1;
            } elseif (isOpenTag($tokens[$i])) {
                $inPara = $inPara + 1;
            }
            # In ODT the text right after a boundary is a paragraph's too.
            if ($d.textTag == "" and $inPara > 0) {
                $cur[] = $i + 1;
            }
            continue;
        }
        if ($inPara <= 0) {
            continue;
        }
        if ($d.textTag == "" or ($name == $d.textTag and isOpenTag($tokens[$i]))) {
            $cur[] = $i + 1;
        }
    }
    if (len($cur) > 0) {
        $out[] = $cur;
    }
    return $out;
}

/**
 * A segment's text, unescaped.
 *
 * @param tokens {list of string} the tokens
 * @param seg {list of int} the segment's text token indices
 * @return {string} the text
 */
func segmentText(tokens as list of string, seg as list of int) {
    def parts as list of string init [];
    for (def k in $seg) {
        $parts[] = xmlUnescape($tokens[$k]);
    }
    return strings.join($parts, "");
}

/**
 * The placeholders in a text: `[start, end, name]` for each `{{name}}`, start
 * and end as rune offsets of the braces. Text between braces that is not a
 * valid name is not a placeholder.
 *
 * @param s {string} the text
 * @return {list of list of string} the placeholders, offsets as decimal strings
 */
func findPlaceholders(s as string) {
    def out as list of list of string init [];
    def from as int init 0;
    repeat {
        def open as int init strings.indexOf($s, '{{', $from);
        if ($open < 0) {
            break;
        }
        def close as int init strings.indexOf($s, '}}', $open + 2);
        if ($close < 0) {
            break;
        }
        def name as string init strings.trim($s[$open + 2..$close]);
        if (regex.matches(PLACEHOLDER_NAME, $name)) {
            $out[] = [convert.toString($open), convert.toString($close + 2), $name];
            $from = $close + 2;
        } else {
            $from = $open + 1;
        }
    } until (false);
    return $out;
}

/**
 * Fill one XML part: repeat the rows, then fill the paragraphs.
 *
 * @param xml {string} the part
 * @param d {Dialect} the format's dialect
 * @param values {map of string to string} the values
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {string} the filled part
 * @throws {Error} kind "docs" for a placeholder without a value
 */
func fillXml(
    xml as string,
    d as Dialect,
    values as map of string to string,
    rows as map of string to list of map of string to string) {
    def tokens as list of string init xmlTokens($xml);
    if (len($rows) == 0) {
        return strings.join(fillTokens($tokens, {}, $d, $values), "");
    }
    def out as FilledRows init expandRows($tokens, $d, $values, $rows, 0);
    return strings.join(fillTokens($out.tokens, $out.done, $d, $values), "");
}

/**
 * The index of the tag that closes the row opened at `i`, counting nested rows.
 *
 * @param tokens {list of string} the tokens
 * @param i {int} the index of the row's open tag
 * @param row {string} the row tag name
 * @return {int} the index of its close tag
 * @throws {Error} kind "docs" for a row without its end
 */
func rowEnd(tokens as list of string, i as int, row as string) {
    def depth as int init 0;
    for (def j as int init $i; $j < len($tokens); $j = $j + 2) {
        def t as string init $tokens[$j];
        if (tagName($t) == $row) {
            if (strings.startsWith($t, "</")) {
                $depth = $depth - 1;
            } elseif (isOpenTag($t)) {
                $depth = $depth + 1;
            }
        }
        if ($depth == 0) {
            return $j;
        }
    }
    fail("malformed XML: a table row without its end");
}

/**
 * Repeat each table row that holds a `{{key.field}}` placeholder of a row
 * key, once per record, filling the copies. The placeholders of a table inside
 * the row belong to that table's rows.
 *
 * @param tokens {list of string} the part's tokens, text first
 * @param d {Dialect} the format's dialect
 * @param values {map of string to string} the values
 * @param rows {map of string to list of map of string to string} records by row key
 * @param depth {int} how many repeated rows the tokens are in
 * @return {FilledRows} the tokens with the rows repeated
 * @throws {Error} kind "docs" for a placeholder without a value; kind "limit"
 *   for repeated rows nested past `MAX_NESTING`
 */
func expandRows(
    tokens as list of string,
    d as Dialect,
    values as map of string to string,
    rows as map of string to list of map of string to string,
    depth as int) {
    checkDepth($depth, "a table row");
    def out as list of string init [$tokens[0]];
    def done as map of int to bool init {};
    def i as int init 1;
    while ($i < len($tokens)) {
        def tag as string init $tokens[$i];
        def key as string init "";
        def j as int init $i;
        if (tagName($tag) == $d.row and isOpenTag($tag)) {
            $j = rowEnd($tokens, $i, $d.row);
            $key = rowKey($tokens[$i..$j + 1], $d, $rows);
        }
        if ($key == "") {
            $out[] = $tag;
            $out[] = $tokens[$i + 1];
            $i = $i + 2;
            continue;
        }
        # What is between the row's open and close tags, text first and last.
        def inner as list of string init $tokens[$i + 1..$j];
        def first as bool init true;
        for (def record in $rows[$key]) {
            def merged as map of string to string init $values;
            for (def f in maps.keys($record)) {
                $merged[$key + "." + $f] = $record[$f];
            }
            if (not $first) {
                $out[] = "";
            }
            $first = false;
            $out[] = $tag;
            def nested as FilledRows init expandRows($inner, $d, $merged, $rows, $depth + 1);
            for (def t in fillTokens($nested.tokens, $nested.done, $d, $merged)) {
                $done[len($out)] = true;
                $out[] = $t;
            }
            $out[] = $tokens[$j];
        }
        if ($first) {
            $out[len($out) - 1] = $out[len($out) - 1] + $tokens[$j + 1];
        } else {
            $out[] = $tokens[$j + 1];
        }
        $i = $j + 2;
    }
    return FilledRows{tokens: $out, done: $done};
}

/**
 * The row key a row's placeholders name, or `""` when it names none. Those
 * in the rows of a table inside it do not count.
 *
 * @param span {list of string} the row's tokens, from its open tag to its close tag
 * @param d {Dialect} the format's dialect
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {string} the key
 */
func rowKey(
    span as list of string,
    d as Dialect,
    rows as map of string to list of map of string to string) {
    def tokens as list of string init [""];
    def depth as int init 0;
    for (def i as int init 0; $i < len($span); $i = $i + 2) {
        if (tagName($span[$i]) == $d.row) {
            if (strings.startsWith($span[$i], "</")) {
                $depth = $depth - 1;
            } elseif (isOpenTag($span[$i])) {
                $depth = $depth + 1;
            }
        }
        $tokens[] = $span[$i];
        # The text after a tag; a nested row's is blanked, its tags kept.
        if ($i + 1 < len($span) and $depth <= 1) {
            $tokens[] = $span[$i + 1];
        } else {
            $tokens[] = "";
        }
    }
    for (def seg in paragraphSegments($tokens, $d)) {
        for (def p in findPlaceholders(segmentText($tokens, $seg))) {
            def dot as int init strings.indexOf($p[2], ".");
            if ($dot > 0 and maps.has($rows, $p[2][..$dot])) {
                return $p[2][..$dot];
            }
        }
    }
    return "";
}

/**
 * Fill the placeholders of every paragraph in a token list.
 *
 * @param tokens {list of string} the tokens, text first
 * @param done {map of int to bool} the indices of text that is filled already
 * @param d {Dialect} the format's dialect
 * @param values {map of string to string} the values
 * @return {list of string} the filled tokens
 * @throws {Error} kind "docs" for a placeholder without a value, every such name listed
 */
func fillTokens(
    tokens as list of string,
    done as map of int to bool,
    d as Dialect,
    values as map of string to string) {
    def out as list of string init $tokens;
    def missing as list of string init [];
    for (def seg in paragraphSegments($tokens, $d)) {
        def at as list of int init [];
        # Each token's text up to the placeholders replaced so far, and what was
        # written after it.
        def pieces as list of string init [];
        def tails as list of string init [];
        def changed as list of bool init [];
        for (def k in $seg) {
            if (maps.has($done, $k)) {
                continue;
            }
            $at[] = $k;
            $pieces[] = xmlUnescape($tokens[$k]);
            $tails[] = "";
            $changed[] = false;
        }
        def found as list of list of string init findPlaceholders(strings.join($pieces, ""));
        # From the last placeholder back, so the offsets of earlier ones hold.
        for (def fi as int init len($found) - 1; $fi >= 0; $fi = $fi - 1) {
            def name as string init $found[$fi][2];
            if (not maps.has($values, $name)) {
                if (not lists.contains($missing, $name)) {
                    $missing[] = $name;
                }
                continue;
            }
            def s as int init convert.toInt($found[$fi][0]);
            def e as int init convert.toInt($found[$fi][1]);
            def lo as int init 0;
            for (def pi in 0..len($pieces)) {
                def plen as int init len($pieces[$pi]);
                def hi as int init $lo + $plen;
                if ($plen > 0 and $lo < $e and $s < $hi) {
                    def mid as string init "";
                    if ($s >= $lo) {
                        $mid = writeTemplateText($values[$name], $d);
                    }
                    $tails[$pi] = $mid + xmlText($pieces[$pi][math.min($e - $lo, $plen)..]) +
                        $tails[$pi];
                    $pieces[$pi] = $pieces[$pi][..math.max($s - $lo, 0)];
                    $changed[$pi] = true;
                }
                $lo = $hi;
            }
        }
        for (def pi in 0..len($at)) {
            if ($changed[$pi]) {
                $out[$at[$pi]] = xmlText($pieces[$pi]) + $tails[$pi];
                if (not $d.odt) {
                    $out[$at[$pi] - 1] = preserveSpace($out[$at[$pi] - 1]);
                }
            }
        }
    }
    if (len($missing) > 0) {
        fail("no value for placeholder(s) " + strings.join($missing, ", "));
    }
    return $out;
}

/**
 * A value as the format writes it: escaped, a line end as a break, a tab as a
 * tab, and in ODT the spaces it would collapse or drop as `text:s`.
 *
 * @param s {string} the value
 * @param d {Dialect} the format's dialect
 * @return {string} the XML
 */
func writeTemplateText(s as string, d as Dialect) {
    def br as string init "</w:t><w:br/><w:t xml:space=\"preserve\">";
    def tb as string init "</w:t><w:tab/><w:t xml:space=\"preserve\">";
    if ($d.odt) {
        $br = "<text:line-break/>";
        $tb = "<text:tab/>";
    }
    def lines as list of string init [];
    for (def line in strings.split(lineFeeds($s), "\n")) {
        def cells as list of string init [];
        for (def c in strings.split($line, "\t")) {
            def esc as string init xmlText($c);
            if ($d.odt) {
                $esc = odtKeepEnd(odtTextRun($c));
            }
            $cells[] = $esc;
        }
        $lines[] = strings.join($cells, $tb);
    }
    return strings.join($lines, $br);
}

/**
 * A `w:t` open tag with `xml:space="preserve"`, so filled text keeps its
 * leading and trailing spaces.
 *
 * @param tag {string} the tag token
 * @return {string} the tag
 */
func preserveSpace(tag as string) {
    if (strings.indexOf($tag, "xml:space") >= 0) {
        return $tag;
    }
    return "<w:t xml:space=\"preserve\"" + $tag[4..];
}
