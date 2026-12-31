# RTF

`readRtf` reads a Rich Text Format file (`.rtf`, as Microsoft™ Word™,
LibreOffice™ and older editors write it) into a `Document`; `writeRtf` writes
one as RTF 1.9.1.

```jennifer
import "@deckyard/docs/" as docs;
use fs;
use io;

def d as docs.Document init docs.readRtf(fs.readBytes("letter.rtf"));
io.printf("%s\n", docs.plainText($d));
fs.writeBytes("letter.docx", docs.writeDocx($d));
fs.writeBytes("copy.rtf", docs.writeRtf($d));
```

## Reading

| RTF | Document |
| --- | --- |
| a `TOC` field in the body | a `"toc"` block, its depth from `\o "1-N"` (3 without); its result (the entries) left out |
| `\par`, `\pard`, `\sN`, `\qc \qr \qj` | paragraph; its role from the stylesheet (below), alignment as `align` |
| `\b \i \ul \strike \super \sub \fN \fsN \cfN \highlightN \cbN`, `\plain` | `RunStyle`: what differs from the paragraph style's own formatting |
| a monospace font (`\fmodern`, `\fprq1`, or a known name) | `code`; the font is named unless it is the code style's (else Courier New) |
| `\deffN`, the fonts of `heading 1` and the code style | `fonts`: `body`, `heading` (`""` when it is the body font), `code` |
| `\tab`, `\line`, `\page` and `\pagebb` | tab, line break, a `"pagebreak"` block |
| `\emdash \endash \bullet \lquote \rquote \ldblquote \rdblquote \enspace \emspace`, `\~`, `\_` | their characters; `\-` is dropped |
| `\uN` (with `\ucN` fallback skipping), `\'hh`, 8-bit text | text; see code pages below |
| `\listtable`, `\listoverridetable`, `\lsN \ilvlN` | `listId` and `listLevel`; one `ListDef` per override, in table order, from its level 0 |
| `{\*\pn ...}` (old-style numbering) | a list per run of paragraphs with the same format and start |
| `\trowd \cellxN \intbl \cell \row` | table; `\clmgf`/`\clmrg` and wider `\cellx` edges as `colspan`, `\clvmgf`/`\clvmrg` as `rowspan` with the covered cells left out, leading `\trhdr` rows as `headerRows` |
| `\itapN \nestcell \nestrow`, `\nesttableprops` | tables in cells |
| `HYPERLINK` field | `link` on the field result; `\l` gives `#anchor` |
| any other field | its result text |
| `\footnote` | `"note"` inline and a `Note` (endnotes too) |
| `\annotation` with `\atnauthor`, `\atnid`, `\atndate` | `"comment"` inline and a `Comment` |
| `\pict` with `\pngblip` / `\jpegblip` (hex or `\bin`) | `"image"` inline and a `Media`; size from `\picwgoal`/`\pichgoal` and the scale, alt text from `wzDescription` |
| `\shppict` / `\nonshppict` | the first; the fallback is skipped |
| `\header`, `\headerr`, `\footer`, `\footerr` | `header` / `footer`, the first of each |
| `\deleted`, `\revised` | `change` `"delete"` / `"insert"` |
| `\v` | hidden text, dropped |
| `\info` | `meta`: title, subject, author, keywords, `doccomm`, `\creatim`, `\revtim` |
| `\paperw \paperh \margl \margr \margt \margb` (and the `sxn` forms) | `page`; without them US Letter with RTF's default margins |

Unknown control words are ignored and unknown `{\*...}` destinations are
skipped, as the format requires. Left out on purpose: first-page and
left-page headers and footers, `\listtext` and `\pntext` (the rendered
numbers), index entries, bookmarks, shapes and text
boxes, sections (`\sect` only ends a paragraph).

### Paragraph roles

| Style name (any case) | Role |
| --- | --- |
| `heading 1` to `heading 9` (7 to 9 as 6) | `"heading"`, its level |
| any other with `\outlinelevelN` | `"heading"`, level N + 1 |
| `Title`, `Subtitle` | `"title"`, `"subtitle"` |
| `Quote`, `Quotations`, `Intense Quote`, `Block Text` | `"quote"` |
| `caption` | `"caption"` |
| `Source Code`, `Preformatted Text`, `HTML Preformatted`, or a monospace font | `"code"` |
| `Term`, `Definition Term`, `List Heading` / `Definition`, `List Contents` | `"term"` / `"definition"` |
| `Horizontal Rule`, `Horizontal Line` | `"rule"` |

### Code pages

`\'hh` and 8-bit bytes are decoded through the code page of the current
font's `\fcharsetN` (or `\cpgN`), else the document's (`\ansicpgN`, `\mac`).

| Supported | Refused, kind `"docs"` |
| --- | --- |
| 1250 to 1258, Mac Roman (`\mac`, `\fcharset77`), 20127 (ASCII), 28591 (Latin-1) | 874, 932, 936, 949, 950, 1361, 437 (`\pc`), 850 (`\pca`), any other |

A refusal happens only when a byte above 0x7F has to be decoded. Word writes
East Asian text as `\uN` with the code page bytes as the skipped fallback, so
such a file reads. A byte a code page leaves undefined (0x81 in 1252) is
refused too. A font name that cannot be decoded is dropped.

