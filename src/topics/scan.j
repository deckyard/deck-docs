# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# docs - the element scanner the XML codecs walk a document with.
# Spliced into docs.j via include - not a standalone module.
#
# Forked from @deckyard/sheets (which took it from @deckyard/geo); the copies
# are free to diverge. ODT paragraphs are mixed content (`a<span>B</span>b`),
# which a decoded `xml` tree flattens out of order, so they are walked here.
# Needs fail, failLimit, quoted, isGeneric, localName and xmlUnescape from core.j.
#
# `rootNode` has core `xml` check the whole part before anything is walked,
# and the walk functions rely on it: in a checked part every `<` outside a
# comment, a CDATA section or a processing instruction starts a tag, and each
# element is closed by its own name.

/**
 * Where one element sits in a buffer.
 *
 * Byte offsets into the buffer the scanner was handed, not rune offsets:
 * `binary.indexOf` works in bytes and scans at native speed, where
 * `strings.indexOf` would have to decode the whole document to count runes.
 *
 * @field name {string} the tag as written, namespace prefix and all
 * @field start {int} the offset of the opening `<`
 * @field end {int} the offset just past the element
 * @field openEnd {int} the offset just past the `>` of the open tag
 * @field innerEnd {int} the offset of the `<` that closes the element
 * @field closed {bool} whether a closing tag was found; always true for a
 *   node the scanner returns, which refuses an unclosed element
 */
def struct Node {
    name as string,
    start as int,
    end as int,
    openEnd as int,
    innerEnd as int,
    closed as bool
};

/** The byte value of `<`. */
def const LT as int init 0x3c;

# The one-byte needles below are what turn the scan from an interpreted loop
# per byte into one `binary.indexOf` per element: `binary` scans at native
# speed, and `bytes` has no literal, so each probe is built once here rather
# than converted on every call.

/** `<` as a one-byte buffer, for `binary.indexOf`. */
def const LT_PROBE as bytes init encoding.encode("utf-8", "<");

/** `>` as a one-byte buffer. */
def const GT_PROBE as bytes init encoding.encode("utf-8", ">");

/** `=` as a one-byte buffer. */
def const EQ_PROBE as bytes init encoding.encode("utf-8", "=");

/** A space as a one-byte buffer. */
def const SPACE_PROBE as bytes init encoding.encode("utf-8", " ");

/** A double quote as a one-byte buffer. */
def const DQUOTE_PROBE as bytes init encoding.encode("utf-8", "\"");

/** A single quote as a one-byte buffer. */
def const SQUOTE_PROBE as bytes init encoding.encode("utf-8", "'");

/** The opening of a CDATA section. */
def const CDATA_PROBE as bytes init encoding.encode("utf-8", "<![CDATA[");

/** The end of a CDATA section. */
def const CDATA_END_PROBE as bytes init encoding.encode("utf-8", "]]>");

/** The opening of a comment. */
def const COMMENT_PROBE as bytes init encoding.encode("utf-8", "<!--");

/** The end of a comment. */
def const COMMENT_END_PROBE as bytes init encoding.encode("utf-8", "-->");

/** The opening of a comment, CDATA section or declaration. */
def const BANG_PROBE as bytes init encoding.encode("utf-8", "<!");

/** The opening of a processing instruction. */
def const PI_PROBE as bytes init encoding.encode("utf-8", "<?");

/** The end of a processing instruction. */
def const PI_END_PROBE as bytes init encoding.encode("utf-8", "?>");

/** The UTF-8 byte order mark. */
def const BOM_PROBE as bytes init encoding.encode("utf-8", "\uFEFF");

/** The byte value of `>`. */
def const GT as int init 0x3e;

/** The byte value of `/`. */
def const SLASH as int init 0x2f;

/** The byte value of `!`. */
def const BANG as int init 0x21;

/** The byte value of `?`. */
def const QUESTION as int init 0x3f;

/**
 * How deep elements may nest in one XML part before `rootNode` gives up with
 * kind "limit". Above what any reader accepts (`MAX_NESTING` counts lists,
 * tables and spans, each several elements deep), so it is a backstop that
 * fires before anything walks a hostile part.
 */
def const XML_MAX_DEPTH as int init 400;

/**
 * Whether a byte ends an XML name.
 *
 * Whitespace, `>` and `/` are the only things that can follow a tag name, so
 * this is what tells `<row>` from `<rowBreaks>` without a regex.
 *
 * @param b {int} the byte to test
 * @return {bool} whether the byte terminates a name
 */
func isNameEnd(b as int) {
    return $b == GT or $b == SLASH or $b == 0x20 or $b == 0x09 or $b == 0x0a or $b == 0x0d;
}

/**
 * The next direct element child at or after an offset.
 *
 * The streaming half of the scanner, and the reason a sheet of any size
 * costs the same memory as a short one. {@link childNodes} is the convenient
 * form, but it materialises a list - and a `<sheetData>` has as many children
 * as the sheet has rows, so for 50,000 rows that list is the largest thing in
 * the program. A reader that only ever holds one child at a time walks the same
 * document in a fraction of the memory.
 *
 * Comments, processing instructions and CDATA sections are skipped; text
 * between the children is passed over (see {@link nextElement} for a
 * container that holds elements only).
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {Node} the next child, or a node with `start` `-1` when there is none
 * @throws {Error} kind "docs" for a stray close tag, an unterminated tag,
 *   comment or section, a declaration, or an element that is not closed
 * @example
 *   def at as int init $node.openEnd;
 *   def child as Node init nextChild($src, $at, $node.innerEnd);
 *   while (isNode($child)) {
 *       $child = nextChild($src, $child.end, $node.innerEnd);
 *   }
 */
