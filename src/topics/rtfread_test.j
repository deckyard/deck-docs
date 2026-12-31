# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.31.0

# docs - white-box tests for the rtfread topic.
# Spliced into docs_test.j via include - run with:
#   jennifer test src/docs_test.j
#
# The fixtures are RTF as Word, WordPad and LibreOffice write it, cut down by
# hand. A raw string cannot hold a `'`, and still reads `\u` and four hex
# digits as an escape, so a fixture writes `\"` for RTF's `\'` and `\\u`
# for its `\u`; `rtfReadText` turns both back.

/** Read an RTF fixture: `\"` stands for `\'` and `\\u` for `\u`. */
func rtfReadText(s as string) {
    def raw as string init strings.replace($s, '\\u', '\' + "u");
    return readRtf(encoding.encode("utf-8", strings.replace($raw, '\"', '\' + "'")));
}

/** The text of a document's paragraphs, one entry each. */
func rtfParaTexts(d as Document) {
    def out as list of string init [];
    for (def b in $d.blocks) {
        $out[] = inlinesText($b.inlines);
    }
    return $out;
}

/** What WordPad writes: no stylesheet, old-style numbering, \'hh text. */
def const RTF_WORDPAD as string init '{\rtf1\ansi\ansicpg1252\deff0\nouicompat\deflang1033{' +
    '\fonttbl{\f0\fnil\fcharset0 Calibri;}{\f1\fnil\fcharset2 Symbol;}}
{\*\generator Riched20 10.0.19041}\viewkind4\uc1
\pard\sa200\sl276\slmult1\f0\fs22\lang9 Hello \b bold\b0  and \i italic\i0 .\par
{\pntext\f1\"B7\tab}{\*\pn\pnlvlblt\pnf1\pnindent0{\pntxtb\"B7}}' +
    '\fi-360\li720\sa200\sl276\slmult1 one\par
{\pntext\f1\"B7\tab}two\par
\pard\sa200\sl276\slmult1 Caf\"e9 costs 5\\u8364? \emdash\~ok\par
}
';

/** What Word writes, cut down: a stylesheet, lists, a field, a footnote, a comment. */
def const RTF_WORD_DOC as string init '{\rtf1\adeflang1025\ansi\ansicpg1252\uc1\adeff31507\deff0' +
    '\stshfdbch31505\deflang1033\deflangfe1033{\upr{\fonttbl{\f0\fbidi \froman\fcharset0\fprq2{\*' +
    '\panose 02020603050405020304}Times New Roman;}}{\*\ud{\fonttbl{\f0\fbidi \froman\fcharset0' +
    '\fprq2{\*\panose 02020603050405020304}Times New Roman;}{\f2\fbidi \fmodern\fcharset0\fprq1{' +
    '\*\panose 02070309020205020404}Courier New;}{\f13\fbidi \fmodern\fcharset128\fprq1{\*' +
    '\panose 02020609040205080304}MS Mincho{\*\falt ?l?r ??\"96\"be};}' +
    '{\f39\fbidi \fswiss\fcharset0\fprq2 Calibri;}}}}
{\colortbl;\red0\green0\blue0;\red5\green99\blue193;\ctextone\ctint255\cshade255\red0\green0\blue0;}
{\*\defchp \fs22 }{\stylesheet{\ql \li0\ri0\sa160\sl259\slmult1\widctlpar\wrapdefault\aspalpha' +
    '\aspnum\faauto\adjustright\rin0\lin0\itap0 \rtlch\fcs1 \af31507\afs22\alang1025 \ltrch\fcs0 ' +
    '\f39\fs22\lang1033\langfe1033\cgrid\langnp1033\langfenp1033 \snext0 \sqformat \spriority0 ' +
    'Normal;}{\s1\ql \li0\ri0\sb240\keepn\widctlpar\wrapdefault\aspalpha\aspnum\faauto' +
    '\outlinelevel0\adjustright\rin0\lin0\itap0 \rtlch\fcs1 \af31503\afs32\alang1025 \ltrch\fcs0 ' +
    '\f39\fs32\cf2\lang1033\langfe1033\kerning32\sbasedon0 \snext0 \slink15 \sqformat ' +
    '\spriority9 heading 1;}{\*\cs10 \additive \ssemihidden \sunhideused \spriority1 Default ' +
    'Paragraph Font;}{\s16\ql \li0\ri0\widctlpar\wrapdefault\aspalpha\aspnum\faauto\adjustright' +
    '\rin0\lin0\itap0 \rtlch\fcs1 \af31507\afs20\alang1025 \ltrch\fcs0 \f39\fs20\lang1033' +
    '\langfe1033\cgrid\langnp1033\langfenp1033 \sbasedon0 \snext16 \slink17 \ssemihidden ' +
    '\sunhideused footnote text;}{\*\cs18 \additive \rtlch\fcs1 \af0 \ltrch\fcs0 \super ' +
    '\sbasedon10 \ssemihidden \sunhideused footnote reference;}{\s20\ql \li720\ri720\widctlpar' +
    '\itap0 \i\f39\fs22 \sbasedon0 \snext0 \sqformat Quote;}{\s21\ql \li0\ri0\widctlpar\tqc' +
    '\tx4513\tqr\tx9026\itap0 \f39\fs22 \sbasedon0 \snext21 \slink23 header;}}
{\*\listtable{\list\listtemplateid-1\listhybrid{\listlevel\levelnfc23\levelnfcn23\leveljc0' +
    '\leveljcn0\levelfollow0\levelstartat1\lvltentative{\leveltext\leveltemplateid67698689\"01\' +
    '\u-3913 ?;}{\levelnumbers;}\f3\fbias0 \fi-360\li720\lin720 }{\listlevel\levelnfc4\levelnfcn4' +
    '\leveljc0\leveljcn0\levelfollow0\levelstartat1{\leveltext\"02\"01.;}{\levelnumbers\"01;}' +
    '\fi-360\li1440\lin1440 }{\listname ;}\listid1531187547}{\list\listtemplateid42\listhybrid{' +
    '\listlevel\levelnfc2\levelnfcn2\leveljc0\leveljcn0\levelfollow0\levelstartat4{\leveltext\"02' +
    '\"00.;}{\levelnumbers\"01;}\fi-360\li720\lin720 }{\listname ;}\listid42}}
{\*\listoverridetable{\listoverride\listid42\listoverridecount0\ls1}' +
    '{\listoverride\listid1531187547\listoverridecount0\ls2}}
{\*\rsidtbl \rsid1771235\rsid5974373}{\mmathPr\mmathFont34\mbrkBin0}' +
    '{\info{\title Quarterly report}{\author Ada Lovelace}{\operator Ada}' +
    '{\creatim\yr2026\mo12\dy3\hr10\min5}{\revtim\yr2026\mo12\dy4\hr9\min30}{\version2}{\edmins3}' +
    '{\nofpages1}{\*\company Example}}
\paperw11906\paperh16838\margl1440\margr1440\margt1440\margb1440\gutter0\ltrsect
\widowctrl\ftnbj\aenddoc\trackmoves0\trackformatting1\donotembedsysfont1\relyonvml0' +
    '\donotembedlingdata0\viewkind1\viewscale100
\sectd \ltrsect\linex0\headery708\footery708\colsx708\endnhere\sectlinegrid360\sectdefaultcl' +
    '\sftnbj {\headerr \ltrpar \pard\plain \ltrpar\s21\ql \li0\ri0\widctlpar\itap0 \f39\fs22 {' +
    '\rtlch\fcs1 \af31507 \ltrch\fcs0 \insrsid5974373 Running head}{\par }}
{\footerf \ltrpar \pard\plain First page footer\par }
\pard\plain \ltrpar\s1\ql \li0\ri0\sb240\keepn\widctlpar\outlinelevel0\itap0 \rtlch\fcs1 ' +
    '\af31503\afs32 \ltrch\fcs0 \f39\fs32\cf2\kerning32 {\rtlch\fcs1 \af31503 \ltrch\fcs0 ' +
    '\insrsid5974373 Introduction}{\par }
\pard\plain \ltrpar\ql \li0\ri0\sa160\sl259\slmult1\widctlpar\itap0 \f39\fs22 {\insrsid1771235 ' +
    'See }{\field{\*\fldinst {\insrsid1771235  HYPERLINK "https://example.org/" \\o "tip" }' +
    '{\insrsid1771235 {\*\datafield 00d0c9ea79f9bace118c8200aa004ba90b02}}}' +
    '{\fldrslt {\cs19\ul\cf2\insrsid1771235 example}}}{\insrsid1771235 , }' +
    '{\f2\insrsid1771235 code()}{\insrsid1771235 , }{\b\insrsid1771235 bold}{\insrsid1771235 .}' +
    '{\cs18\super\insrsid1771235 \chftn {\footnote \ltrpar \pard\plain \ltrpar\s16\ql ' +
    '\li0\ri0\widctlpar\itap0 \f39\fs20 {\cs18\super \chftn }{ A source.}}}{\insrsid1771235  }' +
    '{\*\atrfstart 1}{Noted}{\*\atrfend 1}{\*\atnid AL}{\*\atnauthor Ada Lovelace}' +
    '\chatn {\*\annotation{\*\atnref 1}{\*\atndate 132913797}\pard\plain \s22 {\field{\*\fldinst ' +
    '{\chatn }}{\fldrslt }}{Check this.}\par }{\par }
\pard\plain \ltrpar\ql \fi-360\li720\ri0\widctlpar\ls1\ilvl0\itap0 \f39\fs22 ' +
    '{\listtext\pard\plain \ltrpar iv.\tab}{First}{\par }
{\listtext\pard\plain \ltrpar v.\tab}{Second}{\par }
\pard\plain \ltrpar\ql \fi-360\li1440\ri0\widctlpar\ls2\ilvl1\itap0 \f39\fs22 ' +
    '{\listtext\pard\plain \ltrpar a.\tab}{Nested}{\par }
\pard\plain \ltrpar\s20\ql \li720\ri720\widctlpar\itap0 \i\f39\fs22 {Quoted.}{\par }
\pard\plain \ltrpar\qc \f39\fs22 {\i0 Centred}{\par }
}
';

/** A Word table: a header row, a merged pair of columns, a merged pair of rows. */
def const RTF_WORD_TABLE as string init '{\rtf1\ansi\ansicpg1252\deff0{\fonttbl{\f0 Calibri;}}
\trowd \irow0\irowband0\ltrrow\ts11\trgaph108\trleft-108\trhdr\trbrdrt\brdrs\brdrw10 ' +
    '\clvmgf\clvertalt\clbrdrt\brdrs\brdrw10 \cltxlrtb\clftsWidth3\clwWidth3000\clshdrawnil ' +
    '\cellx2892\clmgf\clvertalt\cltxlrtb \cellx5892\clmrg\clvertalt\cltxlrtb ' +
    '\cellx8892\pard\plain \ltrpar\ql ' +
    '\li0\ri0\widctlpar\intbl\wrapdefault\aspalpha\aspnum\faauto\adjustright\rin0\lin0 \f0\fs22 ' +
    '{Tall}{\cell }{Wide}{\cell }{\cell }' +
    '\pard\plain \ltrpar\ql ' +
    '\li0\ri0\widctlpar\intbl\wrapdefault\aspalpha\aspnum\faauto\adjustright\rin0\lin0 {\trowd ' +
    '\irow0\irowband0\ltrrow\ts11\trgaph108\trleft-108\trhdr\trbrdrt\brdrs\brdrw10 ' +
    '\clvmgf\cellx2892\clmgf\cellx5892\clmrg\cellx8892\row }
\trowd \irow1\irowband1\lastrow\ltrrow\ts11\trgaph108\trleft-108 ' +
    '\clvmrg\cellx2892\cellx5892\cellx8892\pard\plain \ltrpar\intbl \f0\fs22 {\cell }{B}{\cell }' +
    '{C1}{\par }{C2}{\cell }' +
    '\pard\plain \intbl {\trowd \irow1\irowband1\lastrow\ltrrow\ts11\trgaph108\trleft-108 ' +
    '\clvmrg\cellx2892\cellx5892\cellx8892\row }
\pard\plain \ltrpar\ql \itap0 \f0\fs22 {After.}{\par }
}
';

/** A nested table as Word 2000 and later write it. */
def const RTF_NESTED as string init '{\rtf1\ansi\deff0{\fonttbl{\f0 Arial;}}
\trowd\trgaph108\cellx3000\cellx6000
\pard\intbl outer\cell
\pard\intbl\itap2 x\nestcell
\pard\intbl\itap2 y\nestcell
\pard\intbl\itap2 {\*\nesttableprops\trowd\trgaph108\cellx1500\cellx3000\nestrow}{\nonesttables\par}
\pard\intbl\itap1 after\cell
\row
\pard after table\par
}
';

func testRtfReadWordPad() {
    def d as Document init rtfReadText(RTF_WORDPAD);
    testing.assertEqual(
        rtfParaTexts($d),
        ["Hello bold and italic.", "one", "two", "Café costs 5€ —\u00A0ok"]);
    testing.assertEqual($d.blocks[0].inlines[1].text, "bold");
    testing.assertTrue($d.blocks[0].inlines[1].style.bold);
    testing.assertEqual($d.blocks[0].inlines[1].style.size, 22);
    testing.assertTrue($d.blocks[0].inlines[3].style.italic);
    # Old-style numbering: both items in one bulleted list.
    testing.assertEqual($d.lists, [bullets()]);
    testing.assertEqual($d.blocks[1].listId, 1);
    testing.assertEqual($d.blocks[2].listId, 1);
    testing.assertEqual($d.blocks[3].listId, 0);
}

func testRtfReadWordRolesAndRuns() {
    def d as Document init rtfReadText(RTF_WORD_DOC);
    testing.assertEqual($d.blocks[0].style, "heading");
    testing.assertEqual($d.blocks[0].level, 1);
    # The heading's colour and size are its style's, not its text's.
    testing.assertEqual($d.blocks[0].inlines, [text("Introduction")]);
    def ins as list of Inline init $d.blocks[1].inlines;
    testing.assertEqual($ins[0], text("See "));
    testing.assertEqual($ins[1].text, "example");
    testing.assertEqual($ins[1].link, "https://example.org/");
    testing.assertTrue($ins[1].style.underline);
    testing.assertEqual($ins[1].style.color, "0563C1");
    testing.assertEqual($ins[3].text, "code()");
    testing.assertTrue($ins[3].style.code);
    testing.assertEqual($ins[3].style.font, "");
    testing.assertTrue($ins[5].style.bold);
    testing.assertEqual($d.blocks[5].style, "quote");
    testing.assertEqual($d.blocks[5].inlines, [text("Quoted.")]);
    testing.assertEqual($d.blocks[6].align, "center");
}

func testRtfReadWordFootnoteAndComment() {
    def d as Document init rtfReadText(RTF_WORD_DOC);
    testing.assertEqual(len($d.notes), 1);
    testing.assertEqual($d.notes[0].blocks, [paragraph([text("A source.")])]);
    def kinds as list of string init [];
    for (def x in $d.blocks[1].inlines) {
        $kinds[] = $x.kind;
    }
    testing.assertEqual(
        $kinds,
        ["text", "text", "text", "text", "text", "text", "text", "note", "text", "comment"]);
    testing.assertEqual(len($d.comments), 1);
    testing.assertEqual(
        $d.comments[0],
        Comment{author: "Ada Lovelace", date: "2026-12-03T10:05:00", text: "Check this."});
}

func testRtfReadWordListsInfoHeaderAndPage() {
    def d as Document init rtfReadText(RTF_WORD_DOC);
    # \ls1 uses list 42 (lower Roman from 4), \ls2 the bulleted one.
    testing.assertEqual($d.lists, [numbering("lowerRoman", 4), bullets()]);
    testing.assertEqual(rtfParaTexts($d)[2..5], ["First", "Second", "Nested"]);
    testing.assertEqual([$d.blocks[2].listId, $d.blocks[3].listId, $d.blocks[4].listId], [1, 1, 2]);
    testing.assertEqual($d.blocks[4].listLevel, 1);
    testing.assertEqual($d.meta.title, "Quarterly report");
    testing.assertEqual($d.meta.author, "Ada Lovelace");
    testing.assertEqual($d.meta.created, "2026-12-03T10:05:00");
    testing.assertEqual($d.meta.modified, "2026-12-04T09:30:00");
    testing.assertEqual($d.header, [paragraph([text("Running head")])]);
    # A first-page footer has no place in the model.
    testing.assertEqual($d.footer, []);
    testing.assertEqual(
        $d.page,
        Page{
            width: 11906,
            height: 16838,
            marginTop: 1440,
            marginBottom: 1440,
            marginLeft: 1440,
            marginRight: 1440
        });
}

func testRtfReadWordTable() {
    def d as Document init rtfReadText(RTF_WORD_TABLE);
    testing.assertEqual(len($d.blocks), 2);
    def t as Block init $d.blocks[0];
    testing.assertEqual($t.kind, "table");
    testing.assertEqual($t.headerRows, 1);
    testing.assertEqual(len($t.rows), 2);
    testing.assertEqual(len($t.rows[0].cells), 2);
    testing.assertEqual($t.rows[0].cells[0].rowspan, 2);
    testing.assertEqual($t.rows[0].cells[1].colspan, 2);
    testing.assertEqual(inlinesText($t.rows[0].cells[1].blocks[0].inlines), "Wide");
    testing.assertEqual(len($t.rows[1].cells), 2);
    testing.assertEqual(inlinesText($t.rows[1].cells[0].blocks[0].inlines), "B");
    testing.assertEqual(len($t.rows[1].cells[1].blocks), 2);
    testing.assertEqual(rtfParaTexts($d)[1], "After.");
}

func testRtfReadNestedTable() {
    def d as Document init rtfReadText(RTF_NESTED);
    testing.assertEqual(len($d.blocks), 2);
    def outer as Row init $d.blocks[0].rows[0];
    testing.assertEqual(len($outer.cells), 2);
    def inner as Block init $outer.cells[1].blocks[0];
    testing.assertEqual($inner.kind, "table");
    testing.assertEqual(len($inner.rows[0].cells), 2);
    testing.assertEqual(inlinesText($inner.rows[0].cells[1].blocks[0].inlines), "y");
    testing.assertEqual(inlinesText($outer.cells[1].blocks[1].inlines), "after");
    testing.assertEqual(inlinesText($d.blocks[1].inlines), "after table");
}

func testRtfReadLibreOfficeStyleNames() {
    def d as Document init rtfReadText('{\rtf1\ansi\deff0{\fonttbl{\f0\froman Liberation Serif;}' +
        '{\f1\fmodern Liberation Mono;}}
{\stylesheet{\s0\snext0 Normal;}{\s1\sb240\sa120\keepn\outlinelevel1\b\fs28\sbasedon2\snext3 ' +
        'Heading 2;}{\s2\sa0\f1\fs20 Preformatted Text;}{\s3 Body Text;}' +
        '{\s4\outlinelevel3 My Heading;}{\s5\f1 Listing;}{\s6 Horizontal Line;}}
{\s1\outlinelevel1\b\fs28 Two\par}
{\s2\f1\fs20 x = 1\par}
{\s3 Body\par}
{\s4 Custom\par}
{\s5\f1 Mono style\par}
{\s6\par}
}');
    def roles as list of string init [];
    for (def b in $d.blocks) {
        $roles[] = $b.style + convert.toString($b.level);
    }
    testing.assertEqual($roles, ["heading2", "code0", "0", "heading4", "code0", "rule0"]);
    testing.assertEqual($d.blocks[1].inlines, [text("x = 1")]);
}

func testRtfReadCodePages() {
    def ru as Document init rtfReadText('{\rtf1\ansi\ansicpg1251\deff0 ' +
        '\"cf\"f0\"e8\"e2\"e5\"f2\par}');
    testing.assertEqual(rtfParaTexts($ru), ["Привет"]);
    # A font's character set wins over the document's code page.
    def gr as Document init rtfReadText('{\rtf1\ansi\ansicpg1252{\fonttbl{\f0 ' +
        'Arial;}{\f1\fcharset161 Arial Greek;}}\f1 \"e1\"e2\f0  \"e9\par}');
    testing.assertEqual(rtfParaTexts($gr), ["αβ é"]);
    # Raw 8-bit bytes are decoded the same way.
    def raw as bytes init encoding.encode("utf-8", '{\rtf1\ansi\ansicpg1250 ');
    $raw[] = 0x9a;
    $raw = binary.concat($raw, encoding.encode("utf-8", '\par}'));
    testing.assertEqual(rtfParaTexts(readRtf($raw)), ["š"]);
    def mac as Document init rtfReadText('{\rtf1\mac\deff0 caf\"8e\par}');
    testing.assertEqual(rtfParaTexts($mac), ["café"]);
}

func testRtfReadRefusesUnsupportedCodePages() {
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1\ansi\ansicpg932 \"82\"a0\par}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1\pc caf\"82\par}'], ERROR_KIND);
    # 0x81 is undefined in Windows-1252.
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1\ansi x\"81\par}'], ERROR_KIND);
}

func testRtfReadUnicodeSkipsFallbacks() {
    # With \uc2 two fallback bytes follow, so a Shift-JIS fallback is never decoded.
    def jp as Document init rtfReadText('{\rtf1\ansi\ansicpg932\uc2 ' +
        '\\u12354\"82\"a0\\u12356\"82\"a2\par}');
    testing.assertEqual(rtfParaTexts($jp), ["あい"]);
    def d as Document init rtfReadText('{\rtf1\ansi\uc1 a\\u-10179?\\u-8704?b\\u233 ' +
        '?c{\uc0\\u8364}\\u8364?\par}');
    testing.assertEqual(rtfParaTexts($d), ["a😀béc€€"]);
}

func testRtfReadRefusesAnUnpairedSurrogate() {
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1\ansi \\u-10179?x\par}'], ERROR_KIND);
}

func testRtfReadSymbolsAndSpecialCharacters() {
    def d as Document init rtfReadText('{\rtf1\ansi \{a\}\\\lquote q\rquote \ldblquote ' +
        'dq\rdblquote \endash\bullet x\-y\_z\par}');
    testing.assertEqual(rtfParaTexts($d), ['{a}\' + "‘q’“dq”–•xy\u2011z"]);
}

func testRtfReadSkipsUnknownWordsAndDestinations() {
    def d as Document init rtfReadText('{\rtf1\ansi\frobnicate42 a{\*\unknowndest secret ' +
        '{nested}}b{\v hidden}c{\xe index}{\*\bkmkstart top}d\par}');
    testing.assertEqual(rtfParaTexts($d), ["abcd"]);
}

func testRtfReadTabsBreaksPagesAndChanges() {
    def d as Document init rtfReadText('{\rtf1\ansi a\tab b\line c\page d{\deleted gone}' +
        '{\revised new}\par
\pard{\page}\par
\pard\pagebb e\par
\pard\par}');
    def kinds as list of string init [];
    for (def b in $d.blocks) {
        $kinds[] = $b.kind;
    }
    def para as string init "paragraph";
    def brk as string init "pagebreak";
    testing.assertEqual($kinds, [$para, $brk, $para, $brk, $brk, $para, $para]);
    testing.assertEqual(inlinesText($d.blocks[0].inlines), "a\tb\nc");
    testing.assertEqual($d.blocks[2].inlines[1].change, "delete");
    testing.assertEqual($d.blocks[2].inlines[2].change, "insert");
    testing.assertEqual(plainText($d), "a\tb\nc\nd" + "new\ne\n");
}

func testRtfReadPictures() {
    def png as bytes init rtfTestPicture("png");
    def hex as string init encoding.toText("hex", $png);
    def d as Document init rtfReadText('{\rtf1\ansi {\*\shppict{\pict{\*\picprop{\sp{\sn ' +
        'wzDescription}{\sv A dot}}}\pngblip\picw2\pich1\picwgoal300\pichgoal150 ' +
        $hex[..20] + "\n" + $hex[20..] +
        '}}{\nonshppict{\pict\wmetafile8\picw2\pich1 0100}} {\pict\emfblip 0102}\par}');
    testing.assertEqual(len($d.media), 1);
    testing.assertEqual(
        $d.media[0],
        Media{name: "image1.png", contentType: "image/png", data: $png, width: 20, height: 10});
    testing.assertEqual($d.blocks[0].inlines[0], image("image1.png", "A dot"));
    testing.assertEqual(len($d.blocks[0].inlines), 2);
}

func testRtfReadRefusesMalformedPictures() {
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 {\pict\pngblip 89zz}\par}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 {\pict\jpegblip 0102}\par}'], ERROR_KIND);
}

func testRtfReadBinaryPictureData() {
    def png as bytes init rtfTestPicture("png");
    def raw as bytes init encoding.encode(
        "utf-8",
        '{\rtf1 {\pict\pngblip\bin' + convert.toString(len($png)) + " ");
    $raw = binary.concat($raw, $png);
    $raw = binary.concat($raw, encoding.encode("utf-8", '}\par}'));
    def d as Document init readRtf($raw);
    testing.assertEqual($d.media[0].data, $png);
    testing.assertEqual([$d.media[0].width, $d.media[0].height], [2, 1]);
}

func testRtfReadDefaultsToALetterPage() {
    testing.assertEqual(rtfReadText('{\rtf1 x\par}').page.width, 12240);
}

func testRtfReadTextWithoutAFinalPar() {
    testing.assertEqual(rtfParaTexts(rtfReadText('{\rtf1\ansi Hello}')), ["Hello"]);
}

func testRtfReadRefusesWhatIsNotRtf() {
    testing.assertThrowsArgs("rtfReadText", ["plain text"], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf2 x}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 {x}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 x}}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 x} trailing'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \"zz}'], ERROR_KIND);
    testing.assertThrowsArgs(
        "rtfReadText",
        ['{\rtf1 \abcdefghijabcdefghijabcdefghijabc x}'],
        ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 {\pict\bin99 x}}'], ERROR_KIND);
    # Trailing white space and a NUL are what some writers leave.
    testing.assertEqual(rtfParaTexts(rtfReadText('{\rtf1 x}' + "\r\n\u0000")), ["x"]);
}

func testRtfReadLimitsGroupNesting() {
    def deep as string init '{\rtf1 ' + strings.replicate('{', MAX_NESTING) + "x" +
        strings.replicate('}', MAX_NESTING) + '}';
    testing.assertThrowsArgs("rtfReadText", [$deep], "limit");
    def ok as string init '{\rtf1 ' + strings.replicate('{', MAX_NESTING - 1) + "x" +
        strings.replicate('}', MAX_NESTING - 1) + '}';
    testing.assertEqual(rtfParaTexts(rtfReadText($ok)), ["x"]);
}

func testRtfReadHyperlinkArguments() {
    testing.assertEqual(rtfHyperlink(' HYPERLINK "https://a.b/c" \o "tip" '), "https://a.b/c");
    testing.assertEqual(rtfHyperlink('HYPERLINK \l "sec"'), "#sec");
    testing.assertEqual(rtfHyperlink('HYPERLINK "file:///C:\\x" \l "y"'), 'file:///C:\x#y');
    testing.assertEqual(rtfHyperlink("PAGE"), "");
}

/** A document using every feature RTF holds, for the round trip. */
func rtfRoundTripDoc() {
    def d as Document init newDocument();
    $d = addList($d, bullets());
    $d = addList($d, numbering("upperRoman", 2));
    $d = addMedia($d, "image1.png", rtfTestPicture("png"), 40, 20);
    $d = addNote($d, [paragraph([text("A note "), bold("with bold")])]);
    $d.meta.title = "Titel ü";
    $d.meta.subject = "Subject";
    $d.meta.author = "Ada";
    $d.meta.keywords = "a, b";
    $d.meta.description = "Desc";
    $d.meta.created = "2026-12-03T10:05:09";
    $d.meta.modified = "2026-12-04T00:00:00";
    $d.page = letter();
    $d.header = [paragraph([text("Head")])];
    $d.footer = [styledParagraph("caption", [text("Foot")])];
    def s as RunStyle init plain();
    $s.bold = true;
    $s.italic = true;
    $s.underline = true;
    $s.strike = true;
    $s.color = "C00000";
    $s.size = 30;
    $s.font = "Georgia";
    $s.highlight = true;
    def sup as RunStyle init plain();
    $sup.superscript = true;
    def sub as RunStyle init plain();
    $sub.subscript = true;
    def code as RunStyle init plain();
    $code.code = true;
    $d.blocks[] = styledParagraph("title", [text("Title")]);
    $d.blocks[] = styledParagraph("subtitle", [text("Sub")]);
    for (def lvl in 1..7) {
        $d.blocks[] = heading($lvl, [text("H" + convert.toString($lvl))]);
    }
    $d.blocks[] = paragraph([
        text("Plain \{braces\} \\ and ünïcödé 😀 "),
        styled("styled", $s),
        styled("2", $sup),
        styled("i", $sub),
        styled("x()", $code),
        tab(),
        lineBreak(),
        link("site", "https://example.org/?q=1&r=2"),
        link("anchor", "#intro"),
        noteRef(0),
        image("image1.png", "A dot")
    ]);
    $d.blocks[] = listItem(1, 0, [text("bullet")]);
    $d.blocks[] = listItem(2, 1, [text("roman")]);
    $d.blocks[] = styledParagraph("quote", [text("Quote")]);
    $d.blocks[] = styledParagraph("code", [text("let x = 1;")]);
    $d.blocks[] = styledParagraph("term", [text("Term")]);
    $d.blocks[] = styledParagraph("definition", [text("Definition")]);
    $d.blocks[] = styledParagraph("rule", []);
    $d.blocks[] = pageBreak();
    def right as Block init paragraph([text("Right")]);
    $right.align = "right";
    $d.blocks[] = $right;
    def t as Block init textTable([["A", "B"], ["C", "D"], ["E", "F", "G"]], 1);
    $t.rows[0].cells[0].rowspan = 2;
    $t.rows[0].cells[1].colspan = 2;
    $d.blocks[] = $t;
    $d.blocks[] = paragraph([]);
    return $d;
}

func testRtfRoundTripKeepsTheModel() {
    def d as Document init rtfRoundTripDoc();
    def back as Document init readRtf(writeRtf($d));
    testing.assertEqual(len($back.blocks), len($d.blocks));
    for (def i in 0..len($d.blocks)) {
        testing.assertEqual($back.blocks[$i], $d.blocks[$i]);
    }
    testing.assertEqual($back.lists, $d.lists);
    testing.assertEqual($back.notes, $d.notes);
    testing.assertEqual($back.media, $d.media);
    testing.assertEqual($back.header, $d.header);
    testing.assertEqual($back.footer, $d.footer);
    testing.assertEqual($back.meta, $d.meta);
    testing.assertEqual($back.page, $d.page);
}

func testRtfRoundTripIsStable() {
    def once as bytes init writeRtf(rtfRoundTripDoc());
    testing.assertEqual(writeRtf(readRtf($once)), $once);
}

func testRtfRoundTripNestedTable() {
    def inner as Block init textTable([["x", "y"], ["z", "w"]], 0);
    def t as Block init textTable([["outer", "second"]], 0);
    $t.rows[0].cells[1].blocks = [paragraph([text("before")]), $inner, paragraph([text("after")])];
    def d as Document init newDocument();
    $d.blocks[] = $t;
    testing.assertEqual(readRtf(writeRtf($d)).blocks, $d.blocks);
}

func testRtfRoundTripFromMarkdown() {
    def d as Document init fromMarkdown("# Title\n\nSome *emphasis* and `code`.\n\n- one\n- two\n" +
        "\n| a | b |\n|---|---|\n| 1 | 2 |\n");
    def back as Document init readRtf(writeRtf($d));
    testing.assertEqual(plainText($back), plainText($d));
    testing.assertEqual($back.blocks[0].style, "heading");
}

func testRtfReadRefusesAUnicodeEscapeOutOfRange() {
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \\u65536?x\par}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \\u-32769?x\par}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \\u-9999999999 x\par}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 {\info{\title \\u70000?}}x\par}'], ERROR_KIND);
    testing.assertEqual(rtfParaTexts(rtfReadText('{\rtf1 \\u-32768?\\u65533?\par}')), ["耀�"]);
}

func testRtfReadDropsUnicodeNonCharacters() {
    # U+FFFF, U+FFFE and controls are not characters a document holds.
    def d as Document init rtfReadText('{\rtf1 a\\u-1?b\\u-2?c\\u7?d\\u65535?e\par}');
    testing.assertEqual(rtfParaTexts($d), ["abcde"]);
    checkDocument($d);
}

func testRtfReadRefusesANegativeUc() {
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \uc-5 \\u65 abc\par}'], ERROR_KIND);
}

