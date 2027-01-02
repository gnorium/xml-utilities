import XCTest
import XMLUtilities

/// Regression tests for cross-page broken-word quotes, context inheritance, and TEI parallel assembly in XMLUtilities.
final class TEICrossPageQuoteAndContextTests: XCTestCase {

  // MARK: - Broken-word quote round-trip across pages

  func testBrokenWordQuoteRoundTripAcrossPagesHighlightsEveryParticipatingPage() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/a/full/100,/0/default.jpg"/>\
      <p><s part="I">Before <w xml:id="w1" part="I">com</w></s></p>\
      <pb n="2" facs="https://example.org/iiif/b/full/100,/0/default.jpg"/>\
      <p><s part="F"><w part="F">puter</w> after.</s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let spansOnPage = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0]))
    let spansInDoc = try XCTUnwrap(
      TEIRenderer.quoteSpans(of: ["w1"], in: pages, frameID: "https://example.org/iiif/a"))
    XCTAssertEqual(spansOnPage.count, 1)
    XCTAssertEqual(spansOnPage[0].start, spansOnPage[0].end)
    XCTAssertEqual(spansOnPage[0].start.surface, "computer")
    XCTAssertEqual(spansInDoc[0].start, spansOnPage[0].start)

    let highlights = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/a", spans: spansOnPage))
    let pageATitles = try XCTUnwrap(highlights["https://example.org/iiif/a"]).filter { $0.kind == .title }
    let pageBTitles = try XCTUnwrap(highlights["https://example.org/iiif/b"]).filter { $0.kind == .title }
    XCTAssertEqual(pageATitles.map(\.range), [7..<10])
    XCTAssertEqual(pageBTitles.map(\.range), [0..<5])

    let rendered = TEIRenderer.pages(in: xml, highlights: highlights)
    let titledA = rendered[0].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text).joined()
    let titledB = rendered[1].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text).joined()
    XCTAssertEqual(titledA, "com")
    XCTAssertEqual(titledB, "puter")
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(
        in: pages, frameID: "https://example.org/iiif/a",
        start: spansOnPage[0].start, end: spansOnPage[0].end),
      "Before after.")

    // Existing surface verification still rejects a stale surface.
    let stale = TEIWordPosition(line: 1, word: 2, surface: "com")
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/a", start: stale, end: stale))

    // Manually constructed pages without DocumentContext also resolve via `quoteSpans(of:in:frameID:)`.
    let manualPages = [
      TEIPage(
        label: "1", facsimileURL: "https://example.org/iiif/a/full/100,/0/default.jpg", lines: [],
        markup: #"<p><s part="I">Before <w xml:id="w1" part="I">com</w></s></p>"#),
      TEIPage(
        label: "2", facsimileURL: "https://example.org/iiif/b/full/100,/0/default.jpg", lines: [],
        markup: #"<p><s part="F"><w part="F">puter</w> after.</s></p>"#),
    ]
    let manualSpans = try XCTUnwrap(
      TEIRenderer.quoteSpans(of: ["w1"], in: manualPages, frameID: "https://example.org/iiif/a"))
    XCTAssertEqual(manualSpans[0].start.surface, "computer")
    let manualMarks = try XCTUnwrap(
      TEIRenderer.quote(in: manualPages, frameID: "https://example.org/iiif/a", spans: manualSpans))
    XCTAssertEqual(manualMarks["https://example.org/iiif/a"]?.filter { $0.kind == .title }.map(\.range), [7..<10])
    XCTAssertEqual(manualMarks["https://example.org/iiif/b"]?.filter { $0.kind == .title }.map(\.range), [0..<5])
  }

  func testThreePageBrokenWordResolvesAndHighlightsAllThreePages() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/><p><w xml:id="w1" part="I">un</w></p>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/><p><w part="M">der</w></p>\
      <pb n="3" facs="https://example.org/iiif/p3/full/100,/0/default.jpg"/><p><w part="F">stand</w> <w>now</w></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0]))
    XCTAssertEqual(spans[0].start.surface, "understand")
    let marks = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/p1", spans: spans))
    XCTAssertEqual(marks["https://example.org/iiif/p1"]?.filter { $0.kind == .title }.map(\.range), [0..<2])
    XCTAssertEqual(marks["https://example.org/iiif/p2"]?.filter { $0.kind == .title }.map(\.range), [0..<3])
    XCTAssertEqual(marks["https://example.org/iiif/p3"]?.filter { $0.kind == .title }.map(\.range), [0..<5])
  }

  // MARK: - Intervening notes keep independent broken-word state

  func testInterveningNotesKeepIndependentBrokenWordState() {
    let splitInNote = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/n1/full/100,/0/default.jpg"/>\
      <p><w part="I">ser</w><note><w part="I">no</w><w part="F">te</w></note><lb break="no"/><w part="F">uants</w></p>\
      </body></text></TEI>
      """
    let words1 = TEIRenderer.words(of: TEIRenderer.pages(in: splitInNote)[0])
    XCTAssertEqual(words1.map(\.surface), ["seruants", "note"])

    let orphanInNote = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/n2/full/100,/0/default.jpg"/>\
      <p><w part="I">ser</w><note><w part="F">orphan</w></note><lb break="no"/><w part="F">uants</w></p>\
      </body></text></TEI>
      """
    let words2 = TEIRenderer.words(of: TEIRenderer.pages(in: orphanInNote)[0])
    XCTAssertEqual(words2.map(\.surface), ["seruants", "orphan"])

    let nestedNotes = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/n3/full/100,/0/default.jpg"/>\
      <p><w part="I">ab</w><note><w part="I">cd</w><note><w part="I">ef</w><w part="F">gh</w></note><w part="F">ij</w></note><w part="F">kl</w></p>\
      </body></text></TEI>
      """
    let words3 = TEIRenderer.words(of: TEIRenderer.pages(in: nestedNotes)[0])
    XCTAssertEqual(words3.map(\.surface), ["abkl", "cdij", "efgh"])
  }

  // MARK: - Broken-word highlights & containment exclude intervening text

  func testBrokenWordHighlightsAndContainmentExcludeInterveningNote() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/s1/full/100,/0/default.jpg"/>\
      <p><s><w xml:id="w0">The</w> <w xml:id="w1" part="I">ser</w>\
      <note><w xml:id="n1"><m xml:id="m1">gloss</m></w></note>\
      <lb break="no"/><w part="F">uants</w></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)

    // Single broken-word highlight uses actual component ranges, excluding "gloss".
    let w1Spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0]))
    let w1Marks = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/s1", spans: w1Spans))
    let titleRanges = try XCTUnwrap(w1Marks["https://example.org/iiif/s1"]).filter { $0.kind == .title }.map(\.range)
    XCTAssertEqual(titleRanges.count, 2)

    let rendered = TEIRenderer.pages(in: xml, highlights: w1Marks)
    let titledRuns = rendered[0].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text)
    XCTAssertEqual(titledRuns, ["ser", "uants"])
    XCTAssertFalse(titledRuns.contains("gloss"))

    // quoteWords classification checks component ranges, excluding inline <note> text.
    let qWordsForW1 = TEIRenderer.quoteWords(
      in: pages, frameID: "https://example.org/iiif/s1", start: w1Spans[0].start, end: w1Spans[0].end)
    XCTAssertEqual(qWordsForW1.filter(\.isTitle).map(\.word.surface), ["seruants"])
    XCTAssertFalse(qWordsForW1.contains { $0.word.surface == "gloss" })

    // Selecting "gloss" inside <note> excludes surrounding body word "seruants".
    let n1Spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["n1"], on: pages[0]))
    let qWordsForN1 = TEIRenderer.quoteWords(
      in: pages, frameID: "https://example.org/iiif/s1", start: n1Spans[0].start, end: n1Spans[0].end)
    XCTAssertEqual(qWordsForN1.filter(\.isTitle).map(\.word.surface), ["gloss"])
    XCTAssertFalse(qWordsForN1.contains { $0.word.surface == "seruants" })

    // Morpheme containment checks individual components: m1 belongs to n1, not w1.
    let m1Spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["m1"], on: pages[0]))
    XCTAssertEqual(m1Spans[0].start.surface, "gloss")
    let bogusMorphemeOnW1 = TEIWordPosition(
      line: w1Spans[0].start.line, word: w1Spans[0].start.word, surface: "seruants", morphemeID: "m1")
    XCTAssertNil(
      TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/s1", start: bogusMorphemeOnW1, end: bogusMorphemeOnW1))

    // Multi-word selection from "The" through "seruants" keeps the space between
    // "The" and "ser" while excluding the intervening note "gloss".
    let w0Spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w0"], on: pages[0]))
    let multiMarks = try XCTUnwrap(
      TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/s1", start: w0Spans[0].start, end: w1Spans[0].end))
    let multiRendered = TEIRenderer.pages(in: xml, highlights: multiMarks)
    let multiTitled = multiRendered[0].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text)
    XCTAssertEqual(multiTitled.joined(), "The seruants")
    XCTAssertFalse(multiTitled.contains("gloss"))
  }

  // MARK: - Continuation detection and exclusion parity

  func testContinuationOwnershipParityAcrossHeaderAndLeadingPunctuation() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/c1/full/100,/0/default.jpg"/>\
      <p><s part="I">Before <w xml:id="w1" part="I">king</w></s></p>\
      <pb n="2" facs="https://example.org/iiif/c2/full/100,/0/default.jpg"/>\
      <fw type="header"><w>HAMLET</w></fw>\
      <p><s part="F"><pc>“</pc><w part="F">dom</w> <w>here</w><pc>.</pc></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)

    // Continuation fragment "dom" is owned by page 1's word and never numbered independently on page 2.
    XCTAssertEqual(TEIRenderer.words(of: pages[1]).map(\.surface), ["HAMLET", "“", "here", "."])

    let spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0]))
    XCTAssertEqual(spans[0].start.surface, "kingdom")

    let highlights = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/c1", spans: spans))
    let rendered = TEIRenderer.pages(in: xml, highlights: highlights)
    XCTAssertEqual(rendered[0].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text).joined(), "king")
    XCTAssertEqual(rendered[1].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text).joined(), "dom")

    // Surrounding sentence excludes both "king" and "dom" despite the leading <fw> header and <pc>.
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(
        in: pages, frameID: "https://example.org/iiif/c1", start: spans[0].start, end: spans[0].end),
      "Before “ here.")
  }

  // MARK: - Root-tag discovery: PIs, comments, and qualified <tei:pb>

  func testProcessingInstructionsAndQualifiedTEIPageBreaksAgreeAcrossAPIs() throws {
    let xml = """
      <?xml version="1.0" encoding="UTF-8"?>\
      <!-- <TEI xml:lang="wrong"><text xml:lang="wrong"><pb facs="comment-fake"/></text></TEI> -->\
      <?pi <tei:pb facs="pi-fake/full/max/0/default.jpg"/> ?>\
      <tei:TEI xmlns:tei="http://www.tei-c.org/ns/1.0" xmlns:x="http://example.org/other">\
      <tei:text xml:lang="eng"><tei:body>\
      <?editor <pb facs="pi-in-body/full/max/0/default.jpg"/> ?>\
      <tei:pb n="1r" facs="https://example.org/iiif/a/full/max/0/default.jpg"/>\
      <tei:p>One <x:pb facs="https://example.org/iiif/foreign/full/max/0/default.jpg"/>word.</tei:p>\
      <tei:pb n="1v" facs="https://example.org/iiif/b/full/max/0/default.jpg"/>\
      <tei:p>Two.</tei:p>\
      </tei:body></tei:text></tei:TEI>
      """
    let expectedFacs = [
      "https://example.org/iiif/a/full/max/0/default.jpg",
      "https://example.org/iiif/b/full/max/0/default.jpg",
    ]
    let pages = TEIRenderer.pages(in: xml)
    XCTAssertEqual(pages.map(\.facsimileURL), expectedFacs)
    XCTAssertEqual(pages.map(\.label), ["1 recto", "1 verso"])
    XCTAssertEqual(TEIRenderer.pageFrames(in: xml), expectedFacs)
    XCTAssertEqual(TEIRenderer.pageRanges(in: xml).count, 2)
    XCTAssertEqual(TEIRenderer.language(in: xml), "eng")

    let parallel = TEIParallel(source: xml)
    XCTAssertEqual(parallel.pages.map(\.facsimileURL), expectedFacs)

    let docs = TEIRenderer.pageDocuments(in: xml)
    XCTAssertEqual(docs.map(\.facsimileURL), expectedFacs)
    XCTAssertTrue(docs[0].xml.hasPrefix(#"<tei:TEI xmlns:tei="http://www.tei-c.org/ns/1.0""#))
    XCTAssertTrue(docs[0].xml.hasSuffix("</tei:text></tei:TEI>"))

    let excerpt = try XCTUnwrap(TEIRenderer.excerpt(of: xml, around: "https://example.org/iiif/a", radius: 0))
    XCTAssertEqual(TEIRenderer.pages(in: excerpt).map(\.facsimileURL), [expectedFacs[0]])
    XCTAssertTrue(excerpt.hasSuffix("</tei:text></tei:TEI>"))

    let replaced = try XCTUnwrap(TEIRenderer.replacingPage(1, with: "<tei:p>Replaced.</tei:p>", in: xml))
    XCTAssertEqual(TEIRenderer.pages(in: replaced).map(\.facsimileURL), expectedFacs)
    XCTAssertEqual(TEIRenderer.pages(in: replaced)[1].lines.map(\.text), ["Replaced."])

    let side = TEIRenderer.openingSideBreak(of: #"<tei:pb n="2r"/><tei:p>Hi</tei:p>"#)
    XCTAssertEqual(side.tag, #"<tei:pb n="2r"/>"#)
    XCTAssertEqual(side.rest, "<tei:p>Hi</tei:p>")
    let foreignSide = TEIRenderer.openingSideBreak(
      of: #"<x:pb xmlns:x="http://example.org/other" n="2r"/><p>Hi</p>"#)
    XCTAssertNil(foreignSide.tag)
  }

  // MARK: - Inherited xml:lang and xml:space context on page rendering

  func testInheritedXMLLangAndSpaceContextPreservedWithoutShiftingEditOffsets() throws {
    let xml = """
      <text xml:lang="eng">
        <body>
          <p xml:space="preserve"><pb n="1" facs="https://example.org/iiif/a/full/max/0/default.jpg"/><w>a</w>  <w>b</w></p>
          <p><w>c</w>  <w>d</w></p>
        </body>
      </text>
      """
    let pages = TEIRenderer.pages(in: xml)
    XCTAssertEqual(pages.count, 1)
    let page = pages[0]
    XCTAssertEqual(page.lines.map(\.text), ["a  b", "c d"])
    XCTAssertTrue(page.lines[0].runs.allSatisfy(\.preserved))
    XCTAssertFalse(page.lines[1].runs.contains(where: \.preserved))

    let words = TEIRenderer.words(of: page)
    XCTAssertEqual(words.map(\.surface), ["a", "b", "c", "d"])
    XCTAssertEqual(words.map(\.language), ["eng", "eng", "eng", "eng"])

    // Synthetic ancestors must not pollute word glosses.
    let encoding = try XCTUnwrap(TEIRenderer.encoding(of: page, at: words[2].place))
    XCTAssertEqual(encoding.map(\.element), ["p", "w"])

    // Source ranges stay anchored to the exact original XML for editing.
    let ranges = TEIRenderer.pageRanges(in: xml)
    XCTAssertEqual(ranges.count, 1)
    XCTAssertEqual(String(xml[ranges[0]]).trimmingCharacters(in: .whitespacesAndNewlines), page.markup)

    // Scoped xml:lang override terminates when its ancestor closes on the page.
    let scopedLangXML = """
      <TEI><text xml:lang="eng"><body>\
      <div xml:lang="fra"><pb facs="https://example.org/iiif/a/full/max/0/default.jpg"/><p><w>bonjour</w></p></div>\
      <div><p><phr lemma="hello"><w>hello</w></phr></p></div>\
      </body></text></TEI>
      """
    let scopedPage = try XCTUnwrap(TEIRenderer.pages(in: scopedLangXML).first)
    XCTAssertEqual(TEIRenderer.words(of: scopedPage).map(\.language), ["fra", "eng"])
    XCTAssertEqual(TEIRenderer.phrases(of: scopedPage).first?.language, "eng")
  }

  // MARK: - Quote-aware facs extraction when folding <pb>

  func testLayingPageCopiesRealFacsAttributeIgnoringQuotedFacsInOtherAttributes() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="proof facs='wrong'" facs="https://example.org/iiif/right/full/max/0/default.jpg"/>\
      <p>Old.</p>\
      </body></text></TEI>
      """
    let laid = try XCTUnwrap(
      TEIRenderer.layingPage(0, with: #"<pb n="1r"/><p>New.</p>"#, in: xml))
    XCTAssertFalse(laid.contains("facs='wrong'"))
    XCTAssertTrue(laid.contains(#"<pb n="1r" facs="https://example.org/iiif/right/full/max/0/default.jpg"/>"#))
    XCTAssertEqual(
      TEIRenderer.pages(in: laid).first?.facsimileURL,
      "https://example.org/iiif/right/full/max/0/default.jpg")
  }

  // MARK: - TEIParallel placeholder boundaries, pageIndex validation, and ID reservation

  func testTEIParallelRejectsCombiningMarkOnPlaceholderBoundaryAndOutOfBoundsPageIndex() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/max/0/default.jpg"/>\
      <p>Hello <hi rend="italic">world</hi>.</p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    let segments = parallel.pages[0].segments
    XCTAssertEqual(segments.count, 1)
    XCTAssertEqual(segments[0].placeholders, 2)

    // Combining acute mark immediately after `⟧` splits a grapheme cluster.
    let bad = "Bonjour ⟦1⟧\u{0301}monde⟦2⟧."
    XCTAssertEqual(TEIParallel.placeholders(in: bad), [-1, 2])
    XCTAssertFalse(TEIParallel.violations(of: ["s1": bad], for: segments).isEmpty)
    XCTAssertThrowsError(try parallel.translatedPage(0, texts: ["s1": bad])) { error in
      XCTAssertTrue(error is TEIParallel.Broken)
    }

    // Combining mark on ordinary text before a placeholder remains valid.
    let good = "Cafe\u{0301} ⟦1⟧monde⟦2⟧."
    XCTAssertEqual(TEIParallel.placeholders(in: good), [1, 2])
    XCTAssertEqual(TEIParallel.violations(of: ["s1": good], for: segments), [])
    let translated = try parallel.translatedPage(0, texts: ["s1": good])
    XCTAssertTrue(translated.contains("Cafe\u{0301} "))
    XCTAssertFalse(translated.contains("⟦"))

    // Out-of-bounds page indexes throw typed errors instead of trapping.
    for invalid in [-1, 1, 99] {
      XCTAssertThrowsError(try parallel.translatedPage(invalid, texts: [:])) { error in
        XCTAssertTrue(error is TEIParallel.Broken)
      }
      XCTAssertThrowsError(try parallel.rawPage(at: invalid)) { error in
        XCTAssertTrue(error is TEIParallel.Broken)
      }
      XCTAssertEqual(parallel.rawPage(invalid), "")
    }
  }

  func testTEIParallelRoundTripsCombiningMarksAcrossInlineTagBoundaries() throws {
    let cases: [(markup: String, expectedText: String, newlyBroken: String)] = [
      // Devanagari matra U+093F after </hi> and immediately after <hi>
      ("<p><hi>क</hi>\u{093F}</p>", "क\u{093F}", "⟦1⟧\u{093F}क⟦2⟧\u{093F}"),
      ("<p>क<hi>\u{093F}</hi></p>", "क\u{093F}", "क⟦1⟧\u{093F}⟦2⟧\u{093F}"),
      // Arabic combining marks crossing inline tag boundary
      ("<p><hi>ك</hi>\u{064E}</p>", "ك\u{064E}", "⟦1⟧\u{064E}ك⟦2⟧\u{064E}"),
      ("<p><hi>ب</hi>\u{0651}\u{064E}</p>", "ب\u{0651}\u{064E}", "⟦1⟧\u{064E}ب⟦2⟧\u{0651}\u{064E}"),
      // Decomposed Latin combining acute crossing inline tag boundary
      ("<p><hi>e</hi>\u{0301}</p>", "e\u{0301}", "⟦1⟧\u{0301}e⟦2⟧\u{0301}"),
      ("<p>e<hi>\u{0301}</hi></p>", "e\u{0301}", "e⟦1⟧\u{0301}⟦2⟧\u{0301}"),
    ]

    let resp = TEIParallel.Responsibility(
      language: "en", languageName: "English", translator: "t", model: "m", source: "s")
    let facs = "https://example.org/iiif/p1/full/max/0/default.jpg"

    for sample in cases {
      let source = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><pb n="1" facs="\#(facs)"/>\#(sample.markup)</body></text></TEI>"#
      let parallel = TEIParallel(source: source)
      let segments = parallel.pages[0].segments
      XCTAssertEqual(segments.count, 1)
      let identityTexts = [segments[0].key: segments[0].text]

      XCTAssertEqual(TEIParallel.violations(of: identityTexts, for: segments), [], sample.markup)
      XCTAssertEqual(
        try TEIParallel.strictPageSegments(
          entries: [(key: segments[0].key, text: segments[0].text)], for: segments),
        identityTexts)
      let page = try parallel.translatedPage(0, texts: identityTexts)
      let doc = parallel.document(pages: [page], title: "T", responsibility: resp)
      XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [], doc)

      let rendered = TEIRenderer.pages(in: doc).first?.lines.first?.text ?? ""
      XCTAssertEqual(Array(rendered.utf8), Array(sample.expectedText.utf8), sample.markup)

      // Parity validation accepts the valid round-tripped page against source segments.
      XCTAssertEqual(
        TEIParallel.validateTranslatedPageParity(
          proposedMarkup: page, label: "1", facsimileURL: facs,
          standingMarkup: page, sourceSegments: segments),
        [], sample.markup)

      // Newly introduced combining mark on a clean placeholder boundary is still rejected.
      XCTAssertFalse(
        TEIParallel.violations(of: ["s1": sample.newlyBroken], for: segments).isEmpty,
        sample.markup)
      XCTAssertThrowsError(try parallel.translatedPage(0, texts: ["s1": sample.newlyBroken])) { error in
        XCTAssertTrue(error is TEIParallel.Broken)
      }
    }
  }

  func testTEIParallelReservesExplicitXMLIDsBeforeAllocatingSyntheticPointers() throws {
    let pageless = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><p xml:id="e2">A<hi>B</hi></p></body></text></TEI>"#
    let p1 = TEIParallel(source: pageless)
    let page1 = try p1.translatedPage(0, texts: ["s1": "X⟦1⟧Y⟦2⟧"])
    let doc1 = p1.document(
      pages: [page1], title: "t",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))
    XCTAssertEqual(TEIParallel.check(translation: doc1, of: pageless), [])
    XCTAssertTrue(page1.contains(##"<p xml:id="e2" corresp="#e2">"##))
    XCTAssertTrue(page1.contains(##"<hi corresp="#e3">"##))

    let paged = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/max/0/default.jpg"/>\
      <p xml:id="p1.e3">A<hi>B</hi></p>\
      </body></text></TEI>
      """
    let p2 = TEIParallel(source: paged)
    let page2 = try p2.translatedPage(0, texts: ["s1": "X⟦1⟧Y⟦2⟧"])
    let doc2 = p2.document(
      pages: [page2], title: "t",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))
    XCTAssertEqual(TEIParallel.check(translation: doc2, of: paged), [])
    XCTAssertTrue(page2.contains(##"<p xml:id="p1.e3" corresp="#p1.e3">"##))
    XCTAssertTrue(page2.contains(##"<hi corresp="#p1.e4">"##))
  }

  // MARK: - Rendering, normalization, and scaling edge cases

  func testLineEndingsNormalizeConsistentlyAcrossRenderModes() {
    let markup = "<p xml:space=\"preserve\">a\r\nb\rc</p>"
    let plain = TEIRenderer.lines(in: markup)
    let marked = TEIRenderer.lines(in: markup, marksWords: true)
    let highlighted = TEIRenderer.lines(in: markup, highlights: [.init(0..<1, kind: .title)])
    XCTAssertEqual(plain.map(\.text), ["a\nb\nc"])
    XCTAssertEqual(marked.map(\.text), ["a\nb\nc"])
    XCTAssertEqual(highlighted.map(\.text), ["a\nb\nc"])
  }

  func testUnligaturedExpandsLigatureScalarsWithCombiningMarks() {
    XCTAssertEqual(TEIRenderer.unligatured("\u{FB01}\u{0301}"), "fi\u{0301}")
    XCTAssertEqual(TEIRenderer.unligatured("\u{FB00}\u{0308}\u{FB05}\u{0301}"), "ff\u{0308}ſt\u{0301}")
    XCTAssertEqual(TEIRenderer.unligatured("o\u{FB03}\u{0301}ce"), "offi\u{0301}ce")
  }

  func testMultiwordChoiceAlternativePreservesPerWordIdentityAndHighlights() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/ch/full/max/0/default.jpg"/>\
      <p><choice><orig>two words</orig><reg>TWO WORDS</reg></choice></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let secondWord = TEIWordPosition(line: 1, word: 2, surface: "words")
    let marks = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/ch", start: secondWord, end: secondWord))
    let drawn = TEIRenderer.pages(in: xml, highlights: marks, marksWords: true)
    let runs = drawn[0].lines.flatMap(\.runs)
    let runOne = try XCTUnwrap(runs.first { $0.text == "two" })
    let runTwo = try XCTUnwrap(runs.first { $0.text == "words" })
    XCTAssertEqual(runOne.word, TEIWordPlace(line: 1, word: 1))
    XCTAssertEqual(runTwo.word, TEIWordPlace(line: 1, word: 2))
    XCTAssertEqual(runOne.highlight, .sentence)
    XCTAssertEqual(runTwo.highlight, .title)
    XCTAssertEqual(runOne.alternative, "TWO WORDS")
    XCTAssertEqual(runTwo.alternative, "TWO WORDS")
  }

  func testGapOnlyMathMLFormulaIsPreserved() throws {
    let markup = """
      <p><formula notation="mathml"><math xmlns="http://www.w3.org/1998/Math/MathML" display="block">\
      <semantics><mrow/><annotation-xml encoding="application/tei+xml">\
      <gap xmlns="http://www.tei-c.org/ns/1.0" reason="illegible"/>\
      </annotation-xml></semantics></math></formula></p>
      """
    let lines = TEIRenderer.lines(in: markup)
    XCTAssertEqual(lines.count, 1)
    guard case .math(let formula) = try XCTUnwrap(lines.first?.runs.first).kind else {
      return XCTFail("Expected structured math run for gap-only MathML formula")
    }
    XCTAssertEqual(formula.content, [.gap(reason: "illegible")])
  }

  func testHasMarkupTreatsOpenCloseGapIdenticallyToSelfClosingGap() {
    XCTAssertTrue(TEIRenderer.hasMarkup("<gap/>"))
    XCTAssertTrue(TEIRenderer.hasMarkup("<gap></gap>"))
    XCTAssertTrue(TEIRenderer.hasMarkup(#"<gap reason="blank"></gap>"#))
    XCTAssertTrue(TEIRenderer.hasMarkup(#"<tei:gap reason="torn"></tei:gap>"#))
    XCTAssertTrue(TEIRenderer.hasMarkup(#"<figure><graphic url="x"></graphic></figure>"#))
    XCTAssertFalse(TEIRenderer.hasMarkup("<pb></pb><lb></lb>"))
    XCTAssertFalse(TEIRenderer.hasMarkup("<div><p></p></div>"))
  }

  func testPartiallyAnnotatedTokenPreservesUncoveredSegments() {
    let page1 = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<p>pre<w>fix</w></p>")
    XCTAssertEqual(TEIRenderer.words(of: page1).map(\.surface), ["pre", "fix"])

    let page2 = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<p><w>pre</w>fix</p>")
    XCTAssertEqual(TEIRenderer.words(of: page2).map(\.surface), ["pre", "fix"])

    let page3 = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<p>a<w>b</w>c</p>")
    XCTAssertEqual(TEIRenderer.words(of: page3).map(\.surface), ["a", "b", "c"])
  }

  func testPrintedPageDecodesXMLEntitiesOnceAndIgnoresComments() {
    let xml = """
      <TEI><teiHeader><fileDesc><sourceDesc><bibl>\
      <!-- <biblScope unit="page">comment-fake</biblScope> -->\
      <biblScope n="unit='page'" unit="volume">2</biblScope>\
      <biblScope unit="page">A&amp;B</biblScope>\
      <biblScope unit="page">C&amp;amp;D</biblScope>\
      </bibl></sourceDesc></fileDesc></teiHeader><text><body><p>Hi</p></body></text></TEI>
      """
    XCTAssertEqual(TEIRenderer.printedPage(of: xml), "A&B–C&amp;D")
  }

  func testBinarySearchAndOrderedSentenceSweepScaleLinearly() {
    let count = 2_000
    var body = ""
    body.reserveCapacity(count * 32)
    for i in 1...count {
      body += "<s><w>w\(i)</w></s><lb/>"
    }
    let page = TEIPage(label: "1", facsimileURL: "https://example.org/iiif/big/full/max/0/default.jpg", lines: [], markup: "<p>\(body)</p>")
    let words = TEIRenderer.words(of: page)
    XCTAssertEqual(words.count, count)
    XCTAssertEqual(words.first?.place, TEIWordPlace(line: 1, word: 1))
    XCTAssertEqual(words.last?.place, TEIWordPlace(line: count, word: 1))
    let sentenceMap = TEIRenderer.sentences(of: page)
    XCTAssertEqual(sentenceMap.count, count)
    XCTAssertEqual(sentenceMap[TEIWordPlace(line: 1, word: 1)], 0)
    XCTAssertEqual(sentenceMap[TEIWordPlace(line: count, word: 1)], count - 1)
    let elements = TEIRenderer.sentenceElements(in: [page])
    XCTAssertEqual(elements[0].count, count)
    XCTAssertEqual(elements[0].last?.words.first?.surface, "w\(count)")
  }

  func testIterativeSpacesAreBoundedHandlesDeepNestingSafely() {
    // Deep valid nesting under the limit renders cleanly.
    let ok = String(repeating: "<seg>", count: 100) + "ok" + String(repeating: "</seg>", count: 100)
    XCTAssertEqual(TEIRenderer.lines(in: "<p>\(ok)</p>").map(\.text), ["ok"])

    // Adversarial nesting beyond the limit is rejected cleanly without stack overflow.
    let extreme = String(repeating: "<seg>", count: 2_000) + "deep" + String(repeating: "</seg>", count: 2_000)
    XCTAssertTrue(TEIRenderer.lines(in: "<p>\(extreme)</p>").isEmpty)
  }
}