func nextChild(src as bytes, from as int, limit as int) {
    def at as int init math.max($from, 0);
    def stop as int init math.min($limit, len($src));
    while ($at < $stop) {
        def lt as int init binary.indexOf($src, LT_PROBE, $at, $stop);
        if ($lt < 0) {
            return missingNode();
        }
        # the common case first: a `<` that opens an element
        if ($lt + 1 < $stop) {
            def next as int init $src[$lt + 1];
            if ($next != SLASH and $next != BANG and $next != QUESTION) {
                return readNode($src, $lt, $stop);
            }
        }
        def skip as int init skipNonElement($src, $lt, $stop);
        if ($skip < 0) {
            return readNode($src, $lt, $stop);
        }
        $at = $skip;
    }
    return missingNode();
}

/**
 * The next direct element child of a container that holds elements only.
 *
 * As {@link nextChild}, but the text before the child (or before `limit`
 * when there is none) must be white space: a body, a list or a table row
 * holds no character data of its own, and text there is a malformed document
 * rather than something to drop.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {Node} the next child, or a node with `start` `-1` when there is none
 * @throws {Error} kind "docs" for text outside an element, and as {@link nextChild}
 */
func nextElement(src as bytes, from as int, limit as int) {
    def child as Node init nextChild($src, $from, $limit);
    def stop as int init $limit;
    if (isNode($child)) {
        $stop = $child.start;
    }
    if ($stop > $from) {
        def between as string init charData($src, $from, $stop);
        if (strings.trim($between) != "") {
            fail("text where only elements belong: " + quoted(strings.trim($between)));
        }
    }
    return $child;
}

/**
 * The direct element children of a byte range, as a list.
 *
 * Convenient where the count is small and known to be - a document's header, a
 * row's cells. For the children of a `<sheetData>` or an ODS `<table:table>`,
 * which can number in the tens of thousands, walk them with
 * {@link nextChild} instead.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {list of Node} the direct children, in document order
 * @throws {Error} kind "docs" as {@link nextChild}
 */
func childNodes(src as bytes, from as int, limit as int) {
    def out as list of Node init [];
    def child as Node init nextChild($src, $from, $limit);
    while (isNode($child)) {
        $out[] = $child;
        $child = nextChild($src, $child.end, $limit);
    }
    return $out;
}

/**
 * The direct element children of a container that holds elements only.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {list of Node} the direct children, in document order
 * @throws {Error} kind "docs" as {@link nextElement}
 */
func elementNodes(src as bytes, from as int, limit as int) {
    def out as list of Node init [];
    def child as Node init nextElement($src, $from, $limit);
    while (isNode($child)) {
        $out[] = $child;
        $child = nextElement($src, $child.end, $limit);
    }
    return $out;
}

/**
 * A node that points at nothing.
 *
 * @return {Node} a node whose `start` is `-1`
 */
func missingNode() {
    return Node{name: "", start: -1, end: 0, openEnd: 0, innerEnd: 0, closed: false};
}

/**
 * Step over a comment, processing instruction or CDATA section.
 *
 * @param src {bytes} the whole document
 * @param lt {int} the offset of a `<`
 * @param limit {int} the offset to stop at
 * @return {int} where to resume, or `-1` when the `<` opens an element
 * @throws {Error} kind "docs" for a close tag (none can stand where an element
 *   may start), a declaration, or a comment, instruction or section that is
 *   not closed before `limit`
 */
func skipNonElement(src as bytes, lt as int, limit as int) {
    if ($lt + 1 >= $limit) {
        fail("a `<` that opens nothing");
    }
    def next as int init $src[$lt + 1];
    if ($next == SLASH) {
        fail("a close tag with no element to close: " + snippet($src, $lt, $limit));
    }
    if ($next == QUESTION) {
        return skipTo($src, $lt + 2, PI_END_PROBE, $limit, "a processing instruction");
    }
    if ($next != BANG) {
        return -1;
    }
    if (matchesAt($src, $lt, CDATA_PROBE)) {
        return skipTo($src, $lt + 9, CDATA_END_PROBE, $limit, "a CDATA section");
    }
    if (matchesAt($src, $lt, COMMENT_PROBE)) {
        return skipTo($src, $lt + 4, COMMENT_END_PROBE, $limit, "a comment");
    }
    fail("a declaration (DOCTYPE, ENTITY) is not supported: " + snippet($src, $lt, $limit));
}

/**
 * The offset just past the next occurrence of a terminator.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to search from
 * @param probe {bytes} the terminator
 * @param limit {int} the offset to stop at
 * @param what {string} the construct it ends, for the message
 * @return {int} the offset just past the terminator
 * @throws {Error} kind "docs" when the terminator is not there
 */
