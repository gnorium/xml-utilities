import XCTest
@testable import XMLUtilities

final class SameRowMarginalRenderingTests: XCTestCase {
  /// Sanskrit pothi 1v-2r embeds left/right marginal `<fw facs>` and `<seg facs>`
  /// riders inside `<ab>` without `<lb/>`: every body line and its same-row
  /// marginal stay in a single block without splitting or leaking margins.
  func testSanskritPothiSameRowMarginalsStayInOneBlockWithoutSplitting() {
    let document = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
      <teiHeader><encodingDesc><tagsDecl>
        <rendition xml:id="size-1" scheme="css">font-size:0.65rem</rendition>
        <rendition xml:id="size-2" scheme="css">font-size:1rem</rendition>
        <rendition xml:id="leading-2" scheme="css">line-height:1.2669rem</rendition>
      </tagsDecl></encodingDesc></teiHeader>
      <text><body>
      <pb n="1v-2r" facs="https://example.org/1v2r"/>
      <ab rendition="#size-2 #leading-2">
        <lb facs="#p2-z-L2"/><s xml:id="s-L2-1" part="I"><w>श्रीगणेशायनमः</w></s>
        <fw rendition="#size-1" type="header" facs="#p2-z-L1" rend="align(left)" style="margin-inline-start:-3.3338rem">त॰स॰</fw>
        <s xml:id="s-L2-2" part="M"><lb facs="#p2-z-L4"/><w>सूर्यकुतः</w></s>
        <fw rendition="#size-1" type="pageNum" facs="#p2-z-L3" rend="align(left)" style="margin-inline-start:-2.6707rem"><w>९</w></fw>
        <s xml:id="s-L4-1" part="M"><lb facs="#p2-z-L5"/><w>मुने</w>
        <lb facs="#p2-z-L7"/><w>हित्सम्भिनं</w></s>
        <seg rendition="#size-1" facs="#p2-z-L8" rend="align(left)" style="margin-inline-start:16.5267rem"><gap reason="cut" extent="1" unit="chars"/><w>ल</w></seg>
        <s xml:id="s-L7-1" part="M"><lb facs="#p2-z-L9"/><w>मनुब्रूहि</w>
        <lb facs="#p2-z-L10"/><w>किर्मविष्णति</w></s>
        <fw rendition="#size-1" type="pageNum" facs="#p2-z-L11" rend="align(left)" style="margin-inline-start:17.0294rem"><w>९</w></fw>
      </ab>
      </body></text></TEI>
      """#
    let lines = TEIRenderer.pages(in: document)[0].lines
    XCTAssertEqual(
      lines.map(\.text),
      ["श्रीगणेशायनमः", "त॰स॰", "सूर्यकुतः", "९", "मुने", "हित्सम्भिनं", "ल", "मनुब्रूहि", "किर्मविष्णति", "९"]
    )
    // Only the opening body line (L2) opens the block; no marginal breaks it.
    XCTAssertEqual(
      lines.map(\.opensBlock),
      [true, false, false, false, false, false, false, false, false, false]
    )
    // Marginals L1, L3, L8, L11 share their body line's row.
    XCTAssertEqual(
      lines.map(\.sharesLine),
      [false, true, false, true, false, false, true, false, false, true]
    )
    XCTAssertEqual(lines[1].kind, .forme(.header))
    XCTAssertEqual(lines[3].kind, .forme(.pageNumber))
    XCTAssertEqual(lines[6].kind, .text)
    XCTAssertEqual(lines[9].kind, .forme(.pageNumber))
    // Following body lines keep the block's body rend without leaking marginal offsets.
    XCTAssertFalse(lines[2].rend.contains("-3.3338"))
    XCTAssertFalse(lines[4].rend.contains("-2.6707"))
    XCTAssertFalse(lines[7].rend.contains("16.5267"))
  }

  /// Two marginal `<fw facs>` elements (or `<seg facs>` + `<fw facs>`) riding on
  /// the same body row must both attach to the row opener without splitting `<ab>`.
  func testMultipleSameRowFwMarginalsStayOnOpenerRowWithoutBreakingBlock() {
    let document = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
      <text><body>
      <pb n="1v-2r" facs="https://example.org/1v2r"/>
      <ab rendition="#size-2 #leading-2">
        <lb facs="#z-L2"/>body one
        <fw type="header" facs="#z-L1" rend="align(left)" style="margin-inline-start:-3.2rem">त॰स॰</fw>
        <fw type="pageNum" facs="#z-L11" rend="align(left)" style="margin-inline-start:17.1rem">९</fw>
        <lb facs="#z-L4"/>body two
        <seg facs="#z-L8" rend="align(left)" style="margin-inline-start:16.5rem">ल</seg>
        <fw type="pageNum" facs="#z-L12" rend="align(left)" style="margin-inline-start:17.4rem">१०</fw>
        <lb facs="#z-L5"/>body three
      </ab>
      </body></text></TEI>
      """#
    let lines = TEIRenderer.pages(in: document)[0].lines
    XCTAssertEqual(lines.map(\.text), ["body one", "त॰स॰", "९", "body two", "ल", "१०", "body three"])
    XCTAssertEqual(lines.map(\.opensBlock), [true, false, false, false, false, false, false])
    XCTAssertEqual(lines.map(\.sharesLine), [false, true, true, false, true, true, false])
    XCTAssertEqual(lines[1].kind, .forme(.header))
    XCTAssertEqual(lines[2].kind, .forme(.pageNumber))
    XCTAssertEqual(lines[4].kind, .text)
    XCTAssertEqual(lines[5].kind, .forme(.pageNumber))
  }