func testRtfReadUcSkipsControlWordsAsCharacters() {
    # RTF 1.9.1, \uN: a control word or symbol counts as one skipped character.
    def d as Document init rtfReadText('{\rtf1 \uc3\\u233\"e9\par after\par}');
    testing.assertEqual(rtfParaTexts($d), ["éfter"]);
    def b as Document init rtfReadText('{\rtf1 \uc1\\u233\b x\par}');
    testing.assertEqual(rtfParaTexts($b), ["éx"]);
    testing.assertFalse($b.blocks[0].inlines[0].style.bold);
    # A group ends the skipping.
    testing.assertEqual(rtfParaTexts(rtfReadText('{\rtf1 {\uc5\\u233 }ab\par}')), ["éab"]);
}

func testRtfReadSurrogatePairs() {
    testing.assertEqual(rtfParaTexts(rtfReadText('{\rtf1 \uc0\\u-10179\\u-8704 x\par}')), ["😀x"]);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \uc1\\u-10179?ab\\u-8704?\par}'], ERROR_KIND);
    testing.assertThrowsArgs("rtfReadText", ['{\rtf1 \uc0\\u-10179{x}\\u-8704 \par}'], ERROR_KIND);
    def d as Document init rtfReadText('{\rtf1 {\info{\title \\u-10179?\\u-8704? ok}}x\par}');
    testing.assertEqual($d.meta.title, "😀 ok");
    testing.assertThrowsArgs(
        "rtfReadText",
        ['{\rtf1 {\info{\title \\u-10179?}}x\par}'],
        ERROR_KIND);
}