func skipTo(src as bytes, from as int, probe as bytes, limit as int, what as string) {
    def found as int init indexOfByte($src, $probe, $from, $limit);
    if ($found < 0 or $found + len($probe) > $limit) {
        fail($what + " is not closed");
    }
    return $found + len($probe);
}

/**
 * Read the element that starts at a `<`.
 *
 * @param src {bytes} the whole document
 * @param lt {int} the offset of the opening `<`
 * @param limit {int} the offset to stop at
 * @return {Node} the element
 * @throws {Error} kind "docs" when its open tag is unterminated or it is not
 *   closed before `limit`
 */
func readNode(src as bytes, lt as int, limit as int) {
    def openEnd as int init endOfOpenTag($src, $lt + 1, $limit);
    if ($openEnd < 0) {
        fail("an unterminated tag: " + snippet($src, $lt, $limit));
    }
    def name as string init openTagName($src, $lt, $openEnd);
    if ($src[$openEnd - 2] == SLASH) {
        # <c ... /> - no content, so the element ends where its open tag does
        return Node{
            name: $name,
            start: $lt,
            end: $openEnd,
            openEnd: $openEnd,
            innerEnd: $openEnd - 2,
            closed: true
        };
    }
    def innerEnd as int init matchingClose($src, $name, $openEnd, $limit);
    if ($innerEnd < 0) {
        fail("<" + $name + "> is not closed");
    }
    return Node{
        name: $name,
        start: $lt,
        end: indexOfByte($src, GT_PROBE, $innerEnd, $limit) + 1,
        openEnd: $openEnd,
        innerEnd: $innerEnd,
        closed: true
    };
}

/**
 * The name of the tag that opens at an offset.
 *
 * One native search for the space that usually ends it; the byte loop runs
 * only for a name ended by a tab or a line break.
 *
 * @param src {bytes} the whole document
 * @param lt {int} the offset of the `<`
 * @param openEnd {int} the offset just past the tag's `>`
 * @return {string} the name as written
 */
func openTagName(src as bytes, lt as int, openEnd as int) {
    def stop as int init $openEnd - 1;
    if ($src[$stop - 1] == SLASH) {
        $stop = $stop - 1;
    }
    def space as int init indexOfByte($src, SPACE_PROBE, $lt + 1, $stop);
    if ($space >= 0) {
        $stop = $space;
    }
    def name as string init byteText($src, $lt + 1, $stop);
    if (strings.contains($name, "\n") or strings.contains($name, "\t") or
        strings.contains($name, "\r")) {
        def end as int init $lt + 1;
        while ($end < $stop and not isNameEnd($src[$end])) {
            $end = $end + 1;
        }
        $name = byteText($src, $lt + 1, $end);
    }
    return $name;
}

/**
 * The offset just past the `>` that ends an open tag.
 *
 * Quoted attribute values are stepped over, so a `>` inside one does not end
 * the tag. Driven by native searches for `>` and for the quotes, so the cost
 * is one hop per quoted attribute rather than one step per byte.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset just past the tag name
 * @param limit {int} the offset to stop at
 * @return {int} the offset just past the `>`, or `-1` when there is none
 */
func endOfOpenTag(src as bytes, from as int, limit as int) {
    def stop as int init math.min($limit, len($src));
    if ($from < 0 or $from >= $stop) {
        return -1;
    }
    def at as int init $from;
    def gt as int init binary.indexOf($src, GT_PROBE, $at, $stop);
    while ($gt >= 0) {
        # the nearer quote before the `>`, if any; the probe constants are
        # passed straight to the search: binding a `def const` of a compound
        # type to a local deep-copies it
        def quote as int init binary.indexOf($src, DQUOTE_PROBE, $at, $gt);
        def single as int init -1;
        if ($quote < 0) {
            $single = binary.indexOf($src, SQUOTE_PROBE, $at, $gt);
        } else {
            $single = binary.indexOf($src, SQUOTE_PROBE, $at, $quote);
        }
        def close as int init -1;
        if ($single >= 0) {
            $close = binary.indexOf($src, SQUOTE_PROBE, $single + 1, $stop);
        } elseif ($quote >= 0) {
            $close = binary.indexOf($src, DQUOTE_PROBE, $quote + 1, $stop);
        } else {
            return $gt + 1;
        }
        # a quote opens before the `>`: resume past the closing quote
        if ($close < 0) {
            return -1;
        }
        $at = $close + 1;
        if ($gt < $at) {
            if ($at >= $stop) {
                return -1;
            }
            $gt = binary.indexOf($src, GT_PROBE, $at, $stop);
        }
    }
    return -1;
}

/**
 * The offset of the quote that closes the one at an offset.
 *
 * @param src {bytes} the buffer to search
 * @param quote {int} the offset of the opening quote
 * @param limit {int} the offset to stop at
 * @return {int} the offset of the closing quote, or `-1` when there is none
 */
func closingQuote(src as bytes, quote as int, limit as int) {
    if ($src[$quote] == 0x22) {
        return indexOfByte($src, DQUOTE_PROBE, $quote + 1, $limit);
    }
    return indexOfByte($src, SQUOTE_PROBE, $quote + 1, $limit);
}

/**
 * The offset of the first quote character before a limit.
 *
 * @param src {bytes} the buffer to search
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {int} the offset of the nearer quote, or `-1` when there is none
 */
