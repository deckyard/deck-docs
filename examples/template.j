#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

/**
 * template example - fill an invoice template.
 *
 * The template is built here so the example needs no file; one saved from
 * Word or LibreOffice works the same. Works in a temporary directory:
 *   jennifer run examples/template.j
 */

use io;
use fs;
use path;
use os;
use strings;

import "../src/docs.j" as docs;

def dir as string init fs.makeTempDir(os.tempDir(), "docs-template");
defer fs.removeAll($dir);

# A template: placeholders in the text, and a row repeated per item.
def t as docs.Document init docs.newDocument();
$t.blocks[] = docs.heading(1, [docs.text("Invoice \{\{number\}\}")]);
$t.blocks[] = docs.paragraph([docs.text("For "), docs.bold("\{\{customer\}\}")]);
$t.blocks[] = docs.textTable([["Item", "Qty"], ["\{\{items.name\}\}", "\{\{items.qty\}\}"]], 1);
def tpl as bytes init docs.writeDocx($t);
io.printf("placeholders: %s\n", strings.join(docs.placeholders($tpl), ", "));

def items as list of map of string to string init [
    {"name": "Pen", "qty": "2"},
    {"name": "Ink", "qty": "1"}
];
def out as bytes init docs.fillDocx(
    $tpl,
    {"number": "7", "customer": "Ada Lovelace"},
    docs.FillOptions{rows: {"items": $items}});
def file as string init path.join($dir, "invoice-7.docx");
fs.writeBytes($file, $out);
io.printf("%s\n", docs.plainText(docs.open($file)));
