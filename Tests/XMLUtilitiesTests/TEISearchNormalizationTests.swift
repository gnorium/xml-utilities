import XCTest
import XMLUtilities

/// Unit tests for the WASI-safe shared
/// `TEISearchNormalization` rules used by both server `ReaderPages` indexing
/// and Embedded Swift browser Find (`ArtifactFindView`).
final class TEISearchNormalizationTests: XCTestCase {

  // MARK: - Line-Break Hyphens

  func testLineBreakHyphenClassificationCoversExactSixHyphens() {
    let expectedHyphens: [UInt32] = [
      0x002D,  // -  HYPHEN-MINUS
      0x2010,  // ‐  HYPHEN
      0x2011,  // ‑  NON-BREAKING HYPHEN
      0x00AD,  //    SOFT HYPHEN
      0x00AC,  // ¬  NOT SIGN
      0x2E17,  // ⸗  DOUBLE OBLIQUE HYPHEN
    ]
    for scalar in expectedHyphens {
      XCTAssertTrue(
        TEISearchNormalization.isLineBreakHyphen(scalar),
        "Expected U+\(String(scalar, radix: 16, uppercase: true)) to be recognized as a line-break hyphen")
    }

    let nonHyphens: [UInt32] = [
      0x0020,  // space
      0x005F,  // _
      0x0061,  // a
      0x2012,  // figure dash
      0x2013,  // en dash
      0x2014,  // em dash
      0x2212,  // minus sign
      0x1F600, // non-BMP emoji
    ]
    for scalar in nonHyphens {
      XCTAssertFalse(
        TEISearchNormalization.isLineBreakHyphen(scalar),
        "Expected U+\(String(scalar, radix: 16, uppercase: true)) NOT to be recognized as a line-break hyphen")
    }
  }

  func testStripTrailingLineBreakHyphenRemovesEverySupportedHyphenAndAtMostOne() {
    let cases: [(name: String, hyphen: String)] = [
      ("hyphen-minus", "-"),
      ("unicode hyphen U+2010", "\u{2010}"),
      ("non-breaking hyphen U+2011", "\u{2011}"),
      ("soft hyphen U+00AD", "\u{00AD}"),
      ("not sign U+00AC", "\u{00AC}"),
      ("double oblique hyphen U+2E17", "\u{2E17}"),
    ]
    for entry in cases {
      var bytes = Array(("co" + entry.hyphen).utf8)
      TEISearchNormalization.stripTrailingLineBreakHyphen(from: &bytes)
      XCTAssertEqual(String(decoding: bytes, as: UTF8.self), "co", "Failed for \(entry.name)")
    }

    // Must strip at most ONE trailing hyphen, never chaining multiple passes.
    var doubleSoftAndASCII = Array("co\u{00AD}-".utf8)
    TEISearchNormalization.stripTrailingLineBreakHyphen(from: &doubleSoftAndASCII)
    XCTAssertEqual(String(decoding: doubleSoftAndASCII, as: UTF8.self), "co\u{00AD}")

    var doubleUnicodeAndASCII = Array("co\u{2010}-".utf8)
    TEISearchNormalization.stripTrailingLineBreakHyphen(from: &doubleUnicodeAndASCII)
    XCTAssertEqual(String(decoding: doubleUnicodeAndASCII, as: UTF8.self), "co\u{2010}")

    // Non-hyphen suffixes and short/empty buffers must stay intact.
    var emDash = Array("co\u{2014}".utf8)
    TEISearchNormalization.stripTrailingLineBreakHyphen(from: &emDash)
    XCTAssertEqual(String(decoding: emDash, as: UTF8.self), "co\u{2014}")

    var empty: [UInt8] = []
    TEISearchNormalization.stripTrailingLineBreakHyphen(from: &empty)
    XCTAssertTrue(empty.isEmpty)

    var shortTwoBytePrefix: [UInt8] = [0xC2]
    TEISearchNormalization.stripTrailingLineBreakHyphen(from: &shortTwoBytePrefix)
    XCTAssertEqual(shortTwoBytePrefix, [0xC2])

    var shortThreeBytePrefix: [UInt8] = [0xE2, 0x80]
    TEISearchNormalization.stripTrailingLineBreakHyphen(from: &shortThreeBytePrefix)
    XCTAssertEqual(shortThreeBytePrefix, [0xE2, 0x80])
  }

  // MARK: - Unicode Search Spaces

