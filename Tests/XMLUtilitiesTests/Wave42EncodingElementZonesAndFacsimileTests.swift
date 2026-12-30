import XCTest

@testable import XMLUtilities

/// Wave 42 WP-42A unit tests covering Audit #42 findings F16, F19, F20, F22, and F23:
/// - `TEIEncoding.choiceID` ancestry for sibling, asymmetric, and nested `<choice>` elements (F22)
/// - Multi-polygon `TEIElementZone` and `TEIRenderer.elementZones(of:)` for copy evidence,
///   glossable `<figure>`, and directly `@facs`-anchored non-word elements (F19)
/// - `TEIFacsimile` noncanonical surface extent normalization and degenerate-extent rejection (F23)
/// - `TEIPageSnapshot.token(of:header:)` pure-Swift RFC 6234 SHA-256 determinism, multi-page
///   parity, and sensitivity to markup/geometry/rendition/header changes (F16, F20)
final class Wave42EncodingElementZonesAndFacsimileTests: XCTestCase {
  private static let serviceA = "https://example.org/iiif/p1"
  private static let serviceB = "https://example.org/iiif/p2"

  private func assertPolygonsEqual(
    _ actual: [[Double]],
    _ expected: [[Double]],
    accuracy: Double = 1e-9,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertEqual(actual.count, expected.count, "polygon count mismatch", file: file, line: line)
    for (polyIndex, (a, e)) in zip(actual, expected).enumerated() {
      XCTAssertEqual(a.count, e.count, "vertex coordinate count mismatch at polygon \(polyIndex)", file: file, line: line)
      for (coordIndex, (av, ev)) in zip(a, e).enumerated() {
        XCTAssertEqual(
          av, ev, accuracy: accuracy,
          "coordinate mismatch at polygon \(polyIndex) index \(coordIndex)",
          file: file, line: line)
      }
    }
  }

  // MARK: - F22: TEIEncoding.choiceID

  func testMultipleSiblingChoicesInsideWordReceiveDistinctChoiceIDs() throws {
    let tei = """
      <TEI><text><body>\
      <pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <p><w><choice><orig>olde</orig><reg>old</reg></choice><choice><orig>ſ</orig><reg>s</reg></choice></w></p>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let words = TEIRenderer.words(of: page)
    XCTAssertEqual(words.count, 1)

    let encodings = try XCTUnwrap(TEIRenderer.encoding(of: page, at: words[0].place))
    XCTAssertNil(encodings.first { $0.element == "p" }?.choiceID)
    XCTAssertNil(encodings.first { $0.element == "w" }?.choiceID)

    let choices = encodings.filter { $0.element == "choice" }
    XCTAssertEqual(choices.count, 2)
    let firstChoiceID = try XCTUnwrap(choices[0].choiceID)
    let secondChoiceID = try XCTUnwrap(choices[1].choiceID)
    XCTAssertNotEqual(firstChoiceID, secondChoiceID)
    XCTAssertLessThan(firstChoiceID, secondChoiceID)

    let origs = encodings.filter { $0.element == "orig" }
    let regs = encodings.filter { $0.element == "reg" }
    XCTAssertEqual(origs.map(\.text), ["olde", "ſ"])
    XCTAssertEqual(regs.map(\.text), ["old", "s"])
    XCTAssertEqual(origs[0].choiceID, firstChoiceID)
    XCTAssertEqual(regs[0].choiceID, firstChoiceID)
    XCTAssertEqual(origs[1].choiceID, secondChoiceID)
    XCTAssertEqual(regs[1].choiceID, secondChoiceID)
  }

  func testAsymmetricSiblingChoicesKeepSeparateChoiceIDs() throws {
    let tei = """
      <TEI><text><body>\
      <pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <p><w><choice><orig>a</orig></choice><choice><reg>b</reg></choice></w></p>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let word = try XCTUnwrap(TEIRenderer.words(of: page).first)
    let encodings = try XCTUnwrap(TEIRenderer.encoding(of: page, at: word.place))

    let orig = try XCTUnwrap(encodings.first { $0.element == "orig" })
    let reg = try XCTUnwrap(encodings.first { $0.element == "reg" })
    XCTAssertNotNil(orig.choiceID)
    XCTAssertNotNil(reg.choiceID)
    XCTAssertNotEqual(orig.choiceID, reg.choiceID, "asymmetric choices must never share a choiceID")
  }