func testRtfReadNormalisesSizesThePageAndDates() {
    def d as Document init rtfReadText('{\rtf1 \paperw-5\paperh9999999999\margl-99 ' +
        '{\info{\creatim\yr2026\mo13\dy1}{\revtim\yr2026\mo2\dy3}}\fs999999999 x\par}');
    testing.assertEqual($d.blocks[0].inlines[0].style.size, 3276);
    testing.assertEqual($d.page.width, 12240);
    testing.assertEqual($d.page.height, MAX_PAGE_TWIPS);
    testing.assertEqual($d.page.marginLeft, 99);
    testing.assertEqual($d.meta.created, "");
    testing.assertEqual($d.meta.modified, "2026-02-03T00:00:00");
    def m as Document init rtfReadText('{\rtf1 \paperw1000\margl800\margr800 x\par}');
    testing.assertEqual([$m.page.marginLeft, $m.page.marginRight], [499, 499]);
    checkDocument($d);
    checkDocument($m);
}

func testRtfReadNoteInANoteBecomesText() {
    def d as Document init rtfReadText('{\rtf1 a{\footnote b{\footnote c}}\par}');
    testing.assertEqual(len($d.notes), 1);
    testing.assertEqual(inlinesText($d.notes[0].blocks[0].inlines), "bc");
    checkDocument($d);
}

