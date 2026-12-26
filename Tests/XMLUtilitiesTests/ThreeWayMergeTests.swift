import XCTest

@testable import XMLUtilities

/// `ThreeWayMerge`: two corrections from one text merge, as diff3 merges
/// them, where an unchanged line stands between them; where they touch the
/// same or neighboring lines, a person decides.
final class ThreeWayMergeTests: XCTestCase {
  static let base = "<div>\n  <p>One</p>\n  <p>Two</p>\n  <p>Three</p>\n</div>"

  private func merged(_ ours: String, _ theirs: String) -> String? {
    if case .merged(let text) = ThreeWayMerge.merge(base: Self.base, ours: ours, theirs: theirs) { return text }
    return nil
  }

  /// Lines with an unchanged line between them merge; neighboring lines
  /// conflict, as in diff3 and Git. Leading indentation is preserved verbatim (`F06`).
  func testOnlyLinesApartMerge() {
    let one = Self.base.replacingOccurrences(of: "One", with: "Uno")
    XCTAssertEqual(
      merged(one, Self.base.replacingOccurrences(of: "Three", with: "Tres")),
      "<div>\n  <p>Uno</p>\n  <p>Two</p>\n  <p>Tres</p>\n</div>")
    XCTAssertNil(merged(one, Self.base.replacingOccurrences(of: "Two", with: "Dos")))
  }

  func testALineAddedBesideALineChangedMerges() {
    let ours = Self.base.replacingOccurrences(of: "<p>One</p>", with: "<p>Uno</p>")
    let theirs = Self.base.replacingOccurrences(of: "  <p>Three</p>", with: "  <p>Two and a half</p>\n  <p>Three</p>")
    XCTAssertEqual(
      merged(ours, theirs),
      "<div>\n  <p>Uno</p>\n  <p>Two</p>\n  <p>Two and a half</p>\n  <p>Three</p>\n</div>")
  }

  func testTheSameLineChangedTwoWaysConflicts() {
    XCTAssertNil(merged(
      Self.base.replacingOccurrences(of: "Two", with: "Dos"), Self.base.replacingOccurrences(of: "Two", with: "Deux")))
  }

  /// Two lines put in at one place: which goes first is a guess.
  func testTwoInsertionsAtOnePlaceConflict() {
    XCTAssertNil(merged(
      Self.base.replacingOccurrences(of: "  <p>Two</p>", with: "  <p>A</p>\n  <p>Two</p>"),
      Self.base.replacingOccurrences(of: "  <p>Two</p>", with: "  <p>B</p>\n  <p>Two</p>")))
  }

  /// One side replaces two lines, the other changes one of them.
  func testAChangeInsideAnotherConflicts() {
    XCTAssertNil(merged(
      Self.base.replacingOccurrences(of: "  <p>One</p>\n  <p>Two</p>", with: "  <p>One and two</p>"),
      Self.base.replacingOccurrences(of: "Two", with: "Dos")))
  }

  /// With `exact: true`, canonically equivalent NFC and NFD spellings differ at
  /// the UTF-8 byte level, so NFC→NFD edits are preserved across early returns,
  /// line matching, and hunk reconciliation rather than silently dropped.
  func testExactMergePreservesNFCVsNFDEdits() {
    let nfc = "caf\u{E9}"
    let nfd = "cafe\u{301}"
    XCTAssertNotEqual(Array(nfc.utf8), Array(nfd.utf8))

    // Early-return path: one side changes NFC to NFD, the other is unchanged.
    if case .merged(let text) = ThreeWayMerge.merge(base: nfc, ours: nfd, theirs: nfc, exact: true) {
      XCTAssertEqual(Array(text.utf8), Array(nfd.utf8))
    } else {
      XCTFail("expected merged NFD result when ours converts NFC to NFD")
    }
    if case .merged(let text) = ThreeWayMerge.merge(base: nfc, ours: nfc, theirs: nfd, exact: true) {
      XCTAssertEqual(Array(text.utf8), Array(nfd.utf8))
    } else {
      XCTFail("expected merged NFD result when theirs converts NFC to NFD")
    }

    // Multi-line merge: ours converts line 2 NFC->NFD, theirs edits line 4.
    let baseDoc = "head\n  \(nfc)\nmiddle\ntail"
    let oursDoc = "head\n  \(nfd)\nmiddle\ntail"
    let theirsDoc = "head\n  \(nfc)\nmiddle\nTAIL"
    let expectedDoc = "head\n  \(nfd)\nmiddle\nTAIL"
    if case .merged(let text) = ThreeWayMerge.merge(base: baseDoc, ours: oursDoc, theirs: theirsDoc, exact: true) {
      XCTAssertEqual(Array(text.utf8), Array(expectedDoc.utf8))
    } else {
      XCTFail("expected merged document keeping both the NFD edit and line 4 edit")
    }

    // Conflict when both sides modify the same line differently (NFD vs text edit).
    let theirsConflict = "head\n  \(nfc)!\nmiddle\ntail"
    if case .conflict(let lines) = ThreeWayMerge.merge(
      base: baseDoc, ours: oursDoc, theirs: theirsConflict, exact: true)
    {
      XCTAssertEqual(lines.map { Array($0.utf8) }, [Array("  \(nfc)".utf8)])
    } else {
      XCTFail("expected conflict when ours changes NFC->NFD and theirs edits the same line")
    }

    // Both sides make the same NFC->NFD edit: merges cleanly preserving NFD bytes.
    if case .merged(let text) = ThreeWayMerge.merge(base: baseDoc, ours: oursDoc, theirs: oursDoc, exact: true) {
      XCTAssertEqual(Array(text.utf8), Array(oursDoc.utf8))
    } else {
      XCTFail("expected identical NFD edits on both sides to merge")
    }
  }
}
