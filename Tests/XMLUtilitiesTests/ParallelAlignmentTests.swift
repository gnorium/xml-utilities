#if !CLIENT && !os(WASI)
import XCTest
@testable import XMLUtilities

final class ParallelAlignmentTests: XCTestCase {
  func testAdjacentCDATAAndDecodedWhitespaceShareTranslationGaps() throws {
    let xml = "<p>&#32;&#9;</p><p>  अ <![CDATA[  ב  ]]>&#32;ج   </p>"
      + "<p xml:space='preserve'> a <![CDATA[ b ]]></p>"
    let parallel = TEIParallel(source: xml)
    let segments = try XCTUnwrap(parallel.pages.first).segments
    XCTAssertEqual(segments.map(\.text), ["अ ב ج", " a  b "])
    let translated = try parallel.translatedPage(0, texts: ["s1": "one", "s2": " two "])
    XCTAssertTrue(translated.contains(">&#32;&#9;</p>"))
    XCTAssertTrue(translated.contains(">one</p>"))
    XCTAssertTrue(translated.contains("> two </p>"))
  }

  func testSpaceCollapseKeepsCombiningMarksAfterWhitespace() {
    let xml = "<p> \u{093E}क  \u{05B8}ב \u{0301}α </p>"
    let segment = TEIParallel(source: xml).pages.first?.segments.first
    XCTAssertEqual(segment.map { Array($0.text.utf8) }, Array("\u{093E}क \u{05B8}ב \u{0301}α".utf8))
  }

  func testEmptyPairedMarkerConsumesInterveningXMLSpaceInFragments() throws {
    let parallel = TEIParallel(source: "<pb facs='a'>\r\n </pb>Ω<pb facs='b'/>क")
    XCTAssertEqual(parallel.pages.map { $0.segments.map(\.text) }, [["Ω"], ["क"]])
    XCTAssertEqual(parallel.rawPage(0), "<pb facs='a'>\r\n </pb>Ω")
    let translated = try parallel.translatedPage(0, texts: ["s1": "B"])
    XCTAssertTrue(translated.hasSuffix(">\r\n </pb>B"))
  }

  func testForeignElementsCannotStartOpaqueOrDictionaryScopes() throws {
    let xml = "<TEI xmlns:x='urn:foreign'><text><body><pb facs='a'/>"
      + "<p>one<x:figure>two</x:figure><figure>hidden</figure>three</p>"
      + "<x:figure><pb facs='b'/><p>four</p></x:figure></body></text></TEI>"
    let parallel = TEIParallel(source: xml)
    XCTAssertEqual(parallel.pages.map { $0.segments.map(\.text) }, [["one⟦1⟧two⟦2⟧⟦3⟧three"], ["four"]])
    let dictionary = TEIParallel(
      source: "<entry xmlns:x='urn:x'><x:def>foreign</x:def><def>real</def></entry>", profile: .dictionary)
    XCTAssertEqual(dictionary.pages.first?.segments.map(\.text), ["real"])
  }

  func testLanguageResetSurvivesAcrossPageBreakInDictionary() {
    let xml = "<TEI xml:lang='fr'><text><body><div xml:lang=''><note>"
      + "<pb facs='a'/>first<pb facs='b'/>second</note></div></body></text></TEI>"
    let parallel = TEIParallel(source: xml, profile: .dictionary)
    XCTAssertEqual(parallel.pages.map { $0.segments.map(\.text) }, [["first"], ["second⟦1⟧⟦2⟧"]])
  }

  func testCanonicallyEquivalentIDsAreSeparateTranslationTargets() throws {
    let xml = "<TEI><text><body><p xml:id='é'>one</p><p xml:id='e\u{301}'>two</p></body></text></TEI>"
    let parallel = TEIParallel(source: xml)
    let translated = try parallel.translatedPage(0, texts: ["s1": "A", "s2": "B"])
    let doc = parallel.document(
      pages: [translated], title: "T",
      responsibility: .init(language: "en", languageName: "English", translator: "T", model: "M", source: "S"))
    XCTAssertTrue(TEIParallel.check(translation: doc, of: xml).isEmpty)
    XCTAssertEqual(parallel.tokenIndexByPointer.count, 2)
  }