func nextQuote(src as bytes, from as int, limit as int) {
    def double as int init indexOfByte($src, DQUOTE_PROBE, $from, $limit);
    if ($double >= 0) {
        $limit = $double;
    }
    def single as int init indexOfByte($src, SQUOTE_PROBE, $from, $limit);
    if ($single >= 0) {
        return $single;
    }
    return $double;
}

/**
 * The offset of the `</name>` that closes an element, counting nesting.
 *
 * Hops between the element's own open and close tags and the comments,
 * CDATA sections and processing instructions on the way, each found by a
 * native search that never covers the same bytes twice, so the cost is the
 * length of the element plus one step per tag of its name inside it.
 *
 * @param src {bytes} the whole document
 * @param name {string} the tag as written
 * @param from {int} the offset just past the open tag
 * @param limit {int} the offset to stop at
 * @return {int} the offset of the closing `<`, or `-1` when it is missing
 * @throws {Error} kind "limit" when the element nests in itself past
 *   `XML_MAX_DEPTH`
 */
func matchingClose(src as bytes, name as string, from as int, limit as int) {
    def closeProbe as bytes init probeOf("</" + $name);
    def openProbe as bytes init probeOf("<" + $name);
    def depth as int init 1;
    def at as int init $from;
    def close as int init closeTagAt($src, $closeProbe, $at, $limit);
    # open and special: the next ones before close, or -1 for none before
    # openTo / specialTo
    def open as int init -1;
    def openTo as int init $at;
    def special as int init -1;
    def specialTo as int init $at;
    while ($close >= 0) {
        if ($open < 0 and $openTo < $close) {
            $open = openTagAt($src, $openProbe, math.max($at, $openTo), $close);
            $openTo = $close;
        }
        if ($special < 0 and $specialTo < $close) {
            $special = specialAt($src, math.max($at, $specialTo), $close);
            $specialTo = $close;
        }
        if ($special >= 0 and ($open < 0 or $special < $open)) {
            def end as int init skipNonElement($src, $special, $limit);
            $at = $end;
            $special = -1;
            $specialTo = $end;
            if ($open >= 0 and $open < $end) {
                $open = -1;
                $openTo = $end;
            }
            if ($close < $end) {
                $close = closeTagAt($src, $closeProbe, $end, $limit);
            }
        } elseif ($open >= 0) {
            def openEnd as int init endOfOpenTag($src, $open + len($openProbe), $limit);
            if ($openEnd < 0) {
                return -1;
            }
            if ($src[$openEnd - 2] != SLASH) {
                $depth = $depth + 1;
                if ($depth > XML_MAX_DEPTH) {
                    failLimit("<" + $name + "> nested in itself more than " +
                        convert.toString(XML_MAX_DEPTH) + " deep");
                }
            }
            $at = $openEnd;
            $open = -1;
            $openTo = $openEnd;
            if ($close < $at) {
                $close = closeTagAt($src, $closeProbe, $at, $limit);
            }
        } else {
            $depth = $depth - 1;
            if ($depth == 0) {
                return $close;
            }
            $at = $close + len($closeProbe);
            $close = closeTagAt($src, $closeProbe, $at, $limit);
        }
    }
    return -1;
}

/**
 * The offset of the next comment, CDATA section, declaration or processing
 * instruction.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {int} the offset of its `<`, or `-1` when there is none
 */
func specialAt(src as bytes, from as int, limit as int) {
    $limit = math.min($limit, len($src));
    if ($from < 0 or $from >= $limit) {
        return -1;
    }
    def bang as int init binary.indexOf($src, BANG_PROBE, $from, $limit);
    if ($bang >= 0) {
        $limit = $bang;
    }
    def pi as int init binary.indexOf($src, PI_PROBE, $from, $limit);
    if ($pi >= 0) {
        return $pi;
    }
    return $bang;
}

/**
 * Every element of one tag in a byte range, nested ones included, in
 * document order.
 *
 * Open and close tags are paired in one pass with a stack, so a tag nested in
 * itself a thousand deep costs a thousand steps, not a walk to its end for
 * every level.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @param tag {string} the tag as written, prefix and all
 * @return {list of Node} the elements, by their start
 * @throws {Error} kind "docs" for a close tag with no open one, an element
 *   that is not closed, or an unterminated tag
 */
