# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - the document model every format reads into and writes from.
# Spliced into docs.j via include - not a standalone module.
#
# A literal of a deck's struct must name every field, so each struct has a
# constructor that fills the defaults; a caller changes fields afterwards.

/**
 * Character formatting of an inline.
 *
 * @field bold {bool} bold
 * @field italic {bool} italic
 * @field underline {bool} single underline
 * @field strike {bool} strikethrough
 * @field code {bool} monospace (inline code)
 * @field superscript {bool} raised
 * @field subscript {bool} lowered
 * @field highlight {bool} highlighted (yellow)
 * @field color {string} text colour as six hex digits (`"C00000"`), `""` for automatic;
 *   either case is accepted, readers return and writers write upper case
 * @field size {int} font size in half-points (`24` is 12 pt), `0` to inherit
 * @field font {string} font family name, `""` to inherit
 */
export def struct RunStyle {
    bold as bool,
    italic as bool,
    underline as bool,
    strike as bool,
    code as bool,
    superscript as bool,
    subscript as bool,
    highlight as bool,
    color as string,
    size as int,
    font as string
};

/**
 * One piece of a paragraph.
 *
 * `kind` is one of `"text"`, `"tab"`, `"break"` (a line break inside the
 * paragraph), `"image"`, `"note"` (a footnote reference) or `"comment"` (where
 * a comment is anchored).
 *
 * @field kind {string} what the inline is
 * @field text {string} the text of a `"text"` inline; an image's alt text
 * @field style {RunStyle} its character formatting
 * @field link {string} the hyperlink target (a URL, or `#name` for a bookmark), `""` for none
 * @field media {string} an image's media name (`Media.name`)
 * @field note {int} a note's or comment's index into `Document.notes` / `Document.comments`
 * @field change {string} a tracked change as read: `""`, `"insert"` or `"delete"`
 */
export def struct Inline {
    kind as string,
    text as string,
    style as RunStyle,
    link as string,
    media as string,
    note as int,
    change as string
};

/**
 * A paragraph, a table, a page break or a table of contents.
 *
 * A paragraph's `style` is one of `""` (body text), `"heading"` (with
 * `level`), `"title"`, `"subtitle"`, `"quote"`, `"code"` (a preformatted
 * line), `"caption"`, `"term"`, `"definition"` and `"rule"` (a horizontal
 * rule, no text). A list item is a paragraph with `listId` > 0.
 *
 * A `"toc"` block is a table of contents: `level` is the deepest heading
 * level it lists (1 to 6) and `inlines` its title (text only; none for no
 * title). The writers write it as the format's own contents field, listing
 * the document's headings, which a word processor brings up to date (page
 * numbers); the readers read such a field back as one `"toc"` block.
 *
 * @field kind {string} `"paragraph"`, `"table"`, `"pagebreak"` or `"toc"`
 * @field style {string} the paragraph's role (see above)
 * @field level {int} a heading's level, 1 to 6; a contents' depth; else 0
 * @field listId {int} the list it belongs to, 1-based into `Document.lists`; 0 for none
 * @field listLevel {int} its nesting level in the list, 0 to 8
 * @field align {string} `""` (start), `"center"`, `"right"` or `"justify"`
 * @field inlines {list of Inline} a paragraph's content
 * @field rows {list of Row} a table's rows
 * @field headerRows {int} how many leading rows of a table are its header
 */
export def struct Block {
    kind as string,
    style as string,
    level as int,
    listId as int,
    listLevel as int,
    align as string,
    inlines as list of Inline,
    rows as list of Row,
    headerRows as int
};

/**
 * One table row. A cell covered by a span from the left or from above is not
 * in the list, as in HTML. A row that ends before a column covered from above
 * is written with empty cells up to it.
 *
 * @field cells {list of Cell} its cells
 */
export def struct Row {
    cells as list of Cell
};

/**
 * One table cell.
 *
 * @field blocks {list of Block} its content (at least one paragraph when written)
 * @field colspan {int} how many columns it spans, 1 or more
 * @field rowspan {int} how many rows it spans, 1 or more
 */
export def struct Cell {
    blocks as list of Block,
    colspan as int,
    rowspan as int
};

/**
 * How a list is numbered.
 *
 * @field ordered {bool} numbered rather than bulleted
 * @field start {int} the first number of an ordered list
 * @field format {string} `"bullet"`, `"decimal"`, `"lowerLetter"`, `"upperLetter"`, `"lowerRoman"`
 *   or `"upperRoman"`
 */
export def struct ListDef {
    ordered as bool,
    start as int,
    format as string
};

/**
 * A footnote: its blocks.
 *
 * @field blocks {list of Block} the note's content
 */
export def struct Note {
    blocks as list of Block
};

/**
 * A picture embedded in the document.
 *
 * @field name {string} its name, unique in the document (`"image1.png"`)
 * @field contentType {string} `"image/png"`, `"image/jpeg"` or `"image/gif"`
 * @field data {bytes} the encoded picture
 * @field width {int} display width in pixels at 96 dpi
 * @field height {int} display height in pixels at 96 dpi
 */
export def struct Media {
    name as string,
    contentType as string,
    data as bytes,
    width as int,
    height as int
};

/**
 * A comment, as read; writers do not emit comments.
 *
 * @field author {string} who wrote it
 * @field date {string} when, as the file states it (ISO 8601)
 * @field text {string} its text, paragraphs joined by a newline
 */
export def struct Comment {
    author as string,
    date as string,
    text as string
};

/**
 * Document properties.
 *
 * @field title {string} title
 * @field subject {string} subject
 * @field author {string} creator
 * @field keywords {string} keywords, as one string
 * @field description {string} description
 * @field language {string} BCP 47 language tag (`"en-US"`), `""` for none
 * @field created {string} creation time, ISO 8601, `""` for none
 * @field modified {string} last modification time, ISO 8601, `""` for none
 */
export def struct Meta {
    title as string,
    subject as string,
    author as string,
    keywords as string,
    description as string,
    language as string,
    created as string,
    modified as string
};

