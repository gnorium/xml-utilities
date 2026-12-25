import XCTest

@testable import XMLUtilities

/// Regression tests for Wave 21 WP-21H (Audit #26 Findings #3, #4, #6–#12):
/// tokenized TEIFacsimile, nesting depth guards, stack-based tag balancing,
/// namespace-aware parsing & dispatch, entity-decoded pointers, XML escaping,
/// bidi strong-RTL detection, adaptive IIIF `pct:`, and exact IIIF service IDs.
final class Wave21XMLAuditTests: XCTestCase {

  // MARK: - #3: Tokenized TEIFacsimile & TEIMarkup.elementSpans

  func testFacsimileIgnoresCommentedElementsAndClosingSurfaceInComment() throws {
    let service = "https://example.org/iiif/book1"
    let xml = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <!-- <teiHeader><encodingDesc><tagsDecl><rendition xml:id="fake" scheme="css">font-size:2em</rendition></tagsDecl></encodingDesc></teiHeader> -->
        <teiHeader><encodingDesc><tagsDecl><rendition xml:id="size-1" scheme="css">font-size:1rem</rendition></tagsDecl></encodingDesc></teiHeader>
        <!-- <facsimile><surface n="fake" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="https://example.org/iiif/fake/full/max/0/default.jpg"/><zone xml:id="fake-z" ulx="1" uly="1" lrx="10" lry="10"/></surface></facsimile> -->
        <facsimile>
          <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
            <!-- </surface><graphic url="https://example.org/iiif/wrong/full/max/0/default.jpg"/> -->
            <!-- <zone xml:id="comment-z" ulx="5" uly="5" lrx="20" lry="20"/> -->
            <!-- <zone type="line" points="1,1 2,1 2,2 1,2"/> -->
            <!-- <zone type="leaf" points="0,0 100,0 100,100 0,100"/> -->
            <graphic url="\(service)/full/max/0/default.jpg" width="2000px" height="3000px"/>
            <zone xml:id="real-z" ulx="100" uly="200" lrx="300" lry="400"/>
            <zone xml:id="tb1" type="textblock" points="100,100 900,100 900,900 100,900" style="font-size:40px"/>
            <zone type = "line" points="100,100 900,100 900,150 100,150"><path type="baseline" points="100,140 900,140"/></zone>
            <zone type = "leaf" points="50,50 950,50 950,950 50,950"/>
          </surface>
        </facsimile>
        <text><body><pb n="1" facs="\(service)/full/max/0/default.jpg"/><p>Hello</p></body></text>
      </TEI>
      """

    XCTAssertFalse(TEIFacsimile.blocks(in: xml).contains("fake-z"))
    XCTAssertTrue(TEIFacsimile.blocks(in: xml).contains("real-z"))

    let zones = TEIFacsimile.zones(in: xml)
    XCTAssertEqual(Set(zones.keys), ["real-z"])

    let zoneIDs = TEIFacsimile.zoneIDs(in: TEIFacsimile.blocks(in: xml))
    XCTAssertEqual(zoneIDs, ["real-z", "tb1"])

    let blocks = TEIFacsimile.textBlocks(in: xml)
    XCTAssertEqual(blocks.count, 1)
    let block = try XCTUnwrap(blocks.first)
    XCTAssertEqual(block.frameURL, "\(service)/full/max/0/default.jpg")
    XCTAssertEqual(TEIFacsimile.layout(of: block).count, 1)
    XCTAssertEqual(TEIFacsimile.layout(of: block).first?.type, "line")
    XCTAssertEqual(block.paperWidth, 1800, accuracy: 0.01)

    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    let foundSurface = TEIFacsimile.surface(of: page, in: xml)
    XCTAssertTrue(foundSurface.contains("real-z"))
    XCTAssertFalse(foundSurface.contains("fake-z"))

    let header = try XCTUnwrap(TEIRenderer.declaredHeader(of: xml))
    XCTAssertTrue(header.contains("size-1"))
    XCTAssertFalse(header.contains("fake"))
  }

  func testFacsimileHandlesPrefixedTEISelfClosingFacsimileAndEmptyRemoval() throws {
    let service = "https://example.org/iiif/prefixed"
    let prefixed = """
      <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0">
        <t:facsimile>
          <t:surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
            <t:graphic url="\(service)/full/max/0/default.jpg" width="1000px" height="1000px"/>
            <t:zone xml:id="z1" ulx="100" uly="100" lrx="400" lry="400"/>
            <t:zone xml:id="tb" type = "textblock" points="100,100 900,100 900,900 100,900" style="font-size:20px"/>
            <t:zone type = "word" xml:id="w1" points="100,100 200,100 200,150 100,150"/>
          </t:surface>
        </t:facsimile>
        <t:text><t:body><t:pb n="1" facs="\(service)/full/max/0/default.jpg"/><t:p>Hi</t:p></t:body></t:text>
      </t:TEI>
      """
    XCTAssertEqual(Set(TEIFacsimile.zones(in: prefixed).keys), ["z1"])
    XCTAssertEqual(TEIFacsimile.zoneIDs(in: prefixed), ["z1", "tb", "w1"])
    let tb = try XCTUnwrap(TEIFacsimile.textBlocks(in: prefixed).first)
    XCTAssertEqual(tb.frameURL, "\(service)/full/max/0/default.jpg")
    XCTAssertTrue(tb.layout.contains("w1"))

    // Self-closing <facsimile/> expands cleanly; removing its only surface drops the empty facsimile.
    let selfClosingDoc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <!-- </teiHeader> -->
        <teiHeader/>
        <!-- <facsimile><surface n="c"/></facsimile> -->
        <facsimile/>
        <text><body><pb n="1" facs="\(service)/full/max/0/default.jpg"/><p>Hi</p></body></text>
      </TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: selfClosingDoc).first)
    let surface = #"<surface n="1" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="\#(service)/full/max/0/default.jpg"/><zone xml:id="z1" ulx="10" uly="10" lrx="20" lry="20"/></surface>"#
    let added = try XCTUnwrap(TEIFacsimile.replacingSurface("", with: surface, of: page, in: selfClosingDoc))
    XCTAssertTrue(added.contains("<facsimile>\(surface)</facsimile>"), added)
    XCTAssertTrue(added.contains("<!-- <facsimile><surface n=\"c\"/></facsimile> -->"))

    let removed = try XCTUnwrap(TEIFacsimile.replacingSurface(surface, with: "", of: page, in: added))
    XCTAssertTrue(TEIFacsimile.blocks(in: removed).isEmpty)
    XCTAssertTrue(removed.contains("<!-- <facsimile><surface n=\"c\"/></facsimile> -->"))
    XCTAssertTrue(removed.contains("<!-- </teiHeader> -->"))

    // Inserting a new facsimile when none exists skips a commented-out </teiHeader>.
    let noFacDoc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <!-- </teiHeader> -->
        <teiHeader><fileDesc/></teiHeader>
        <text><body><pb n="1" facs="\(service)/full/max/0/default.jpg"/><p>Hi</p></body></text>
      </TEI>
      """
    let noFacPage = try XCTUnwrap(TEIRenderer.pages(in: noFacDoc).first)
    let inserted = try XCTUnwrap(TEIFacsimile.replacingSurface("", with: surface, of: noFacPage, in: noFacDoc))
    let headerEnd = try XCTUnwrap(inserted.range(of: "</teiHeader>", options: .backwards)?.upperBound)
    let facStart = try XCTUnwrap(inserted.range(of: "<facsimile>")?.lowerBound)
    XCTAssertGreaterThan(facStart, headerEnd)
  }

