import XCTest
@testable import XMLUtilities

/// Unit tests for `XMLUtilities` search folding, phrases, language inheritance, and MathML:
/// - Shared WASI-safe `TEIRenderer` / `TEISearchNormalization` folding,
///   NFC canonicalization (Latin, Greek monotonic/polytonic capitals, Cyrillic),
///   ligature expansion, long `ſ`, apostrophe folding, and non-overlapping match counts.
/// - `TEIRenderer.searchablePageText(of:)` built on `TEIMarkup.document`
///   (`>` in quoted attributes, `<choice>` original readings, named + numeric entities,
///   spaced `break = "no"`, `</p>` vs `</pc>`, MathML tokens, header/facsimile exclusion).
/// - Unique `pageIndex` ordinals preserved separately from IIIF `serviceID`
///   when multiple `<pb>` elements share one IIIF image service.
/// - Nested `<phr>` expressions retain outer phrases, `occurrenceIndex`,
///   and collision-free `stableKey`.
/// - `TEIRenderer.documentLanguage(of:fallback:)` and `TEIRenderer.language(in:)`
///   inherit `<TEI xml:lang>`, honor explicit `xml:lang=""` reset, and ignore body
///   `<langUsage>`.
/// - `TEIMath.attributes` preserves root (`dir`, `displaystyle`, `mathcolor`,
///   `mathbackground`, `mathsize`, `xml:lang`) and descendant presentation attributes.
final class TEISearchPhrasesLangAndMathMLTests: XCTestCase {

  // MARK: - Unified Search Folding & Non-Overlapping Counts

  func testF03AndF16UnifiedSearchFoldingCoversNFCGreekCapitalsLigaturesAndLongS() {
    // NFC vs NFD Latin & ligature followed by combining acute mark.
    let nfcLatin = "Café \u{FB01}ne \u{017F}weet\u{2019}s"
    let nfdLatin = "Cafe\u{0301} fi\u{0301}ne sweet's"
    XCTAssertEqual(TEIRenderer.foldSearchText(nfcLatin), "café fine sweet's")
    XCTAssertEqual(TEIRenderer.foldSearchText("Cafe\u{0301} \u{FB01}\u{0301}ne \u{017F}weet\u{2019}s"), "café fíne sweet's")
    XCTAssertEqual(
      TEIRenderer.normalizeSearchUnits(Array(nfdLatin.utf16)),
      Array("café fíne sweet's".utf16))
    XCTAssertEqual(TEIRenderer.foldSearchText("CA\u{0046}E\u{0301}"), "café")

    // Reordered combining marks canonicalize identically (CCC 220 dot-below before CCC 230 acute).
    XCTAssertEqual(
      TEIRenderer.foldSearchText("e\u{0301}\u{0323}"),
      TEIRenderer.foldSearchText("e\u{0323}\u{0301}"))

    // Accented Greek monotonic & polytonic capitals, dialytika, oxia, and NFD forms.
    XCTAssertEqual(TEIRenderer.fold(0x0386), 0x03AC)  // Ά -> ά
    XCTAssertEqual(TEIRenderer.fold(0x0388), 0x03AD)  // Έ -> έ
    XCTAssertEqual(TEIRenderer.fold(0x0389), 0x03AE)  // Ή -> ή
    XCTAssertEqual(TEIRenderer.fold(0x038A), 0x03AF)  // Ί -> ί
    XCTAssertEqual(TEIRenderer.fold(0x038C), 0x03CC)  // Ό -> ό
    XCTAssertEqual(TEIRenderer.fold(0x038E), 0x03CD)  // Ύ -> ύ
    XCTAssertEqual(TEIRenderer.fold(0x038F), 0x03CE)  // Ώ -> ώ
    XCTAssertEqual(TEIRenderer.fold(0x03AA), 0x03CA)  // Ϊ -> ϊ
    XCTAssertEqual(TEIRenderer.fold(0x03AB), 0x03CB)  // Ϋ -> ϋ
    XCTAssertEqual(TEIRenderer.foldSearchText("ΆΕΉΊΌΎΏ"), "άεήίόύώ")
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{0391}\u{0301}\u{0395}\u{0301}"), "άέ")
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{03B9}\u{0308}\u{0301}"), "\u{0390}")  // ΐ
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{1F08}"), "\u{1F00}")  // Ἀ -> ἀ
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{1FBB}"), "\u{03AC}")  // Ά (oxia) -> ά (tonos)

    // Cyrillic NFD & precomposed equivalence.
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{0415}\u{0308}"), "\u{0451}")  // Е + ̈ -> ё
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{0401}"), "\u{0451}")  // Ё -> ё
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{0418}\u{0306}"), "\u{0439}")  // И + ̆ -> й
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{0419}"), "\u{0439}")  // Й -> й

    // Ligature copy round-trip with `TEISearchNormalization`.
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{FB01}ne"), TEISearchNormalization.foldSearchText("fine"))
    XCTAssertEqual(TEIRenderer.foldSearchText("\u{FB00} \u{FB02} \u{FB03} \u{FB04} \u{FB05} \u{FB06}"), "ff fl ffi ffl st st")
  }

