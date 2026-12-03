# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

/**
 * White-box unit tests for the docs module.
 *
 * Runs as the co-located test overlay: `jennifer test src/docs_test.j`. The
 * tests are split into topic files under `topics/`, spliced here with
 * `include`, one per implementation topic, in the order `docs.j` splices them.
 * Fixtures are built in memory (a DOCX or ODT member by member, an RTF as
 * text), so the readers are not tested only against the writers.
 */

use testing;
use strings;
use convert;
use math;
use time;
use maps;
use binary;
use archive;
use encoding;
use xml;
use fs;
use os;
use path;

include "topics/core_test.j";
include "topics/emit_test.j";
include "topics/scan_test.j";
include "topics/model_test.j";
include "topics/zip_test.j";
include "topics/docxwrite_test.j";
include "topics/fromtree_test.j";
include "topics/docxread_test.j";
include "topics/totree_test.j";
include "topics/odtwrite_test.j";
include "topics/odtread_test.j";
include "topics/rtfwrite_test.j";
include "topics/rtfread_test.j";
include "topics/template_test.j";
include "topics/file_test.j";