/**
 * Page size and margins, in twips (1/1440 inch). The defaults are A4 with
 * 2.5 cm margins.
 *
 * @field width {int} page width
 * @field height {int} page height
 * @field marginTop {int} top margin
 * @field marginBottom {int} bottom margin
 * @field marginLeft {int} left margin
 * @field marginRight {int} right margin
 */
export def struct Page {
    width as int,
    height as int,
    marginTop as int,
    marginBottom as int,
    marginLeft as int,
    marginRight as int
};

/**
 * The document's fonts: what text is set in when a run names no font of its
 * own. `""` leaves a role to the writer, which names its own default.
 *
 * | | DOCX | ODT | RTF |
 * |---|---|---|---|
 * | `body` `""` | Calibri | the application's | Calibri |
 * | `heading` `""` | the body font | the body font | the body font |
 * | `code` `""` | Courier New | Liberation Mono | Courier New |
 *
 * A reader gives the fonts the file names, and `heading` `""` when it is the
 * body font.
 *
 * @field body {string} body text: the default of every paragraph
 * @field heading {string} headings, title and subtitle
 * @field code {string} code paragraphs and code runs
 */
export def struct Fonts {
    body as string,
    heading as string,
    code as string
};

/**
 * A word-processing document: one section of blocks with its page, header and
 * footer, and the lists, notes, pictures and comments the blocks refer to.
 *
 * @field blocks {list of Block} the body
 * @field lists {list of ListDef} list definitions, referred to 1-based by `Block.listId`
 * @field notes {list of Note} footnotes, referred to by `Inline.note`
 * @field media {list of Media} pictures, referred to by `Inline.media`
 * @field header {list of Block} the page header
 * @field footer {list of Block} the page footer
 * @field comments {list of Comment} comments, as read
 * @field meta {Meta} document properties
 * @field page {Page} page size and margins
 * @field fonts {Fonts} the fonts text is set in when a run names none
 */
export def struct Document {
    blocks as list of Block,
    lists as list of ListDef,
    notes as list of Note,
    media as list of Media,
    header as list of Block,
    footer as list of Block,
    comments as list of Comment,
    meta as Meta,
    page as Page,
    fonts as Fonts
};

/**
 * Plain character formatting: nothing set.
 *
 * @return {RunStyle} a style with every flag off and nothing inherited overridden
 * @example
 *   def s as docs.RunStyle init docs.plain();
 *   $s.bold = true;
 */
export func plain() as RunStyle {
    return RunStyle{
        bold: false,
        italic: false,
        underline: false,
        strike: false,
        code: false,
        superscript: false,
        subscript: false,
        highlight: false,
        color: "",
        size: 0,
        font: ""
    };
}

/**
 * An inline of a kind, with nothing else set.
 *
 * @param kind {string} the inline's kind
 * @return {Inline} the inline
 */
func inlineOf(kind as string) {
    # Bound first: a call's result in a literal element is copied, a local is not.
    def st as RunStyle init plain();
    return Inline{
        kind: $kind,
        text: "",
        style: $st,
        link: "",
        media: "",
        note: 0,
        change: ""
    };
}

/**
 * Unformatted text.
 *
 * @param s {string} the text
 * @return {Inline} a `"text"` inline
 * @example
 *   docs.text("Hello");
 */
export func text(s as string) as Inline {
    def i as Inline init inlineOf("text");
    $i.text = $s;
    return $i;
}

/**
 * Formatted text.
 *
 * @param s {string} the text
 * @param style {RunStyle} its formatting
 * @return {Inline} a `"text"` inline
 * @example
 *   def b as docs.RunStyle init docs.plain();
 *   $b.bold = true;
 *   docs.styled("important", $b);
 */
export func styled(s as string, style as RunStyle) as Inline {
    def i as Inline init text($s);
    $i.style = $style;
    return $i;
}

/**
 * Bold text.
 *
 * @param s {string} the text
 * @return {Inline} a bold `"text"` inline
 */
export func bold(s as string) as Inline {
    def i as Inline init text($s);
    $i.style.bold = true;
    return $i;
}

/**
 * Italic text.
 *
 * @param s {string} the text
 * @return {Inline} an italic `"text"` inline
 */
export func italic(s as string) as Inline {
    def i as Inline init text($s);
    $i.style.italic = true;
    return $i;
}

/**
 * Hyperlinked text.
 *
 * @param s {string} the visible text
 * @param target {string} the URL, or `#name` for a bookmark in the document
 * @return {Inline} a `"text"` inline with `link` set
 * @example
 *   docs.link("Jennifer", "https://www.jennifer-lang.dev/");
 */
export func link(s as string, target as string) as Inline {
    def i as Inline init text($s);
    $i.link = $target;
    return $i;
}

/**
 * A line break inside a paragraph.
 *
 * @return {Inline} a `"break"` inline
 */
export func lineBreak() as Inline {
    return inlineOf("break");
}

/**
 * A tab.
 *
 * @return {Inline} a `"tab"` inline
 */
export func tab() as Inline {
    return inlineOf("tab");
}

/**
 * A picture placed in the text.
 *
 * @param media {string} the `Media.name` of a picture added with `addMedia`
 * @param alt {string} its alternative text
 * @return {Inline} an `"image"` inline
 */
export func image(media as string, alt as string) as Inline {
    def i as Inline init inlineOf("image");
    $i.media = $media;
    $i.text = $alt;
    return $i;
}

/**
 * A footnote reference.
 *
 * @param note {int} the note's index into `Document.notes`, as `addNote` returns it
 * @return {Inline} a `"note"` inline
 */
export func noteRef(note as int) as Inline {
    def i as Inline init inlineOf("note");
    $i.note = $note;
    return $i;
}

/**
 * A block of a kind, with nothing else set.
 *
 * @param kind {string} the block's kind
 * @return {Block} the block
 */
func blockOf(kind as string) {
    return Block{
        kind: $kind,
        style: "",
        level: 0,
        listId: 0,
        listLevel: 0,
        align: "",
        inlines: [],
        rows: [],
        headerRows: 0
    };
}

