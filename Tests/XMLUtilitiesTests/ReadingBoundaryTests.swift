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
}
#endif