  // MARK: - #4: Nesting Depth Guards & Iterative Traversals

  func testDeepNestingBeyondLimitRejectedAcrossParsersProjectionEncodingAndFormatter() {
    let withinLimit = String(repeating: "<seg>", count: 512) + "ok" + String(repeating: "</seg>", count: 512)
    let okRoot = TEIMarkup.document(withinLimit)
    XCTAssertFalse(okRoot.exceededNestingLimit)
    XCTAssertEqual(okRoot.textContent, "ok")

    let deep = String(repeating: "<seg>", count: 600) + "deep" + String(repeating: "</seg>", count: 600)
    let deepRoot = TEIMarkup.document(deep)
    XCTAssertTrue(deepRoot.exceededNestingLimit)
    XCTAssertTrue(deepRoot.children.isEmpty)
    XCTAssertEqual(deepRoot.textContent, "")

    XCTAssertTrue(TEIRenderer.lines(in: deep).isEmpty)
    let deepProjection = TEIProjection.of(markup: deep)
    XCTAssertEqual(deepProjection.size, 0)
    XCTAssertTrue(deepProjection.units.isEmpty)

    let deepPage = TEIPage(label: "1", facsimileURL: "", lines: [], markup: deep)
    XCTAssertNil(TEIRenderer.encoding(of: deepPage, at: TEIWordPlace(line: 1, word: 1)))
    XCTAssertNil(TEIRenderer.encoding(of: deepPage, element: 0))

    XCTAssertEqual(XMLFormatter.formatted(deep), deep)
    XCTAssertEqual(XMLFormatter.prettified(deep), deep)
  }

