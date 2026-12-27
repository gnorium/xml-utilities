import XCTest
@testable import XMLUtilities

/// Wave 58 `WP-58F` regression tests covering `F68`–`F77` and `F79`:
/// - `F68`: Cross-page sentence highlighting excludes unrelated notes on every participating page.
/// - `F69`: Phrase extraction requires TEI namespace eligibility and non-empty counted token spans.
/// - `F70`: `breaksMarkup` rejects unclosed non-self-closing tags such as `<lb>` inside `<p>`.
/// - `F71`: Short valid multi-word transcriptions (`<p>We go</p>`) are not flagged as blank-page statements.
/// - `F72`: Header serialization emits uncompensated `letter-spacing`; final CSS rendering compensates once.
/// - `F73`: Header extraction/rebuilding preserves namespace-qualified `<t:rendition>`, wrapper attributes, and metadata.
/// - `F74`: CSS2 §8.3.1 margin collapsing sums largest positive and most negative margins.
/// - `F75`: Percentage and relative `line-height` resolve in the parent's coordinate system before inheritance.
/// - `F76`: Logical and physical margins preserve deterministic declaration order across `closing` and `cascade`.
/// - `F77`: Equal font-size steps break ties deterministically by `(distance, numericSuffix, utf8Key)`.
/// - `F79`: Bulk sibling `TEIRenderer.encodings(of:at:)` matches single-word queries cleanly at 200-word scale.
final class Wave58TEIProjectionFaultsRenditionAndEncodingTests: XCTestCase {

  // MARK: - F68: Cross-page sentence highlighting excludes unrelated notes