func elementsNamed(src as bytes, from as int, limit as int, tag as string) {
    def openProbe as bytes init probeOf("<" + $tag);
    def closeProbe as bytes init probeOf("</" + $tag);
    def out as list of Node init [];
    def stack as list of int init [];
    def top as int init 0;
    def open as int init openTagAt($src, $openProbe, $from, $limit);
    def close as int init closeTagAt($src, $closeProbe, $from, $limit);
    def special as int init specialAt($src, $from, $limit);
    while ($open >= 0 or $close >= 0) {
        def first as int init $open;
        if ($first < 0 or ($close >= 0 and $close < $first)) {
            $first = $close;
        }
        if ($special >= 0 and $special < $first) {
            def end as int init skipNonElement($src, $special, $limit);
            if ($open >= 0 and $open < $end) {
                $open = openTagAt($src, $openProbe, $end, $limit);
            }
            if ($close >= 0 and $close < $end) {
                $close = closeTagAt($src, $closeProbe, $end, $limit);
            }
            $special = specialAt($src, $end, $limit);
        } elseif ($first == $open) {
            def openEnd as int init endOfOpenTag($src, $open + len($openProbe), $limit);
            if ($openEnd < 0) {
                fail("an unterminated tag: " + snippet($src, $open, $limit));
            }
            def node as Node init Node{
                name: $tag,
                start: $open,
                end: $openEnd,
                openEnd: $openEnd,
                innerEnd: $openEnd - 2,
                closed: true
            };
            if ($src[$openEnd - 2] != SLASH) {
                $node.closed = false;
                if ($top == len($stack)) {
                    $stack[] = len($out);
                } else {
                    $stack[$top] = len($out);
                }
                $top = $top + 1;
            }
            $out[] = $node;
            $open = openTagAt($src, $openProbe, $openEnd, $limit);
        } else {
            if ($top == 0) {
                fail("</" + $tag + "> closes no element");
            }
            $top = $top - 1;
            def i as int init $stack[$top];
            $out[$i].innerEnd = $close;
            $out[$i].end = indexOfByte($src, GT_PROBE, $close, $limit) + 1;
            $out[$i].closed = true;
            $close = closeTagAt($src, $closeProbe, $close + len($closeProbe), $limit);
        }
    }
    if ($top > 0) {
        fail("<" + $tag + "> is not closed");
    }
    return $out;
}

/**
 * The offset of the next close tag whose name is followed by its `>`.
 *
 * @param src {bytes} the whole document
 * @param closeProbe {bytes} `</` plus the tag name, as bytes
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {int} the offset of the `<`, or `-1` when there is none
 */
func closeTagAt(src as bytes, closeProbe as bytes, from as int, limit as int) {
    def at as int init math.max($from, 0);
    $limit = math.min($limit, len($src));
    while ($at < $limit) {
        def found as int init binary.indexOf($src, $closeProbe, $at, $limit);
        if ($found < 0) {
            return -1;
        }
        if (isCloseEnd($src, $found + len($closeProbe), $limit)) {
            return $found;
        }
        $at = $found + 1;
    }
    return -1;
}

/**
 * The offset of the next open tag whose name ends where the probe does.
 *
 * @param src {bytes} the whole document
 * @param openProbe {bytes} `<` plus the tag name, as bytes
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {int} the offset of the `<`, or `-1` when there is none
 */
func openTagAt(src as bytes, openProbe as bytes, from as int, limit as int) {
    def at as int init math.max($from, 0);
    $limit = math.min($limit, len($src));
    while ($at < $limit) {
        def found as int init binary.indexOf($src, $openProbe, $at, $limit);
        if ($found < 0) {
            return -1;
        }
        def after as int init $found + len($openProbe);
        if ($after >= $limit or isNameEnd($src[$after])) {
            return $found;
        }
        $at = $found + 1;
    }
    return -1;
}

/**
 * Whether a close tag's name is followed by its `>`.
 *
 * @param src {bytes} the whole document
 * @param at {int} the offset just past the name in a `</name` sequence
 * @param limit {int} the offset to stop at
 * @return {bool} whether only whitespace stands between `at` and a `>`
 */
func isCloseEnd(src as bytes, at as int, limit as int) {
    def i as int init $at;
    while ($i < $limit and
        ($src[$i] == 0x20 or $src[$i] == 0x09 or $src[$i] == 0x0a or $src[$i] == 0x0d)) {
        $i = $i + 1;
    }
    return $i < $limit and $src[$i] == GT;
}

/**
 * The offset of the next occurrence of a probe, inside a range.
 *
 * The search must stop at `limit`: a probe that is not in the range would
 * otherwise cost a scan of everything after it, which made reading 3 000
 * Gnumeric style regions superlinear in the file's size. `binary.indexOf`
 * takes the window itself, so nothing is copied out to bound it.
 *
 * @param src {bytes} the buffer to search
 * @param probe {bytes} the bytes to find
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {int} the offset, or `-1` when the probe is not in the range
 */
func indexOfByte(src as bytes, probe as bytes, from as int, limit as int) {
    if ($from < 0 or $from >= $limit) {
        return -1;
    }
    return binary.indexOf($src, $probe, $from, math.min($limit, len($src)));
}

/**
 * Whether a probe stands at an offset.
 *
 * One native slice and one value comparison, rather than a loop per byte. The
 * probe is `bytes` so a caller in a loop converts it once, outside.
 *
 * @param src {bytes} the buffer to test
 * @param at {int} the offset to test at
 * @param probe {bytes} the bytes to look for
 * @return {bool} whether they are there
 */
func matchesAt(src as bytes, at as int, probe as bytes) {
    def size as int init len($probe);
    if ($at < 0 or $at + $size > len($src)) {
        return false;
    }
    return $src[$at..$at + $size] == $probe;
}

/**
 * The offset just past the next occurrence of a literal.
 *
 * @param src {bytes} the buffer to search
 * @param from {int} the offset to start at
 * @param literal {string} the ASCII literal to find
 * @param limit {int} the offset to stop at
 * @return {int} the offset just past it, or `limit` when it is not there
 */
