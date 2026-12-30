#if !CLIENT && !os(WASI)
import XCTest
@testable import XMLUtilities

final class MultilingualSearchTests: XCTestCase {
  private func assertSearchKey(
    _ input: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertEqual(
      Array(TEISearchNormalization.foldSearchText(input).utf8), Array(expected.utf8), file: file, line: line)
    XCTAssertEqual(
      TEISearchNormalization.normalizeSearchUnits(Array(input.utf16)), Array(expected.utf16), file: file, line: line)
  }

  func testGreekFinalSigmaAndPartiallyComposedSubscripts() {
    assertSearchKey("ΛΌΓΟΣ λόγος \u{1FBE}", "λόγοσ λόγοσ ι")
    assertSearchKey("ᾳ\u{0314}\u{0342} ᾐ\u{0301} ῳ\u{0313}", "ᾇ ᾔ ᾠ")
    assertSearchKey("\u{0345}\u{0313}Α", "\u{0313}\u{0345}α")
    for scalar in 0x1F80...0x1FAF {
      guard let vowel = Unicode.Scalar(scalar) else { continue }
      let text = String(vowel)
      assertSearchKey(text.decomposedStringWithCanonicalMapping, text.lowercased().precomposedStringWithCanonicalMapping)
    }
  }

  func testIndicNuktaExclusionsAndSplitVowelsUseCanonicalKeys() {
    for value in 0x0900...0x0DFF {
      guard let scalar = Unicode.Scalar(value) else { continue }
      let text = String(scalar)
      let expected = text.precomposedStringWithCanonicalMapping
      assertSearchKey(text, expected)
      assertSearchKey(text.decomposedStringWithCanonicalMapping, expected)
    }
    assertSearchKey("क़ि क्‍षि কো", "क\u{093C}ि क्‍षि কো")
  }

  func testVedicAccentsAndViramaReorderBeforeComposition() {
    for text in ["क\u{094D}\u{093C}", "न\u{0951}\u{093C}\u{0952}", "अ\u{0951}\u{0952}"] {
      assertSearchKey(text, text.precomposedStringWithCanonicalMapping)
    }
    assertSearchKey("\u{0315}\u{0316}\u{0300}β", "\u{0316}\u{0300}\u{0315}β")
  }

  func testUnicodeLineAndSpaceSeparatorsAgreeInBytesAndUnits() {
    for space in ["\u{85}", "\u{1680}", "\u{2028}", "\u{2029}", "\u{205F}"] {
      let text = "a" + space + "b"
      assertSearchKey(text, "a b")
      XCTAssertEqual(TEIRenderer.searchablePageText(of: text), "a b")
      XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: Array(space.utf8.dropLast()), at: 0), 0)
    }
  }

  func testTransliteratedIndicCapitalsAndCombiningMarks() {
    assertSearchKey("Ṛ Ṝ Ḹ Ṅ Ṁ Ṃ Ṣ Ḍ", "ṛ ṝ ḹ ṅ ṁ ṃ ṣ ḍ")
    assertSearchKey("ṝ ḹ ṅ ṁ".decomposedStringWithCanonicalMapping, "ṝ ḹ ṅ ṁ")
  }

  func testRTLMarksKeepLetterOrderAndCanonicalizeWithinEachLetter() {
    assertSearchKey("א\u{05BC}\u{05B8}ב", "א\u{05B8}\u{05BC}ב")
    assertSearchKey("ا\u{0654}\u{064E} و\u{0654} ي\u{0654} ا\u{0655}", "أ\u{064E} ؤ ئ إ")
  }

  func testMatchesCannotStartOrEndInsideASurrogatePair() {
    let pair = Array("𐀀".utf16)
    let haystack = pair + pair
    for needle in [[pair[0]], [pair[1]], [pair[1], pair[0]]] {
      XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: needle, inFolded: haystack), 0)
    }
    XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: pair, inFolded: haystack), 2)
    assertSearchKey("𐀀Σ\u{10FFFF}", "𐀀σ\u{10FFFF}")
  }

  func testSearchJoinsIndentedBreaksWithoutErasingExplicitSpace() {
    for name in ["lb", "cb", "pb"] {
      let join = "<\(name) break='no'/>"
      let xml = "<p>re-\(join)\n <hi>  ad</hi> co--\(join)\(join)op a\(join)<space/>b</p>"
      XCTAssertEqual(TEIRenderer.searchablePageText(of: xml), "read co-op a b")
      let lines = TEIRenderer.lines(in: "<p>आ\(join)गे</p>")
      XCTAssertEqual(lines.map(\.joinsPrevious), [false, true])
    }
  }
}
#endif