func testRtfReadPictureSizeOutOfRange() {
    def hex as string init encoding.toText("hex", rtfTestPicture("png"));
    def d as Document init rtfReadText('{\rtf1 {\pict\pngblip\picwgoal999999999\pichgoal-5 ' +
        $hex + '}\par}');
    testing.assertEqual([$d.media[0].width, $d.media[0].height], [2, 1]);
    def big as Document init rtfReadText('{\rtf1 ' +
        '{\pict\pngblip\picwgoal9999999999\pichgoal30\picscalex9999999999 ' +
        $hex + '}\par}');
    testing.assertEqual([$big.media[0].width, $big.media[0].height], [2, 1]);
}

func testRtfReadDropsControlCharacters() {
    testing.assertEqual(rtfParaTexts(rtfReadText('{\rtf1 a' + "\u0001" + 'b\"02c\par}')), ["abc"]);
    testing.assertEqual(rtfHyperlink('HYPERLINK \l "a\"b"'), "#ab");
}

/** A body flow that has placed `MAX_BLOCKS` blocks, given one more. */
func rtfTestBlocksCap() {
    def f as list of RtfFlow init [rtfNewFlow()];
    $f[0].placed = MAX_BLOCKS;
    $f = rtfCountPlaced($f);
}

/** A document that has ended `MAX_CELLS` cells, given one more. */
func rtfTestCellsCap() {
    def f as list of RtfFlow init [rtfNewFlow()];
    $f[0].cells = MAX_CELLS;
    $f = rtfEndCell($f, 0, 1);
}