func skipPast(src as bytes, from as int, literal as string, limit as int) {
    def needle as bytes init encoding.encode("utf-8", $literal);
    def found as int init binary.indexOf($src, $needle, $from);
    if ($found < 0 or $found + len($needle) > $limit) {
        return $limit;
    }
    return $found + len($needle);
}

/**
 * One ASCII literal as a byte probe.
 *
 * @param literal {string} the literal to convert
 * @return {bytes} its UTF-8 bytes
 */
func probeOf(literal as string) {
    return encoding.encode("utf-8", $literal);
}

/**
 * A byte range as text.
 *
 * @param src {bytes} the buffer to read from
 * @param from {int} the first offset
 * @param limit {int} the offset to stop at
 * @return {string} the range, decoded as UTF-8
 * @throws {Error} kind "docs" when the range is not valid UTF-8
 */
func byteText(src as bytes, from as int, limit as int) {
    if ($limit <= $from) {
        return "";
    }
    return encoding.decode("utf-8", $src[$from..$limit]);
}

/**
 * The start of the input at an offset, quoted for a message.
 *
 * Cut on a character boundary, so a multi-byte character is never split.
 *
 * @param src {bytes} the buffer
 * @param from {int} the offset to quote from
 * @param limit {int} the offset to stop at
 * @return {string} up to 48 bytes, quoted
 */
func snippet(src as bytes, from as int, limit as int) {
    def stop as int init math.min(math.min($limit, len($src)), $from + 48);
    while ($stop > $from and $stop < len($src) and ($src[$stop] & 0xc0) == 0x80) {
        $stop = $stop - 1;
    }
    def text as string init "";
    try {
        $text = byteText($src, $from, $stop);
    } catch (e) {
        $text = "(not UTF-8)";
    }
    return quoted($text);
}

/**
 * One element, as a standalone XML document.
 *
 * Not used by the codecs, which read leaves in place. It is how a fragment
 * becomes reportable: an error message, or a test, can quote the element it is
 * about without the caller keeping track of offsets.
 *
 * @param src {bytes} the whole document
 * @param node {Node} the element to cut out
 * @return {string} the element and everything inside it
 */
func nodeBytes(src as bytes, node as Node) {
    return byteText($src, $node.start, $node.end);
}

/**
 * The text content of an element, entities resolved.
 *
 * The character data of the element and of the elements inside it, whose
 * tags are dropped; CDATA sections are kept verbatim, comments and processing
 * instructions dropped.
 *
 * @param src {bytes} the whole document
 * @param node {Node} the element to read
 * @return {string} the text, trimmed, with entity references resolved
 */
func nodeText(src as bytes, node as Node) {
    if ($node.innerEnd <= $node.openEnd) {
        return "";
    }
    return strings.trim(charData($src, $node.openEnd, $node.innerEnd));
}

/**
 * The character data of a byte range, entities resolved.
 *
 * CDATA sections are kept verbatim; comments, processing instructions and
 * tags are dropped (the text inside an element is kept).
 *
 * @param src {bytes} the whole document
 * @param from {int} the first offset
 * @param limit {int} the offset to stop at
 * @return {string} the text
 * @throws {Error} kind "docs" for an unknown entity, or a comment, section or
 *   tag that is not closed before `limit`
 */
func charData(src as bytes, from as int, limit as int) {
    def lt as int init indexOfByte($src, LT_PROBE, $from, $limit);
    if ($lt < 0) {
        return xmlUnescape(byteText($src, $from, $limit));
    }
    def parts as list of string init [];
    def at as int init $from;
    while ($lt >= 0) {
        $parts[] = xmlUnescape(byteText($src, $at, $lt));
        if (matchesAt($src, $lt, CDATA_PROBE)) {
            $at = skipTo($src, $lt + 9, CDATA_END_PROBE, $limit, "a CDATA section");
            $parts[] = byteText($src, $lt + 9, $at - 3);
        } elseif ($lt + 1 < $limit and ($src[$lt + 1] == BANG or $src[$lt + 1] == QUESTION)) {
            $at = skipNonElement($src, $lt, $limit);
        } else {
            $at = endOfOpenTag($src, $lt + 1, $limit);
            if ($at < 0) {
                fail("an unterminated tag: " + snippet($src, $lt, $limit));
            }
        }
        $lt = indexOfByte($src, LT_PROBE, $at, $limit);
    }
    $parts[] = xmlUnescape(byteText($src, $at, $limit));
    return strings.join($parts, "");
}

/**
 * The content of every CDATA section in a run of character data.
 *
 * @param raw {string} the element's content as written
 * @return {string} the sections' contents, run together, verbatim
 */
func cdataText(raw as string) {
    def out as string init "";
    def parts as list of string init strings.split($raw, "<![CDATA[");
    for (def i as int init 1; $i < len($parts); $i = $i + 1) {
        def close as int init strings.indexOf($parts[$i], "]]>");
        if ($close < 0) {
            $out = $out + $parts[$i];
        } else {
            $out = $out + $parts[$i][..$close];
        }
    }
    return $out;
}

/**
 * Character data with every tag dropped.
 *
 * A `<name>` that carries markup is not something this deck models, so the
 * markup is dropped and the words are kept.
 *
 * @param raw {string} the element's content as written
 * @return {string} the content with every `<...>` removed
 */
