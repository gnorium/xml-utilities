#if !CLIENT && !os(WASI)
import XCTest
@testable import XMLUtilities

final class MarkupBoundaryTests: XCTestCase {
  func testMarksAfterDelimitersBelongToTheReading() throws {
    for marker in ["<pb n='1'/>", "<pb n='1'></pb>"] {
      let result = TEIRenderer.openingSideBreak(of: marker + "\u{093E}ब")
      XCTAssertEqual(result.tag, marker)
      XCTAssertEqual(Array(result.rest.utf8), Array("\u{093E}ब".utf8))
    }
    let scope = "<biblScope unit='page'>\u{0301}Α</biblScope>"
    let printed = try XCTUnwrap(TEIRenderer.printedPage(of: scope))
    XCTAssertEqual(Array(printed.utf8), Array("\u{0301}Α".utf8))
    let block = "<t:facsimile>\u{093F}क</t:facsimile>"
    let xml = "<TEI xmlns:t='\(TEIMarkup.teiNamespace)'>\(block)</TEI>"
    let fragment = TEIFacsimile.blocks(in: xml)
    XCTAssertTrue(fragment.contains("<t:facsimile xmlns:t=\"\(TEIMarkup.teiNamespace)\">\u{093F}क"))
    let original = "<TEI><text><body><pb facs='\u{0301}image'/>old</body></text></TEI>"
    let replaced = try XCTUnwrap(TEIRenderer.layingPage(0, with: "<pb n='1'/>new", in: original))
    XCTAssertTrue(replaced.contains("facs='\u{0301}image'"))
  }

  func testTruncatedCDATAAndComparisonTextAreNotSilentlyDropped() {
    let xml = "<p>α < β > γ <> <![CDATA[क &amp; <w>"
    XCTAssertEqual(TEIMarkup.document(xml).textContent, "α < β > γ <> क &amp; <w>")
    XCTAssertTrue(TEIRenderer.hasMarkup("<![CDATA[क<w>"))
    XCTAssertTrue(TEIRenderer.breaksMarkup(xml, from: "<p>α</p>"))
    XCTAssertFalse(TEIRenderer.hasMarkup("<p>&#9;&#xA;&#32;</p>"))
    XCTAssertTrue(TEIRenderer.hasMarkup("&#160;"))
    XCTAssertTrue(TEIRenderer.hasMarkup("<>"))
    XCTAssertTrue(TEIRenderer.hasMarkup("< β >"))
  }

  func testPairedMilestonesDoNotCapturePreviousText() {
    let xml = "<p>one<lb></lb>two<pb n='a'> </pb>three<lb break='no'></lb>four</p>"
    let pretty = XMLFormatter.prettified(xml)
    XCTAssertEqual(pretty, "<p>one<lb></lb>\ntwo<pb n='a'> </pb>\nthree<lb break='no'></lb>four</p>")
    XCTAssertEqual(XMLFormatter.prettified(pretty), pretty)
    XCTAssertEqual(XMLFormatter.formatted(xml), xml)
  }

  func testFormatterRespectsNamespaceShadowingAndRestoration() {
    let xml = "<p xmlns:t='\(TEIMarkup.teiNamespace)'>a<t:lb xmlns:t='urn:other'/>b"
      + "<hi xmlns='urn:other'><lb/>c</hi><t:lb/>d</p>"
    let pretty = XMLFormatter.prettified(xml)
    XCTAssertEqual(pretty, xml.replacingOccurrences(of: "<t:lb/>d", with: "<t:lb/>\nd"))
    XCTAssertEqual(TEIRenderer.lines(in: pretty).map(\.text), ["abc", "d"])
    let foreign = "<div xmlns='urn:x'><p>left</p><p>right</p></div>"
    XCTAssertEqual(XMLFormatter.formatted(foreign), foreign)
  }

