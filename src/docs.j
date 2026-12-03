# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * docs - read, edit and write word-processing documents over one model.
 *
 * DOCX (Office Open XML), ODT (OpenDocument text) and RTF read into and write
 * from one value-semantic `Document`: paragraphs with roles (headings,
 * quotes, code, ...) and formatted inlines, lists, tables with spans,
 * pictures, hyperlinks, footnotes, a header and a footer, and properties.
 * `fromDoctree` / `toDoctree` bridge to the bundled `doctree`, so Markdown,
 * reStructuredText and MyST become documents, and a document renders to HTML
 * or PDF. Templates fill `{{name}}` placeholders in an existing file without
 * touching what the model cannot hold.
 *
 *   model       {@link Document} / {@link Block} / {@link Inline} / {@link checkDocument}
 *   build       {@link newDocument} / {@link paragraph} / {@link heading} / {@link table}
 *   text        {@link plainText}
 *   DOCX        {@link readDocx} / {@link writeDocx}
 *   ODT         {@link readOdt} / {@link writeOdt}
 *   RTF         {@link readRtf} / {@link writeRtf}
 *   any format  {@link read} / {@link write} / {@link open} / {@link save} / {@link formatOf}
 *   doctree     {@link fromDoctree} / {@link fromMarkdown} / {@link toDoctree}
 *   render      {@link toHtml} / {@link toPdf}
 *   templates   {@link fillDocx} / {@link fillOdt} / {@link fillDocxWith} /
 *               {@link fillOdtWith} / {@link placeholders}
 *
 * The topic files under `topics/` are spliced in with `include`; this file is
 * the only compilable unit.
 *
 * @module docs
 */
use strings;
use convert;
use math;
use maps;
use lists;
use fs;
use path;
use binary;
use archive;
use encoding;
use regex;
use images;
use xml;

import "doctree.j" as doctree;
import "pdf.j" as pdf;
import "markdown.j" as markdown;

include "topics/core.j";
include "topics/emit.j";
include "topics/scan.j";
include "topics/model.j";
include "topics/zip.j";
include "topics/docxwrite.j";
include "topics/fromtree.j";
include "topics/docxread.j";
include "topics/totree.j";
include "topics/odtwrite.j";
include "topics/odtread.j";
include "topics/rtfwrite.j";
include "topics/rtfread.j";
include "topics/template.j";
include "topics/file.j";