  /// Standalone `<fw>` pairs (signature + catchword outside a text row) keep
  /// their standalone furniture row behavior.
  func testStandaloneSignatureAndCatchwordRemainFurnitureRow() {
    let document = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
      <text><body>
      <pb n="p. 5" facs="https://example.org/p5"/>
      <fw type="sig" facs="#z-L38" rend="align(left)" style="margin-inline-start:10rem">B 2</fw>
      <fw type="catch" facs="#z-L39" rend="align(left)" style="margin-inline-start:20rem">Hath</fw>
      </body></text></TEI>
      """#
    let lines = TEIRenderer.pages(in: document)[0].lines
    XCTAssertEqual(lines.map(\.text), ["B 2", "Hath"])
    XCTAssertEqual(lines.map(\.sharesLine), [false, true])
    XCTAssertEqual(lines[0].kind, .forme(.signature))
    XCTAssertEqual(lines[1].kind, .forme(.catchword))
  }

  /// When right-hanging marginals extend past the trimmed type-area measure,
  /// `TEIPage.typeArea` widens the right margin up to the leaf's measured right
  /// margin symmetrically with `hangingLeftMargin`.
  func testHangingRightMarginWidensTypeAreaWithinLeaf() throws {
    let image = "https://example.org/pothi/full/max/0/default.jpg"
    let xml = ##"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
      <teiHeader><encodingDesc><tagsDecl>
        <rendition xml:id="text-block" scheme="css" selector="text">font-size:10px;inline-size:60em;block-size:70em;margin:10em 5em 10em 5em;max-inline-size:100em</rendition>
      </tagsDecl></encodingDesc></teiHeader>
      <facsimile>
        <surface n="1v-2r" ulx="0" uly="0" lrx="1000" lry="1000">
          <graphic url="\##(image)" width="1000px" height="1000px"/>
          <zone type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
          <zone type="textblock" points="200,100 800,100 800,800 200,800" style="font-size:10px"/>
          <zone xml:id="z-L1" ulx="200" uly="100" lrx="800" lry="120"/>
          <zone xml:id="z-L2" ulx="860" uly="105" lrx="890" lry="118"/>
        </surface>
      </facsimile>
      <text><body>
        <pb n="1v-2r" facs="\##(image)"/>
        <ab>
          <lb facs="#z-L1"/>body line
          <fw type="pageNum" facs="#z-L2" rend="align(left)" style="margin-inline-start:66rem">९</fw>
        </ab>
      </body></text></TEI>
      """##
    let area = try XCTUnwrap(TEIRenderer.pages(in: xml).first?.typeArea)
    // Right margin starts at 5em, marginal at 66rem past 60em measure requires
    // at least 7.5em (66 - 60 + 1.0 + 0.5), capped by leaf right margin (20em).
    XCTAssertGreaterThan(area.outer, 5.0)
    XCTAssertLessThanOrEqual(area.outer, 20.0)
  }

  /// On RTL pages, logical `margin-inline-start` overhangs widen the physical
  /// right margin when `< 0` and physical left margin when `>= measure`, while
  /// physical `margin-left` continues widening physical left.
  func testRTLHangingMarginsMapLogicalInlineStartAndKeepPhysicalMarginLeft() throws {
    let image = "https://example.org/rtl/full/max/0/default.jpg"
    func makeDoc(marginalStyle: String) -> String {
      ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="text-block" scheme="css" selector="text">font-size:10px;inline-size:60em;block-size:70em;margin:10em 5em 10em 5em;max-inline-size:100em</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <facsimile>
          <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
            <graphic url="\##(image)" width="1000px" height="1000px"/>
            <zone type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
            <zone type="textblock" points="200,100 800,100 800,800 200,800" style="font-size:10px"/>
            <zone xml:id="z-L1" ulx="200" uly="100" lrx="800" lry="120"/>
            <zone xml:id="z-L2" ulx="860" uly="105" lrx="890" lry="118"/>
          </surface>
        </facsimile>
        <text><body>
          <pb n="1r" facs="\##(image)"/>
          <ab>
            <lb facs="#z-L1"/>مرحبا بالعالم
            <fw type="pageNum" facs="#z-L2" style="\##(marginalStyle)">١</fw>
          </ab>
        </body></text></TEI>
        """##
    }

    // Negative logical `margin-inline-start` on RTL widens physical right (`outer` on recto), not left.
    let negLogical = try XCTUnwrap(TEIRenderer.pages(in: makeDoc(marginalStyle: "margin-inline-start:-8rem")).first?.typeArea)
    XCTAssertEqual(negLogical.left, 5.0, accuracy: 1e-9)
    XCTAssertEqual(negLogical.right, 8.5, accuracy: 1e-9)

    // Logical `margin-inline-start >= measure` on RTL widens physical left (`inner` on recto), not right.
    let posLogical = try XCTUnwrap(TEIRenderer.pages(in: makeDoc(marginalStyle: "margin-inline-start:66rem")).first?.typeArea)
    XCTAssertGreaterThan(posLogical.left, 5.0)
    XCTAssertLessThanOrEqual(posLogical.left, 20.0)
    XCTAssertEqual(posLogical.right, 5.0, accuracy: 1e-9)

    // Physical `margin-left` stays physical left even on RTL pages.
    let negPhysical = try XCTUnwrap(TEIRenderer.pages(in: makeDoc(marginalStyle: "margin-left:-8rem")).first?.typeArea)
    XCTAssertEqual(negPhysical.left, 8.5, accuracy: 1e-9)
    XCTAssertEqual(negPhysical.right, 5.0, accuracy: 1e-9)
  }
}
