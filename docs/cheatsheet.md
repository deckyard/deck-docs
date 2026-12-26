<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Cheatsheet

Every exported name, written bare. In your code they carry the alias you
import the deck under:

```jennifer
import "@deckyard/docs/" as docs;
```

Functions that change a document return a new one: `$d = addList($d, ...)`.
A struct is changed in place through its fields: `$d.blocks[] = ...`.

## Errors and limits

| Constant | Value | Meaning |
| --- | --- | --- |
| `ERROR_KIND` | `"docs"` | The `kind` of every error this deck raises, except a reached cap (`"limit"`) |
| `MAX_NESTING` | 100 | Nesting depth (tables, lists, RTF groups) past which a reader stops |
| `MAX_INFLATED` | 268435456 | Bytes a DOCX or ODT container may declare in total |
| `MAX_ENTRIES` | 4096 | Members a DOCX or ODT container may hold |
| `MAX_BLOCKS` | 200000 | Blocks one document may hold: body, cells, notes, comments, header and footer together |
| `MAX_SPAN` | 1000 | Columns or rows one table cell may span |
| `MAX_CELLS` | 200000 | Table cells one document may hold, all tables together, a spanned cell counted as the slots it covers; a reader counts repeated and spanned rows before building them |
| `MAX_INLINES` | 100000 | Inlines one paragraph may hold |
| `MAX_TEXT` | 67108864 | Characters of text one document may hold, counted as a reader expands it (repeated spaces, tabs, field instructions included) |

Every reader also caps an XML part at 400 levels of nesting and about 2
million nodes (core `xml`), and `readRtf` at 4 Mi tokens and 256 MiB of input.

## Any format

| Function | Returns | Does |
| --- | --- | --- |
| `formatOf(b)` | `string` | `"docx"`, `"odt"` or `"rtf"`, from the content |
| `read(b)` | `Document` | Read any format, detected from the content |
| `write(d, format)` | `bytes` | Write `"docx"`, `"odt"` or `"rtf"` |
| `open(file)` | `Document` | Read a file; the format comes from the content |
| `save(d, file)` | - | Write a file in the format its extension names |

## DOCX

| Function | Returns | Does |
| --- | --- | --- |
| `readDocx(b)` | `Document` | Read a DOCX: roles from style names, lists, tables with spans, links, pictures, notes, comments, tracked changes, header and footer, page, properties |
| `writeDocx(d)` | `bytes` | The document as a `.docx` |

## ODT

| Function | Returns | Does |
| --- | --- | --- |
| `readOdt(b)` | `Document` | Read an `.odt` package (a flat `.fodt` is refused) |
| `writeOdt(d)` | `bytes` | The document as an ODF 1.3 `.odt`; comments and deleted tracked text are not written |

## RTF

| Function | Returns | Does |
| --- | --- | --- |
| `readRtf(b)` | `Document` | Read an RTF file: roles from the stylesheet, lists, tables with spans and nesting, links, notes, comments, PNG and JPEG pictures; code pages 1250 to 1258 and Mac Roman |
| `writeRtf(d)` | `bytes` | The document as 7-bit RTF 1.9.1; the same document gives the same bytes |

## Doctree and Markdown

| Function | Returns | Does |
| --- | --- | --- |
| `fromDoctree(tree, opts?)` | `Document` | A doctree (Markdown, reST, MyST) as a document; `TreeOptions` for its pictures |
| `fromMarkdown(md, opts?)` | `Document` | Markdown through the bundled `markdown` module; `TreeOptions` for its pictures |
| `toDoctree(d)` | `doctree.Node` | The document as a doctree: grouped lists, quotes, code and definitions, footnotes at the end |
| `toHtml(d)` | `string` | HTML through `doctree.renderHtml`, pictures as `data:` URIs |
| `toPdf(d)` | `bytes` | PDF through `doctree.renderPdf`: page size, properties, stand-alone pictures; throws only `"docs"` and `"limit"` |

## Templates

| Function | Returns | Does |
| --- | --- | --- |
| `fillDocx(b, values, opts?)` | `bytes` | Fill the `{{name}}` placeholders of a DOCX; `FillOptions` for repeated table rows |
| `fillOdt(b, values, opts?)` | `bytes` | Fill the placeholders of an ODT, the same way |
| `placeholders(b)` | `list of string` | The placeholder names a DOCX or ODT holds, in order of first use |

