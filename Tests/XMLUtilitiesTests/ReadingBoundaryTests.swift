#if !CLIENT && !os(WASI)
import XCTest
@testable import XMLUtilities

final class ReadingBoundaryTests: XCTestCase {
  private func page(_ markup: String, label: String = "") -> TEIPage {
    TEIPage(label: label, facsimileURL: "", lines: [], markup: markup)
  }

  func testLooseTokensStopAtStreamEdgesWithoutMovingScalars() {
    let projection = TEIProjection.of(markup: "किताब<note>שם</note>هنا<label>α</label>ἐν")
    XCTAssertEqual(projection.units.map(\.surface), ["किताब", "שם", "هنا", "α", "ἐν"])
    XCTAssertEqual(projection.units.map(\.stream), [.body, .note(1), .body, .furniture, .body])
    XCTAssertEqual(projection.text(0..<projection.size), "किताबשם\nهناαἐν")
    XCTAssertEqual(projection.units.first?.range, 0..<5)
    let digits = TEIProjection.of(markup: "12,<fw>34</fw>go'<note>on</note>")
    XCTAssertEqual(digits.units.map(\.surface), ["12", ",", "34", "go", "'", "on"])
  }

  func testColumnsAndVerticalSpaceSeparateOnlyUnjoinedLooseWords() {
    let xml = "ab<cb/>cd<space unit='lines'/>ef<cb break='no'/>gh"
    let projection = TEIProjection.of(markup: xml)
    XCTAssertEqual(projection.units.map(\.surface), ["ab", "cd", "efgh"])
    XCTAssertEqual(projection.units.map(\.range), [0..<2, 2..<4, 4..<8])
  }

  func testContinuationPartsResolveToOnePhraseMemberAndKeepPunctuation() {
    let xml = "<w part='I' facs='# #a'>re</w><pc>-</pc><lb break='no'/>"
      + "<phr><w part='M' facs='#b'>ad</w><w part='F' facs='#c'>ing</w></phr>"
    let source = page(xml)
    let words = TEIRenderer.words(of: source)
    XCTAssertEqual(words.map(\.surface), ["reading", "-"])
    XCTAssertEqual(words.first?.zones, ["a", "b", "c"])
    XCTAssertEqual(TEIRenderer.phrases(of: source).map(\.surface), ["reading"])
    XCTAssertEqual(TEIRenderer.phrases(of: source).first?.words, [.init(line: 1, word: 1)])
  }