  func testF68CrossPageQuoteExcludesNotesOnBothPages() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1">We</w> <w xml:id="w2">must</w></s></p>\
      <note xml:id="n1"><s><w xml:id="wn1">aside</w></s></note>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/>\
      <note xml:id="n2"><s><w xml:id="wn2">gloss</w></s></note>\
      <p><s part="F"><w xml:id="w3">go</w> <w xml:id="w4">now</w></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/p1"
    let f2 = "https://example.org/iiif/p2"
    let w1 = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first?.start)
    let w3 = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w3"], on: pages[1])?.first?.end)

    let highlights = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: f1, start: w1, end: w3, endFrameID: f2))
    let read = TEIRenderer.pages(in: xml, highlights: highlights)
    let highlightedText = read.flatMap { $0.lines.flatMap(\.runs) }
      .filter { $0.highlight != nil }
      .map(\.text)
      .joined(separator: " ")
    XCTAssertFalse(highlightedText.contains("aside"), highlightedText)
    XCTAssertFalse(highlightedText.contains("gloss"), highlightedText)

    let words = TEIRenderer.quoteWords(in: pages, frameID: f1, start: w1, end: w3, endFrameID: f2)
    XCTAssertEqual(words.map(\.word.surface), ["We", "must", "go", "now"])
    XCTAssertEqual(words.filter(\.isTitle).map(\.word.surface), ["We", "must", "go"])
  }

  func testF68UnsegmentedCrossPageQuoteExcludesNotesOnBothPages() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/u1/full/100,/0/default.jpg"/>\
      <p><w xml:id="w1">We</w> <w xml:id="w2">must</w></p>\
      <note><w xml:id="wn1">aside</w></note>\
      <pb n="2" facs="https://example.org/iiif/u2/full/100,/0/default.jpg"/>\
      <note><w xml:id="wn2">gloss</w></note>\
      <p><w xml:id="w3">go</w> <w xml:id="w4">now</w></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/u1"
    let f2 = "https://example.org/iiif/u2"
    let w1 = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first?.start)
    let w3 = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w3"], on: pages[1])?.first?.end)

    let words = TEIRenderer.quoteWords(in: pages, frameID: f1, start: w1, end: w3, endFrameID: f2)
    XCTAssertEqual(words.map(\.word.surface), ["We", "must", "go", "now"])
    XCTAssertEqual(words.filter(\.isTitle).map(\.word.surface), ["We", "must", "go"])
  }

  func testF68InlineNoteInsideBodySentenceIsExcludedFromHighlights() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/i1/full/100,/0/default.jpg"/>\
      <p><s><w xml:id="w1">We</w> <note><w xml:id="wn">aside</w></note> <w xml:id="w2">go</w></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/i1"
    let w1 = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first?.start)
    let words = TEIRenderer.quoteWords(in: pages, frameID: f1, start: w1, end: w1)
    XCTAssertEqual(words.map(\.word.surface), ["We", "go"])
  }

  // MARK: - F69: Phrase extraction requires TEI namespace & counted token spans

  func testF69PhrasesIgnoreForeignNamespaceAndExcludedOnlyContent() {
    let markup = #"""
      <p>
        <phr lemma="ghost"><supplied reason="damage"><w>lost</w></supplied></phr>
        <x:phr xmlns:x="urn:other" lemma="foreign"><w>real</w></x:phr>
        <phr lemma="foreign-word"><x:w xmlns:x="urn:other">token</x:w></phr>
        <phr lemma="empty-supplied"><w><supplied reason="damage">gone</supplied></w></phr>
        <phr lemma="choice-reg"><choice><orig>kept</orig><reg><w>modern</w></reg></choice></phr>
        <phr lemma="valid"><w>good</w> <w>day</w></phr>
      </p>
      """#
    let page = TEIPage(label: "1", facsimileURL: "", lines: [], markup: markup)
    let phrases = TEIRenderer.phrases(of: page)
    XCTAssertEqual(phrases.map(\.lemma), ["valid"])
    XCTAssertEqual(phrases.first?.surface, "good day")
  }

  // MARK: - F70: Unclosed non-self-closing tags rejected by breaksMarkup

  func testF70BreaksMarkupRejectsUnclosedLineBreakTag() {
    XCTAssertTrue(TEIRenderer.breaksMarkup("<p>x<lb></p>", from: "<p>x<lb/></p>"))
    XCTAssertTrue(TEIRenderer.breaksMarkup("<p>x<lb>", from: "<p>x<lb/>"))
    XCTAssertNotNil(TEIRenderer.unbalancedElement(in: "<p>x<lb></p>"))
    XCTAssertFalse(TEIRenderer.breaksMarkup("<p>x<lb></lb></p>", from: "<p>x<lb/></p>"))
    XCTAssertFalse(TEIRenderer.breaksMarkup("<p>ok<gap></gap></p>", from: "<p>ok</p>"))
  }

  // MARK: - F71: Short valid multi-word text is not flagged as literalBlank

  func testF71LiteralBlankRequiresOneQualifyingTokenAndNoOtherReadingLines() {
    let twoWords = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<p>We go</p>")
    XCTAssertFalse(TEIRenderer.faults(in: twoWords).contains { $0.kind == .literalBlank })

    let twoLines = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<p>blank</p><p>note</p>")
    XCTAssertFalse(TEIRenderer.faults(in: twoLines).contains { $0.kind == .literalBlank })

    let withHeading = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<head>Ch.</head><p>blank</p>")
    XCTAssertFalse(TEIRenderer.faults(in: withHeading).contains { $0.kind == .literalBlank })

    let singleBlank = TEIPage(label: "1", facsimileURL: "", lines: [], markup: "<p>blank</p>")
    XCTAssertTrue(TEIRenderer.faults(in: singleBlank).contains { $0.kind == .literalBlank })

    let blankWithFolio = TEIPage(
      label: "1", facsimileURL: "", lines: [], markup: #"<fw type="pageNum">12</fw><p>blank</p>"#)
    XCTAssertTrue(TEIRenderer.faults(in: blankWithFolio).contains { $0.kind == .literalBlank })
  }

  // MARK: - F72: Letter-spacing compensation applied exactly once

  func testF72HeaderSerializationIsUncompensatedAndRenderCompensatesOnce() throws {
    let xml = #"""
      <TEI><teiHeader><encodingDesc><tagsDecl>
        <rendition xml:id="track" scheme="css">letter-spacing:0.1em</rendition>
      </tagsDecl></encodingDesc></teiHeader>
      <text><body><pb n="1" facs="https://example.org/p1/full/max/0/default.jpg"/><ab rendition="#track">HAMLET</ab></body></text></TEI>
      """#
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    let serialized = TEIRendition.header(page.renditions)
    XCTAssertEqual(serialized, TEIRendition.serializeHeader(page.renditions))
    XCTAssertTrue(serialized.contains("letter-spacing:0.1em;"), serialized)
    XCTAssertFalse(serialized.contains("margin-inline-end"), serialized)

    let reparsed = TEIRendition.declarations(of: serialized)
    XCTAssertEqual(reparsed["track"], "css:letter-spacing=0.1em")
    XCTAssertEqual(
      TEIRendition.renderedCSS(from: reparsed["track"] ?? "", applyingCompensation: false),
      "letter-spacing:0.1em;")
    XCTAssertEqual(
      TEIRendition.renderedCSS(from: reparsed["track"] ?? "", applyingCompensation: true),
      "letter-spacing:0.1em;margin-inline-end:-0.1em;")

    let frameDiffDoc = "<TEI>\(serialized)<text><body><pb n=\"1\" facs=\"https://example.org/p1/full/max/0/default.jpg\"/><ab rendition=\"#track\">HAMLET</ab></body></text></TEI>"
    let line = try XCTUnwrap(TEIRenderer.pages(in: frameDiffDoc).first?.lines.first)
    XCTAssertEqual(TEIRendition.css(from: line.rend), "letter-spacing:0.1em;margin-inline-end:-0.1em;")
  }

  // MARK: - F73: Namespace-qualified renditions and header metadata preserved

  func testF73RebuildingHeaderPreservesPrefixedRenditionAndMetadata() {
    let doc = #"""
      <TEI xmlns:t="http://www.tei-c.org/ns/1.0">
        <t:teiHeader>
          <t:encodingDesc>
            <t:tagsDecl xml:id="td-main">
              <t:namespace name="http://www.tei-c.org/ns/1.0"><t:tagUsage gi="p" occurs="1"/></t:namespace>
              <t:rendition xml:id="emph" scheme="css">font-style:italic</t:rendition>
            </t:tagsDecl>
          </t:encodingDesc>
        </t:teiHeader>
        <t:text><t:body><t:p>Hello</t:p></t:body></t:text>
      </TEI>
      """#
    let extracted = TEIRendition.renditions(of: doc)
    XCTAssertTrue(extracted.contains("t:rendition"), extracted)
    XCTAssertTrue(extracted.contains(#"xmlns:t="http://www.tei-c.org/ns/1.0""#), extracted)
    XCTAssertEqual(TEIRendition.orderedDeclarations(of: extracted).map(\.id), ["emph"])

    let incoming = #"<rendition xml:id="size-1" scheme="css">font-size:1rem</rendition>"#
    let joined = TEIRendition.joining(incoming, into: doc)
    XCTAssertTrue(joined.contains(#"xml:id="td-main""#), joined)
    XCTAssertTrue(joined.contains(#"<t:tagUsage gi="p" occurs="1"/>"#), joined)
    XCTAssertTrue(joined.contains(#"xml:id="emph""#), joined)
    XCTAssertTrue(joined.contains(#"xml:id="size-1""#), joined)
  }

  // MARK: - F74: CSS2 §8.3.1 negative margin collapsing

  func testF74NegativeMarginsCollapseToSumOfMaxPositiveAndMinNegative() {
    XCTAssertEqual(
      TEIRendition.cascade("css:margin-block-start=2em", "css:margin-block-start=-1em", .block(first: true)),
      "css:margin-block-start=1em")
    XCTAssertEqual(
      TEIRendition.closing("css:margin-block-end=-1em", within: "css:margin-block-end=2em"),
      "css:margin-block-end=1em")
    XCTAssertEqual(
      TEIRendition.closing("css:margin-block-end=-2em", within: "css:margin-block-end=-1em"),
      "css:margin-block-end=-2em")
    XCTAssertEqual(
      TEIRendition.Length.collapseMargins([
        .init(value: 2, unit: "em"),
        .init(value: -3, unit: "em"),
        .init(value: 1, unit: "em"),
      ])?.text,
      "-1em")
    XCTAssertEqual(
      TEIRendition.Length.collapseMargins([
        .init(value: 3, unit: "pt"),
        .init(value: -2, unit: "px"),
      ])?.text,
      "2px")
  }

  // MARK: - F75: Percentage line-height resolved in parent coordinate system

  func testF75PercentageLineHeightResolvesBeforeInheritanceWhileUnitlessStaysMultiplier() {
    let pctBlock = TEIRendition.cascade(
      "css:font-size=1em css:line-height=150%", "css:font-size=2em", .block(first: false))
    XCTAssertEqual(pctBlock, "css:font-size=2em css:line-height=0.75em")
    XCTAssertEqual(TEIRendition.leading(of: pctBlock), 0.75)

    let pctInline = TEIRendition.cascade(
      "css:font-size=1em css:line-height=150%", "css:font-size=2em", .inline)
    XCTAssertEqual(pctInline, "css:font-size=2em css:line-height=0.75em")

    let unitless = TEIRendition.cascade(
      "css:font-size=1em css:line-height=1.5", "css:font-size=2em", .block(first: false))
    XCTAssertEqual(unitless, "css:font-size=2em css:line-height=1.5")
    XCTAssertEqual(TEIRendition.leading(of: unitless), 1.5)

    let outOfRange = TEIRendition.cascade(
      "css:font-size=1em css:line-height=120%", "css:font-size=2em", .block(first: false))
    XCTAssertEqual(outOfRange, "css:font-size=2em css:line-height=1.2rem")
    XCTAssertEqual(try XCTUnwrap(TEIRendition.leading(of: outOfRange)), 0.6, accuracy: 1e-12)
  }

  // MARK: - F76: Deterministic logical/physical margin precedence

  func testF76ClosingAndCascadePreserveLogicalPhysicalMarginOrder() {
    let outerA = "css:margin-bottom=1em css:margin-block-end=2em"
    let outerB = "css:margin-block-end=2em css:margin-bottom=1em"
    for _ in 0..<20 {
      XCTAssertEqual(TEIRendition.closing("", within: outerA), outerA)
      XCTAssertEqual(TEIRendition.closing("", within: outerB), outerB)
      XCTAssertEqual(
        TEIRendition.closing("css:margin-block-end=2em", within: "css:margin-bottom=1em"),
        "css:margin-bottom=1em css:margin-block-end=2em")
    }
    XCTAssertEqual(
      TEIRendition.cascade(
        "css:margin-block-end=0.5em", "css:margin-bottom=1em css:margin-block-end=2em", .inline),
      "css:margin-bottom=1em css:margin-block-end=2em")
  }

  // MARK: - F77: Deterministic bodyLeading tie-breaking

  func testF77BodyLeadingBreaksEqualFontSizeTiesDeterministically() {
    let declarations: [String: String] = [
      "size-10": "css:font-size=1rem",
      "leading-10": "css:line-height=1.6rem",
      "size-2": "css:font-size=1rem",
      "leading-2": "css:line-height=1.4rem",
      "size-alpha": "css:font-size=1rem",
      "leading-alpha": "css:line-height=1.8rem",
    ]
    for _ in 0..<20 {
      XCTAssertEqual(TEIRendition.bodyLeading(in: declarations), 1.4)
    }
    let nonNumeric: [String: String] = [
      "size-b": "css:font-size=1rem",
      "leading-b": "css:line-height=1.9rem",
      "size-a": "css:font-size=1rem",
      "leading-a": "css:line-height=1.3rem",
    ]
    for _ in 0..<20 {
      XCTAssertEqual(TEIRendition.bodyLeading(in: nonNumeric), 1.3)
    }
  }

  // MARK: - F79: Indexed bulk sibling encoding lookup

  func testF79BulkSiblingEncodingsMatchSingleQueriesAcrossTwoHundredWords() throws {
    let wordsXML = (0..<200).map { i -> String in
      if i % 20 == 0 {
        return #"<choice><sic><w xml:id="w\#(i)">word\#(i)</w></sic><corr>fix\#(i)</corr></choice>"#
      }
      return #"<w xml:id="w\#(i)" lemma="l\#(i)">word\#(i)</w>"#
    }.joined(separator: " ")
    let page = TEIPage(
      label: "1", facsimileURL: "", lines: [], markup: "<p><s>\(wordsXML)</s></p>")
    let words = TEIRenderer.words(of: page)
    XCTAssertEqual(words.count, 200)
    let places = Set(words.map(\.place))
    let bulk = TEIRenderer.encodings(of: page, at: places)
    XCTAssertEqual(bulk.count, 200)
    for sample in [0, 1, 20, 99, 180, 199] {
      let place = words[sample].place
      XCTAssertEqual(bulk[place], TEIRenderer.encoding(of: page, at: place))
    }
    let first = try XCTUnwrap(bulk[words[0].place])
    XCTAssertTrue(first.contains { $0.element == "corr" && $0.text == "fix0" })
  }
}
