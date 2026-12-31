# Doctree and Markdown

The bundled `doctree` is the tree `markdown`, `rst` and `myst` parse into and
the renderers draw from. `fromDoctree` turns one into a document;
`toDoctree` turns a document back, so a document renders to HTML and PDF.

```jennifer
import "@deckyard/docs/" as docs;
use fs;

def d as docs.Document init docs.fromMarkdown(
    fs.readString("README.md"),
    docs.TreeOptions{images: {"logo.png": fs.readBytes("logo.png")}});
docs.save($d, "README.docx");
```

## Mapping

| doctree | document |
| --- | --- |
| `heading` | heading paragraph, level 1 to 6 |
| `paragraph`, `line` | paragraph |
| `code`, `html_block` | one `"code"` paragraph, lines as line ends in the text |
| `list` / `item` | a `ListDef` per list; items as list paragraphs, a nested list one level deeper; an item's later paragraphs as body text; task items with a ballot box; an item that opens with something else (a code block, a list) keeps its bullet on an empty paragraph |
| `table` / `row` / `cell` | table with `colspan`, `rowspan`, alignment and `headerRows`; a table title as a `"caption"` paragraph before it |
| `quote`, `admonition`, `topic` | `"quote"` paragraphs, a title first in bold |
| `definition_list` | `"term"` and `"definition"` paragraphs |
| `thematic_break` | `"rule"` paragraph |
| `page_break` | page break |
| `toc` | a `"toc"` block, its `depth` (6 without) and title |
| `footnote` / `footnote_ref` | a note and its reference |
| `figure` | the picture, a `"caption"` paragraph and the legend's blocks |
| `strong`, `emphasis`, `strikethrough`, `highlight`, `subscript`, `superscript`, `codespan` | the matching `RunStyle` flags, nested |
| `link`, `image`, `line_break` | link target, picture, line break |
| `html_inline`, `span`, `abbr`, `cite` | their text |

### Values and limits

| doctree | document |
| --- | --- |
| a heading level outside 1 to 6 | the nearest of them |
| a list nested deeper than nine levels | its items at `listLevel` 8 |
| a list `start` of 0 (Markdown's `0.`) | 1, the lowest a `ListDef` holds |
| a list `start` below 0 or past 2147483647, a `colspan` or `rowspan` below 1, `headerRows` past the rows, a `toc` `depth` outside 1 to 6, any that is not a number | `"docs"` |
| a span past `MAX_SPAN` | `"limit"` |
| a `footnote_ref` inside a footnote | its number as text (`[2]`): a note holds no note |

### Left out

| Direction | Dropped |
| --- | --- |
| `fromDoctree` | a code block's language, the title of a link or image, a `left` cell alignment, an admonition's kind (its title when it has none), what a citation refers to, ids and classes |
| `toDoctree` | deleted tracked text, comments; underline, colour, size and font of a run; a paragraph's alignment (a table cell's `center` and `right` are kept) |

A link's target is taken as it stands, whatever its scheme (`javascript:`,
`file:`), and the DOCX, ODT and RTF writers write it as a hyperlink; `toHtml`
replaces an unsafe one with `#`. Filter the targets of an untrusted source
with the bundled `html.safeUrl` before converting it.

Pictures need their data: `fromDoctree` and `fromMarkdown` take it in
`TreeOptions.images`, by the URL the tree writes. An image whose URL the map lacks is an error, not
a silent omission.

## Back to a doctree

`toDoctree` maps the other way; `toHtml` and `toPdf` render through it.

| document | doctree |
| --- | --- |
| list paragraphs | nested `list` / `item` by `listLevel`, with `start` and `enumtype` |
| consecutive `"quote"` paragraphs | one `quote` |
| consecutive `"code"` paragraphs | one `code`, lines joined by line ends |
| `"term"` / `"definition"` | `definition_list` |
| `"rule"` | `thematic_break` |
| `"title"` | heading 1 with class `title` |
| `"subtitle"` | `rubric` |
| `"caption"` | paragraph with class `caption` |
| notes | `footnote` nodes at the end, `footnote_ref` where they are referred to, with ids `fnref-1`, then `fnref-1-2` for the next reference to the same note |
| `"toc"` | `toc` with its `depth` and title |
| pictures | `image` with the media name as URL; `toHtml` embeds them as `data:` URIs, `toPdf` loads them |

```jennifer
import "@deckyard/docs/" as docs;
use fs;

def d as docs.Document init docs.open("report.docx");
fs.writeString("report.html", docs.toHtml($d));
fs.writeBytes("report.pdf", docs.toPdf($d));
```
