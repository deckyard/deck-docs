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

/** A tag from its `<` to the first `>` outside a quoted attribute value. */
def const TAG_END as string init "^<(?:[^\"'>]|\"[^\"]*\"|'[^']*')*>";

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
 * @field done {list of bool} for each token, whether a repeated row already filled it
 */
def struct FilledRows {
    tokens as list of string,
    done as list of bool
};

/**
 * What the parts of one template use of the caps, each copy of a repeated row
 * counted.
 *
 * @field tags {int} tags, comments and processing instructions, against `MAX_TAGS`
 * @field chars {int} characters of XML, against `MAX_INFLATED`
 */
def struct TemplateUse {
    tags as int,
    chars as int
};

/**
 * A table row of a template part.
 *
 * @field end {int} the index of its close tag
 * @field key {string} the row key its placeholders name, or `""`
 */
def struct RowSpan {
    end as int,
    key as string
};

/**
 * A filled part.
 *
 * @field xml {string} the part
 * @field used {TemplateUse} what the template has used, this part included
 */
def struct FilledPart {
    xml as string,
    used as TemplateUse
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
 *   listed), or a file that is not a DOCX; kind "limit" past the container
 *   caps, or past `MAX_TAGS` tags with the repeated rows written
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
 * Fill the `{{name}}` placeholders of an ODT template, in the body and in the
 * styles part (headers and footers). See `fillDocx`.
 *
 * @param b {bytes} the `.odt` template
 * @param values {map of string to string} the value of each placeholder name
 * @param opts? {FillOptions} the records of repeated rows (optional)
 * @return {bytes} the filled `.odt`
 * @throws {Error} kind "docs" for a placeholder without a value, or a file that
 *   is not an ODT; kind "limit" past the container caps, or past `MAX_TAGS`
 *   tags with the repeated rows written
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
 * @throws {Error} kind "docs" for a placeholder without a value, or a file of
 *   another format; kind "limit" past a cap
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
    def used as TemplateUse init TemplateUse{tags: 0, chars: 0};
    def out as list of archive.Entry init [];
    for (def e in $entries) {
        if ($e.name == $main) {
            $found = true;
        }
        if (regex.matches($pattern, $e.name)) {
            def part as FilledPart init fillXml(entryText($e, $what), $d, $values, $rows, $used);
            $used = $part.used;
            $e.data = encoding.encode("utf-8", $part.xml);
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
 * @throws {Error} kind "docs" for a file that is neither a DOCX nor an ODT;
 *   kind "limit" past the container caps or `MAX_TAGS` tags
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
    def used as TemplateUse init TemplateUse{tags: 0, chars: 0};
    for (def e in unzipEntries($b, $what)) {
        if (not regex.matches($pattern, $e.name)) {
            continue;
        }
        def part as string init entryText($e, $what);
        $used = chargeTemplate($used, strings.count($part, "<"), len($part));
        def tokens as list of string init xmlTokens($part);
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
        # rejoin pieces until its end, which holds none.
        def close as string init specialEnd($tag);
        if ($close != "" and strings.indexOf($tag, $close) < 0) {
            def from as int init $i;
            def open as bool init true;
            while ($open and $i < len($pieces)) {
                $open = strings.indexOf($pieces[$i], $close) < 0;
                $i = $i + 1;
            }
            $tag = $tag + "<" + strings.join($pieces[$from..$i], "<");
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
 * quoted attribute value does not count; the other quote character inside a
 * value (`"Client's name"`) is text.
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
    # Everything up to the first `>` that is not in a quoted value.
    def m as regex.Match init regex.find(TAG_END, $tag);
    if ($m.start < 0) {
        return -1;
    }
    return $m.end - 1;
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
        # A name holds no brace, so only the last `{{` before the `}}` opens one.
        def before as string init $s[$open..$close];
        def last as int init strings.lastIndexOf($before, '{{');
        def name as string init strings.trim($before[$last + 2..]);
        if (regex.matches(PLACEHOLDER_NAME, $name)) {
            $out[] = [convert.toString($open + $last), convert.toString($close + 2), $name];
            $from = $close + 2;
        } else {
            $from = $close;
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
 * @param used {TemplateUse} what the template's earlier parts used
 * @return {FilledPart} the filled part
 * @throws {Error} kind "docs" for a placeholder without a value; kind "limit"
 *   past `MAX_TAGS` or `MAX_INFLATED`
 */
func fillXml(
    xml as string,
    d as Dialect,
    values as map of string to string,
    rows as map of string to list of map of string to string,
    used as TemplateUse) {
    def spent as TemplateUse init chargeTemplate($used, strings.count($xml, "<"), len($xml));
    def tokens as list of string init xmlTokens($xml);
    if (len($rows) == 0) {
        return FilledPart{
            xml: strings.join(fillTokens($tokens, [], $d, $values), ""),
            used: $spent
        };
    }
    def spans as map of int to RowSpan init templateRows($tokens, $d, $rows);
    $spent = chargeRows($used, $tokens, $spans, $rows);
    def out as FilledRows init expandRows($tokens, 0, len($tokens), $spans, $d, $values, $rows, 0);
    return FilledPart{
        xml: strings.join(fillTokens($out.tokens, $out.done, $d, $values), ""),
        used: $spent
    };
}

/**
 * Count tags and characters a template's parts hold or its repeated rows
 * write.
 *
 * @param used {TemplateUse} the use so far
 * @param tags {int} the tags to add
 * @param chars {int} the characters to add
 * @return {TemplateUse} the sum
 * @throws {Error} kind "limit" past `MAX_TAGS` tags or `MAX_INFLATED` characters
 */
func chargeTemplate(used as TemplateUse, tags as int, chars as int) {
    def out as TemplateUse init TemplateUse{tags: $used.tags + $tags, chars: $used.chars + $chars};
    if ($out.tags > MAX_TAGS) {
        failLimit("a template of more than " + convert.toString(MAX_TAGS) +
            " tags, its repeated rows written out");
    }
    if ($out.chars > MAX_INFLATED) {
        failLimit("a template of more than " + convert.toString(MAX_INFLATED) +
            " characters, its repeated rows written out");
    }
    return $out;
}

/**
 * Find a part's table rows: where each ends and which row key its
 * placeholders name, `""` for none. A placeholder belongs to the innermost row
 * around it, so those in the rows of a table inside a row do not count for it.
 *
 * @param tokens {list of string} the part's tokens, text first
 * @param d {Dialect} the format's dialect
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {map of int to RowSpan} each row by the index of its open tag
 * @throws {Error} kind "docs" for a row without its end
 */
func templateRows(
    tokens as list of string,
    d as Dialect,
    rows as map of string to list of map of string to string) {
    def out as map of int to RowSpan init {};
    # The open rows; entries past top are stale.
    def opens as list of int init [];
    def top as int init -1;
    # The innermost row around the text after each tag, -1 for none.
    def owners as list of int init [];
    for (def i as int init 1; $i < len($tokens); $i = $i + 2) {
        if (tagName($tokens[$i]) == $d.row) {
            if (strings.startsWith($tokens[$i], "</")) {
                if ($top >= 0) {
                    $out[$opens[$top]] = RowSpan{end: $i, key: ""};
                    $top = $top - 1;
                }
            } elseif (isOpenTag($tokens[$i])) {
                $top = $top + 1;
                if ($top == len($opens)) {
                    $opens[] = $i;
                } else {
                    $opens[$top] = $i;
                }
            }
        }
        if ($top >= 0) {
            $owners[] = $opens[$top];
        } else {
            $owners[] = -1;
        }
    }
    if ($top >= 0) {
        fail("malformed XML: a table row without its end");
    }
    if (len($out) == 0) {
        return $out;
    }
    for (def seg in paragraphSegments($tokens, $d)) {
        def texts as map of int to list of string init {};
        for (def k in $seg) {
            def row as int init $owners[$k // 2 - 1];
            if ($row >= 0 and $out[$row].key == "") {
                if (not maps.has($texts, $row)) {
                    $texts[$row] = [];
                }
                $texts[$row][] = xmlUnescape($tokens[$k]);
            }
        }
        for (def row in maps.keys($texts)) {
            for (def p in findPlaceholders(strings.join($texts[$row], ""))) {
                def dot as int init strings.indexOf($p[2], ".");
                if ($dot > 0 and maps.has($rows, $p[2][..$dot])) {
                    $out[$row].key = $p[2][..$dot];
                    break;
                }
            }
        }
    }
    return $out;
}

/**
 * Count what a part holds once its rows are repeated, before any copy is
 * made: rows repeated inside repeated rows multiply.
 *
 * @param used {TemplateUse} what the template's earlier parts used
 * @param tokens {list of string} the part's tokens, text first
 * @param spans {map of int to RowSpan} the part's rows
 * @param rows {map of string to list of map of string to string} records by row key
 * @return {TemplateUse} the use with the part added
 * @throws {Error} kind "limit" past `MAX_TAGS` or `MAX_INFLATED`
 */
func chargeRows(
    used as TemplateUse,
    tokens as list of string,
    spans as map of int to RowSpan,
    rows as map of string to list of map of string to string) {
    def out as TemplateUse init chargeTemplate($used, 0, len($tokens[0]));
    # How often the tag at hand is written, and for each repeated row around it
    # the index of its close tag and the count outside it; entries past top are
    # stale.
    def times as int init 1;
    def ends as list of int init [];
    def outside as list of int init [];
    def top as int init -1;
    for (def i as int init 1; $i < len($tokens); $i = $i + 2) {
        if (maps.has($spans, $i) and $spans[$i].key != "") {
            $top = $top + 1;
            if ($top == len($ends)) {
                $ends[] = 0;
                $outside[] = 0;
            }
            $ends[$top] = $spans[$i].end;
            $outside[$top] = $times;
            # Past the cap the exact count does not matter; it must not overflow.
            $times = math.min($times * len($rows[$spans[$i].key]), MAX_TAGS + 1);
        }
        def size as int init len($tokens[$i]) * $times;
        def tags as int init $times;
        if ($top >= 0 and $ends[$top] == $i) {
            $times = $outside[$top];
            $top = $top - 1;
        }
        $out = chargeTemplate($out, $tags, $size + len($tokens[$i + 1]) * $times);
    }
    return $out;
}

/**
 * Repeat each table row that holds a `{{key.field}}` placeholder of a row
 * key, once per record, filling the copies. The placeholders of a table inside
 * the row belong to that table's rows.
 *
 * @param tokens {list of string} the part's tokens, text first
 * @param from {int} the index of the first token to write, a text
 * @param stop {int} the index after the last one
 * @param spans {map of int to RowSpan} the part's rows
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
    from as int,
    stop as int,
    spans as map of int to RowSpan,
    d as Dialect,
    values as map of string to string,
    rows as map of string to list of map of string to string,
    depth as int) {
    checkDepth($depth, "a table row");
    def out as list of string init [$tokens[$from]];
    def done as list of bool init [false];
    def i as int init $from + 1;
    while ($i < $stop) {
        if (not maps.has($spans, $i) or $spans[$i].key == "") {
            $out[] = $tokens[$i];
            $out[] = $tokens[$i + 1];
            $done[] = false;
            $done[] = false;
            $i = $i + 2;
            continue;
        }
        def key as string init $spans[$i].key;
        def j as int init $spans[$i].end;
        def first as bool init true;
        for (def record in $rows[$key]) {
            def merged as map of string to string init $values;
            for (def f in maps.keys($record)) {
                $merged[$key + "." + $f] = $record[$f];
            }
            if (not $first) {
                $out[] = "";
                $done[] = false;
            }
            $first = false;
            $out[] = $tokens[$i];
            $done[] = false;
            # What is between the row's open and close tags, text first and last.
            def nested as FilledRows init expandRows(
                $tokens,
                $i + 1,
                $j,
                $spans,
                $d,
                $merged,
                $rows,
                $depth + 1);
            for (def t in fillTokens($nested.tokens, $nested.done, $d, $merged)) {
                $out[] = $t;
                $done[] = true;
            }
            $out[] = $tokens[$j];
            $done[] = false;
        }
        if ($first) {
            $out[len($out) - 1] = $out[len($out) - 1] + $tokens[$j + 1];
        } else {
            $out[] = $tokens[$j + 1];
            $done[] = false;
        }
        $i = $j + 2;
    }
    return FilledRows{tokens: $out, done: $done};
}

/**
 * Fill the placeholders of every paragraph in a token list.
 *
 * @param tokens {list of string} the tokens, text first
 * @param done {list of bool} for each token, whether it is filled already, or
 *   empty when none is
 * @param d {Dialect} the format's dialect
 * @param values {map of string to string} the values
 * @return {list of string} the filled tokens
 * @throws {Error} kind "docs" for a placeholder without a value, every such name listed
 */
func fillTokens(
    tokens as list of string,
    done as list of bool,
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
        # Where each token's text starts and ends in the paragraph's.
        def starts as list of int init [];
        def ends as list of int init [];
        def length as int init 0;
        for (def k in $seg) {
            if ($k < len($done) and $done[$k]) {
                continue;
            }
            def piece as string init xmlUnescape($tokens[$k]);
            $at[] = $k;
            $pieces[] = $piece;
            $tails[] = "";
            $changed[] = false;
            $starts[] = $length;
            $length = $length + len($piece);
            $ends[] = $length;
        }
        def found as list of list of string init findPlaceholders(strings.join($pieces, ""));
        # From the last placeholder back, so the offsets of earlier ones hold;
        # `hi` is the last token that may hold a part of it.
        def hi as int init len($pieces) - 1;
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
            while ($hi >= 0 and $starts[$hi] >= $e) {
                $hi = $hi - 1;
            }
            for (def pi as int init $hi; $pi >= 0 and $ends[$pi] > $s; $pi = $pi - 1) {
                def lo as int init $starts[$pi];
                def plen as int init len($pieces[$pi]);
                if ($plen > 0) {
                    def mid as string init "";
                    if ($s >= $lo) {
                        $mid = writeTemplateText($values[$name], $d);
                    }
                    $tails[$pi] = $mid + xmlText($pieces[$pi][math.min($e - $lo, $plen)..]) +
                        $tails[$pi];
                    $pieces[$pi] = $pieces[$pi][..math.max($s - $lo, 0)];
                    $changed[$pi] = true;
                }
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