/** A document of `MAX_TEXT` characters, given one more. */
func rtfTestTextCap() {
    def f as list of RtfFlow init [rtfNewFlow()];
    $f[0].chars = MAX_TEXT;
    $f = rtfAddText($f, 0, "x", plain(), "", "");
}

/** A paragraph of `MAX_INLINES` inlines, given one more. */
func rtfTestInlinesCap() {
    def f as list of RtfFlow init [rtfNewFlow()];
    $f[0].inlines = lists.replicate([tab()], MAX_INLINES);
    $f = rtfAddInline($f, 0, tab());
}

func testRtfReadCountsAgainstTheCaps() {
    testing.assertThrows("rtfTestBlocksCap", "limit");
    testing.assertThrows("rtfTestCellsCap", "limit");
    testing.assertThrows("rtfTestTextCap", "limit");
    testing.assertThrows("rtfTestInlinesCap", "limit");
    # Every \par is a block, over the body and the notes alike.
    def f as list of RtfFlow init [rtfNewFlow()];
    $f = rtfEndPara($f, 0, rtfBaseState(), rtfTestInfo(), 0, true);
    testing.assertEqual($f[0].placed, 1);
}

/** An empty reading context. */
func rtfTestInfo() {
    return RtfInfo{
        cp: 1252,
        deff: 0,
        fonts: {},
        colors: [""],
        styles: {},
        listDefs: {},
        lsMap: {},
        codeFont: RTF_CODE_FONT
    };
}

