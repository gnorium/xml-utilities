import XCTest
import XMLUtilities

/// Namespace-aware SVG drawing extraction tests for `TEIDrawing`.
final class TEIDrawingTests: XCTestCase {
  func testRejectsForeignAndUnnamespacedSVGDocuments() {
    let foreignRoot = #"<svg xmlns="urn:other" viewBox="0 0 10 10"><path d="M0 0L1 1"/></svg>"#
    XCTAssertNil(TEIDrawing(svg: foreignRoot))

    let unnamespacedRoot = #"<svg viewBox="0 0 10 10"><path d="M0 0L1 1"/></svg>"#
    XCTAssertNil(TEIDrawing(svg: unnamespacedRoot))

    let onlyForeignPath =
      #"<svg xmlns="http://www.w3.org/2000/svg" xmlns:f="urn:other" viewBox="0 0 10 10"><f:path d="M0 0L1 1"/></svg>"#
    XCTAssertNil(TEIDrawing(svg: onlyForeignPath))
  }

  func testIgnoresForeignPathsAndGroupsWhileKeepingGenuineSVGGeometry() throws {
    let mixed = """
      <svg xmlns="http://www.w3.org/2000/svg" xmlns:f="urn:other" width="20" height="30" viewBox="0 0 20 30">
        <f:path d="M9 9L8 8"/>
        <path xmlns="" d="M7 7L6 6"/>
        <f:g>
          <f:path d="M5 5L4 4"/>
          <path xmlns="http://www.w3.org/2000/svg" d="M3 3L2 2"/>
        </f:g>
        <path fill="currentColor" d="M0 0L10 10"/>
        <g>
          <f:path d="M1 2L3 4"/>
          <path class="ink-red" fill="currentColor" fill-rule="evenodd" d="M2 2L8 8Z"/>
        </g>
      </svg>
      """
    let drawing = try XCTUnwrap(TEIDrawing(svg: mixed))
    XCTAssertEqual(drawing.width, "20")
    XCTAssertEqual(drawing.height, "30")
    XCTAssertEqual(drawing.viewBox, "0 0 20 30")
    XCTAssertEqual(
      drawing.paths,
      [
        .init(ink: "", fill: "currentColor", fillRule: "", d: "M0 0L10 10"),
        .init(ink: "ink-red", fill: "currentColor", fillRule: "evenodd", d: "M2 2L8 8Z"),
      ])

    let out = drawing.referenced
    XCTAssertTrue(out.contains(#"d="M0 0L10 10""#), out)
    XCTAssertTrue(out.contains(#"d="M2 2L8 8Z""#), out)
    for dropped in ["M9 9", "M7 7", "M5 5", "M3 3", "M1 2"] {
      XCTAssertFalse(out.contains(dropped), "Foreign geometry must not survive: \(out)")
    }
  }

  func testAcceptsPrefixedSVGNamespaceAndSkipsUnprefixedForeignDescendants() throws {
    let prefixed = """
      <s:svg xmlns:s="http://www.w3.org/2000/svg" width="12" height="16" viewBox="0 0 12 16">
        <path d="M9 9L1 1"/>
        <s:g>
          <s:path fill="currentColor" d="M1 1L11 15"/>
        </s:g>
      </s:svg>
      """
    let drawing = try XCTUnwrap(TEIDrawing(svg: prefixed))
    XCTAssertEqual(drawing.paths, [.init(ink: "", fill: "currentColor", fillRule: "", d: "M1 1L11 15")])
    XCTAssertTrue(drawing.referenced.contains(#"d="M1 1L11 15""#))
    XCTAssertFalse(drawing.referenced.contains("M9 9"))
  }
}