  func testSyntheticAncestorsManualDeepTreeAndUnmatchedClosingTagsAreGuarded() {
    let manyAncestors = (0..<600).map { _ in TEIMarkup.Ancestor(name: "div") }
    let ancRoot = TEIMarkup.document("<p>hello</p>", ancestors: manyAncestors)
    XCTAssertTrue(ancRoot.exceededNestingLimit)
    XCTAssertTrue(ancRoot.children.isEmpty)

    let deepDoc =
      "<TEI><text><body>"
      + String(repeating: "<div>", count: 600)
      + #"<pb n="1" facs="https://example.org/iiif/p1/full/max/0/default.jpg"/><p>hello</p>"#
      + String(repeating: "</div>", count: 600)
      + "</body></text></TEI>"
    let pages = TEIRenderer.pages(in: deepDoc)
    XCTAssertEqual(pages.count, 1)
    XCTAssertTrue(pages[0].lines.isEmpty)

    // Independently constructed deep TEIMarkup.Element tree must not overflow TEIProjection / TEIEncoding / textContent.
    let manualRoot = TEIMarkup.Element(name: "root")
    var cursor = manualRoot
    for _ in 0..<600 {
      let child = TEIMarkup.Element(name: "seg")
      cursor.children.append(.element(child))
      cursor = child
    }
    cursor.children.append(.text("leaf"))
    let proj = TEIProjection(manualRoot)
    XCTAssertEqual(proj.size, 0)
    XCTAssertTrue(TEIRenderer.elements(of: manualRoot).isEmpty)
    XCTAssertEqual(manualRoot.textContent, "")

    // Repeated unmatched closing tags in XMLFormatter must not build a 600-deep chain.
    let unmatchedCloses = String(repeating: "</a>", count: 600)
    XCTAssertEqual(XMLFormatter.formatted(unmatchedCloses), unmatchedCloses)
    XCTAssertEqual(XMLFormatter.prettified(unmatchedCloses), unmatchedCloses)

    let mixedDepth = String(repeating: "<a>", count: 300) + String(repeating: "</b>", count: 300)
    XCTAssertEqual(XMLFormatter.formatted(mixedDepth), mixedDepth)
    XCTAssertEqual(XMLFormatter.prettified(mixedDepth), mixedDepth)
  }

  func testTEIEncodingParentIndexPreservesFullAncestryWithoutQuadraticCopying() throws {
    let depth = 200
    let markup = "<p>" + String(repeating: "<seg>", count: depth) + "<w>hello</w>" + String(repeating: "</seg>", count: depth) + "</p>"
    let page = TEIPage(label: "1", facsimileURL: "", lines: [], markup: markup)
    let enc = try XCTUnwrap(TEIRenderer.encoding(of: page, at: TEIWordPlace(line: 1, word: 1)))
    XCTAssertEqual(enc.count, depth + 2)  // p + 200 seg + w
    XCTAssertEqual(enc.first?.element, "p")
    XCTAssertEqual(enc.first?.relation, .around)
    XCTAssertEqual(enc.last?.element, "w")
    XCTAssertEqual(enc.last?.relation, .own)
  }

  // MARK: - #6: Stack-Based Tag Balancing

  func testStackBasedTagBalanceRejectsCrossedNestingAndOrderSwapsWhilePreservingSlices() {
    XCTAssertTrue(TEIRenderer.breaksMarkup("<a><b></a></b>", from: "<p>x</p>"))
    XCTAssertNotNil(TEIRenderer.unbalancedElement(in: "<a><b></a></b>"))
    XCTAssertTrue(TEIRenderer.breaksMarkup("<p><a><b></a></b></p>", from: "<p>x</p>"))
    XCTAssertTrue(TEIRenderer.breaksMarkup("</p><p>x", from: "<p>x</p>"))
    XCTAssertTrue(TEIRenderer.breaksMarkup("<div><p>x</hi></p></div>", from: "<div><p>x</p></div>"))

    // Swapping boundary close or open order is rejected.
    XCTAssertTrue(TEIRenderer.breaksMarkup("x</div></p><div><p>y", from: "x</p></div><div><p>y"))
    XCTAssertTrue(TEIRenderer.breaksMarkup("<p><div>y", from: "<div><p>y"))

    // Valid page slices and <gap></gap> remain accepted.
    XCTAssertFalse(TEIRenderer.breaksMarkup("x</p></div><div><p>edited<gap></gap>", from: "x</p></div><div><p>y"))
    XCTAssertNil(TEIRenderer.unbalancedElement(in: "<p>ok<gap></gap></p>"))

    // Repairing a pre-existing crossed tag is allowed.
    XCTAssertFalse(TEIRenderer.breaksMarkup("<div><p><b>x</b></p>", from: "<div><p><b>x</p>"))
  }