func testRtfReadLimitsTokens() {
    def flood as string init '{\rtf1 ' + strings.replicate('\b', RTF_MAX_TOKENS + 1) + '}';
    testing.assertThrowsArgs("rtfReadText", [$flood], "limit");
}

func testRtfReadLimitsSpans() {
    # Row one has MAX_SPAN + 2 cells; row two's one cell spans all of them.
    def p as list of string init ['{\rtf1 \trowd'];
    for (def k in 1..MAX_SPAN + 3) {
        $p[] = '\cellx' + convert.toString($k * 10);
    }
    $p[] = '\pard\intbl ' + strings.replicate('x\cell ', MAX_SPAN + 2) + '\row ';
    $p[] = '\trowd\cellx' + convert.toString((MAX_SPAN + 2) * 10) + '\pard\intbl y\cell\row}';
    testing.assertThrowsArgs("rtfReadText", [strings.join($p, "")], "limit");
    # A cell merged with the MAX_SPAN cells below it.
    def v as string init '{\rtf1 \trowd\clvmgf\cellx100\pard\intbl a\cell\row ' +
        strings.replicate('\trowd\clvmrg\cellx100\pard\intbl\cell\row ', MAX_SPAN) + '}';
    testing.assertThrowsArgs("rtfReadText", [$v], "limit");
    def ok as string init '{\rtf1 \trowd\clvmgf\cellx100\pard\intbl a\cell\row ' +
        strings.replicate('\trowd\clvmrg\cellx100\pard\intbl\cell\row ', MAX_SPAN - 1) + '}';
    testing.assertEqual(rtfReadText($ok).blocks[0].rows[0].cells[0].rowspan, MAX_SPAN);
}