  func testNestedChoicesAssignNearestEnclosingChoiceID() throws {
    let tei = """
      <TEI><text><body>\
      <pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <p><w><choice><abbr><choice><orig>yͤ</orig><reg>ye</reg></choice></abbr><expan>the</expan></choice></w></p>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let word = try XCTUnwrap(TEIRenderer.words(of: page).first)
    let encodings = try XCTUnwrap(TEIRenderer.encoding(of: page, at: word.place))

    let choices = encodings.filter { $0.element == "choice" }
    XCTAssertEqual(choices.count, 2)
    let outerID = try XCTUnwrap(choices[0].choiceID)
    let innerID = try XCTUnwrap(choices[1].choiceID)
    XCTAssertLessThan(outerID, innerID)

    XCTAssertEqual(encodings.first { $0.element == "abbr" }?.choiceID, outerID)
    XCTAssertEqual(encodings.first { $0.element == "expan" }?.choiceID, outerID)
    XCTAssertEqual(encodings.first { $0.element == "orig" }?.choiceID, innerID)
    XCTAssertEqual(encodings.first { $0.element == "reg" }?.choiceID, innerID)
  }

  func testChoiceAroundWordAndStandaloneReadingsOutsideChoice() throws {
    let tei = """
      <TEI><text><body>\
      <pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <p><choice><sic><w>teh</w></sic><corr>the</corr></choice> <w><orig>bare</orig></w></p>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let words = TEIRenderer.words(of: page)
    XCTAssertEqual(words.map(\.surface), ["teh", "bare"])

    let first = try XCTUnwrap(TEIRenderer.encoding(of: page, at: words[0].place))
    let choiceID = try XCTUnwrap(first.first { $0.element == "choice" }?.choiceID)
    XCTAssertNil(first.first { $0.element == "p" }?.choiceID)
    XCTAssertEqual(first.first { $0.element == "sic" }?.choiceID, choiceID)
    XCTAssertEqual(first.first { $0.element == "w" }?.choiceID, choiceID)
    XCTAssertEqual(first.first { $0.element == "corr" }?.choiceID, choiceID)

    let second = try XCTUnwrap(TEIRenderer.encoding(of: page, at: words[1].place))
    XCTAssertNil(second.first { $0.element == "orig" }?.choiceID)

    // Default initializer preserves nil choiceID.
    let direct = TEIEncoding(element: "orig", attributes: [], text: "bare", relation: .within, parent: "w")
    XCTAssertNil(direct.choiceID)
  }

  // MARK: - F19: Multi-Polygon TEIElementZone

  func testProvenanceNoteWithDisjointZonesReturnsIndependentPolygonsWithoutUnioning() throws {
    let tei = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader/>
        <facsimile><surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <zone xml:id="z1" ulx="100" uly="100" lrx="200" lry="120"/>\
      <zone xml:id="z2" ulx="100" uly="180" lrx="200" lry="200"/>\
      </surface></facsimile>
      <text><body><pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <note type="provenance" facs="#z1 #z2 #z1">Ex libris</note>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let elementZones = TEIRenderer.elementZones(of: page)
    XCTAssertEqual(elementZones.count, 1)
    XCTAssertEqual(elementZones[0].element, 0)
    assertPolygonsEqual(
      elementZones[0].polygons,
      [
        [0.1, 0.1, 0.2, 0.1, 0.2, 0.12, 0.1, 0.12],
        [0.1, 0.18, 0.2, 0.18, 0.2, 0.2, 0.1, 0.2],
      ])
  }

