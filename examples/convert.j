#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * convert example - Markdown into every format, and each read back.
 *
 * Works in a temporary directory that it removes afterwards:
 *   jennifer run examples/convert.j
 */

use io;
use fs;
use path;
use os;

import "../src/docs.j" as docs;

def dir as string init fs.makeTempDir(os.tempDir(), "docs-convert");
defer fs.removeAll($dir);

def md as string init "# Release notes\n\nVersion **0.1.0** adds:\n\n1. DOCX\n2. ODT\n3. RTF\n\n" +
    "| Format | Read | Write |\n|---|---|---|\n| DOCX | yes | yes |\n";
def d as docs.Document init docs.fromMarkdown($md);
$d.meta.title = "Release notes";

for (def ext in [".docx", ".odt", ".rtf"]) {
    def file as string init path.join($dir, "notes" + $ext);
    docs.save($d, $file);
    def back as docs.Document init docs.open($file);
    io.printf(
        "%s: %s, %d blocks, first line %s\n",
        $ext,
        docs.formatOf(fs.readBytes($file)),
        len($back.blocks),
        docs.plainText($back)[..13]);
}