  func testF16CountNonOverlappingMatchesCountsConsistently() {
    let aaa = TEIRenderer.normalizeSearchUnits(Array("aaaa".utf16))
    let aa = TEIRenderer.normalizeSearchUnits(Array("aa".utf16))
    XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: aa, inFolded: aaa), 2)

    let five = TEIRenderer.normalizeSearchUnits(Array("aaaaa".utf16))
    XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: aa, inFolded: five), 2)

    let hay = TEIRenderer.normalizeSearchUnits(Array("Άνθρωπος \u{0391}\u{0301}νθρωπος".utf16))
    let needle = TEIRenderer.normalizeSearchUnits(Array("άνθρωπος".utf16))
    XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: needle, inFolded: hay), 2)

    XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: [], inFolded: hay), 0)
    XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: hay + [0x61], inFolded: hay), 0)
  }

  // MARK: - Tokenizer-Backed searchablePageText(of:)

  func testF15SearchablePageTextHandlesAttributesChoiceEntitiesBreaksAndPC() {
    let fragment = #"""
      <teiHeader><title>Ignored Header</title></teiHeader>
      <facsimile><surface><desc>Ignored Surface</desc></surface></facsimile>
      <p><note resp="a>b">Quoted</note> <choice><orig>colour</orig><reg>color</reg></choice>
      <choice><abbr>Dr.</abbr><expan>Doctor</expan></choice>
      <w>caf&#x00E9;</w> &#233; &amp; &lt;ok&gt;
      <w>hel</w><pc>,</pc> <w>auto</w>-<lb break = "no"/><w>matic</w>
      <w>co</w>&#x00AD;<lb break = 'no'/><w>op</w></p>
      <p><w>&#xFB01;ne</w> <formula><math xmlns="http://www.w3.org/1998/Math/MathML"><mrow><mi>x</mi><mo>+</mo><mn>1</mn><annotation encoding="application/x-tex">x+1</annotation></mrow></math></formula></p>
      """#
    let text = TEIRenderer.searchablePageText(of: fragment)
    XCTAssertFalse(text.contains("Ignored Header"), text)
    XCTAssertFalse(text.contains("Ignored Surface"), text)
    XCTAssertTrue(text.contains("Quoted colour Dr. café é & <ok> hel, automatic coop"), text)
    XCTAssertFalse(text.contains("hel ,"), "</pc> must not insert a space before punctuation: \(text)")
    XCTAssertFalse(text.contains("color"), "Regularized <reg> reading must not leak: \(text)")
    XCTAssertFalse(text.contains("Doctor"), "Expanded <expan> reading must not leak: \(text)")
    XCTAssertTrue(text.contains("fine x + 1"), text)
  }

  // MARK: - Distinct Page Ordinals Sharing One IIIF Service

  func testF19PagesSharingOneIIIFServiceRetainDistinctOrdinals() {
    let service = "https://example.org/iiif/opening1"
    let xml = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <text><body>
          <pb n="1r" facs="\#(service)/0,0,500,800/full/0/default.jpg"/>
          <p>First region</p>
          <pb n="1v" facs="\#(service)/500,0,500,800/full/0/default.jpg"/>
          <p>Second region</p>
        </body></text>
      </TEI>
      """#
    let pages = TEIRenderer.pages(in: xml)
    XCTAssertEqual(pages.count, 2)
    XCTAssertEqual(pages[0].pageIndex, 0)
    XCTAssertEqual(pages[1].pageIndex, 1)
    XCTAssertEqual(pages[0].serviceID, service)
    XCTAssertEqual(pages[1].serviceID, service)
    XCTAssertNotEqual(pages[0].pageIndex, pages[1].pageIndex)
  }

  // MARK: - Nested Phrases Retain Outer Phrase & Stable Key

  func testF29NestedPhrasesPreserveOuterExpressionAndAssignStableKeys() {
    let page = TEIPage(
      label: "", facsimileURL: "", lines: [],
      markup: #"""
        <p xml:lang="eng">
          <phr lemma="A B C"><phr lemma="A B"><w>A</w> <w>B</w></phr> <w>C</w></phr>
          <phr xml:id="phr-explicit" lemma="D"><w>D</w></phr>
          <phr lemma="same"><phr lemma="same-inner"><w>E</w> <w>F</w></phr></phr>
        </p>
        """#)
    let phrases = TEIRenderer.phrases(of: page)
    XCTAssertEqual(phrases.count, 5)
    XCTAssertEqual(phrases.map(\.lemma), ["A B C", "A B", "D", "same", "same-inner"])
    XCTAssertEqual(phrases[0].stableKey, "1:1-1:3#0")
    XCTAssertEqual(phrases[1].stableKey, "1:1-1:2#0")
    XCTAssertEqual(phrases[2].stableKey, "phr-explicit")
    XCTAssertEqual(phrases[3].occurrenceIndex, 0)
    XCTAssertEqual(phrases[4].occurrenceIndex, 1)
    XCTAssertEqual(phrases[3].stableKey, "1:5-1:6#0")
    XCTAssertEqual(phrases[4].stableKey, "1:5-1:6#1")
    XCTAssertEqual(Set(phrases.map(\.stableKey)).count, 5)
  }

  // MARK: - Root xml:lang Inheritance, Explicit Reset & Header-Only langUsage

  func testF58DocumentLanguageInheritsRootResetsExplicitlyAndIgnoresBodyLangUsage() {
    let rootInherited = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0" xml:lang="he">
        <text><body><p>שלום</p></body></text>
      </TEI>
      """#
    XCTAssertEqual(TEIRenderer.language(in: rootInherited), "he")
    XCTAssertEqual(TEIRenderer.documentLanguage(of: rootInherited, fallback: "en"), "he")

    let explicitReset = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0" xml:lang="he">
        <teiHeader><profileDesc><langUsage><language ident="ar"/></langUsage></profileDesc></teiHeader>
        <text xml:lang=""><body><p>neutral</p></body></text>
      </TEI>
      """#
    XCTAssertNil(TEIRenderer.language(in: explicitReset))
    XCTAssertEqual(TEIRenderer.documentLanguage(of: explicitReset, fallback: "en"), "en")

    let bodyLangUsageIgnored = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><profileDesc/></teiHeader>
        <text><body><langUsage><language ident="fra"/></langUsage></body></text>
      </TEI>
      """#
    XCTAssertNil(TEIRenderer.language(in: bodyLangUsageIgnored))
    XCTAssertEqual(TEIRenderer.documentLanguage(of: bodyLangUsageIgnored, fallback: "eng"), "eng")
  }

  // MARK: - MathML Root & Descendant Presentation Attributes

  func testF87MathMLPreservesRootAndDescendantPresentationAttributes() throws {
    let xml = #"""
      <p><formula notation="mathml">
        <math xmlns="http://www.w3.org/1998/Math/MathML" display="block" dir="rtl" displaystyle="false" mathcolor="#112233" mathbackground="#fefefe" mathsize="1.2em" xml:lang="ara">
          <mi mathcolor="#0055aa" mathsize="0.9em" xml:lang="lat">x</mi>
        </math>
      </formula></p>
      """#
    let lines = TEIRenderer.lines(in: xml)
    guard case .math(let formula) = try XCTUnwrap(lines.first?.runs.first).kind else {
      return XCTFail("Expected .math run")
    }
    XCTAssertTrue(formula.display)
    XCTAssertEqual(formula.attributes["dir"], "rtl")
    XCTAssertEqual(formula.attributes["displaystyle"], "false")
    XCTAssertEqual(formula.attributes["mathcolor"], "#112233")
    XCTAssertEqual(formula.attributes["mathbackground"], "#fefefe")
    XCTAssertEqual(formula.attributes["mathsize"], "1.2em")
    XCTAssertEqual(formula.attributes["xml:lang"], "ara")
    XCTAssertNil(formula.attributes["display"])

    XCTAssertTrue(formula.markup.contains(#"dir="rtl""#), formula.markup)
    XCTAssertTrue(formula.markup.contains(#"displaystyle="false""#), formula.markup)
    XCTAssertTrue(formula.markup.contains(##"mathcolor="#112233""##), formula.markup)
    XCTAssertTrue(formula.markup.contains(#"xml:lang="ara""#), formula.markup)

    let roundTripped = try XCTUnwrap(TEIRenderer.math(markup: formula.markup))
    XCTAssertEqual(roundTripped, formula)
  }

  func testFormulaPreservesInlineRenditionAndMfencedHandlesMultiByteChildren() throws {
    let xml = #"""
      <p><formula notation="mathml" rend="color(red)" style="font-size:1.2em;margin-inline-start:2em">
        <math xmlns="http://www.w3.org/1998/Math/MathML">
          <mfenced open="[" close="]" separators=",;">
            <mi>a&#x0301;</mi>
            <mi>β</mi>
            <mi>γ</mi>
          </mfenced>
        </math>
      </formula></p>
      """#
    let lines = TEIRenderer.lines(in: xml)
    let run = try XCTUnwrap(lines.first?.runs.first)
    let rendTokens = Set(run.rend.split(separator: " ").map(String.init))
    XCTAssertTrue(rendTokens.contains("color(red)"))
    XCTAssertTrue(rendTokens.contains("css:font-size=1.2em"))
    XCTAssertFalse(run.rend.contains("margin-inline-start"))
    XCTAssertEqual(run.text, "[a\u{0301},β;γ]")

    // Astral 4-byte UTF-8 scalars round-trip cleanly through search folding.
    XCTAssertEqual(TEIRenderer.foldSearchText("  𝕳  𝔽  "), "𝕳 𝔽")
  }

  func testSharedIIIFServiceRegionsTargetQuotesHighlightsAndWordsIndependently() throws {
    let service = "https://iiif.example/opening1"
    let region1 = "\(service)/0,0,500,800/full/0/default.jpg"
    let region2 = "\(service)/500,0,500,800/full/0/default.jpg"

    func verify(padding: String, label: String) throws {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
        <pb n="1v" facs="\(region1)"/><p><s><w>alpha</w> <w>first</w></s></p>\
        <pb n="2r" facs="\(region2)"/><p><s><w>beta</w> <w>second</w></s></p>\(padding)\
        </body></text></TEI>
        """
      let pages = TEIRenderer.pages(in: xml, marksWords: true)
      XCTAssertEqual(pages.count, 2, label)
      XCTAssertEqual(pages[0].pageIndex, 0, label)
      XCTAssertEqual(pages[1].pageIndex, 1, label)

      let region2Word = TEIWordPosition(line: 1, word: 2, surface: "second")
      let marks = try XCTUnwrap(
        TEIRenderer.quote(in: pages, frameID: service, start: region2Word, end: region2Word, pageIndex: 1),
        label)
      let keyedMarks = try XCTUnwrap(
        TEIRenderer.quoteHighlights(in: pages, page: pages[1].pageKey, start: region2Word, end: region2Word),
        label)
      XCTAssertNil(keyedMarks[pages[0].pageKey], label)
      XCTAssertNotNil(keyedMarks[pages[1].pageKey], label)

      // Exact region URL also targets region 2 directly without an explicit pageIndex.
      XCTAssertEqual(
        TEIRenderer.quote(in: pages, frameID: region2, start: region2Word, end: region2Word),
        marks, label)

      // Highlights must apply ONLY to region 2 and never bleed onto region 1.
      for highlighted in [
        TEIRenderer.pages(in: xml, highlights: marks, marksWords: true),
        TEIRenderer.pages(in: xml, pageHighlights: keyedMarks, marksWords: true),
      ] {
        XCTAssertTrue(
          highlighted[0].lines.flatMap(\.runs).allSatisfy { $0.highlight == nil },
          "Region 1 must receive no highlights (\(label))")
        let region2Titles = highlighted[1].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text)
        XCTAssertEqual(region2Titles, ["second"], label)
      }

      // quoteWords returns ONLY region 2's words, never region 1's.
      let words = TEIRenderer.quoteWords(
        in: pages, frameID: service, start: region2Word, end: region2Word, pageIndex: 1)
      XCTAssertEqual(words.map(\.word.surface), ["beta", "second"], label)
      XCTAssertEqual(words.map(\.isTitle), [false, true], label)

      let keyedWords = TEIRenderer.quoteWords(
        in: pages, page: pages[1].pageKey, start: region2Word, end: region2Word)
      XCTAssertEqual(keyedWords.map(\.page), [pages[1].pageKey, pages[1].pageKey], label)
      XCTAssertEqual(keyedWords.map(\.word.surface), ["beta", "second"], label)
    }

    // Exercise both uncached (< 256 KiB) and PageIndex-cached (>= 256 KiB) paths.
    try verify(padding: "", label: "uncached")
    let commentPadding = "<!--" + String(repeating: "x", count: TEIRenderer.PageIndex.threshold + 1024) + "-->"
    try verify(padding: commentPadding, label: "cached")
  }
}