  func testProvenanceNoteInheritingDescendantLineBreaksPreservesIndependentPolygons() throws {
    let tei = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader/>
        <facsimile><surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <zone xml:id="z-L1" ulx="100" uly="120" lrx="400" lry="160"/>\
      <zone xml:id="z-L2" ulx="150" uly="200" lrx="550" lry="250"/>\
      <zone xml:id="z-L3" ulx="160" uly="260" lrx="520" lry="300"/>\
      </surface></facsimile>
      <text><body><pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <lb facs="#z-L1"/><note type="binding" subtype="copy">BOUND BY MACDONALD</note>\
      <note type="provenance"><lb facs="#z-L2"/>Ex libris<lb facs="#z-L3"/>69304</note>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let elementZones = TEIRenderer.elementZones(of: page)
    XCTAssertEqual(elementZones.count, 2)
    assertPolygonsEqual(
      elementZones[0].polygons,
      [[0.1, 0.12, 0.4, 0.12, 0.4, 0.16, 0.1, 0.16]])
    assertPolygonsEqual(
      elementZones[1].polygons,
      [
        [0.15, 0.2, 0.55, 0.2, 0.55, 0.25, 0.15, 0.25],
        [0.16, 0.26, 0.52, 0.26, 0.52, 0.3, 0.16, 0.3],
      ])
  }