/**
 * A body-text paragraph.
 *
 * @param inlines {list of Inline} its content
 * @return {Block} the paragraph
 * @example
 *   docs.paragraph([docs.text("Hello, "), docs.bold("world")]);
 */
export func paragraph(inlines as list of Inline) as Block {
    def b as Block init blockOf("paragraph");
    $b.inlines = $inlines;
    return $b;
}

/**
 * A paragraph with a role (`"title"`, `"quote"`, `"code"`, ...; see `Block`).
 *
 * @param style {string} the role
 * @param inlines {list of Inline} its content
 * @return {Block} the paragraph
 * @throws {Error} kind "docs" for a role this deck does not know
 */
export func styledParagraph(style as string, inlines as list of Inline) as Block {
    checkStyle($style);
    def b as Block init paragraph($inlines);
    $b.style = $style;
    return $b;
}

/** The paragraph roles a `Block` may have. */
def const STYLES as list of string init [
    "",
    "heading",
    "title",
    "subtitle",
    "quote",
    "code",
    "caption",
    "term",
    "definition",
    "rule"
];

/**
 * Refuse a paragraph role this deck does not know.
 *
 * @param style {string} the role
 * @throws {Error} kind "docs" for an unknown role
 */
func checkStyle(style as string) {
    for (def s in STYLES) {
        if ($s == $style) {
            return;
        }
    }
    fail("unknown paragraph style " + quoted($style));
}

/**
 * A heading.
 *
 * @param level {int} 1 to 6
 * @param inlines {list of Inline} its content
 * @return {Block} the heading paragraph
 * @throws {Error} kind "docs" for a level outside 1 to 6
 * @example
 *   docs.heading(1, [docs.text("Introduction")]);
 */
export func heading(level as int, inlines as list of Inline) as Block {
    if ($level < 1 or $level > 6) {
        fail("heading level " + convert.toString($level) + " outside 1..6");
    }
    def b as Block init paragraph($inlines);
    $b.style = "heading";
    $b.level = $level;
    return $b;
}

/**
 * A list item: a paragraph in list `listId` at nesting level `level`.
 *
 * @param listId {int} the list, 1-based into `Document.lists` (its length after `addList`)
 * @param level {int} the nesting level, 0 to 8
 * @param inlines {list of Inline} its content
 * @return {Block} the item paragraph
 * @throws {Error} kind "docs" for a list below 1 or a level outside 0 to 8
 */
export func listItem(listId as int, level as int, inlines as list of Inline) as Block {
    if ($listId < 1) {
        fail("list " + convert.toString($listId) + ": lists are numbered from 1");
    }
    if ($level < 0 or $level > 8) {
        fail("list level " + convert.toString($level) + " outside 0..8");
    }
    def b as Block init paragraph($inlines);
    $b.listId = $listId;
    $b.listLevel = $level;
    return $b;
}

/**
 * A page break.
 *
 * @return {Block} a `"pagebreak"` block
 */
export func pageBreak() as Block {
    return blockOf("pagebreak");
}

/**
 * A table of contents listing the headings down to `depth`.
 *
 * @param depth {int} the deepest heading level listed, 1 to 6
 * @param title {string} its title, `""` for none
 * @return {Block} a `"toc"` block
 * @throws {Error} kind "docs" for a depth outside 1 to 6
 * @example
 *   docs.contents(3, "Contents");
 */
export func contents(depth as int, title as string) as Block {
    if ($depth < 1 or $depth > 6) {
        fail("contents depth " + convert.toString($depth) + " outside 1..6");
    }
    def b as Block init blockOf("toc");
    $b.level = $depth;
    if ($title != "") {
        $b.inlines = [text($title)];
    }
    return $b;
}

/**
 * The entries a table of contents lists: the document's headings (top level,
 * outside tables) down to its depth, in order.
 *
 * @param blocks {list of Block} the document's blocks
 * @param depth {int} the deepest level listed
 * @return {list of Block} each heading, as it stands
 */
func contentsEntries(blocks as list of Block, depth as int) {
    def out as list of Block init [];
    for (def b in $blocks) {
        if ($b.kind == "paragraph" and $b.style == "heading" and $b.level <= $depth) {
            $out[] = $b;
        }
    }
    return $out;
}

/**
 * A table cell holding blocks, spanning one row and one column.
 *
 * @param blocks {list of Block} its content
 * @return {Cell} the cell
 */
export func cell(blocks as list of Block) as Cell {
    return Cell{blocks: $blocks, colspan: 1, rowspan: 1};
}

/**
 * A table.
 *
 * @param rows {list of Row} its rows
 * @param headerRows {int} how many leading rows are the header
 * @return {Block} a `"table"` block
 * @throws {Error} kind "docs" for a negative `headerRows` or more than there are rows
 */
export func table(rows as list of Row, headerRows as int) as Block {
    if ($headerRows < 0 or $headerRows > len($rows)) {
        fail("headerRows " + convert.toString($headerRows) + " outside 0.." +
            convert.toString(len($rows)));
    }
    def b as Block init blockOf("table");
    $b.rows = $rows;
    $b.headerRows = $headerRows;
    return $b;
}

/**
 * A table of plain-text cells, one paragraph each.
 *
 * @param cells {list of list of string} the rows, each a list of cell texts
 * @param headerRows {int} how many leading rows are the header
 * @return {Block} a `"table"` block
 * @example
 *   docs.textTable([["Name", "Age"], ["Ada", "36"]], 1);
 */
export func textTable(cells as list of list of string, headerRows as int) as Block {
    def rows as list of Row init [];
    for (def r in $cells) {
        def cs as list of Cell init [];
        for (def c in $r) {
            $cs[] = cell([paragraph([text($c)])]);
        }
        $rows[] = Row{cells: $cs};
    }
    return table($rows, $headerRows);
}

/**
 * Empty document properties.
 *
 * @return {Meta} every property `""`
 */
export func emptyMeta() as Meta {
    return Meta{
        title: "",
        subject: "",
        author: "",
        keywords: "",
        description: "",
        language: "",
        created: "",
        modified: ""
    };
}

