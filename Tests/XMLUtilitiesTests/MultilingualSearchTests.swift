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
      XCTAssertEqual(TEIRenderer.searchablePageText(of: "<p>a<space/>\(join)b</p>"), "a b")
      XCTAssertEqual(TEIRenderer.searchablePageText(of: "<p>a-<space/>\(join)b</p>"), "a- b")
      let lines = TEIRenderer.lines(in: "<p>आ\(join)गे</p>")
      XCTAssertEqual(lines.map(\.joinsPrevious), [false, true])
    }
  }

  func testImageLevelNonbreakingPageBreakPreservesContinuationWordsQuotesAndSnapshots() throws {
    let serviceA = "https://example.org/iiif/join-a"
    let serviceB = "https://example.org/iiif/join-b"
    let joinXML = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1r" facs="\(serviceA)/full/max/0/default.jpg"/><p>inter\
      <pb n="1v" facs="\(serviceB)/full/max/0/default.jpg" break="no"/>national</p>\
      </body></text></TEI>
      """
    let breakXML = joinXML.replacingOccurrences(of: #" break="no""#, with: "")

    let joinPages = TEIRenderer.pages(in: joinXML, marksWords: true)
    let breakPages = TEIRenderer.pages(in: breakXML, marksWords: true)
    XCTAssertEqual(joinPages.count, 2)
    XCTAssertFalse(joinPages[0].joinsPrevious)
    XCTAssertTrue(joinPages[1].joinsPrevious)
    XCTAssertEqual(joinPages[1].lines.first?.joinsPrevious, true)
    XCTAssertFalse(breakPages[1].joinsPrevious)
    XCTAssertEqual(breakPages[1].lines.first?.joinsPrevious, false)

    // Snapshot tokens distinguish breaking vs nonbreaking image-level <pb>.
    XCTAssertNotEqual(TEIPageSnapshot.token(of: joinPages[0]), TEIPageSnapshot.token(of: breakPages[0]))
    XCTAssertNotEqual(TEIPageSnapshot.token(of: joinPages[1]), TEIPageSnapshot.token(of: breakPages[1]))

    // Reconstructed word surface and cross-page quote ranges join across the nonbreaking <pb>.
    XCTAssertEqual(TEIRenderer.words(of: joinPages[0]).map(\.surface), ["inter"])
    XCTAssertEqual(TEIRenderer.words(of: joinPages[1]).map(\.surface), [])
    let anchor = TEIWordPosition(line: 1, word: 1, surface: "international")
    let marks = try XCTUnwrap(
      TEIRenderer.quote(in: joinPages, frameID: serviceA, start: anchor, end: anchor))
    XCTAssertEqual(marks[serviceA]?.filter { $0.kind == .title }.map(\.range), [0..<5])
    XCTAssertEqual(marks[serviceB]?.filter { $0.kind == .title }.map(\.range), [0..<8])

    // Cached reread (>= 256 KiB) preserves joinsPrevious across both cached and highlighted readings.
    let pad = "<!--" + String(repeating: "p", count: TEIRenderer.PageIndex.threshold + 512) + "-->"
    let largeJoinXML = joinXML.replacingOccurrences(of: "</body>", with: pad + "</body>")
    _ = TEIRenderer.pages(in: largeJoinXML, marksWords: false)
    let reread = TEIRenderer.pages(in: largeJoinXML, highlights: marks, marksWords: true)
    XCTAssertTrue(reread[1].joinsPrevious)
    XCTAssertEqual(reread[1].lines.first?.joinsPrevious, true)
  }

  func testJapaneseKanaVoicedMarksAndDecomposedLatinDiacriticsNormalizeIdentically() {
    // All Japanese Hiragana and Katakana voiced / semi-voiced canonical pairs.
    for value in 0x3040...0x30FF {
      guard let scalar = Unicode.Scalar(value) else { continue }
      let text = String(scalar)
      let nfc = text.precomposedStringWithCanonicalMapping
      let nfd = text.decomposedStringWithCanonicalMapping
      if nfc != nfd {
        assertSearchKey(nfd, nfc)
        assertSearchKey(nfc, nfc)
      }
    }
    assertSearchKey("か\u{3099} は\u{309A} カ\u{3099} ハ\u{309A} ウ\u{3099}", "が ぱ ガ パ ヴ")

    // Decomposed Latin diacritics including dot-below, mixed combining order, and Latin Extended-B.
    assertSearchKey("e\u{0323} E\u{0323} Ẹ", "ẹ ẹ ẹ")
    assertSearchKey("a\u{0323} i\u{0323} o\u{0323} u\u{0323}", "ạ ị ọ ụ")
    assertSearchKey("ê\u{0323} e\u{0302}\u{0323} e\u{0323}\u{0302} Ệ", "ệ ệ ệ ệ")
    assertSearchKey("é\u{0323}", "ẹ\u{0301}")
    assertSearchKey("e\u{0323}\u{0301}", "ẹ\u{0301}")
    assertSearchKey("a\u{030C} Ǎ s\u{0326} Ș ẛ ſ\u{0307}", "ǎ ǎ ș ș ṡ ṡ")

    // Bidirectional match counting on decomposed vs precomposed haystacks and needles.
    let kanaPairs = [("がっこう", "か\u{3099}っこう"), ("ぱん", "は\u{309A}ん"), ("ẹlẹ", "e\u{0323}le\u{0323}")]
    for (composed, decomposed) in kanaPairs {
      let cUnits = TEIRenderer.normalizeSearchUnits(Array(composed.utf16))
      let dUnits = TEIRenderer.normalizeSearchUnits(Array(decomposed.utf16))
      XCTAssertEqual(cUnits, dUnits)
      XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: cUnits, inFolded: dUnits), 1)
      XCTAssertEqual(TEIRenderer.countNonOverlappingMatches(needleFolded: dUnits, inFolded: cUnits), 1)
    }
  }
}
#endif
