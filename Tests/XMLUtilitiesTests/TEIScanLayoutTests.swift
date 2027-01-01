import XCTest
import XMLUtilities

/// The scan's measured layout (user, 2026-10-14): the tools' block, line and
/// word zones after a page's text block, read and kept wherever its surface
/// is written; each word naming its word zones by its `@facs` (user,
/// 2026-10-15).
final class TEIScanLayoutTests: XCTestCase {
  static let service = "https://example.org/iiif/layout"
  static let layout =
    #"<zone type="block" subtype="main" points="100,100 900,100 900,200 100,200"/>"#
    + #"<zone type="line" points="100,100 900,100 900,150 100,150"/>"#
    + #"<zone xml:id="wz1" type="word" points="100,100 300,100 300,150 100,150"/>"#
  static func document(layout: String) -> String {
    #"<TEI><teiHeader><encodingDesc><tagsDecl><rendition xml:id="size-1" scheme="css">font-size:0.8rem</rendition><rendition xml:id="size-2" scheme="css">font-size:1.0029rem</rendition><rendition xml:id="leading-1" scheme="css">line-height:1.1rem</rendition><rendition xml:id="leading-2" scheme="css">line-height:1.569rem</rendition></tagsDecl></encodingDesc></teiHeader><facsimile><surface n="1" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="\#(service)/full/max/0/default.jpg" width="2000px" height="3000px"/><zone xml:id="textblock" type="textblock" points="100,100 900,100 900,900 100,900" style="font-size:40px"/>"#
      + layout + #"</surface></facsimile><text><body><pb n="1" facs="\#(service)/full/max/0/default.jpg"/><p>One<lb/></p></body></text></TEI>"#
  }

  func testAPagesLayoutIsReadAndKeptWithItsTextBlock() throws {
    let page = try XCTUnwrap(TEIRenderer.pages(in: Self.document(layout: Self.layout)).first)
    let block = try XCTUnwrap(page.textBlock)
    XCTAssertEqual(block.layout, Self.layout)
    let zones = TEIFacsimile.layout(of: block)
    XCTAssertEqual(zones.map(\.type), ["block", "line", "word"])
    XCTAssertEqual(zones[0].subtype, "main")
    XCTAssertEqual(zones[2].fractions, [0.1, 0.1, 0.3, 0.1, 0.3, 0.15, 0.1, 0.15])
    // A page's own facsimile (the editor's, the recognition's) keeps it.
    XCTAssertTrue(TEIFacsimile.block(for: page).contains(Self.layout))
  }

  /// A line's zone holds its baseline as TEI's `<path type="baseline">`
  /// (user, 2026-10-17): read with it, kept with it, never a zone of its
  /// own (no `@facs` names it).
  func testALinesBaselineIsReadAndKeptWithItsZone() throws {
    let layout =
      #"<zone type="block" subtype="main" points="100,100 900,100 900,200 100,200"/>"#
      + #"<zone type="line" points="100,100 900,100 900,150 100,150"><path type="baseline" points="100,140 900,142"/></zone>"#
      + #"<zone xml:id="wz1" type="word" points="100,100 300,100 300,150 100,150"/>"#
    let page = try XCTUnwrap(TEIRenderer.pages(in: Self.document(layout: layout)).first)
    let block = try XCTUnwrap(page.textBlock)
    XCTAssertEqual(block.layout, layout)
    let zones = TEIFacsimile.layout(of: block)
    XCTAssertEqual(zones.map(\.type), ["block", "line", "word"])
    XCTAssertEqual(zones[1].baseline, [0.1, 0.14, 0.9, 0.142])
    XCTAssertEqual(zones[0].baseline, [])
    XCTAssertEqual(zones[2].baseline, [])
    XCTAssertTrue(TEIFacsimile.block(for: page).contains(layout))
    XCTAssertEqual(page.zoneIDs.contains("wz1"), true)
  }