/**
 * The document's fonts.
 *
 * @param body {string} body text, `""` for the writer's default
 * @param heading {string} headings, title and subtitle, `""` for the body font
 * @param code {string} code paragraphs and runs, `""` for the writer's default
 * @return {Fonts} the fonts
 * @example
 *   $d.fonts = docs.fonts("Arial", "Times New Roman", "Courier New");
 */
export func fonts(body as string, heading as string, code as string) as Fonts {
    return Fonts{body: $body, heading: $heading, code: $code};
}

/**
 * An A4 page with 2.5 cm (1418 twip) margins.
 *
 * @return {Page} the page
 */
export func a4() as Page {
    return Page{
        width: 11906,
        height: 16838,
        marginTop: 1418,
        marginBottom: 1418,
        marginLeft: 1418,
        marginRight: 1418
    };
}

/**
 * A US Letter page with 1 inch (1440 twip) margins.
 *
 * @return {Page} the page
 */
export func letter() as Page {
    return Page{
        width: 12240,
        height: 15840,
        marginTop: 1440,
        marginBottom: 1440,
        marginLeft: 1440,
        marginRight: 1440
    };
}

/**
 * An empty document on an A4 page.
 *
 * @return {Document} the document
 * @example
 *   def d as docs.Document init docs.newDocument();
 *   $d.blocks[] = docs.heading(1, [docs.text("Report")]);
 */
export func newDocument() as Document {
    return Document{
        blocks: [],
        lists: [],
        notes: [],
        media: [],
        header: [],
        footer: [],
        comments: [],
        meta: emptyMeta(),
        page: a4(),
        fonts: fonts("", "", "")
    };
}

/**
 * A bulleted list definition.
 *
 * @return {ListDef} the definition
 */
export func bullets() as ListDef {
    return ListDef{ordered: false, start: 1, format: "bullet"};
}

/**
 * A numbered list definition.
 *
 * @param format {string} `"decimal"`, `"lowerLetter"`, `"upperLetter"`, `"lowerRoman"` or
 *   `"upperRoman"`
 * @param start {int} the first number, 1 or more
 * @return {ListDef} the definition
 * @throws {Error} kind "docs" for an unknown format or a start below 1
 */
export func numbering(format as string, start as int) as ListDef {
    if ($format != "decimal" and $format != "lowerLetter" and $format != "upperLetter" and
        $format != "lowerRoman" and $format != "upperRoman") {
        fail("unknown number format " + quoted($format));
    }
    if ($start < 1) {
        fail("a list starts at 1 or more, not " + convert.toString($start));
    }
    return ListDef{ordered: true, start: $start, format: $format};
}

/**
 * Add a list definition. Its number, for `listItem`, is the new length of
 * `lists`.
 *
 * @param d {Document} the document
 * @param numbered {ListDef} the list definition
 * @return {Document} the document with the list added
 * @example
 *   $d = docs.addList($d, docs.bullets());
 *   $d.blocks[] = docs.listItem(len($d.lists), 0, [docs.text("first")]);
 */
export func addList(d as Document, numbered as ListDef) as Document {
    def out as Document init $d;
    $out.lists[] = $numbered;
    return $out;
}

/**
 * Add a footnote. Its index, for `noteRef`, is the old length of `notes`.
 *
 * @param d {Document} the document
 * @param blocks {list of Block} the note's content
 * @return {Document} the document with the note added
 * @example
 *   def n as int init len($d.notes);
 *   $d = docs.addNote($d, [docs.paragraph([docs.text("A source.")])]);
 *   $d.blocks[] = docs.paragraph([docs.text("Claim"), docs.noteRef($n)]);
 */
export func addNote(d as Document, blocks as list of Block) as Document {
    def out as Document init $d;
    $out.notes[] = Note{blocks: $blocks};
    return $out;
}

/**
 * Add a picture. Its size in pixels is read from the data unless given (a
 * width or height of 0 takes the picture's own, keeping the aspect ratio when
 * the other is set).
 *
 * @param d {Document} the document
 * @param name {string} a unique name with the format's extension (`"logo.png"`)
 * @param data {bytes} a PNG, JPEG or GIF
 * @param width {int} display width in pixels, or 0
 * @param height {int} display height in pixels, or 0
 * @return {Document} the document with the picture added
 * @throws {Error} kind "docs" for a name already used, or data that is not a PNG, JPEG or GIF
 * @example
 *   $d = docs.addMedia($d, "logo.png", fs.readBytes("logo.png"), 0, 0);
 *   $d.blocks[] = docs.paragraph([docs.image("logo.png", "Logo")]);
 */
export func addMedia(
    d as Document,
    name as string,
    data as bytes,
    width as int,
    height as int) as Document {
    for (def m in $d.media) {
        if ($m.name == $name) {
            fail("a picture named " + quoted($name) + " is already in the document");
        }
    }
    def info as list of int init pictureInfo($data);
    def w as int init $width;
    def h as int init $height;
    if ($w <= 0 and $h <= 0) {
        $w = $info[1];
        $h = $info[2];
    } elseif ($w <= 0) {
        $w = ($info[1] * $h) // math.max($info[2], 1);
    } elseif ($h <= 0) {
        $h = ($info[2] * $w) // math.max($info[1], 1);
    }
    def types as list of string init ["image/png", "image/jpeg", "image/gif"];
    def out as Document init $d;
    $out.media[] = Media{
        name: $name,
        contentType: $types[$info[0]],
        data: $data,
        width: $w,
        height: $h
    };
    return $out;
}

/**
 * A picture's format and pixel size, from its header.
 *
 * @param data {bytes} the encoded picture
 * @return {list of int} `[format, width, height]`; format 0 PNG, 1 JPEG, 2 GIF
 * @throws {Error} kind "docs" for data that is not a PNG, JPEG or GIF
 */