  func testSearchSpaceClassificationAndUTF8Lengths() {
    var expectedSpaces: [(unit: UInt16, utf8Len: Int)] = [
      (0x0000, 1),
      (0x0009, 1),
      (0x000A, 1),
      (0x000D, 1),
      (0x0020, 1),
      (0x00A0, 2),
      (0x202F, 3),
      (0x3000, 3),
    ]
    for unit: UInt16 in 0x2000...0x200A {
      expectedSpaces.append((unit, 3))
    }

    for (unit, expectedLen) in expectedSpaces {
      XCTAssertTrue(
        TEISearchNormalization.isSearchSpace(unit),
        "Expected U+\(String(unit, radix: 16, uppercase: true)) to be a search space")
      let scalar = Unicode.Scalar(UInt32(unit))!
      let bytes = Array(String(scalar).utf8)
      XCTAssertEqual(
        TEISearchNormalization.searchSpaceUTF8Length(in: bytes, at: 0),
        expectedLen,
        "UTF-8 space length mismatch for U+\(String(unit, radix: 16, uppercase: true))")
    }

    let nonSpaces: [UInt16] = [0x0021, 0x0041, 0x00A1, 0x200B, 0x2010, 0x202E, 0x2030, 0x3001, 0xFEFF]
    for unit in nonSpaces {
      XCTAssertFalse(
        TEISearchNormalization.isSearchSpace(unit),
        "Expected U+\(String(unit, radix: 16, uppercase: true)) NOT to be a search space")
      let scalar = Unicode.Scalar(UInt32(unit))!
      let bytes = Array(String(scalar).utf8)
      XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: bytes, at: 0), 0)
    }

    // Truncated multi-byte prefixes and out-of-range indices must fail closed with 0.
    XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: [0xC2], at: 0), 0)
    XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: [0xE2, 0x80], at: 0), 0)
    XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: [0xE3, 0x80], at: 0), 0)
    XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: [0x20], at: 1), 0)
  }

  // MARK: - Ligatures, Long S, Curly Apostrophe & Case Folding

  func testLigatureExpansionCoversFB00ThroughFB06() {
    let cases: [(unit: UInt16, expected: String)] = [
      (0xFB00, "ff"),
      (0xFB01, "fi"),
      (0xFB02, "fl"),
      (0xFB03, "ffi"),
      (0xFB04, "ffl"),
      (0xFB05, "st"),
      (0xFB06, "st"),
    ]
    for (unit, expected) in cases {
      let expanded = TEISearchNormalization.ligatureLetters(unit)
      XCTAssertEqual(expanded, Array(expected.utf16), "Mismatch for U+\(String(unit, radix: 16, uppercase: true))")
    }
    XCTAssertNil(TEISearchNormalization.ligatureLetters(0xFB07))
    XCTAssertNil(TEISearchNormalization.ligatureLetters(0x0066))
  }

  func testFoldHandlesLongSCurlyApostropheAndScriptCase() {
    XCTAssertEqual(TEISearchNormalization.fold(0x017F), 0x0073)  // ſ -> s
    XCTAssertEqual(TEISearchNormalization.fold(0x2019), 0x0027)  // ’ -> '
    XCTAssertEqual(TEISearchNormalization.fold(0x0041), 0x0061)  // A -> a
    XCTAssertEqual(TEISearchNormalization.fold(0x005A), 0x007A)  // Z -> z
    XCTAssertEqual(TEISearchNormalization.fold(0x00C0), 0x00E0)  // À -> à
    XCTAssertEqual(TEISearchNormalization.fold(0x00D7), 0x00D7)  // × unchanged
    XCTAssertEqual(TEISearchNormalization.fold(0x00DE), 0x00FE)  // Þ -> þ
    XCTAssertEqual(TEISearchNormalization.fold(0x0391), 0x03B1)  // Α -> α
    XCTAssertEqual(TEISearchNormalization.fold(0x03A2), 0x03A2)  // unassigned reserved Greek unchanged
    XCTAssertEqual(TEISearchNormalization.fold(0x03A9), 0x03C9)  // Ω -> ω
    XCTAssertEqual(TEISearchNormalization.fold(0x0400), 0x0450)  // Ѐ -> ѐ
    XCTAssertEqual(TEISearchNormalization.fold(0x0410), 0x0430)  // А -> а
    XCTAssertEqual(TEISearchNormalization.fold(0x042F), 0x044F)  // Я -> я
  }

  func testNormalizeSearchUnitsAndFoldSearchTextAgreeEndToEnd() {
    let bmpInput =
      "\u{00A0}Mo\u{FB05}\u{2009}\u{3000}\u{FB01}re\u{202F}\u{FB00} \u{FB02} \u{FB03} \u{FB04} \u{FB06} \u{017F}weet\u{2019}s \u{0391}\u{0410} \u{2002}"
    let expectedBMP = "most fire ff fl ffi ffl st sweet's \u{03B1}\u{0430}"

    let foldedUTF8 = TEISearchNormalization.foldSearchText(bmpInput)
    let normalizedUTF16 = String(
      decoding: TEISearchNormalization.normalizeSearchUnits(Array(bmpInput.utf16)),
      as: UTF16.self)

    XCTAssertEqual(foldedUTF8, expectedBMP)
    XCTAssertEqual(normalizedUTF16, expectedBMP)

    // Supplementary-plane 4-byte UTF-8 scalars survive untouched.
    let nonBMP = " \u{20000}\u{00A0}\u{FB01}nd "
    XCTAssertEqual(TEISearchNormalization.foldSearchText(nonBMP), "\u{20000} find")
  }

  func testPolytonicGreekYpogegrammeniComposesToCorrectVowelAndLeavesIotaUncomposed() {
    // NFD alpha, eta, and omega with breathing (+ optional tone) + U+0345 ypogegrammeni
    // must compose to their exact Unicode NFC code points (U+1F80..1F87, U+1F90..1F97, U+1FA0..1FA7).
    let pairs: [(nfd: String, nfc: String)] = [
      ("\u{03B1}\u{0313}\u{0345}", "\u{1F80}"),                  // ἀ + ͅ -> ᾀ
      ("\u{03B1}\u{0314}\u{0342}\u{0345}", "\u{1F87}"),          // ἇ + ͅ -> ᾇ
      ("\u{03B7}\u{0313}\u{0345}", "\u{1F90}"),                  // ἠ + ͅ -> ᾐ
      ("\u{03B7}\u{0314}\u{0300}\u{0345}", "\u{1F93}"),          // ἣ + ͅ -> ᾓ
      ("\u{03B7}\u{0313}\u{0301}\u{0345}", "\u{1F94}"),          // ἤ + ͅ -> ᾔ
      ("\u{03B7}\u{0313}\u{0342}\u{0345}", "\u{1F96}"),          // ἦ + ͅ -> ᾖ
      ("\u{03B7}\u{0314}\u{0342}\u{0345}", "\u{1F97}"),          // ἧ + ͅ -> ᾗ
      ("\u{03C9}\u{0313}\u{0345}", "\u{1FA0}"),                  // ὠ + ͅ -> ᾠ
      ("\u{03C9}\u{0314}\u{0301}\u{0345}", "\u{1FA5}"),          // ὥ + ͅ -> ᾥ
      ("\u{03C9}\u{0313}\u{0342}\u{0345}", "\u{1FA6}"),          // ὦ + ͅ -> ᾦ
      ("\u{03C9}\u{0314}\u{0342}\u{0345}", "\u{1FA7}"),          // ὧ + ͅ -> ᾧ
    ]
    for entry in pairs {
      let foldedNFD = TEISearchNormalization.foldSearchText(entry.nfd)
      let foldedNFC = TEISearchNormalization.foldSearchText(entry.nfc)
      XCTAssertEqual(Array(foldedNFD.utf8), Array(entry.nfc.utf8), "NFD mismatch for \(entry.nfc)")
      XCTAssertEqual(Array(foldedNFD.utf8), Array(foldedNFC.utf8))
      let unitsNFD = TEISearchNormalization.normalizeSearchUnits(Array(entry.nfd.utf16))
      XCTAssertEqual(unitsNFD, Array(entry.nfc.utf16))
    }

    // Iota with breathing (U+1F30 / U+1F31) has no precomposed ypogegrammeni form and must not
    // corrupt into alpha with vrachy (U+1FB0 / U+1FB1).
    let iotaPsiliWithSubscript = "\u{1F30}\u{0345}"
    let iotaDasiaWithSubscript = "\u{1F31}\u{0345}"
    XCTAssertEqual(
      TEISearchNormalization.normalizeSearchUnits(Array(iotaPsiliWithSubscript.utf16)),
      [0x1F30, 0x0345])
    XCTAssertEqual(
      TEISearchNormalization.normalizeSearchUnits(Array(iotaDasiaWithSubscript.utf16)),
      [0x1F31, 0x0345])
    XCTAssertEqual(
      Array(TEISearchNormalization.foldSearchText(iotaPsiliWithSubscript).utf8),
      Array(iotaPsiliWithSubscript.utf8))
  }
}