func testReadRtfCountsInlinesOverTheDocument() {
    def flows as list of RtfFlow init [rtfNewFlow(), rtfNewFlow()];
    $flows[0].runs = MAX_DOC_INLINES - 1;
    $flows = rtfAddInline($flows, 1, tab());
    testing.assertEqual(len($flows[1].inlines), 1);
    testing.assertThrowsArgs("rtfAddInline", [$flows, 0, tab()], "limit");
    $flows[1].pieces = ["x"];
    testing.assertThrowsArgs("rtfFlush", [$flows, 1], "limit");
}

func testReadRtfCapsARowDefinition() {
    def cells as string init strings.replicate('\cellx9', RTF_MAX_DEFS);
    testing.assertEqual(
        len(rtfReadText('{\rtf1\trowd' + $cells + '\intbl a\cell\row}').blocks[0].rows),
        1);
    testing.assertThrowsArgs(
        "rtfReadText",
        ['{\rtf1\trowd' + $cells + '\cellx9\intbl a\cell\row}'],
        "limit");
}

# A row keeps the part of the definition its cells use.
func testRtfEndRowKeepsTheDefsOfItsCells() {
    def flows as list of RtfFlow init [rtfNewFlow()];
    def defs as list of RtfCellDef init [];
    for (def i in 1..100) {
        $defs[] = RtfCellDef{right: $i, hmerge: 0, vmerge: 0};
    }
    $flows[0].defs = [$defs];
    $flows[0].headers = [false];
    $flows = rtfEndCell($flows, 0, 1);
    $flows = rtfEndCell($flows, 0, 1);
    $flows = rtfEndRow($flows, 0, 1);
    testing.assertEqual($flows[0].tables[0].rows[0].defs, $defs[..2]);
}

# Closing a table in a cell must not copy the rows read around it.
func nestedTables(rows as int) {
    def row as string init '\pard\intbl\itap2 x\nestcell{\*\nesttableprops\trowd\cellx500' +
        '\nestrow}\pard\intbl\cell\trowd\cellx1000\row' + "\n";
    return '{\rtf1\ansi ' + strings.replicate($row, $rows) + '}';
}

func testReadRtfNestedTablesAreLinear() {
    def small as string init nestedTables(250);
    def large as string init nestedTables(2000);
    def t0 as int init time.unixMilliseconds(time.now());
    testing.assertEqual(len(rtfReadText($small).blocks[0].rows), 250);
    def t1 as int init time.unixMilliseconds(time.now());
    def d as Document init rtfReadText($large);
    def t2 as int init time.unixMilliseconds(time.now());
    testing.assertEqual($d.blocks[0].rows[1999].cells[0].blocks[0].kind, "table");
    testing.assertTrue($t2 - $t1 < 14 * ($t1 - $t0) + 500);
}