func pictureInfo(data as bytes) {
    def info as images.Info init images.Info{format: "", width: 0, height: 0};
    try {
        $info = images.info($data);
    } catch (e) {
        if (isGeneric($e.kind)) {
            throw $e;
        }
        fail("a picture must be a PNG, JPEG or GIF: " + $e.message);
    }
    if ($info.format == "png") {
        return [0, $info.width, $info.height];
    }
    if ($info.format == "jpeg") {
        return [1, $info.width, $info.height];
    }
    if ($info.format == "gif") {
        return [2, $info.width, $info.height];
    }
    fail("a picture must be a PNG, JPEG or GIF, not " + quoted($info.format));
}

/**
 * The document's text: paragraphs one per line, table cells separated by tabs
 * and rows by line ends, list items and headings as plain lines. Deleted
 * tracked text is left out.
 *
 * @param d {Document} the document
 * @return {string} the text
 * @example
 *   io.printf("%s\n", docs.plainText($d));
 */
export func plainText(d as Document) as string {
    def lines as list of string init blocksText($d.blocks, 0, []);
    return strings.join($lines, "\n");
}

/**
 * Append the text of blocks to `lines`, one entry per paragraph or table row.
 *
 * @param blocks {list of Block} the blocks
 * @param depth {int} table nesting depth
 * @param lines {list of string} the lines so far
 * @return {list of string} the lines with these blocks' text appended
 */
func blocksText(blocks as list of Block, depth as int, lines as list of string) {
    checkDepth($depth, "a table");
    def out as list of string init $lines;
    for (def b in $blocks) {
        if ($b.kind == "paragraph") {
            $out[] = inlinesText($b.inlines);
        } elseif ($b.kind == "table") {
            for (def r in $b.rows) {
                def cells as list of string init [];
                for (def c in $r.cells) {
                    def inner as list of string init blocksText($c.blocks, $depth + 1, []);
                    $cells[] = strings.join($inner, " ");
                }
                $out[] = strings.join($cells, "\t");
            }
        }
    }
    return $out;
}

/**
 * The text of a paragraph's inlines: text, a tab character for a tab, a line
 * end for a break; deleted tracked text left out.
 *
 * @param inlines {list of Inline} the inlines
 * @return {string} the text
 */
func inlinesText(inlines as list of Inline) {
    def parts as list of string init [];
    for (def i in $inlines) {
        if ($i.change == "delete") {
            continue;
        }
        if ($i.kind == "text") {
            $parts[] = $i.text;
        } elseif ($i.kind == "tab") {
            $parts[] = "\t";
        } elseif ($i.kind == "break") {
            $parts[] = "\n";
        }
    }
    return strings.join($parts, "");
}

/** The longest side of a page, in twips: 200 inches, the largest PDF page. */
def const MAX_PAGE_TWIPS as int init 288000;

/** The largest display width or height of a picture, in pixels. */
def const MAX_PICTURE_PX as int init 100000;

/**
 * The characters XML 1.0 cannot carry: the C0 controls but tab, line feed and
 * carriage return, and U+FFFE / U+FFFF. A string holds no surrogates.
 */
def const NON_XML as string init '[\x00-\x08\x0B\x0C\x0E-\x1F\x{FFFE}\x{FFFF}]';

/** An ISO 8601 date, optionally with a time and a zone, as the writers take it. */
def const ISO_DATE as string init '^\d{4}-\d{2}-\d{2}(?:[T ' +
    ']\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$';

/**
 * What `checkDocument` gathers while it walks the blocks: what references
 * may point at, the running counts, and every string written, checked for
 * XML characters at the end in one pass.
 *
 * @field lists {int} how many list definitions there are
 * @field notes {int} how many footnotes there are
 * @field comments {int} how many comments there are
 * @field media {map of string to bool} the picture names
 * @field blocks {int} blocks so far
 * @field cells {int} table grid slots so far (a cell counts colspan x rowspan, a gap 1)
 * @field texts {list of string} the text strings, counted for `MAX_TEXT` when joined
 * @field others {list of string} the other strings written (fonts, links, properties)
 */
def struct DocCheck {
    lists as int,
    notes as int,
    comments as int,
    media as map of string to bool,
    blocks as int,
    cells as int,
    texts as list of string,
    others as list of string
};

/**
 * Check a document against the rules every writer applies, so a document that
 * passes can be written in any format (a GIF picture in RTF aside). Every
 * reader calls it on what it read, and every writer before it writes.
 *
 * The rules: a page with a positive width and height up to 288000 twips and
 * margins from 0 that leave room between them; pictures with a plain unique
 * file name, a size from 1 to 100000 pixels and PNG, JPEG or GIF data of the
 * type they name; list definitions with a known format (`"bullet"` exactly
 * when unordered) and a start from 1; known block, inline and paragraph
 * kinds, heading levels 1 to 6, alignments, list references with levels 0 to
 * 8, note, comment and picture references that exist, no note referred to
 * from a note; tables with a row or more, every row holding a cell or
 * covered from above, header rows within the table, spans from 1 to
 * `MAX_SPAN` that end inside the table and do not cover a column covered from
 * above; colours as six hex digits (either case), font sizes 0 or 2 to 3276
 * half-points, font names (runs and the document's) without `;`, bookmark
 * links without `"`; dates as ISO 8601; and in every string only
 * characters XML 1.0 can carry. The caps: `MAX_NESTING`, `MAX_BLOCKS` (body,
 * header, footer, cells, notes and comment paragraphs together),
 * `MAX_INLINES` per paragraph, `MAX_CELLS` (grid slots of all tables) and
 * `MAX_TEXT`.
 *
 * @param d {Document} the document
 * @throws {Error} kind "docs" for a value outside its rule; kind "limit" past a cap
 * @example
 *   docs.checkDocument($d);
 */