  func testGlossableFiguresAndAnchoredNonWordElementsExposePolygonsWhileExcludingTokensAndBreaks() throws {
    let tei = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader/>
        <facsimile><surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <zone xml:id="z-fig-1" ulx="200" uly="100" lrx="800" lry="400"/>\
      <zone xml:id="z-fig-2" ulx="250" uly="420" lrx="750" lry="520"/>\
      <zone xml:id="z-lb" ulx="100" uly="550" lrx="900" lry="580"/>\
      <zone xml:id="z-w" ulx="100" uly="550" lrx="200" lry="580"/>\
      <zone xml:id="z-gap" ulx="220" uly="550" lrx="320" lry="580"/>\
      <zone xml:id="z-date" ulx="340" uly="550" lrx="440" lry="580"/>\
      <zone xml:id="z-fw" ulx="460" uly="600" lrx="560" lry="630"/>\
      <zone xml:id="z-stamp" ulx="600" uly="700" lrx="700" lry="780"/>\
      </surface></facsimile>
      <text><body><pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <figure type="device" facs="#z-fig-1"><figDesc>Printer device.</figDesc></figure>\
      <figure type="ornament"><graphic url="https://example.org/orn.svg" facs="#z-fig-2"/></figure>\
      <figure type="caption-only"><head><w facs="#z-w">Caption</w></head></figure>\
      <p><lb facs="#z-lb"/><w facs="#z-w">Word</w><pc facs="#z-w">.</pc>\
      <gap reason="damaged" facs="#z-gap"/><date when="1603" facs="#z-date">1603</date>\
      <fw type="catch" facs="#z-fw">The</fw><stamp facs="#z-stamp">BM</stamp></p>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei, marksWords: true).first)
    let elementZones = TEIRenderer.elementZones(of: page)

    // Verify figure 1 matches its exact TEILine.element index from marksWords.
    let figureLine = try XCTUnwrap(page.lines.first {
      if case .figure(let type, _, _) = $0.kind { return type == "device" }
      return false
    })
    let figureElementIndex = try XCTUnwrap(figureLine.element)
    let figureEntry = try XCTUnwrap(elementZones.first { $0.element == figureElementIndex })
    assertPolygonsEqual(figureEntry.polygons, [[0.2, 0.1, 0.8, 0.1, 0.8, 0.4, 0.2, 0.4]])

    // Verify every resolved element name via encoding(of:element:).
    let names: [String] = try elementZones.map { entry in
      let enc = try XCTUnwrap(TEIRenderer.encoding(of: page, element: entry.element))
      return try XCTUnwrap(enc.first { $0.relation == .own }?.element)
    }
    XCTAssertEqual(names, ["figure", "figure", "gap", "date", "fw", "stamp"])
    XCTAssertFalse(names.contains("lb"))
    XCTAssertFalse(names.contains("w"))
    XCTAssertFalse(names.contains("pc"))
  }

  func testElementZonesPreservesSkewedMeasuredLayoutPolygonDirectly() throws {
    let tei = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader/>
        <facsimile><surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(Self.serviceA)/full/max/0/default.jpg" width="2000px" height="3000px"/>\
      <zone xml:id="tb" type="textblock" points="100,100 900,100 900,900 100,900" style="font-size:40px"/>\
      <zone type="block" subtype="main" points="100,100 900,100 900,200 100,200"/>\
      <zone xml:id="skewed-stamp" type="line" points="100,100 300,120 290,170 90,150"/>\
      </surface></facsimile>
      <text><body><pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <stamp facs="#skewed-stamp">OWNER</stamp>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let elementZones = TEIRenderer.elementZones(of: page)
    XCTAssertEqual(elementZones.count, 1)
    assertPolygonsEqual(
      elementZones[0].polygons,
      [[0.1, 0.1, 0.3, 0.12, 0.29, 0.17, 0.09, 0.15]])
  }

  // MARK: - F23: Noncanonical Surface Extent Normalization & Degenerate Guards

  func testNoncanonicalSurfaceNormalizesBoxAndPolygonZonesIdentically() throws {
    // Surface extends from (100, 200) to (2100, 1200): width = 2000, height = 1000.
    // Center is (1100, 700) -> (0.5, 0.5).
    // Rectangle [600, 450, 1600, 950] -> [0.25, 0.25, 0.75, 0.75].
    let tei = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader/>
        <facsimile><surface n="1" ulx="100" uly="200" lrx="2100" lry="1200">\
      <graphic url="\(Self.serviceA)/full/max/0/default.jpg" width="2000px" height="1000px"/>\
      <zone xml:id="box-center" ulx="600" uly="450" lrx="1600" lry="950"/>\
      <zone xml:id="tb" type="textblock" points="600,450 1600,450 1600,950 600,950" style="font-size:20px"/>\
      <zone type="block" subtype="main" points="600,450 1600,450 1600,950 600,950"/>\
      <zone xml:id="poly-center" type="line" points="600,450 1600,450 1600,950 600,950">\
      <path type="baseline" points="600,700 1600,700"/></zone>\
      <zone xml:id="wz-center" type="word" points="1100,700 1600,700 1600,950 1100,950"/>\
      </surface></facsimile>
      <text><body><pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>\
      <figure facs="#box-center"/><stamp facs="#poly-center">MARK</stamp>\
      </body></text></TEI>
      """
    let page = try XCTUnwrap(TEIRenderer.pages(in: tei).first)
    let boxZone = try XCTUnwrap(page.zones["box-center"])
    let normBox = try XCTUnwrap(boxZone.normalizedBox)
    XCTAssertEqual(normBox.left, 0.25, accuracy: 1e-12)
    XCTAssertEqual(normBox.top, 0.25, accuracy: 1e-12)
    XCTAssertEqual(normBox.right, 0.75, accuracy: 1e-12)
    XCTAssertEqual(normBox.bottom, 0.75, accuracy: 1e-12)
    XCTAssertEqual((normBox.left + normBox.right) / 2, 0.5, accuracy: 1e-12)
    XCTAssertEqual((normBox.top + normBox.bottom) / 2, 0.5, accuracy: 1e-12)

    let block = try XCTUnwrap(page.textBlock)
    let expectedRect = [0.25, 0.25, 0.75, 0.25, 0.75, 0.75, 0.25, 0.75]
    assertPolygonsEqual([block.fractions], [expectedRect], accuracy: 1e-12)

    let layoutZones = TEIFacsimile.layout(of: block)
    XCTAssertEqual(layoutZones.count, 3)
    assertPolygonsEqual([layoutZones[1].fractions], [expectedRect], accuracy: 1e-12)
    XCTAssertEqual(layoutZones[1].baseline, [0.25, 0.5, 0.75, 0.5])
    assertPolygonsEqual([layoutZones[2].fractions], [[0.5, 0.5, 0.75, 0.5, 0.75, 0.75, 0.5, 0.75]], accuracy: 1e-12)

    // Element zones normalize box-center and poly-center identically.
    let elementZones = TEIRenderer.elementZones(of: page)
    XCTAssertEqual(elementZones.count, 2)
    assertPolygonsEqual(elementZones[0].polygons, [expectedRect], accuracy: 1e-12)
    assertPolygonsEqual(elementZones[1].polygons, [expectedRect], accuracy: 1e-12)
  }

  func testDegenerateAndNonFiniteSurfaceExtentsFailClosed() {
    let degenerateXML = """
      <TEI><facsimile>
        <surface n="eq-x" ulx="100" uly="200" lrx="100" lry="1200">
          <graphic url="\(Self.serviceA)/full/max/0/default.jpg" width="1000px" height="1000px"/>
          <zone xml:id="z-eq-x" ulx="100" uly="250" lrx="100" lry="300"/>
          <zone xml:id="tb-eq-x" type="textblock" points="100,250 100,250 100,300 100,300"/>
        </surface>
        <surface n="rev-x" ulx="500" uly="0" lrx="100" lry="1000">
          <zone xml:id="z-rev-x" ulx="200" uly="100" lrx="400" lry="200"/>
        </surface>
        <surface n="rev-y" ulx="0" uly="800" lrx="1000" lry="200">
          <zone xml:id="z-rev-y" ulx="100" uly="300" lrx="400" lry="500"/>
        </surface>
        <surface n="nan" ulx="NaN" uly="0" lrx="1000" lry="1000">
          <zone xml:id="z-nan" ulx="100" uly="100" lrx="400" lry="400"/>
        </surface>
        <surface n="missing">
          <zone xml:id="z-missing" ulx="100" uly="100" lrx="400" lry="400"/>
        </surface>
        <surface n="malformed-points" ulx="0" uly="0" lrx="1000" lry="1000">
          <zone xml:id="tb-bad" type="textblock" points="100,200,300 400,500 600,700,800"/>
        </surface>
      </facsimile><text><body><pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/><p>Text</p></body></text></TEI>
      """
    XCTAssertTrue(TEIFacsimile.zones(in: degenerateXML).isEmpty)
    XCTAssertTrue(TEIFacsimile.textBlocks(in: degenerateXML).isEmpty)

    // Direct Swift construction with degenerate surface extents must fail closed everywhere.
    let eqXZone = TEIZone(
      id: "z1", ulx: 100, uly: 200, lrx: 150, lry: 300,
      surfaceULX: 100, surfaceULY: 200, surfaceLRX: 100, surfaceLRY: 1200)
    XCTAssertNil(eqXZone.normalizedBox)
    XCTAssertNil(eqXZone.normalizedPolygon)
    XCTAssertEqual(eqXZone.percent.width, 0)

    let revYZone = TEIZone(
      id: "z2", ulx: 100, uly: 200, lrx: 400, lry: 300,
      surfaceULX: 0, surfaceULY: 1000, surfaceLRX: 1000, surfaceLRY: 200)
    XCTAssertNil(revYZone.normalizedBox)
    XCTAssertNil(revYZone.normalizedPolygon)

    let nanZone = TEIZone(
      id: "z3", ulx: 100, uly: 200, lrx: 400, lry: 300,
      surfaceULX: .nan, surfaceULY: 0, surfaceLRX: 1000, surfaceLRY: 1000)
    XCTAssertNil(nanZone.normalizedBox)
    XCTAssertNil(nanZone.normalizedPolygon)

    let badBlock = TEITextBlock(
      id: "tb", points: [100, 100, 900, 100, 900, 900, 100, 900],
      surfaceULX: 500, surfaceULY: 0, surfaceLRX: 100, surfaceLRY: 1000,
      layout: #"<zone type="line" points="100,100 900,100 900,200 100,200"/>"#)
    XCTAssertTrue(badBlock.fractions.isEmpty)
    XCTAssertTrue(TEIFacsimile.layout(of: badBlock).isEmpty)
    XCTAssertEqual(TEIFacsimile.surface([eqXZone], textBlock: badBlock, label: "1", frameURL: Self.serviceA), "")

    // Normalized coordinates guard rejects odd lengths, reversed spans, and non-finite inputs.
    XCTAssertNil(TEIFacsimile.normalizedCoordinates([100, 200, 300], surfaceULX: 0, surfaceULY: 0, surfaceLRX: 1000, surfaceLRY: 1000))
    XCTAssertNil(TEIFacsimile.normalizedCoordinates([100, 200], surfaceULX: 1000, surfaceULY: 0, surfaceLRX: 1000, surfaceLRY: 1000))
    XCTAssertNil(TEIFacsimile.normalizedCoordinates([.infinity, 200], surfaceULX: 0, surfaceULY: 0, surfaceLRX: 1000, surfaceLRY: 1000))

    // Degenerate zone referenced by <lb> on a page without measured layout is skipped, never [0,0,0,0,0,0,0,0].
    let validBlock = TEITextBlock(id: "tb", points: [100, 100, 900, 100, 900, 900, 100, 900])
    let pageWithDegenerateZone = TEIPage(
      label: "1", facsimileURL: Self.serviceA, lines: [],
      markup: ##"<p><lb facs="#bad"/>Hello</p>"##,
      zones: ["bad": eqXZone], textBlock: validBlock)
    XCTAssertTrue(TEIFacsimile.layout(of: pageWithDegenerateZone).isEmpty)
    XCTAssertTrue(TEIRenderer.elementZones(of: TEIPage(
      label: "1", facsimileURL: Self.serviceA, lines: [],
      markup: ##"<figure facs="#bad"/>"##,
      zones: ["bad": eqXZone])).isEmpty)
  }

  // MARK: - F16 / F20: TEIPageSnapshot & Pure-Swift RFC 6234 SHA-256

  func testPureSwiftSHA256MatchesOfficialRFC6234Vectors() {
    XCTAssertEqual(
      TEIPageSnapshot.sha256Hex(""),
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    XCTAssertEqual(
      TEIPageSnapshot.sha256Hex("abc"),
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    XCTAssertEqual(
      TEIPageSnapshot.sha256Hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
      "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    XCTAssertEqual(
      TEIPageSnapshot.sha256Hex(
        "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
      ),
      "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1")
    // 55-byte (single-block boundary) and 64-byte (exact-block boundary) inputs.
    XCTAssertEqual(
      TEIPageSnapshot.sha256Hex(String(repeating: "a", count: 55)),
      "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318")
    XCTAssertEqual(
      TEIPageSnapshot.sha256Hex(String(repeating: "a", count: 64)),
      "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb")
  }

  func testSnapshotTokenFormatDeterminismAndSensitivity() throws {
    func makeDoc(
      facsimileURL: String = "\(Self.serviceA)/full/max/0/default.jpg",
      markup: String = ##"<ab><lb facs="#z1"/><w>A</w><lb facs="#z2"/><w>B</w><lb facs="#z3"/><w>C</w></ab>"##,
      z2ULY: Int = 200,
      wordPolygon: String = "100,200 300,200 300,250 100,250",
      rendition: String = "font-size:1rem"
    ) -> String {
      """
      <TEI><teiHeader><encodingDesc><tagsDecl>\
      <rendition xml:id="r1" scheme="css">\(rendition)</rendition>\
      </tagsDecl></encodingDesc></teiHeader>\
      <facsimile><surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(facsimileURL)" width="2000px" height="3000px"/>\
      <zone xml:id="z1" ulx="100" uly="100" lrx="900" lry="150"/>\
      <zone xml:id="z2" ulx="100" uly="\(z2ULY)" lrx="900" lry="\(z2ULY + 50)"/>\
      <zone xml:id="z3" ulx="100" uly="300" lrx="900" lry="350"/>\
      <zone xml:id="tb" type="textblock" points="100,100 900,100 900,900 100,900" style="font-size:40px"/>\
      <zone xml:id="wz1" type="word" points="\(wordPolygon)"/>\
      </surface></facsimile>\
      <text><body><pb n="1" facs="\(facsimileURL)"/>\(markup)</body></text></TEI>
      """
    }

    let basePage = try XCTUnwrap(TEIRenderer.pages(in: makeDoc()).first)
    let baseToken = TEIPageSnapshot.token(of: basePage)

    // Strict "v2:<32 lowercase hex>" format.
    XCTAssertTrue(baseToken.hasPrefix("v2:"))
    let hex = String(baseToken.dropFirst(3))
    XCTAssertEqual(hex.count, 32)
    XCTAssertTrue(hex.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) })

    // Deterministic across independent parses and equivalent IIIF sizing parameters for the same service.
    let reparsed = try XCTUnwrap(TEIRenderer.pages(in: makeDoc()).first)
    XCTAssertEqual(TEIPageSnapshot.token(of: reparsed), baseToken)
    let resizedIIIF = try XCTUnwrap(
      TEIRenderer.pages(in: makeDoc(facsimileURL: "\(Self.serviceA)/full/1300,/0/default.jpg")).first)
    XCTAssertEqual(TEIPageSnapshot.token(of: resizedIIIF), baseToken)

    // F16 reproducer: removing the first line must invalidate the snapshot token.
    let removedLine = try XCTUnwrap(
      TEIRenderer.pages(in: makeDoc(markup: ##"<ab><lb facs="#z2"/><w>B</w><lb facs="#z3"/><w>C</w></ab>"##)).first)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: removedLine), baseToken)

    // Moving a box zone must invalidate the snapshot token.
    let movedBox = try XCTUnwrap(TEIRenderer.pages(in: makeDoc(z2ULY: 220)).first)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: movedBox), baseToken)

    // Moving a measured word polygon in textBlock.layout must invalidate the snapshot token.
    let movedPolygon = try XCTUnwrap(
      TEIRenderer.pages(in: makeDoc(wordPolygon: "100,210 300,210 300,260 100,260")).first)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: movedPolygon), baseToken)

    // Changing a rendition declaration must invalidate the snapshot token.
    let changedRendition = try XCTUnwrap(TEIRenderer.pages(in: makeDoc(rendition: "font-size:1.2rem")).first)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: changedRendition), baseToken)

    // Changing service ID must invalidate the snapshot token.
    let otherService = try XCTUnwrap(
      TEIRenderer.pages(in: makeDoc(facsimileURL: "\(Self.serviceB)/full/max/0/default.jpg")).first)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: otherService), baseToken)

    // Header categories/renditions slice sensitivity.
    let headerWithTaxA = """
      <teiHeader><fileDesc><titleStmt><title>Title A</title></titleStmt></fileDesc>\
      <encodingDesc><classDecl><taxonomy xml:id="reg"><category xml:id="arch"><catDesc>Archaic</catDesc></category></taxonomy></classDecl></encodingDesc></teiHeader>
      """
    let headerWithTaxAOtherTitle = """
      <teiHeader><fileDesc><titleStmt><title>Title B</title></titleStmt></fileDesc>\
      <encodingDesc><classDecl><taxonomy xml:id="reg"><category xml:id="arch"><catDesc>Archaic</catDesc></category></taxonomy></classDecl></encodingDesc></teiHeader>
      """
    let headerWithTaxB = """
      <teiHeader><encodingDesc><classDecl><taxonomy xml:id="reg"><category xml:id="arch"><catDesc>Obsolete</catDesc></category></taxonomy></classDecl></encodingDesc></teiHeader>
      """
    let tokenTaxA = TEIPageSnapshot.token(of: basePage, header: headerWithTaxA)
    let tokenTaxAOtherTitle = TEIPageSnapshot.token(of: basePage, header: headerWithTaxAOtherTitle)
    let tokenTaxB = TEIPageSnapshot.token(of: basePage, header: headerWithTaxB)
    XCTAssertNotEqual(tokenTaxA, baseToken)
    XCTAssertEqual(tokenTaxA, tokenTaxAOtherTitle)
    XCTAssertNotEqual(tokenTaxA, tokenTaxB)
  }

  func testSnapshotTokenMatchesBetweenFullMultiPageDocumentAndSinglePageDocument() throws {
    let surfaceA = """
      <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(Self.serviceA)/full/max/0/default.jpg" width="2000px" height="3000px"/>\
      <zone xml:id="p1-z1" ulx="100" uly="100" lrx="900" lry="150"/>\
      </surface>
      """
    let surfaceB = """
      <surface n="2" ulx="0" uly="0" lrx="1000" lry="1000">\
      <graphic url="\(Self.serviceB)/full/max/0/default.jpg" width="2000px" height="3000px"/>\
      <zone xml:id="p2-z1" ulx="120" uly="140" lrx="880" lry="190"/>\
      <zone xml:id="p2-tb" type="textblock" points="100,100 900,100 900,900 100,900" style="font-size:40px"/>\
      <zone xml:id="p2-wz1" type="word" points="120,140 300,140 300,190 120,190"/>\
      </surface>
      """
    let renditions = #"<teiHeader><encodingDesc><tagsDecl><rendition xml:id="r1" scheme="css">font-size:1rem</rendition></tagsDecl></encodingDesc></teiHeader>"#
    let fullDoc = """
      <TEI>\(renditions)<facsimile>\(surfaceA)\(surfaceB)</facsimile>\
      <text><body>\
      <pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/><p><lb facs="#p1-z1"/><w>First</w></p>\
      <pb n="2" facs="\(Self.serviceB)/full/max/0/default.jpg"/><p><lb facs="#p2-z1"/><w facs="#p2-wz1">Second</w></p>\
      </body></text></TEI>
      """
    let singlePageBDoc = """
      <TEI>\(renditions)<facsimile>\(surfaceB)</facsimile>\
      <text><body>\
      <pb n="2" facs="\(Self.serviceB)/full/max/0/default.jpg"/><p><lb facs="#p2-z1"/><w facs="#p2-wz1">Second</w></p>\
      </body></text></TEI>
      """
    let pagesFromFull = TEIRenderer.pages(in: fullDoc)
    XCTAssertEqual(pagesFromFull.count, 2)
    let pageBFromSingle = try XCTUnwrap(TEIRenderer.pages(in: singlePageBDoc).first)

    XCTAssertEqual(
      TEIPageSnapshot.token(of: pagesFromFull[1]),
      TEIPageSnapshot.token(of: pageBFromSingle),
      "single-page ReaderParts slice and full multi-page document must produce the identical snapshot token")

    // Editing page 1's zone must not invalidate page 2's snapshot token.
    let editedPage1Doc = fullDoc.replacingOccurrences(of: #"uly="100" lrx="900""#, with: #"uly="110" lrx="900""#)
    let editedPages = TEIRenderer.pages(in: editedPage1Doc)
    XCTAssertNotEqual(TEIPageSnapshot.token(of: editedPages[0]), TEIPageSnapshot.token(of: pagesFromFull[0]))
    XCTAssertEqual(TEIPageSnapshot.token(of: editedPages[1]), TEIPageSnapshot.token(of: pagesFromFull[1]))
  }
}