func textOnly(raw as string) {
    def out as string init "";
    def depth as int init 0;
    for (def ch in strings.chars($raw)) {
        if ($ch == "<") {
            $depth = $depth + 1;
        } elseif ($ch == ">") {
            if ($depth > 0) {
                $depth = $depth - 1;
            }
        } elseif ($depth == 0) {
            $out = $out + $ch;
        }
    }
    return $out;
}

/**
 * An attribute of an element, entities resolved.
 *
 * Read straight out of the open tag's bytes, attribute by attribute with
 * native searches, so a name inside another attribute's value is never taken
 * for an attribute. Matched on the attribute's local part, so `table:name`
 * answers to `name`, and tolerant of whitespace around the equals sign, which
 * is legal XML.
 *
 * @param src {bytes} the whole document
 * @param node {Node} the element to read
 * @param name {string} the attribute to read, matched on its local part
 * @return {string} the value, or `""` when the attribute is absent
 * @throws {Error} kind "docs" for an unquoted or unterminated value, or an
 *   unknown entity in the value
 */
func nodeAttr(src as bytes, node as Node, name as string) {
    def stop as int init $node.openEnd - 1;
    def at as int init $node.start + 1 + encoding.lenBytes($node.name);
    if ($at >= $stop) {
        return "";
    }
    # Most lookups are for an attribute the tag does not have, or for its
    # first one: one native search answers both, and the walk below runs only
    # when the name turns up after a quoted value.
    def found as int init binary.indexOf($src, probeOf($name), $at, $stop);
    if ($found < 0) {
        return "";
    }
    if (binary.indexOf($src, DQUOTE_PROBE, $at, $found) < 0 and
        binary.indexOf($src, SQUOTE_PROBE, $at, $found) < 0 and isAttrStart($src, $found)) {
        def eq as int init skipSpaceBytes($src, $found + encoding.lenBytes($name), $stop);
        if (isEquals($src, $eq, $stop)) {
            return attrValueAt($src, $eq + 1, $stop);
        }
    }
    while ($at < $stop) {
        def eq as int init binary.indexOf($src, EQ_PROBE, $at, $stop);
        if ($eq < 0) {
            return "";
        }
        def quote as int init skipSpaceBytes($src, $eq + 1, $stop);
        if ($quote >= $stop or ($src[$quote] != 0x22 and $src[$quote] != 0x27)) {
            fail("an unquoted attribute value in <" + $node.name + ">");
        }
        def close as int init closingQuote($src, $quote, $stop);
        if ($close < 0) {
            fail("an unterminated attribute value in <" + $node.name + ">");
        }
        def attr as string init strings.trim(byteText($src, $at, $eq));
        if ($attr == $name or localName($attr) == $name) {
            return xmlUnescape(byteText($src, $quote + 1, $close));
        }
        $at = $close + 1;
    }
    return "";
}

/**
 * Whether an attribute name begins at an offset.
 *
 * The byte before it must end a previous token: whitespace, or the colon of a
 * namespace prefix. Without this, `name` would match inside `style-name`.
 *
 * @param src {bytes} the whole document
 * @param at {int} the offset the name would start at
 * @return {bool} whether a name starts there
 */
func isAttrStart(src as bytes, at as int) {
    if ($at <= 0) {
        return false;
    }
    def b as int init $src[$at - 1];
    return $b == 0x20 or $b == 0x09 or $b == 0x0a or $b == 0x0d or $b == 0x3a;
}

/**
 * Whether an equals sign stands at an offset.
 *
 * @param src {bytes} the whole document
 * @param at {int} the offset to test
 * @param limit {int} the offset to stop at
 * @return {bool} whether the byte there is `=`
 */
func isEquals(src as bytes, at as int, limit as int) {
    return $at < $limit and $src[$at] == 0x3d;
}

/**
 * The offset of the first byte that is not XML whitespace.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset to start at
 * @param limit {int} the offset to stop at
 * @return {int} the offset of the first non-space byte, or `limit`
 */
func skipSpaceBytes(src as bytes, from as int, limit as int) {
    def at as int init $from;
    while ($at < $limit and isSpaceByte($src[$at])) {
        $at = $at + 1;
    }
    return $at;
}

/**
 * Whether a byte is XML whitespace.
 *
 * @param b {int} the byte to test
 * @return {bool} whether it is a space, tab, newline or carriage return
 */
func isSpaceByte(b as int) {
    return $b == 0x20 or $b == 0x09 or $b == 0x0a or $b == 0x0d;
}

/**
 * An attribute value, from just past its equals sign.
 *
 * @param src {bytes} the whole document
 * @param from {int} the offset just past the equals sign
 * @param limit {int} the offset to stop at
 * @return {string} the value, with entity references resolved
 * @throws {Error} kind "docs" for a value that is not quoted, or whose quote
 *   is not closed
 */
func attrValueAt(src as bytes, from as int, limit as int) {
    def at as int init skipSpaceBytes($src, $from, $limit);
    if ($at >= $limit or ($src[$at] != 0x22 and $src[$at] != 0x27)) {
        fail("an unquoted attribute value: " + snippet($src, $at, $limit));
    }
    def close as int init closingQuote($src, $at, $limit);
    if ($close < 0) {
        fail("an unterminated attribute value: " + snippet($src, $at, $limit));
    }
    return xmlUnescape(byteText($src, $at + 1, $close));
}