export func checkDocument(d as Document) as null {
    checkPage($d.page);
    def media as map of string to bool init {};
    def others as list of string init [];
    def texts as list of string init [];
    for (def i in 0..len($d.media)) {
        def name as string init $d.media[$i].name;
        checkMedia($d.media[$i]);
        if (maps.has($media, $name)) {
            fail("two pictures are named " + quoted($name));
        }
        $media[$name] = true;
        $others[] = $name;
    }
    for (def i in 0..len($d.lists)) {
        checkListDef($d.lists[$i]);
    }
    def blocks as int init 0;
    for (def i in 0..len($d.comments)) {
        $blocks = $blocks + strings.count($d.comments[$i].text, "\n") + 1;
        $texts[] = $d.comments[$i].text;
        $others[] = $d.comments[$i].author;
        $others[] = $d.comments[$i].date;
    }
    def m as Meta init $d.meta;
    for (def v in [$m.title, $m.subject, $m.author, $m.keywords, $m.description, $m.language]) {
        $others[] = $v;
    }
    checkDate($m.created);
    checkDate($m.modified);
    for (def f in [$d.fonts.body, $d.fonts.heading, $d.fonts.code]) {
        if (strings.contains($f, ";")) {
            fail("a font name cannot hold a semicolon: " + quoted($f));
        }
        $others[] = $f;
    }
    def c as DocCheck init DocCheck{
        lists: len($d.lists),
        notes: len($d.notes),
        comments: len($d.comments),
        media: $media,
        blocks: $blocks,
        cells: 0,
        texts: $texts,
        others: $others
    };
    $c = checkBlocks($c, $d.blocks, 0, false);
    $c = checkBlocks($c, $d.header, 0, false);
    $c = checkBlocks($c, $d.footer, 0, false);
    for (def i in 0..len($d.notes)) {
        $c = checkBlocks($c, $d.notes[$i].blocks, 0, true);
    }
    def text as string init strings.join($c.texts, "");
    if (len($text) > MAX_TEXT) {
        failLimit("more than " + convert.toString(MAX_TEXT) + " characters of text");
    }
    if (regex.matches(NON_XML, $text)) {
        checkXmlChars($c.texts);
    }
    checkXmlChars($c.others);
}

/**
 * Refuse a page no format can lay out.
 *
 * @param pg {Page} the page
 * @throws {Error} kind "docs" for a side outside 1 to 288000 twips, a negative
 *   margin, or margins that meet
 */
func checkPage(pg as Page) {
    if ($pg.width < 1 or $pg.height < 1 or $pg.width > MAX_PAGE_TWIPS or
        $pg.height > MAX_PAGE_TWIPS) {
        fail("a page of " + convert.toString($pg.width) + " x " + convert.toString($pg.height) +
            " twips; each side must be 1 to " + convert.toString(MAX_PAGE_TWIPS));
    }
    if ($pg.marginTop < 0 or $pg.marginBottom < 0 or $pg.marginLeft < 0 or $pg.marginRight < 0) {
        fail("a page margin is negative");
    }
    if ($pg.marginLeft + $pg.marginRight >= $pg.width or
        $pg.marginTop + $pg.marginBottom >= $pg.height) {
        fail("the page margins leave no room for text");
    }
}

/**
 * Refuse a picture a package cannot hold.
 *
 * @param m {Media} the picture
 * @throws {Error} kind "docs" for a name that is not a plain file name, a size
 *   outside 1 to 100000 pixels, or data that is not the PNG, JPEG or GIF its
 *   type names
 */
func checkMedia(m as Media) {
    if ($m.name == "" or strings.contains($m.name, "/") or strings.contains($m.name, "\\") or
        $m.name == "." or $m.name == "..") {
        fail("a picture name must be a plain file name, not " + quoted($m.name));
    }
    if ($m.width < 1 or $m.height < 1 or $m.width > MAX_PICTURE_PX or $m.height > MAX_PICTURE_PX) {
        fail("picture " + quoted($m.name) + " is " + convert.toString($m.width) + " x " +
            convert.toString($m.height) + " pixels; each side must be 1 to " +
            convert.toString(MAX_PICTURE_PX));
    }
    def types as list of string init ["image/png", "image/jpeg", "image/gif"];
    if (not lists.contains($types, $m.contentType)) {
        fail("picture " + quoted($m.name) + " has the unsupported type " + quoted($m.contentType));
    }
    if ($types[pictureInfo($m.data)[0]] != $m.contentType) {
        fail("picture " + quoted($m.name) + " is not the " + $m.contentType + " its type names");
    }
}

/**
 * Refuse a list definition the writers cannot number.
 *
 * @param l {ListDef} the definition
 * @throws {Error} kind "docs" for an unknown format, a bullet list with a
 *   number format or the other way round, or a start below 1
 */
func checkListDef(l as ListDef) {
    if (not $l.ordered) {
        if ($l.format != "bullet") {
            fail("a bulleted list has the format " + quoted($l.format) + ", not \"bullet\"");
        }
        return;
    }
    if ($l.format != "decimal" and $l.format != "lowerLetter" and $l.format != "upperLetter" and
        $l.format != "lowerRoman" and $l.format != "upperRoman") {
        fail("unknown number format " + quoted($l.format));
    }
    if ($l.start < 1) {
        fail("a list starts at 1 or more, not " + convert.toString($l.start));
    }
}

/**
 * Refuse a document date that is set but not ISO 8601.
 *
 * @param iso {string} the date, or `""`
 * @throws {Error} kind "docs" for anything but `""` or an ISO 8601 date
 */
func checkDate(iso as string) {
    if ($iso != "" and not regex.matches(ISO_DATE, $iso)) {
        fail("a date must be ISO 8601, not " + quoted($iso));
    }
}

/**
 * Check blocks and what they hold, adding to the counts.
 *
 * @param c {DocCheck} the walk so far
 * @param blocks {list of Block} the blocks
 * @param depth {int} table nesting depth
 * @param inNote {bool} whether they are inside a footnote
 * @return {DocCheck} the walk with these blocks added
 * @throws {Error} kind "docs" for a block outside its rules; kind "limit" past a cap
 */