  func testEachWordNamesItsZonesAndKeepsThemWhenItsPageIsLaidIn() throws {
    let block = try XCTUnwrap(TEIRenderer.pages(in: Self.document(layout: Self.layout)).first?.textBlock)
    XCTAssertEqual(TEIFacsimile.layout(of: block).map(\.id), ["", "", "wz1"])
    // A word's zones, as its @facs names them; a word broken over lines
    // names its two pieces' and is one word with both.
    let words = TEIRenderer.words(of: try XCTUnwrap(TEIRenderer.pages(in: Self.document(layout: "")
      .replacingOccurrences(
        of: "<p>One<lb/></p>",
        with: ##"<p><w facs="#wz1">One</w> <w facs="#wz2 #wz3">bro-<lb break="no"/>ken</w> two<lb/></p>"##)).first))
    XCTAssertEqual(words.map(\.surface), ["One", "bro-ken", "two"])
    XCTAssertEqual(words.map(\.zones), [["wz1"], ["wz2", "wz3"], []])
    // Laid into a document, the zones' ids and the pointers to them take
    // the page's prefix; another page's zones keep theirs.
    let page = Self.document(layout: Self.layout + #"<zone xml:id="wz2" type="word" points="1,1 2,1 2,2 1,2"/>"#)
      .replacingOccurrences(of: #"<pb n="1" facs="\#(Self.service)/full/max/0/default.jpg"/>"#, with: "")
    let fragment = ##"<p><w facs="#wz1 #wz2">One</w><lb/></p>"##
    let document = Self.document(layout: "")
    let laid = try XCTUnwrap(TEIFacsimile.laying(
      page: page, fragment: fragment, over: try XCTUnwrap(TEIRenderer.pages(in: document).first), position: 1,
      in: document))
    XCTAssertTrue(laid.contains(##"<w facs="#p1-wz1 #p1-wz2">One</w>"##))
    let kept = try XCTUnwrap(TEIRenderer.pages(in: laid).first)
    XCTAssertEqual(TEIFacsimile.layout(of: try XCTUnwrap(kept.textBlock)).map(\.id), ["", "", "p1-wz1", "p1-wz2"])
    XCTAssertEqual(TEIRenderer.words(of: kept).first?.zones, ["p1-wz1", "p1-wz2"])
  }

  /// An id the page holds already placed keeps its place when the page is
  /// laid in again; one that lacks it takes it (user, 2026-10-31: Hamlet
  /// Q1's title page, its base line `p7-z-L1` laid in as `p7-p7-z-L1`).
  func testAnIdAlreadyCarryingItsPagesPlaceIsNotPrefixedAgain() throws {
    let page = Self.document(layout: Self.layout)
      .replacingOccurrences(of: #"<pb n="1" facs="\#(Self.service)/full/max/0/default.jpg"/>"#, with: "")
      .replacingOccurrences(
        of: #"<zone xml:id="textblock""#,
        with: #"<zone xml:id="p1-z-L1" ulx="100" uly="100" lrx="900" lry="150"/><zone xml:id="textblock""#)
    let fragment = ##"<p><lb facs="#p1-z-L1"/><w facs="#wz1">One</w></p>"##
    let document = Self.document(layout: "")
    let laid = try XCTUnwrap(TEIFacsimile.laying(
      page: page, fragment: fragment, over: try XCTUnwrap(TEIRenderer.pages(in: document).first), position: 1,
      in: document))
    XCTAssertTrue(laid.contains(##"<lb facs="#p1-z-L1"/><w facs="#p1-wz1">One</w>"##), laid)
    XCTAssertTrue(laid.contains(#"xml:id="p1-z-L1""#), laid)
    XCTAssertFalse(laid.contains("p1-p1-"), laid)
    let kept = try XCTUnwrap(TEIRenderer.pages(in: laid).first)
    XCTAssertEqual(TEIFacsimile.layout(of: try XCTUnwrap(kept.textBlock)).map(\.id), ["", "", "p1-wz1"])
  }

  /// A word's `@facs` names polygons of the scan's layout, which are zones of
  /// the document's facsimile but not boxes: a page whose words point at their
  /// zones is whole, one whose pointer names no zone—one pointer or one of
  /// several—is not (prod madrigal dd5cc0b2, 2026-10-17: `#p5-wz17` was
  /// reported missing while the facsimile held it). The same pages as
  /// gnorium-python `test_facsimile.test_a_pointer_names_any_zone_of_the_document`.
  func testAPointerNamesAnyZoneOfTheDocumentsFacsimile() throws {
    let layout =
      #"<zone type="block" subtype="main" points="100,100 900,100 900,200 100,200"/>"#
      + #"<zone type="line" points="100,100 900,100 900,150 100,150"/>"#
      + #"<zone xml:id="p5-wz1" type="word" points="100,100 300,100 300,150 100,150"/>"#
      + #"<zone xml:id="p5-wz2" type="word" points="310,100 500,100 500,150 310,150"/>"#
      + #"<zone xml:id="p5-wz3" type="word" points="100,160 200,160 200,200 100,200"/>"#
    func document(_ body: String) -> String {
      Self.document(layout: layout).replacingOccurrences(of: "<p>One<lb/></p>", with: body)
    }
    let body = ##"<p><w facs="#p5-wz1">One</w> <w facs="#p5-wz2 #p5-wz3">bro-<lb break="no"/>ken</w><lb/></p>"##
    let page = try XCTUnwrap(TEIRenderer.pages(in: document(body)).first)
    // The boxes are the regions of the image; the zones are all of them.
    XCTAssertTrue(page.zones.isEmpty)
    XCTAssertEqual(page.zoneIDs, ["textblock", "p5-wz1", "p5-wz2", "p5-wz3"])
    XCTAssertEqual(TEIFacsimile.references(in: page.markup), ["p5-wz1", "p5-wz2", "p5-wz3"])
    XCTAssertEqual(TEIRenderer.faults(in: page).filter { $0.kind == .zone }.count, 0)
    // A pointer to no zone: alone, or among a word's several.
    for (dangling, detail) in [("p5-wz1", "p5-wz7"), ("p5-wz3", "p5-wz9")] {
      let broken = try XCTUnwrap(
        TEIRenderer.pages(in: document(body.replacingOccurrences(of: "#" + dangling, with: "#" + detail))).first)
      XCTAssertEqual(TEIRenderer.faults(in: broken).filter { $0.kind == .zone }.map(\.detail), ["#" + detail])
    }
    // A page break's image address is no pointer to a zone.
    XCTAssertEqual(TEIFacsimile.references(in: ##"<pb facs="https://example.org/a.jpg"/><w facs='#a #b'>x</w>"##), ["a", "b"])
  }

  func testTheBodysLeadingIsTheLeadingOfTheSizeNearestTheBody() throws {
    let page = try XCTUnwrap(TEIRenderer.pages(in: Self.document(layout: "")).first)
    XCTAssertEqual(TEIRendition.bodyLeading(in: page.renditions), 1.569)
  }

  /// Extreme finite coordinates (e.g. `1e20` on a `0..1000` surface) or
  /// out-of-surface box regions are rejected rather than yielding unbounded
  /// percentages that could trap downstream integer conversions.
  func testExtremeFiniteCoordinatesAreRejected() {
    let xml = #"""
      <TEI><facsimile>
        <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
          <graphic url="\#(Self.service)/full/max/0/default.jpg" width="1e20px" height="3000px"/>
          <zone xml:id="huge" ulx="0" uly="0" lrx="1e20" lry="1000"/>
          <zone xml:id="oob" ulx="-50" uly="0" lrx="1200" lry="1000"/>
          <zone xml:id="ok" ulx="100" uly="200" lrx="400" lry="600"/>
          <zone xml:id="tb-huge" type="textblock" points="0,0 1e20,0 1e20,1000 0,1000" style="font-size:40px"/>
        </surface>
        <surface n="2" ulx="0" uly="0" lrx="1e-10" lry="1e-10">
          <zone xml:id="tiny-surface" ulx="0" uly="0" lrx="1e-11" lry="1e-11"/>
        </surface>
      </facsimile><text><body><pb n="1" facs="\#(Self.service)/full/max/0/default.jpg"/><p>A</p></body></text></TEI>
      """#
    let zones = TEIFacsimile.zones(in: xml)
    XCTAssertEqual(Set(zones.keys), ["ok"])
    XCTAssertTrue(TEIFacsimile.textBlocks(in: xml).isEmpty)

    // Direct Swift construction with extreme finite coordinates produces (0, 0, 0, 0).
    let extremeZone = TEIZone(id: "huge", ulx: 0, uly: 0, lrx: 1e20, lry: 1000)
    let pct = extremeZone.percent
    XCTAssertEqual(pct.x, 0)
    XCTAssertEqual(pct.y, 0)
    XCTAssertEqual(pct.width, 0)
    XCTAssertEqual(pct.height, 0)
    XCTAssertNil(
      TEIRenderer.regionURL(ofFacsimile: "\(Self.service)/full/max/0/default.jpg", zone: extremeZone))
    XCTAssertNil(
      TEIRenderer.fullResolutionRegionURL(ofFacsimile: "\(Self.service)/full/max/0/default.jpg", zone: extremeZone))

    let tinySpanZone = TEIZone(
      id: "tiny", ulx: 0, uly: 0, lrx: 1000, lry: 1000,
      surfaceULX: 0, surfaceULY: 0, surfaceLRX: 1e-10, surfaceLRY: 1000)
    XCTAssertEqual(tinySpanZone.percent.width, 0)

    let extremeBlock = TEITextBlock(
      id: "tb", points: [0, 0, 1e20, 0, 1e20, 1000, 0, 1000],
      frameWidth: 2000, frameHeight: 3000, body: 40)
    XCTAssertTrue(extremeBlock.fractions.isEmpty)
    XCTAssertNil(extremeBlock.size)
    XCTAssertNil(extremeBlock.typeArea)
  }

  /// Rectangular `@facs` zones referenced by `<hi>`-wrapped `<w>` and `<pc>`
  /// elements normalize to 4-corner polygons in `TEIFacsimile.wordZones(of:)`
  /// with physical block and line identity even when the surface has no
  /// measured `textblock`.
  func testWordZonesNormalizeRectangularZonesForWrappedWordsAndPunctuation() throws {
    let xml = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <facsimile>
          <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
            <graphic url="\#(Self.service)/full/max/0/default.jpg"/>
            <zone xml:id="z1" ulx="200" uly="100" lrx="230" lry="130"/>
            <zone xml:id="z2" ulx="240" uly="100" lrx="270" lry="130"/>
            <zone xml:id="z3" ulx="200" uly="140" lrx="260" lry="170"/>
            <zone xml:id="z4" ulx="20" uly="100" lrx="80" lry="130"/>
          </surface>
        </facsimile>
        <text><body>
          <pb n="1" facs="\#(Self.service)/full/max/0/default.jpg"/>
          <ab><lb/>Black text <hi rend="color(red)"><w facs="#z1">॥</w></hi> <hi rend="color(red)"><pc facs="#z2">॥</pc></hi><lb/><w facs="#z3">Next</w></ab>
          <note place="margin-left"><w facs="#z4">Gloss</w></note>
        </body></text>
      </TEI>
      """#
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml, marksWords: true).first)
    let wordZones = TEIFacsimile.wordZones(of: page)
    XCTAssertEqual(wordZones.map(\.id), ["z1", "z2", "z3", "z4"])
    XCTAssertEqual(wordZones[0].fractions, [0.2, 0.1, 0.23, 0.1, 0.23, 0.13, 0.2, 0.13])
    XCTAssertEqual(wordZones[1].fractions, [0.24, 0.1, 0.27, 0.1, 0.27, 0.13, 0.24, 0.13])
    XCTAssertEqual(wordZones[0].block, wordZones[1].block)
    XCTAssertEqual(wordZones[0].line, wordZones[1].line)
    XCTAssertEqual(wordZones[2].block, wordZones[0].block)
    XCTAssertNotEqual(wordZones[2].line, wordZones[0].line)
    XCTAssertNotEqual(wordZones[3].block, wordZones[0].block)
  }

  /// Mixed surfaces combine measured polygon word zones (preserving skew and
  /// line baselines) with rectangular `@facs` word zones (inheriting matching
  /// layout line/block/baseline), while broken rectangular words across lines
  /// receive distinct physical line indices and noncanonical surfaces normalize
  /// to `[0, 1]`.
  func testWordZonesCombineMeasuredPolygonsAndRectangularZonesWithNoncanonicalExtents() throws {
    let xml = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <facsimile>
          <surface n="1" ulx="100" uly="200" lrx="1100" lry="1200">
            <graphic url="\#(Self.service)/full/max/0/default.jpg" width="2000px" height="2000px"/>
            <zone xml:id="tb" type="textblock" points="200,300 900,300 900,900 200,900" style="font-size:40px"/>
            <zone type="block" subtype="main" points="200,300 900,300 900,900 200,900"/>
            <zone type="line" points="200,300 900,300 900,340 200,340"><path type="baseline" points="200,335 900,335"/></zone>
            <zone xml:id="wz1" type="word" points="200,302 320,304 318,338 198,336"/>
            <zone xml:id="rect-on-line" ulx="340" uly="305" lrx="460" lry="335"/>
            <zone xml:id="broken-1" ulx="200" uly="500" lrx="300" lry="530"/>
            <zone xml:id="broken-2" ulx="200" uly="550" lrx="300" lry="580"/>
          </surface>
        </facsimile>
        <text><body>
          <pb n="1" facs="\#(Self.service)/full/max/0/default.jpg"/>
          <p><lb/><w facs="#wz1">Skewed</w> <w facs="#rect-on-line">Box</w> <w facs="#broken-1 #broken-2">bro-<lb break="no"/>ken</w></p>
        </body></text>
      </TEI>
      """#
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml, marksWords: true).first)
    let zones = TEIFacsimile.wordZones(of: page)
    XCTAssertEqual(zones.map(\.id), ["wz1", "rect-on-line", "broken-1", "broken-2"])
    // Measured skewed word polygon keeps exact skew, block 0, line 0, and baseline.
    XCTAssertEqual(zones[0].block, 0)
    XCTAssertEqual(zones[0].line, 0)
    XCTAssertEqual(zones[0].baseline, [0.1, 0.135, 0.8, 0.135])
    // Rectangular zone inside layout line 0 inherits block 0, line 0, and baseline.
    XCTAssertEqual(zones[1].block, 0)
    XCTAssertEqual(zones[1].line, 0)
    XCTAssertEqual(zones[1].baseline, [0.1, 0.135, 0.8, 0.135])
    XCTAssertEqual(zones[1].fractions, [0.24, 0.105, 0.36, 0.105, 0.36, 0.135, 0.24, 0.135])
    // Broken rectangular word outside measured lines keeps block 0 with distinct line indices.
    XCTAssertEqual(zones[2].block, 0)
    XCTAssertEqual(zones[3].block, 0)
    XCTAssertNotEqual(zones[2].line, zones[0].line)
    XCTAssertNotEqual(zones[2].line, zones[3].line)
  }
}