  func testPageFaultsIgnoreForeignTagsAndDetectDuplicateSides() throws {
    let foreign = "<t:div xmlns:t='urn:x'><t:pb n='other'/><t:p bbox='bogus' facs='#missing'>"
      + String(repeating: "a", count: 170) + "</t:p></t:div>"
    let body = "<t:pb n='A'/>\(foreign)<t:pb n='A'/><t:p>real words</t:p>"
    let xml = "<TEI xmlns:t='\(TEIMarkup.teiNamespace)'><text><body><pb n='A/B' facs='img'/>"
      + body + "</body></text></TEI>"
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    XCTAssertEqual(TEIRenderer.faults(in: page).map(\.kind), [.sidesUnmarked])
    XCTAssertTrue(TEIRenderer.matches("A\u{A0}1", "a 1"))
    let scoped = "<TEI xmlns:t='\(TEIMarkup.teiNamespace)'><text><body><pb facs='img'/><t:gap/></body></text></TEI>"
    XCTAssertTrue(try XCTUnwrap(TEIRenderer.pages(in: scoped).first).hasMarkup)
  }

  func testFacsimileReferencesAndPointerRewritesRespectXMLWhitespace() {
    let markup = "<p xmlns:t='\(TEIMarkup.teiNamespace)'><t:w facs='#a\r\n#b'>a</t:w>"
      + "<t:w xmlns:t='urn:x' facs='#other'/><t:w facs='#c'>c</t:w></p>"
    XCTAssertEqual(TEIFacsimile.references(in: markup), ["a", "b", "c"])
    let renamed = TEIFacsimile.renamingPointers(in: markup, idMap: ["b": "new"])
    XCTAssertEqual(TEIFacsimile.references(in: renamed), ["a", "new", "c"])
  }

  func testPageWritersRespectInheritedNamespaceAndWhitespace() throws {
    let content = "<t:div><t:p>A</t:p><t:p>B</t:p></t:div>"
    let root = "<TEI xmlns:t='\(TEIMarkup.teiNamespace)'><text>"
    let xml = root + "<body><t:pb facs='a'/>" + content + "</body></text></TEI>"
    let formatted = TEIRenderer.formattingPages(in: xml)
    XCTAssertTrue(formatted.contains("<t:div>\n  <t:p>A</t:p>\n  <t:p>B</t:p>\n</t:div>"))
    let laid = try XCTUnwrap(TEIRenderer.layingPage(0, with: "<t:pb n='leaf'/>" + content, in: xml))
    XCTAssertEqual(TEIRenderer.pages(in: laid).map(\.label), ["leaf"])
    let preserved = xml.replacingOccurrences(of: "<body>", with: "<body xml:space='preserve'>")
    XCTAssertEqual(TEIRenderer.formattingPages(in: preserved), preserved)
    XCTAssertEqual(TEIRenderer.replacingPage(0, with: content, in: preserved), preserved)
    let index = TEIRenderer.buildPageRangeIndex(in: preserved)
    XCTAssertEqual(TEIRenderer.replacingPages([(0, content)], in: preserved, index: index), preserved)
    let withoutMarker = preserved.replacingOccurrences(of: "<t:pb facs='a'/>", with: "")
    XCTAssertEqual(TEIRenderer.formattingPages(in: withoutMarker), withoutMarker)
  }

  func testForeignMilestoneNameCanIntroduceLanguageAndNamespace() {
    let xml = "<x:lb xmlns:x='urn:x' xmlns:t='\(TEIMarkup.teiNamespace)' xml:lang='ar'>"
      + "<t:text><t:body>عربي</t:body></t:text></x:lb>"
    XCTAssertEqual(TEIRenderer.language(in: xml), "ar")
  }

  func testPageFaultsDistinguishSpanningElementsFromCrossedTags() {
    let xml = "<TEI><text><body><pb facs='a'/><p>first <hi>part<pb facs='b'/>"
      + "second</hi> part</p></body></text></TEI>"
    let pages = TEIRenderer.pages(in: xml)
    XCTAssertEqual(pages.count, 2)
    for page in pages {
      XCTAssertFalse(TEIRenderer.faults(in: page).contains { $0.kind == .unbalanced })
    }
    let crossed = xml.replacingOccurrences(of: "second</hi> part</p>", with: "second</p> part</hi>")
    XCTAssertTrue(TEIRenderer.pages(in: crossed).contains { page in
      TEIRenderer.faults(in: page).contains { $0.kind == .unbalanced }
    })
  }
}
#endif