  func testXMLIdentifiersKeepDistinctCanonicalSpellings() throws {
    let e = "e\u{0301}"
    let xml = "<p><phr xml:id='pé'><w xml:id='é'><m xml:id='mé'>one</m></w></phr> "
      + "<phr xml:id='p\(e)'><w xml:id='\(e)'><m xml:id='m\(e)'>two</m></w></phr></p>"
    let source = page(xml)
    let index = TEIProjection.PageWordIndex.of(source)
    XCTAssertEqual(index.word(forID: "é")?.surface, "one")
    XCTAssertEqual(index.word(forID: e)?.surface, "two")
    for prefix in ["", "m", "p"] {
      let spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: [prefix + "é", prefix + e], on: source))
      XCTAssertEqual(spans.map { $0.start.word }, [1, 2])
    }
    let single = TEIProjection.PageWordIndex.of(page("<w xml:id='é'>one</w>"))
    XCTAssertNil(single.index(forID: e))
  }

  func testChoiceReadingAndAlternativeAgreeAcrossConsumers() throws {
    let xml = "<p><choice>ग्रन्थ</choice> <choice><x:i xmlns:x='urn:x'>שלום</x:i></choice> "
      + "<choice><reg>other</reg><sic>olde</sic><corr>old</corr></choice></p>"
    let lines = TEIRenderer.lines(in: xml, marksWords: true)
    XCTAssertEqual(lines.map(\.text), ["ग्रन्थ שלום olde"])
    XCTAssertEqual(lines.first?.runs.last?.alternative, "old")
    XCTAssertEqual(TEIRenderer.searchablePageText(of: xml), "ग्रन्थ שלום olde")
    XCTAssertEqual(TEIProjection.of(markup: xml).units.map(\.surface), ["ग्रन्थ", "שלום", "olde"])
    let zone = TEIZone(id: "init", ulx: 0, uly: 0, lrx: 10, lry: 20)
    let initial = "<p><hi rend='initial' facs='#init'><choice><orig>Æ</orig><reg>Ae</reg></choice></hi></p>"
    let run = try XCTUnwrap(TEIRenderer.lines(in: initial, zones: ["init": zone]).first?.runs.first)
    XCTAssertEqual(run.zone?.id, "init")
  }

  func testMathEncodingUsesIndividualPrintedRanges() throws {
    let xml = "<p><formula><math xmlns='http://www.w3.org/1998/Math/MathML'>"
      + "<mi> 𝛼 </mi><mtext> א \u{2062} क </mtext></math></formula></p>"
    let source = page(xml)
    let words = TEIRenderer.words(of: source)
    XCTAssertEqual(words.map(\.surface), ["𝛼", "א", "क"])
    XCTAssertEqual(TEIRenderer.searchablePageText(of: xml), "𝛼 א क")
    for word in words {
      let enc = try XCTUnwrap(TEIRenderer.encoding(of: source, at: word.place))
      XCTAssertEqual(enc.filter { $0.relation == .own }.map(\.element), [word.element])
    }
  }

  func testMetadataNeverBecomesPageTextOrChangesWordNumbers() {
    let xml = "<standOff><p>hidden</p></standOff><tagsDecl><rendition>style</rendition></tagsDecl><p>shown</p>"
    XCTAssertEqual(TEIRenderer.lines(in: xml, marksWords: true).map(\.text), ["shown"])
    XCTAssertEqual(TEIProjection.of(markup: xml).units.map(\.surface), ["shown"])
    XCTAssertEqual(TEIRenderer.searchablePageText(of: xml), "shown")
  }

  func testInheritedPageRolesAndNotePlacement() throws {
    func nextPage(_ tag: String, closing: String) throws -> TEIPage {
      let xml = "<TEI><text><body><pb facs='a'/><\(tag)>first<pb facs='b'/>second</\(closing)>tail</body></text></TEI>"
      let pages = TEIRenderer.pages(in: xml)
      XCTAssertEqual(pages.count, 2)
      return try XCTUnwrap(pages.last)
    }
    let note = try nextPage("note place='margin-right'", closing: "note")
    XCTAssertEqual(note.lines.map(\.kind), [.note(place: "margin-right"), .text])
    XCTAssertEqual(note.lines.last?.sharesLine, false)
    let left = try nextPage("note place='margin-left'", closing: "note")
    XCTAssertNotEqual(TEIPageSnapshot.token(of: note), TEIPageSnapshot.token(of: left))
    let number = try nextPage("fw type='pageNum'", closing: "fw")
    XCTAssertEqual(number.lines.first?.kind, .forme(.pageNumber))
    let stamp = try nextPage("note type='provenance'", closing: "note")
    XCTAssertEqual(stamp.lines.map(\.text), ["tail"])
    let hidden = try nextPage("standOff", closing: "standOff")
    XCTAssertEqual(hidden.lines.map(\.text), ["tail"])
    XCTAssertEqual(TEIRenderer.words(of: hidden).map(\.surface), ["tail"])
  }

  func testNonbreakingSpaceKeepsItsOwnBlockKind() {
    let lines = TEIRenderer.lines(in: "<p>word</p><head>\u{A0}</head>")
    XCTAssertEqual(lines.map(\.kind), [.text, .heading])
  }

  func testLabelsAndDescriptionsDoNotSetReadingDirection() {
    let prefix = "<pb n='leaf'/><figure><figDesc>Diagram</figDesc></figure>"
    for reading in ["שלום", "العربية"] {
      XCTAssertTrue(TEIRenderer.isFirstStrongRTL(TEIRenderer.lines(in: prefix + "<p>" + reading + "</p>")))
    }
    XCTAssertFalse(TEIRenderer.isFirstStrongRTL(TEIRenderer.lines(in: "<pb n='א'/><p>Latin</p>")))
  }

  func testColumnPaddingPreservesPhysicalAndLogicalSideOrder() {
    for side in ["left", "right"] {
      let rend = "css:margin-\(side)=2em css:margin-inline-start=1em"
      XCTAssertEqual(TEIRendition.columnMargins(of: rend), "padding-\(side):2em;padding-inline-start:1em;")
    }
    let rtl = "css:margin-right=1em css:margin-inline-start=2em css:margin-right=3em"
    XCTAssertEqual(TEIRendition.columnMargins(of: rtl), "padding-inline-start:2em;padding-right:3em;")
  }

  func testReflowRecognizesTheFullSetOfPrintedHyphens() {
    let areas = [
      "a": TEIZone(id: "a", ulx: 0, uly: 0, lrx: 100, lry: 50),
      "b": TEIZone(id: "b", ulx: 0, uly: 60, lrx: 900, lry: 110),
    ]
    for mark in ["¬", "⸗", "."] {
      let xml = "<ab><lb facs='#a'/>word\(mark)<lb facs='#b'/>a much longer line</ab>"
      let lines = TEIRenderer.lines(in: xml, zones: areas)
      XCTAssertEqual(lines.last?.breaksReflow, mark == ".")
    }
  }

  func testFigureCropUsesGraphicPointerAndLeavesTheTableStructured() throws {
    let zone = TEIZone(id: "fig", ulx: 10, uly: 20, lrx: 90, lry: 95)
    let xml = "<figure><graphic facs=' #fig '/><figDesc>map</figDesc>"
      + "<table type='contents'><row><cell>अ<lb/>ब</cell><cell/></row></table></figure>"
    let lines = TEIRenderer.lines(in: xml, zones: ["fig": zone])
    guard case .figure(_, let crop, _) = try XCTUnwrap(lines.first).kind,
      case .table(let table) = try XCTUnwrap(lines.last).kind else { return XCTFail("Missing figure or table") }
    XCTAssertEqual(crop, zone)
    for pointer in ["#fig", "#other"] {
      let pair = "<figure><graphic facs='#fig'/><graphic facs='" + pointer + "'/></figure>"
      let figure = try XCTUnwrap(TEIRenderer.lines(in: pair, zones: ["fig": zone]).first)
      guard case .figure(_, let resolved, _) = figure.kind else { return XCTFail("Missing figure") }
      XCTAssertEqual(resolved, pointer == "#fig" ? zone : nil)
    }
    let row = try XCTUnwrap(table.rows.first)
    XCTAssertEqual(row.cells.map { $0.lines.map(\.text) }, [["अ", "ब"], []])
  }

  func testSnapshotDistinguishesLayoutBindingsAndDerivedSide() {
    func token(_ label: String, _ namespace: String, id: String = "tb") -> String {
      let block = TEITextBlock(
        id: id, points: [], label: label, derived: true, layout: "<t:zone xml:id='w' type='word' points='0,0 1,0 1,1'/>",
        namespaceBindings: ["t": namespace])
      let source = TEIPage(label: "", facsimileURL: "image", lines: [], markup: "text", textBlock: block)
      return TEIPageSnapshot.token(of: source)
    }
    let original = token("1r", TEIMarkup.teiNamespace)
    XCTAssertNotEqual(original, token("1v", TEIMarkup.teiNamespace))
    XCTAssertNotEqual(original, token("1r", "urn:other"))
    XCTAssertNotEqual(original, token("1r", TEIMarkup.teiNamespace, id: "other"))
  }

  func testCrossPageChoicePreservesSelectedBranchAndAlternativeAcrossAllPairs() throws {
    let cases: [(name: String, choiceXML: String, p1Text: String, p2Text: String, fullWord: String, alt: String)] = [
      (
        "orig-reg",
        #"<choice><orig>ol<pb facs="https://example.org/iiif/b/full/max/0/default.jpg" break="no"/>de</orig><reg>old</reg></choice>"#,
        "ol", "de", "olde", "old"
      ),
      (
        "sic-corr",
        #"<choice><sic>wr<pb facs="https://example.org/iiif/b/full/max/0/default.jpg" break="no"/>ong</sic><corr>right</corr></choice>"#,
        "wr", "ong", "wrong", "right"
      ),
      (
        "abbr-expan",
        #"<choice><abbr>M<pb facs="https://example.org/iiif/b/full/max/0/default.jpg" break="no"/>r</abbr><expan>Mister</expan></choice>"#,
        "M", "r", "Mr", "Mister"
      ),
      (
        "competing-unclear",
        #"<choice><unclear>fo<pb facs="https://example.org/iiif/b/full/max/0/default.jpg" break="no"/>o</unclear><unclear>bar</unclear></choice>"#,
        "fo", "o", "foo", "bar"
      ),
    ]
    for item in cases {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
        <pb facs="https://example.org/iiif/a/full/max/0/default.jpg"/>\
        <p>\(item.choiceXML)</p>\
        </body></text></TEI>
        """
      let pages = TEIRenderer.pages(in: xml, marksWords: true)
      XCTAssertEqual(pages.count, 2, item.name)
      XCTAssertEqual(pages[0].lines.map(\.text), [item.p1Text], item.name)
      XCTAssertEqual(pages[1].lines.map(\.text), [item.p2Text], item.name)
      XCTAssertEqual(pages[0].lines.first?.runs.first?.alternative, item.alt, item.name)
      XCTAssertEqual(pages[1].lines.first?.runs.first?.alternative, item.alt, item.name)
      XCTAssertEqual(TEIRenderer.searchablePageText(of: pages[0]), item.p1Text, item.name)
      XCTAssertEqual(TEIRenderer.searchablePageText(of: pages[1]), item.p2Text, item.name)
      XCTAssertEqual(TEIRenderer.words(of: pages[0]).map(\.surface), [item.p1Text], item.name)
      XCTAssertEqual(TEIRenderer.words(of: pages[1]).map(\.surface), [], item.name)

      let anchor = TEIWordPosition(line: 1, word: 1, surface: item.fullWord)
      let marks = try XCTUnwrap(
        TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/a", start: anchor, end: anchor),
        item.name)
      XCTAssertEqual(
        marks["https://example.org/iiif/a"]?.filter { $0.kind == .title }.map(\.range),
        [0..<item.p1Text.unicodeScalars.count], item.name)
      XCTAssertEqual(
        marks["https://example.org/iiif/b"]?.filter { $0.kind == .title }.map(\.range),
        [0..<item.p2Text.unicodeScalars.count], item.name)
    }

    // Reversed branch order: <reg> crosses the page break while <orig> lands on page 2.
    let reversedXML = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>
        <pb facs="https://example.org/iiif/a/full/max/0/default.jpg"/>
        <p><choice><reg>ol<pb facs="https://example.org/iiif/b/full/max/0/default.jpg"/>d</reg><orig>olde</orig></choice></p>
      </body></text></TEI>
      """#
    let reversedPages = TEIRenderer.pages(in: reversedXML)
    XCTAssertEqual(reversedPages.count, 2)
    XCTAssertEqual(reversedPages[0].lines.map(\.text), [])
    XCTAssertEqual(reversedPages[1].lines.map(\.text), ["olde"])
    XCTAssertEqual(reversedPages[1].lines.first?.runs.first?.alternative, "old")
    XCTAssertEqual(TEIRenderer.searchablePageText(of: reversedPages[0]), "")
    XCTAssertEqual(TEIRenderer.searchablePageText(of: reversedPages[1]), "olde")
  }

  func testCanonicallyEquivalentRenditionIDsAndNamespacePrefixesStayDistinct() throws {
    let nfc = "\u{00E9}"
    let nfd = "e\u{0301}"
    let xml = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0" xmlns:\(nfc)="http://www.tei-c.org/ns/1.0" xmlns:\(nfd)="urn:other">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="\(nfc)" scheme="css">font-size:1.25rem</rendition>
          <rendition xml:id="\(nfd)" scheme="css">letter-spacing:0.2em</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <text><body>
          <pb facs="https://example.org/iiif/canon/full/max/0/default.jpg"/>
          <\(nfc):p rendition="#\(nfc)">First</\(nfc):p>
          <\(nfc):p rendition="#\(nfd)"><\(nfd):p>Second</\(nfd):p></\(nfc):p>
        </body></text>
      </TEI>
      """
    let exact = TEIRendition.exactDeclarations(of: xml)
    XCTAssertEqual(exact.count, 2)
    XCTAssertEqual(exact[Array(nfc.utf8)]?.tokens, "css:font-size=1.25rem")
    XCTAssertEqual(exact[Array(nfd.utf8)]?.tokens, "css:letter-spacing=0.2em")

    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    XCTAssertEqual(page.lines.count, 2)
    XCTAssertEqual(page.lines[0].text, "First")
    XCTAssertTrue(page.lines[0].rend.contains("css:font-size=1.25em"), page.lines[0].rend)
    XCTAssertFalse(page.lines[0].rend.contains("letter-spacing"), page.lines[0].rend)
    XCTAssertEqual(page.lines[1].text, "Second")
    XCTAssertTrue(page.lines[1].rend.contains("css:letter-spacing=0.2em"), page.lines[1].rend)
    XCTAssertFalse(page.lines[1].rend.contains("font-size"), page.lines[1].rend)

    // Snapshot tokens stay distinct when only the NFD declaration changes.
    let modified = xml.replacingOccurrences(of: "letter-spacing:0.2em", with: "letter-spacing:0.4em")
    let page2 = try XCTUnwrap(TEIRenderer.pages(in: modified).first)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: page), TEIPageSnapshot.token(of: page2))
  }

  func testMathPhantomPreservesGeometryWithoutSearchWordsOrHighlights() throws {
    let xml = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>
        <pb facs="https://example.org/iiif/math/full/max/0/default.jpg"/>
        <p><formula notation="mathml"><math xmlns="http://www.w3.org/1998/Math/MathML">
          <mrow><mphantom><mrow><mi>x</mi><mo>+</mo><mn>1</mn></mrow></mphantom><mi>y</mi></mrow>
        </math></formula></p>
      </body></text></TEI>
      """#
    let pages = TEIRenderer.pages(in: xml, marksWords: true)
    let page = try XCTUnwrap(pages.first)
    XCTAssertEqual(TEIRenderer.searchablePageText(of: page), "y")
    XCTAssertEqual(TEIRenderer.words(of: page).map(\.surface), ["y"])

    let pos = TEIWordPosition(line: 1, word: 1, surface: "y")
    let marks = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/math", start: pos, end: pos))
    let highlightedPages = TEIRenderer.pages(in: xml, highlights: marks, marksWords: true)
    let line = try XCTUnwrap(highlightedPages.first?.lines.first)
    XCTAssertEqual(line.text, "y")
    let run = try XCTUnwrap(line.runs.first)
    guard case .math(let math) = run.kind else { return XCTFail("Expected math run") }
    XCTAssertTrue(math.markup.contains("<mphantom>"), math.markup)
    XCTAssertTrue(math.markup.contains("<mi>x</mi>"), math.markup)
    XCTAssertEqual(math.runs.map(\.text), ["y"])
    XCTAssertEqual(math.runs.map(\.highlight), [.title])
    XCTAssertEqual(math.runs.map(\.word), [TEIWordPlace(line: 1, word: 1)])
  }
}
#endif