### Limits and refusals

| Input | Error |
| --- | --- |
| not starting with `{\rtf1`, unbalanced braces, content after the last `}` | `"docs"` |
| a control word over 32 letters, a parameter over 10 digits, `\'` without two hex digits, `\bin` past the end | `"docs"` |
| an unpaired UTF-16 surrogate in `\uN`, `\uN` outside -32768 to 65535, a negative `\ucN` | `"docs"` |
| picture data that is not hex, or not the PNG or JPEG it claims | `"docs"` |
| groups nested deeper than `MAX_NESTING` (100); more than `MAX_BLOCKS` blocks, `MAX_CELLS` cells, `MAX_DOC_INLINES` inlines or `MAX_TEXT` characters in the document; a row definition of more than 16,384 cells; more than `MAX_INLINES` inlines in a paragraph; a span past `MAX_SPAN`; more than 4 Mi tokens or 256 MiB of input | `"limit"` |

What a file states once and a document holds many times counts every time, on
reading and on writing: a note at each reference to it, a picture's bytes at
each inline that shows it, the headings in each table of contents.

Pictures in formats the model cannot hold (WMF, EMF, PICT, DIB) are not
malformed input: they are left out.

`\ucN` skipping follows RTF 1.9.1: after `\uN` the next N characters are
skipped, a control word or symbol, a `\'hh` or `\bin` data counting as one
character, and a brace ends the skip. Normalised rather than refused, so the
document passes `checkDocument`: a font size is clamped to 2 to 3276
half-points; a page side of 0 or less is ignored and a larger one cut to
288,000 twips; negative margins become positive and margins that fill the
page are narrowed; a date that does not exist reads as `""`; a note inside a note
becomes text; a picture size out of range falls back to the picture's own;
`"` is dropped from a bookmark name; U+FFFE, U+FFFF and control characters
other than tab, line feed and carriage return are dropped.

## Writing

The file is 7-bit ASCII: `{`, `}` and `\` are escaped, every other character
is `\uN?` under `\uc1` (N negative above 32767, a surrogate pair above
U+FFFF). The same document always gives the same bytes.

| Document | RTF |
| --- | --- |
| roles | a stylesheet Word maps: `heading 1` to `heading 6` (with `\outlinelevel`), `Title`, `Subtitle`, `Quote`, `Source Code`, `caption`, `Term`, `Definition`, `Horizontal Rule` (a bottom border); each paragraph repeats its style's formatting |
| `RunStyle` | a group per formatted run; fonts and colours collected into `\fonttbl` (the document's `fonts` first: body `\f0`, Calibri when `""`; code fixed pitch, Courier New when `""`; heading, on headings, `Title` and `Subtitle`) and `\colortbl`; highlight as yellow |
| lists | one `\list` of nine levels per `ListDef` (`\levelnfc` 0, 1, 2, 3, 4 or 23, `\levelstartat`), list i as `\ls` i |
| tables | `\trowd` rows, one cell per grid column: `\clmgf`/`\clmrg` for a column span, `\clvmgf`/`\clvmrg` for a row span, `\trhdr` header rows; tables in cells with `\itapN`, `\nestcell` and `\nesttableprops` |
| links | `HYPERLINK` fields; `#name` as `\l "name"` |
| a table of contents | its title as a bold paragraph, then a `TOC \o "1-N" \h` field whose result lists the headings, indented by level |
| notes | `\footnote` at the reference, so an unreferenced note is not written |
| pictures | `\pict\pngblip` or `\jpegblip` in hex, `\picwgoal` from the display size, alt text as `wzDescription` |
| `header`, `footer`, `meta`, `page` | `\header`, `\footer`, `\info` (dates as `\creatim`/`\revtim`, the zone dropped), `\paperw` and margins |

Refused with kind `"docs"`, as `writeDocx` refuses them: an unknown role,
heading level, alignment or inline kind, a list, note or picture that does not
exist, a span below 1, a colour that is not six hex digits, a control
character, plus what RTF cannot hold: a GIF picture, a footnote inside a
footnote, a font name with `;`, a date that is not ISO 8601 or
does not exist. Comments and the document language are not written; deleted
tracked text is left out and inserted text written as plain text.

## Round trips

`readRtf(writeRtf($d))` gives back the same blocks, lists, notes, pictures,
header, footer, properties and page, with these differences:

| Written | Read back |
| --- | --- |
| a date with a zone or fractional seconds | local time, `YYYY-MM-DDTHH:MM:SS` |
| a run in a monospace font without `code` | `code` set, the font kept |
| text holding a tab or line end | separate `"tab"` / `"break"` inlines |
| a cell ending in a table | an empty paragraph after it |
| media no inline refers to | dropped; pictures are named `image1.png`, `image2.jpg`, ... |
| `language`, comments | lost |
| neighbouring text inlines of the same formatting | one inline |
| tracked changes | deleted text left out, inserted text without its `change` |
| an empty cell | a cell holding one empty paragraph |
| a table of contents' title | a bold paragraph before the `"toc"` block (RTF's `TOC` field has no title) |
| `"` in a link target | `%22` |