  func testPointerAndTagIdentityIsByteExact() throws {
    let xml = "<TEI><text><body><p xml:id='é'>source</p></body></text></TEI>"
    let parallel = TEIParallel(source: xml)
    let translated = try parallel.translatedPage(0, texts: ["s1": "target"])
    let doc = parallel.document(
      pages: [translated], title: "T",
      responsibility: .init(language: "en", languageName: "English", translator: "T", model: "M", source: "S"))
    XCTAssertTrue(TEIParallel.check(translation: doc, of: xml).isEmpty)
    let wrong = doc.replacingOccurrences(of: "#é", with: "#e\u{301}")
    XCTAssertFalse(TEIParallel.check(translation: wrong, of: xml).isEmpty)
    let changedID = doc.replacingOccurrences(of: "xml:id='é'", with: "xml:id='e\u{301}'")
    XCTAssertFalse(TEIParallel.check(translation: changedID, of: xml).isEmpty)
    let violations = TEIParallel.validateTranslatedPageParity(
      proposedMarkup: wrong, label: "", facsimileURL: "", standingMarkup: doc,
      sourceSegments: parallel.pages.first?.segments)
    XCTAssertFalse(violations.isEmpty)
  }

  func testTranslatedDocumentWithPrologAndQualifiedRootIsNotWrappedAgain() {
    let xml = "<?xml version='1.0'?><!--before--><t:TEI xmlns:t='\(TEIMarkup.teiNamespace)'>"
      + "<t:teiHeader><t:p>header</t:p></t:teiHeader><t:text><t:body><t:pb facs='img'/>"
      + "<t:p corresp='#p'>text</t:p></t:body></t:text></t:TEI>"
    let source = TEIParallel.segments(ofPage: xml, label: "leaf", facsimileURL: "img")
    XCTAssertEqual(source.map(\.text), ["text"])
    let translated = TEIParallel.translatedPageSegments(ofPage: xml, label: "leaf", facsimileURL: "img")
    XCTAssertEqual(translated.map { $0.corresp }, ["#p"])
    XCTAssertTrue(TEIParallel.validateTranslatedPageParity(
      proposedMarkup: xml, label: "leaf", facsimileURL: "img", standingSegments: source).isEmpty)
    XCTAssertTrue(TEIParallel.validateTranslatedPageParity(
      proposedMarkup: xml, label: "leaf", facsimileURL: "img", standingMarkup: xml).isEmpty)
  }

  func testForeignMilestoneWrapperSpansTranslatedPagesExactlyOnce() throws {
    let xml = "<TEI xmlns:x='urn:other'><text><body><pb facs='a'/><x:lb>one"
      + "<pb facs='b'/>two</x:lb></body></text></TEI>"
    let parallel = TEIParallel(source: xml)
    let contents = try parallel.pages.enumerated().map { index, page in
      try parallel.translatedPage(index, texts: Dictionary(uniqueKeysWithValues: page.segments.map { ($0.key, $0.text) }))
    }
    guard contents.count == 2 else { return XCTFail("Expected both image pages") }
    let responsibility = TEIParallel.Responsibility(
      language: "en", languageName: "English", translator: "T", model: "M", source: "S")
    let assembled = parallel.assembleDocument(
      includedPages: [(0, contents[0]), (1, contents[1])], title: "T", responsibility: responsibility)
    XCTAssertEqual(assembled, parallel.document(pages: contents, title: "T", responsibility: responsibility))
    XCTAssertTrue(TEIParallel.validateWellFormedXML(assembled).isEmpty)
  }

  func testTruncatedCDATAIsLiteralAndPreservesRawOffsets() {
    for tail in ["क &amp; <w>", "א &amp; क"] {
      let xml = "<p><![CDATA[" + tail
      let parallel = TEIParallel(source: xml)
      XCTAssertEqual(parallel.pages.first?.segments.map(\.text), [tail])
      XCTAssertEqual(parallel.rawPage(0), xml)
    }
  }
}
#endif