/**
 * Whether a character is XML whitespace.
 *
 * @param ch {string} a single character
 * @return {bool} whether it is a space, tab, newline or carriage return
 */
func isSpace(ch as string) {
    return $ch == " " or $ch == "\t" or $ch == "\n" or $ch == "\r";
}

/**
 * The first direct child with a local name, or a node with `start` `-1`.
 *
 * @param nodes {list of Node} the children to search
 * @param name {string} the local name to match
 * @return {Node} the child, or a missing node
 */
func findChild(nodes as list of Node, name as string) {
    for (def node in $nodes) {
        if (localName($node.name) == $name) {
            return $node;
        }
    }
    return missingNode();
}

/**
 * Every direct child with a local name.
 *
 * @param nodes {list of Node} the children to filter
 * @param name {string} the local name to match
 * @return {list of Node} the matching children, in document order
 */
func findChildren(nodes as list of Node, name as string) {
    def out as list of Node init [];
    for (def node in $nodes) {
        if (localName($node.name) == $name) {
            $out[] = $node;
        }
    }
    return $out;
}

/**
 * Whether a node was found.
 *
 * @param node {Node} the node to test
 * @return {bool} whether it points at an element
 */
func isNode(node as Node) {
    return $node.start >= 0;
}

/**
 * The text of a named child, or `""` when there is no such child.
 *
 * @param src {bytes} the whole document
 * @param nodes {list of Node} the children to search
 * @param name {string} the local name to match
 * @return {string} the child's text, or `""`
 */
func childText(src as bytes, nodes as list of Node, name as string) {
    def node as Node init findChild($nodes, $name);
    if (not isNode($node)) {
        return "";
    }
    return nodeText($src, $node);
}

/**
 * One element, decoded into a tree of its own.
 *
 * The other half of the strategy. Walking a leaf element's fields with the
 * scanner means an interpreted step per child; handing the fragment to
 * `xml.decode` is a native parse, and measurably faster at the same memory,
 * because the tree that exists at any moment covers one row rather than the
 * whole document.
 *
 * Use it for an element whose fields are wanted - a `<row>`, a
 * `<table:table-row>`. Never for a container: decoding a `<sheetData>` is
 * decoding the whole sheet, which costs about 12 KB per cell.
 *
 * @param src {bytes} the whole document
 * @param node {Node} the element to decode
 * @param namespaces {map of string to string} the prefixes declared outside
 *   the element, prefix to URI, so the fragment can use them
 * @return {xml.Value} the element as a tree
 * @throws {Error} kind "docs" when the fragment is not well-formed XML,
 *   kind "limit" past the decoder's nesting or node cap
 */
func decodeLeaf(src as bytes, node as Node, namespaces as map of string to string) {
    def text as string init nodeBytes($src, $node);
    def tree as xml.Value init xml.element("empty");
    try {
        $tree = xml.decodeWith($text, xml.DecodeOptions{namespaces: $namespaces});
    } catch (e) {
        # the decoder's nesting and node caps are reached caps
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("<" + $node.name + "> is not well-formed: " + $e.message);
    }
    return $tree;
}

/**
 * The root element of a document, after a check of the whole document.
 *
 * The document is first parsed by core `xml`, natively, and the tree thrown
 * away: that refuses anything that is not well-formed XML (a tag not closed
 * by its own name, an unquoted attribute value or one holding `<`, text or a
 * second element outside the root, an unknown entity, a character XML
 * forbids such as a C0 control or U+FFFF, invalid UTF-8) before anything is
 * walked, and the walk functions rely on that. A DOCTYPE is refused as well:
 * no format this deck reads has one, and it is where entities are declared.
 *
 * @param src {bytes} the whole document
 * @return {Node} the root
 * @throws {Error} kind "docs" for a document that is not well-formed XML or
 *   holds no element; kind "limit" when elements nest past `XML_MAX_DEPTH`
 *   or the document passes the `xml` decoder's node cap
 */
func rootNode(src as bytes) {
    checkWellFormed($src);
    def at as int init 0;
    if (matchesAt($src, 0, BOM_PROBE)) {
        $at = len(BOM_PROBE);
    }
    while (true) {
        def lt as int init indexOfByte($src, LT_PROBE, $at, len($src));
        if ($lt < 0) {
            fail("no XML element in the document");
        }
        def skip as int init skipNonElement($src, $lt, len($src));
        if ($skip < 0) {
            return readNode($src, $lt, len($src));
        }
        $at = $skip;
    }
}

/**
 * Refuse a document that is not well-formed XML.
 *
 * @param src {bytes} the whole document
 * @throws {Error} kind "docs" for malformed XML or text that is not UTF-8;
 *   kind "limit" past `XML_MAX_DEPTH` or the decoder's node cap
 */
func checkWellFormed(src as bytes) {
    try {
        xml.decodeWith(byteText($src, 0, len($src)), xml.DecodeOptions{maxDepth: XML_MAX_DEPTH});
    } catch (e) {
        def why as string init strings.trimPrefix($e.message, "xml.decodeWith: ");
        if ($e.kind == "limit") {
            failLimit("XML past a cap: " + $why);
        }
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("not well-formed XML: " + $why);
    }
}