## Deprecated

Removed in 0.4.0:

| Function | Use |
| --- | --- |
| `fromDoctreeWith(tree, images)` | `fromDoctree` with `TreeOptions{images: ...}` |
| `fromMarkdownWith(md, images)` | `fromMarkdown` with `TreeOptions{images: ...}` |
| `fillDocxWith(b, values, rows)` | `fillDocx` with `FillOptions{rows: ...}` |
| `fillOdtWith(b, values, rows)` | `fillOdt` with `FillOptions{rows: ...}` |

## Building a document

| Function | Returns | Does |
| --- | --- | --- |
| `newDocument()` | `Document` | An empty document on an A4 page |
| `paragraph(inlines)` | `Block` | A body-text paragraph |
| `styledParagraph(style, inlines)` | `Block` | A paragraph with a role (`"title"`, `"quote"`, `"code"`, ...) |
| `heading(level, inlines)` | `Block` | A heading, level 1 to 6 |
| `listItem(listId, level, inlines)` | `Block` | An item of list `listId` (1-based) at level 0 to 8 |
| `pageBreak()` | `Block` | A page break |
| `contents(depth, title)` | `Block` | A table of contents down to heading level `depth` (1 to 6); `title` `""` for none |
| `table(rows, headerRows)` | `Block` | A table; `headerRows` is 0 to the number of rows |
| `textTable(cells, headerRows)` | `Block` | A table of plain-text cells |
| `cell(blocks)` | `Cell` | A cell spanning one row and one column |
| `text(s)` | `Inline` | Unformatted text |
| `styled(s, style)` | `Inline` | Formatted text |
| `bold(s)` | `Inline` | Bold text |
| `italic(s)` | `Inline` | Italic text |
| `link(s, target)` | `Inline` | Hyperlinked text; `#name` for a bookmark |
| `lineBreak()` | `Inline` | A line break inside a paragraph |
| `tab()` | `Inline` | A tab |
| `image(media, alt)` | `Inline` | A picture added with `addMedia` |
| `noteRef(note)` | `Inline` | A footnote reference, by index into `notes` |
| `plain()` | `RunStyle` | Formatting with nothing set |
| `bullets()` | `ListDef` | A bulleted list |
| `numbering(format, start)` | `ListDef` | A numbered list counting from `start` (1 or more) |
| `addList(d, numbered)` | `Document` | Add a list; its id is the new length of `lists` |
| `addNote(d, blocks)` | `Document` | Add a footnote; its index is the old length of `notes` |
| `addMedia(d, name, data, width, height)` | `Document` | Add a PNG, JPEG or GIF; 0 for a size takes the picture's own |
| `emptyMeta()` | `Meta` | Properties all `""` |
| `fonts(body, heading, code)` | `Fonts` | The document's fonts; `""` leaves a role to the writer |
| `a4()` | `Page` | A4, 2.5 cm margins |
| `letter()` | `Page` | US Letter, 1 inch margins |
| `plainText(d)` | `string` | The document's text, a line per paragraph or table row |
| `checkDocument(d)` | - | Throw `"docs"` (or `"limit"` past a cap) for anything a writer cannot hold; every reader and writer calls it, so a document that passes converts to any format |

## The model

### `Document`

| Field | Meaning |
| --- | --- |
| `blocks as list of Block` | The body |
| `lists as list of ListDef` | List definitions, referred to 1-based by `Block.listId` |
| `notes as list of Note` | Footnotes, referred to by `Inline.note` |
| `media as list of Media` | Pictures, referred to by `Inline.media` |
| `header as list of Block` | The page header |
| `footer as list of Block` | The page footer |
| `comments as list of Comment` | Comments, as read |
| `meta as Meta` | Document properties |
| `page as Page` | Page size and margins |
| `fonts as Fonts` | The fonts text is set in when a run names none |

### `Block`