  // MARK: - #7: Namespace-Aware Parsing & Dispatch

  func testNamespaceAwareDispatchIgnoresForeignElementsAndKeepsTEIAndMathML() throws {
    let foreignBreak = #"<p>hello<x:lb xmlns:x="urn:other"/>world</p>"#
    XCTAssertEqual(TEIRenderer.lines(in: foreignBreak).map(\.text), ["helloworld"])
    let foreignProj = TEIProjection.of(markup: foreignBreak)
    XCTAssertEqual(foreignProj.units.map(\.surface), ["helloworld"])
    XCTAssertEqual(foreignProj.units.map(\.line), [1])

    let teiBreak = #"<p>hello<tei:lb xmlns:tei="http://www.tei-c.org/ns/1.0"/>world</p>"#
    XCTAssertEqual(TEIRenderer.lines(in: teiBreak).map(\.text), ["hello", "world"])
    let teiProj = TEIProjection.of(markup: teiBreak)
    XCTAssertEqual(teiProj.units.map(\.surface), ["hello", "world"])
    XCTAssertEqual(teiProj.units.map(\.line), [1, 2])

    // Foreign <x:space> and <x:gap> do not trigger TEI limits or gap lines.
    let foreignSpaceAndGap = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0" xmlns:x="urn:other">
        <text><body>
          <pb n="1" facs="https://example.org/iiif/ns/full/max/0/default.jpg"/>
          <p>one<x:gap reason="fake"/><x:space quantity="999999"/>two</p>
        </body></text>
      </TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: foreignSpaceAndGap).first)
    XCTAssertEqual(page.lines.map(\.text), ["onetwo"])

    // Foreign <x:rendition> is ignored while TEI <rendition> is read.
    let mixedRenditions = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0" xmlns:x="urn:other">
        <teiHeader><encodingDesc><tagsDecl>
          <x:rendition xml:id="foreign" scheme="css">font-size:2em</x:rendition>
          <rendition xml:id="real" scheme="css">font-size:1.5em</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <text><body/></text>
      </TEI>
      """
    let decls = TEIRendition.declarations(of: mixedRenditions)
    XCTAssertNil(decls["foreign"])
    XCTAssertEqual(decls["real"], "css:font-size=1.5em")

    // MathML inside <formula> renders and projects cleanly; foreign <x:math> does not.
    let mathMarkup = #"<p><formula><math xmlns="http://www.w3.org/1998/Math/MathML"><mi>x</mi><mo>=</mo><mn>1</mn></math></formula></p>"#
    let mathLines = TEIRenderer.lines(in: mathMarkup)
    XCTAssertEqual(mathLines.count, 1)
    if case .math(let m) = mathLines[0].runs.first?.kind {
      XCTAssertEqual(m.runs.map(\.text), ["x", "=", "1"])
    } else {
      XCTFail("Expected MathML run")
    }
    XCTAssertEqual(TEIProjection.of(markup: mathMarkup).units.map(\.surface), ["x", "=", "1"])

    let foreignMath = #"<p><formula><x:math xmlns:x="urn:other"><x:mi>x</x:mi></x:math></formula></p>"#
    XCTAssertTrue(TEIProjection.of(markup: foreignMath).units.isEmpty)
  }

  // MARK: - #8: Entity-Decoded Attribute Pointers & Re-Escaping

  func testEntityEncodedPointersAndIDsDecodeResolveAndReEscape() throws {
    let service = "https://example.org/iiif/ent"
    let xml = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="size-1" scheme="css">font-size:1rem</rendition>
          <rendition xml:id="leading-1" scheme="css">line-height:1.4rem</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <facsimile>
          <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
            <graphic url="\(service)/full/max/0/default.jpg"/>
            <zone xml:id="z&#49;" ulx="100" uly="100" lrx="300" lry="300"/>
            <zone xml:id="a&amp;b" ulx="400" uly="400" lrx="600" lry="600"/>
          </surface>
        </facsimile>
        <text><body>
          <pb n="1" facs="\(service)/full/max/0/default.jpg"/>
          <p rendition="&#35;size-1 &#35;leading-1"><figure facs="&#35;z1"/><figure facs="&#35;a&amp;b"/></p>
        </body></text>
      </TEI>
      """

    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    XCTAssertEqual(page.zoneIDs, ["z1", "a&b"])
    XCTAssertEqual(TEIFacsimile.references(in: page.markup), ["z1", "a&b"])
    XCTAssertTrue(TEIRenderer.faults(in: page).filter { $0.kind == .zone }.isEmpty)

    let blockXML = TEIFacsimile.block(for: page.markup, zones: page.zones)
    XCTAssertTrue(blockXML.contains(#"xml:id="z1""#))
    XCTAssertTrue(blockXML.contains(#"xml:id="a&amp;b""#))

    let renamedPtrs = TEIFacsimile.renamingPointers(
      in: #"<figure facs="&#35;z1 &#35;a&amp;b"/>"#, named: ["z1", "a&b"], prefix: "p2-", place: "p2-")
    XCTAssertEqual(renamedPtrs, ##"<figure facs="#p2-z1 #p2-a&amp;b"/>"##)

    let layoutXML = #"<zone xml:id="w&#49;" type="word" points="1,1 2,1 2,2 1,2"/><zone xml:id="a&amp;b" type="word" points="1,1 2,1 2,2 1,2"/>"#
    XCTAssertEqual(TEIFacsimile.layoutIDs(in: layoutXML), ["w1", "a&b"])
    let renamedLayout = TEIFacsimile.renamingLayoutIDs(in: layoutXML, prefix: "p3-", place: "p3-")
    XCTAssertTrue(renamedLayout.contains(#"xml:id="p3-w1""#))
    XCTAssertTrue(renamedLayout.contains(#"xml:id="p3-a&amp;b""#))

    let renamedRend = TEIRendition.renamingRenditionPointers(
      in: #"<p rendition="&#35;size-1 &#35;r&amp;1">x</p>"#, ["size-1": "size-9", "r&1": "r&2"])
    XCTAssertEqual(renamedRend, ##"<p rendition="#size-9 #r&amp;2">x</p>"##)

    let bodyLeading = TEIRendition.bodyLeading(
      in: ["size-a": "css:font-size=1rem", "leading-b": "css:line-height=1.45rem"],
      markup: #"<p rendition="&#35;size-a &#35;leading-b">x</p>"#)
    XCTAssertEqual(bodyLeading, 1.45)
  }

  // MARK: - #9: XML Attribute & Text Control-Char Escaping

  func testXMLFormatterEscapesWhitespaceControlsInAttributesAndCRInText() {
    XCTAssertEqual(XMLFormatter.escapingAttribute("a\tb\nc\rd"), "a&#9;b&#10;c&#13;d")
    let sample = "a\tb\nc\rd&<>\"'"
    XCTAssertEqual(XMLFormatter.decodingEntities(XMLFormatter.escapingAttribute(sample)), sample)

    XCTAssertEqual(XMLFormatter.escapingText("a\tb\nc\rd&<>\"'"), "a\tb\nc&#13;d&amp;&lt;&gt;\"'")
    let header = TEIRendition.header(["title": "css:font-size=2em"])
    XCTAssertTrue(header.contains(#"<rendition xml:id="title" scheme="css">font-size:2em;</rendition>"#))
  }

  // MARK: - #10: Bidi First-Strong-RTL Detection

  func testFirstStrongRTLSkipsDigitsPunctuationMarksAndBOM() {
    func isRTL(_ text: String) -> Bool {
      TEIRenderer.isFirstStrongRTL([TEILine(kind: .text, text: text)])
    }

    XCTAssertFalse(isRTL("١٢٣ Hello"))
    XCTAssertFalse(isRTL("۰۱۲ Hello"))
    XCTAssertFalse(isRTL("؛ Hello"))
    XCTAssertFalse(isRTL("\u{FEFF}Hello"))
    XCTAssertFalse(isRTL("\u{064E}Hello"))
    XCTAssertFalse(isRTL("\u{200E}مرحبا"))

    XCTAssertTrue(isRTL("123 مرحبا"))
    XCTAssertTrue(isRTL("١٢٣ مرحبا"))
    XCTAssertTrue(isRTL("שלום"))
    XCTAssertTrue(isRTL("\u{200F}123"))
    XCTAssertTrue(isRTL("\u{061C}123"))

    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{0661}"), 0)
    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{06F0}"), 0)
    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{061B}"), 0)
    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{FEFF}"), 0)
    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{200F}"), -1)
    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{061C}"), -1)
    XCTAssertEqual(TEIRenderer.strongDirection(of: "\u{200E}"), 1)
  }

  // MARK: - #11: Adaptive IIIF `pct:` & Failable `region(_:)`

  func testRegionUsesAdaptiveNonScientificPrecisionAndRejectsInvalidZones() {
    let tiny = TEIZone(
      id: "tiny", ulx: 0, uly: 0, lrx: 1, lry: 1,
      surfaceULX: 0, surfaceULY: 0, surfaceLRX: 400_000, surfaceLRY: 400_000)
    let region = TEIRenderer.region(tiny)
    XCTAssertEqual(region, "pct:0,0,0.00025,0.00025")
    XCTAssertFalse(region?.contains("e") ?? true)
    XCTAssertFalse(region?.contains("E") ?? true)

    let url = TEIRenderer.regionURL(
      ofFacsimile: "https://example.org/iiif/big/full/max/0/default.jpg", zone: tiny)
    XCTAssertEqual(url, "https://example.org/iiif/big/pct:0,0,0.00025,0.00025/!600,600/0/default.jpg")
    XCTAssertEqual(
      TEIRenderer.fullResolutionRegionURL(
        ofFacsimile: "https://example.org/iiif/big/full/max/0/default.jpg", zone: tiny),
      "https://example.org/iiif/big/pct:0,0,0.00025,0.00025/full/0/default.jpg")

    // Right/bottom edge tiny zone never rounds past 100%.
    let edgeTiny = TEIZone(
      id: "edge", ulx: 399_999, uly: 399_999, lrx: 400_000, lry: 400_000,
      surfaceULX: 0, surfaceULY: 0, surfaceLRX: 400_000, surfaceLRY: 400_000)
    XCTAssertEqual(TEIRenderer.region(edgeTiny), "pct:99.99975,99.99975,0.00025,0.00025")

    // Invalid zones and non-positive fitting return nil.
    let invalid = TEIZone(id: "bad", ulx: 0, uly: 0, lrx: 1e20, lry: 1000)
    XCTAssertNil(TEIRenderer.region(invalid))
    XCTAssertNil(TEIRenderer.regionURL(ofFacsimile: "https://example.org/iiif/big/full/max/0/default.jpg", zone: invalid))
    XCTAssertNil(
      TEIRenderer.fullResolutionRegionURL(
        ofFacsimile: "https://example.org/iiif/big/full/max/0/default.jpg", zone: invalid))
    XCTAssertNil(
      TEIRenderer.regionURL(
        ofFacsimile: "https://example.org/iiif/big/full/max/0/default.jpg", zone: tiny, fitting: 0))
    XCTAssertNil(
      TEIRenderer.regionURL(
        ofFacsimile: "https://example.org/iiif/big/full/max/0/default.jpg", zone: tiny, fitting: -100))
  }

  // MARK: - #12: Exact IIIF Image API Service ID Parsing

  func testServiceIDStripsTrailingIIIFRequestAndPreservesBareServiceIDs() {
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/full/max/0/default.jpg"),
      "https://example.org/iiif/book")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/pct:10,20,30,40/!600,600/0/default.jpg"),
      "https://example.org/iiif/book")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/100,200,300,400/max/90/gray.png"),
      "https://example.org/iiif/book")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/square/full/!0/default.webp"),
      "https://example.org/iiif/book")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/full/^max/22.5/bitonal.tif"),
      "https://example.org/iiif/book")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/full/pct:50/0/color.jp2"),
      "https://example.org/iiif/book")

    // Bare service ID containing `/full/` stays untouched; trailing request strips only the request.
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/full/iiif/book"),
      "https://example.org/full/iiif/book")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/full/iiif/book/full/1300,/0/default.jpg"),
      "https://example.org/full/iiif/book")

    // Host named `full` or malformed IIIF segments are not stripped.
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://full/max/0/default.jpg"),
      "https://full/max/0/default.jpg")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/pct:0,0,0,0/max/0/default.jpg"),
      "https://example.org/iiif/book/pct:0,0,0,0/max/0/default.jpg")
    XCTAssertEqual(
      TEIRenderer.serviceID(ofFacsimile: "https://example.org/iiif/book/full/max/361/default.jpg"),
      "https://example.org/iiif/book/full/max/361/default.jpg")
  }
}