func checkBlocks(c as DocCheck, blocks as list of Block, depth as int, inNote as bool) {
    checkDepth($depth, "a table");
    $c.blocks = $c.blocks + len($blocks);
    if ($c.blocks > MAX_BLOCKS) {
        failLimit("more than " + convert.toString(MAX_BLOCKS) + " blocks");
    }
    for (def i in 0..len($blocks)) {
        def kind as string init $blocks[$i].kind;
        if ($kind == "paragraph") {
            checkParagraph($blocks[$i], $c.lists);
            $c = checkInlines($c, $blocks[$i].inlines, $inNote);
        } elseif ($kind == "table") {
            $c = checkTable($c, $blocks[$i], $depth + 1, $inNote);
        } elseif ($kind == "toc") {
            checkContents($blocks[$i], $depth, $inNote);
            $c = checkInlines($c, $blocks[$i].inlines, $inNote);
        } elseif ($kind != "pagebreak") {
            fail("unknown block kind " + quoted($kind));
        }
    }
    return $c;
}

/**
 * Refuse a table of contents outside the model: its depth outside 1 to 6, a
 * title that is not plain text, one inside a table or a note.
 *
 * @param b {Block} the `"toc"` block
 * @param depth {int} table nesting depth
 * @param inNote {bool} whether it is inside a footnote
 * @throws {Error} kind "docs" when it breaks a rule
 */
func checkContents(b as Block, depth as int, inNote as bool) {
    if ($b.level < 1 or $b.level > 6) {
        fail("contents depth " + convert.toString($b.level) + " outside 1..6");
    }
    if ($depth > 0 or $inNote) {
        fail("a table of contents inside a table or a note");
    }
    for (def x in $b.inlines) {
        if ($x.kind != "text" or $x.link != "") {
            fail("a table of contents' title is plain text: no links, pictures or notes");
        }
    }
}

/**
 * Refuse a paragraph's role, level, list or alignment outside the model.
 *
 * @param b {Block} the paragraph
 * @param lists {int} how many list definitions there are
 * @throws {Error} kind "docs" for an unknown role or alignment, a heading
 *   level outside 1 to 6, a list that does not exist or a level outside 0 to 8
 */
func checkParagraph(b as Block, lists as int) {
    if ($b.style != "") {
        checkStyle($b.style);
    }
    if ($b.style == "heading" and ($b.level < 1 or $b.level > 6)) {
        fail("heading level " + convert.toString($b.level) + " outside 1..6");
    }
    if ($b.listId < 0 or $b.listId > $lists) {
        fail("a paragraph refers to list " + convert.toString($b.listId) + " of " +
            convert.toString($lists));
    }
    if ($b.listId > 0 and ($b.listLevel < 0 or $b.listLevel > 8)) {
        fail("list level " + convert.toString($b.listLevel) + " outside 0..8");
    }
    if ($b.align != "" and $b.align != "left" and $b.align != "center" and $b.align != "right" and
        $b.align != "justify") {
        fail("unknown alignment " + quoted($b.align));
    }
}

/**
 * Check a table: its rows, header rows and spans, then its cells' blocks.
 * Spans are checked before they are counted, and counted before anything
 * walks them.
 *
 * @param c {DocCheck} the walk so far
 * @param b {Block} the table
 * @param depth {int} the nesting depth of its cells
 * @param inNote {bool} whether it is inside a footnote
 * @return {DocCheck} the walk with the table added
 * @throws {Error} kind "docs" for a table outside its rules; kind "limit" past a cap
 */
func checkTable(c as DocCheck, b as Block, depth as int, inNote as bool) {
    def rows as int init len($b.rows);
    if ($rows == 0) {
        fail("a table needs at least one row");
    }
    if ($b.headerRows < 0 or $b.headerRows > $rows) {
        fail("headerRows " + convert.toString($b.headerRows) + " outside 0.." +
            convert.toString($rows));
    }
    # covered[x] counts the rows column x is still covered by a span from above,
    # open how many columns the next row has covered.
    def covered as list of int init [];
    def open as int init 0;
    for (def ri in 0..$rows) {
        def n as int init len($b.rows[$ri].cells);
        if ($n == 0 and $open == 0) {
            fail("row " + convert.toString($ri + 1) + " of a table has no cells");
        }
        # the covered columns this row has not reached yet
        def left as int init $open;
        def col as int init 0;
        def k as int init 0;
        while ($k < $n or $left > 0) {
            if ($col < len($covered) and $covered[$col] > 0) {
                $covered[$col] = $covered[$col] - 1;
                if ($covered[$col] == 0) {
                    $open = $open - 1;
                }
                $left = $left - 1;
                $col = $col + 1;
                continue;
            }
            if ($k >= $n) {
                # a writer fills the gap before a covered column with an empty cell
                $c = countSlots($c, 1);
                $col = $col + 1;
                continue;
            }
            def cs as int init $b.rows[$ri].cells[$k].colspan;
            def rs as int init checkSpans($cs, $b.rows[$ri].cells[$k].rowspan, $rows - $ri);
            $c = countSlots($c, $cs * $rs);
            while (len($covered) < $col + $cs) {
                $covered[] = 0;
            }
            for (def x in $col..$col + $cs) {
                if ($covered[$x] > 0) {
                    fail("a cell in row " + convert.toString($ri + 1) + " of a table spans " +
                        convert.toString($cs) + " columns, over one covered from above");
                }
                $covered[$x] = $rs - 1;
            }
            if ($rs > 1) {
                $open = $open + $cs;
            }
            $c = checkBlocks($c, $b.rows[$ri].cells[$k].blocks, $depth, $inNote);
            $col = $col + $cs;
            $k = $k + 1;
        }
    }
    return $c;
}

/**
 * Count table grid slots against `MAX_CELLS`.
 *
 * @param c {DocCheck} the walk so far
 * @param n {int} how many slots to add
 * @return {DocCheck} the walk with them added
 * @throws {Error} kind "limit" past `MAX_CELLS`
 */
func countSlots(c as DocCheck, n as int) {
    $c.cells = $c.cells + $n;
    if ($c.cells > MAX_CELLS) {
        failLimit("more than " + convert.toString(MAX_CELLS) + " table cells");
    }
    return $c;
}

/**
 * Refuse a cell's spans outside 1 to `MAX_SPAN`, or a row span past the
 * table's end.
 *
 * @param colspan {int} the columns it spans
 * @param rowspan {int} the rows it spans
 * @param left {int} the rows from the cell's own to the table's end
 * @return {int} the row span
 * @throws {Error} kind "docs" for a span below 1 or past the table's end;
 *   kind "limit" for one past `MAX_SPAN`
 */