| Field | Meaning |
| --- | --- |
| `kind as string` | `"paragraph"`, `"table"`, `"pagebreak"` or `"toc"` |
| `style as string` | `""`, `"heading"`, `"title"`, `"subtitle"`, `"quote"`, `"code"`, `"caption"`, `"term"`, `"definition"`, `"rule"` |
| `level as int` | A heading's level or a table of contents' depth, 1 to 6 |
| `listId as int` | The list, 1-based; 0 for none |
| `listLevel as int` | The level in the list, 0 to 8 |
| `align as string` | `""`, `"center"`, `"right"`, `"justify"` |
| `inlines as list of Inline` | A paragraph's content; a table of contents' title |
| `rows as list of Row` | A table's rows |
| `headerRows as int` | A table's header rows |

### `Inline`

| Field | Meaning |
| --- | --- |
| `kind as string` | `"text"`, `"tab"`, `"break"`, `"image"`, `"note"`, `"comment"` |
| `text as string` | The text; an image's alt text |
| `style as RunStyle` | Character formatting |
| `link as string` | Hyperlink target, `""` for none |
| `media as string` | An image's `Media.name` |
| `note as int` | A note's or comment's index |
| `change as string` | Tracked change as read: `""`, `"insert"`, `"delete"` |

### `RunStyle`

| Field | Meaning |
| --- | --- |
| `bold as bool` | Bold |
| `italic as bool` | Italic |
| `underline as bool` | Underline |
| `strike as bool` | Strikethrough |
| `code as bool` | Monospace |
| `superscript as bool` | Raised |
| `subscript as bool` | Lowered |
| `highlight as bool` | Highlighted |
| `color as string` | Six hex digits in either case, `""` for automatic; readers return and writers write upper case |
| `size as int` | Half-points, 0 to inherit |
| `font as string` | Font family, `""` to inherit |

### `Row`

| Field | Meaning |
| --- | --- |
| `cells as list of Cell` | Its cells; one covered by a span is left out |

### `Cell`

| Field | Meaning |
| --- | --- |
| `blocks as list of Block` | Its content |
| `colspan as int` | Columns it spans |
| `rowspan as int` | Rows it spans |

### `ListDef`

| Field | Meaning |
| --- | --- |
| `ordered as bool` | Numbered rather than bulleted |
| `start as int` | The first number |
| `format as string` | `"bullet"`, `"decimal"`, `"lowerLetter"`, `"upperLetter"`, `"lowerRoman"`, `"upperRoman"` |

### `Note`

| Field | Meaning |
| --- | --- |
| `blocks as list of Block` | The note's content |

### `Media`

| Field | Meaning |
| --- | --- |
| `name as string` | Unique name with the format's extension |
| `contentType as string` | `"image/png"`, `"image/jpeg"`, `"image/gif"` |
| `data as bytes` | The encoded picture |
| `width as int` | Display width in pixels at 96 dpi |
| `height as int` | Display height in pixels at 96 dpi |

### `Comment`

| Field | Meaning |
| --- | --- |
| `author as string` | Who wrote it |
| `date as string` | When, ISO 8601 |
| `text as string` | Its text |

### `Meta`

| Field | Meaning |
| --- | --- |
| `title as string` | Title |
| `subject as string` | Subject |
| `author as string` | Creator |
| `keywords as string` | Keywords |
| `description as string` | Description |
| `language as string` | BCP 47 tag |
| `created as string` | Creation time, ISO 8601 |
| `modified as string` | Modification time, ISO 8601 |

### `Fonts`

| Field | Meaning |
| --- | --- |
| `body as string` | Body text, `""` for the writer's default (Calibri; ODT the application's) |
| `heading as string` | Headings, title and subtitle, `""` for the body font |
| `code as string` | Code paragraphs and runs, `""` for the writer's default (Courier New; ODT Liberation Mono) |

### `TreeOptions`

| Field | Default | Meaning |
| --- | --- | --- |
| `images as map of string to bytes` | `{}` | Picture data by image URL, as the source writes it |

### `FillOptions`

| Field | Default | Meaning |
| --- | --- | --- |
| `rows as map of string to list of map of string to string` | `{}` | Records by row key; a table row holding `{{key.field}}` is written once per record |

### `Page`

| Field | Meaning |
| --- | --- |
| `width as int` | Page width in twips |
| `height as int` | Page height in twips |
| `marginTop as int` | Top margin |
| `marginBottom as int` | Bottom margin |
| `marginLeft as int` | Left margin |
| `marginRight as int` | Right margin |