func checkSpans(colspan as int, rowspan as int, left as int) {
    if ($colspan < 1 or $rowspan < 1) {
        fail("a table cell spans " + convert.toString($colspan) + " columns and " +
            convert.toString($rowspan) + " rows; both must be 1 or more");
    }
    if ($colspan > MAX_SPAN or $rowspan > MAX_SPAN) {
        failLimit("a table cell spans " + convert.toString($colspan) + " columns and " +
            convert.toString($rowspan) + " rows, past the " + convert.toString(MAX_SPAN) +
            " this deck writes");
    }
    if ($rowspan > $left) {
        fail("a table cell spans " + convert.toString($rowspan) + " rows, past the table's end " +
            convert.toString($left) + " rows on");
    }
    return $rowspan;
}

/**
 * Check a paragraph's inlines, gathering their strings.
 *
 * @param c {DocCheck} the walk so far
 * @param inlines {list of Inline} the inlines
 * @param inNote {bool} whether the paragraph is inside a footnote
 * @return {DocCheck} the walk with the inlines added
 * @throws {Error} kind "docs" for an inline outside its rules; kind "limit"
 *   past `MAX_INLINES` or `MAX_TEXT`
 */
func checkInlines(c as DocCheck, inlines as list of Inline, inNote as bool) {
    if (len($inlines) > MAX_INLINES) {
        failLimit("a paragraph of more than " + convert.toString(MAX_INLINES) + " inlines");
    }
    for (def x in $inlines) {
        # Plain text, the most common inline, needs only its text gathered.
        if ($x.kind != "text" or $x.change != "" or $x.link != "" or $x.style.color != "" or
            $x.style.size != 0 or $x.style.font != "") {
            $c = checkInline($c, $x, $inNote);
        }
        $c.texts[] = $x.text;
    }
    return $c;
}

/**
 * Check an inline that is not plain text: its kind, reference, change, link
 * and formatting, gathering its font and link.
 *
 * @param c {DocCheck} the walk so far, for what references may point at
 * @param x {Inline} the inline
 * @param inNote {bool} whether it is inside a footnote
 * @return {DocCheck} the walk with the inline's font and link added
 * @throws {Error} kind "docs" for an unknown kind or change, a note, comment
 *   or picture that does not exist, a note inside a note, a bookmark link
 *   holding `"`, or formatting `checkRunStyle` refuses
 */
func checkInline(c as DocCheck, x as Inline, inNote as bool) {
    if ($x.kind == "note") {
        if ($x.note < 0 or $x.note >= $c.notes) {
            fail("a note reference to note " + convert.toString($x.note) + " of " +
                convert.toString($c.notes));
        }
        if ($inNote) {
            fail("a note reference inside a note; notes do not nest");
        }
    } elseif ($x.kind == "comment") {
        if ($x.note < 0 or $x.note >= $c.comments) {
            fail("a comment anchor to comment " + convert.toString($x.note) + " of " +
                convert.toString($c.comments));
        }
    } elseif ($x.kind == "image") {
        if (not maps.has($c.media, $x.media)) {
            fail("an image refers to picture " + quoted($x.media) +
                ", which the document does not hold");
        }
    } elseif ($x.kind != "text" and $x.kind != "tab" and $x.kind != "break") {
        fail("unknown inline kind " + quoted($x.kind));
    }
    if ($x.change != "" and $x.change != "insert" and $x.change != "delete") {
        fail("unknown tracked change " + quoted($x.change));
    }
    if (strings.startsWith($x.link, "#") and strings.contains($x.link, "\"")) {
        fail("a bookmark name cannot hold a double quote: " + quoted($x.link));
    }
    checkRunStyle($x.style);
    if ($x.style.font != "") {
        $c.others[] = $x.style.font;
    }
    if ($x.link != "") {
        $c.others[] = $x.link;
    }
    return $c;
}

/**
 * Refuse a run formatting the writers cannot express.
 *
 * @param s {RunStyle} the formatting
 * @throws {Error} kind "docs" for a colour that is not six hex digits, a size
 *   outside 2 to 3276 half-points (0 inherits), or a font name holding `;`
 */
func checkRunStyle(s as RunStyle) {
    if ($s.color != "" and not regex.matches('^[0-9A-Fa-f]{6}$', $s.color)) {
        fail("a colour is six hex digits, not " + quoted($s.color));
    }
    if ($s.size != 0 and ($s.size < 2 or $s.size > 3276)) {
        fail("font size " + convert.toString($s.size) + " half-points outside 2..3276");
    }
    if (strings.contains($s.font, ";")) {
        fail("a font name cannot hold a semicolon: " + quoted($s.font));
    }
}

/**
 * Refuse strings holding a character XML 1.0 cannot carry: one pass over
 * them joined, then the first such string found for the message.
 *
 * @param strs {list of string} the strings
 * @throws {Error} kind "docs" naming the character and the string
 */
func checkXmlChars(strs as list of string) {
    if (not regex.matches(NON_XML, strings.join($strs, ""))) {
        return;
    }
    for (def s in $strs) {
        checkXmlString($s);
    }
}

/**
 * Refuse a string holding a character XML 1.0 cannot carry.
 *
 * @param s {string} the string
 * @throws {Error} kind "docs" naming the character and the string
 */
func checkXmlString(s as string) {
    def m as regex.Match init regex.find(NON_XML, $s);
    if ($m.start >= 0) {
        fail("character U+" + hex4(convert.toCodepoint($m.text)) +
            " cannot be written to a document: " + quoted($s));
    }
}

/**
 * A code point as at least four upper-case hex digits.
 *
 * @param cp {int} the code point, 0 or more
 * @return {string} the digits
 */
func hex4(cp as int) {
    def digits as string init "0123456789ABCDEF";
    def out as string init "";
    def n as int init $cp;
    while ($n > 0 or len($out) < 4) {
        $out = $digits[$n % 16..$n % 16 + 1] + $out;
        $n = $n // 16;
    }
    return $out;
}
