/// Canonical TEI search-normalization rules shared by the server page indexer
/// (`ReaderPages`) and the Embedded Swift browser Find bar (`ArtifactFindView`).
/// Compiled on both server and WASI without `Foundation` or Swift stdlib
/// Unicode-normalization triggers.
public enum TEISearchNormalization {
  /// Exact Unicode hyphens stripped immediately before `<lb break="no"/>`:
  /// `U+002D` (`-`), `U+2010` (`‐`), `U+2011` (`‑`), `U+00AD` (soft hyphen),
  /// `U+00AC` (`¬`), and `U+2E17` (`⸗`).
  public static func isLineBreakHyphen(_ scalar: UInt32) -> Bool {
    scalar == 0x002D
      || scalar == 0x2010
      || scalar == 0x2011
      || scalar == 0x00AD
      || scalar == 0x00AC
      || scalar == 0x2E17
  }

  /// Strips at most one trailing line-break hyphen from a UTF-8 buffer.
  public static func stripTrailingLineBreakHyphen(from utf8: inout [UInt8]) {
    let count = utf8.count
    guard count > 0 else { return }
    if utf8[count - 1] == 0x2D {
      utf8.removeLast()
      return
    }
    if count >= 2, utf8[count - 2] == 0xC2 {
      let last = utf8[count - 1]
      if last == 0xAD || last == 0xAC {
        utf8.removeLast(2)
        return
      }
    }
    if count >= 3, utf8[count - 3] == 0xE2 {
      let mid = utf8[count - 2]
      let last = utf8[count - 1]
      if mid == 0x80 && (last == 0x90 || last == 0x91) {
        utf8.removeLast(3)
        return
      }
      if mid == 0xB8 && last == 0x97 {
        utf8.removeLast(3)
        return
      }
    }
  }

  /// Unicode White_Space plus ASCII control units fold to a single space.
  public static func isSearchSpace(_ unit: UInt16) -> Bool {
    switch unit {
    case 0...0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: return true
    default: return false
    }
  }

  /// Returns the UTF-8 byte length of a search-space scalar starting at `index`
  /// in `utf8`, or `0` if `utf8[index...]` does not begin with a search space.
  public static func searchSpaceUTF8Length(in utf8: [UInt8], at index: Int) -> Int {
    guard index >= 0 && index < utf8.count else { return 0 }
    let b0 = utf8[index]
    if b0 <= 0x20 { return 1 }
    if b0 == 0xC2, index + 1 < utf8.count, utf8[index + 1] == 0x85 || utf8[index + 1] == 0xA0 {
      return 2
    }
    if b0 >= 0xE1 && b0 <= 0xE3, index + 2 < utf8.count {
      switch (b0, utf8[index + 1], utf8[index + 2]) {
      case (0xE1, 0x9A, 0x80), (0xE2, 0x80, 0x80...0x8A), (0xE2, 0x80, 0xA8...0xA9),
        (0xE2, 0x80, 0xAF), (0xE2, 0x81, 0x9F), (0xE3, 0x80, 0x80): return 3
      default: break
      }
    }
    return 0
  }

  /// Expands a Unicode alphabetic presentation-form ligature (`U+FB00...U+FB06`:
  /// `ﬀ ﬁ ﬂ ﬃ ﬄ ﬅ ﬆ`) into folded ASCII lowercase UTF-16 code units (`ﬅ` folds
  /// its long s to `s`), or `nil` for other units.
  public static func ligatureLetters(_ unit: UInt16) -> [UInt16]? {
    switch unit {
    case 0xFB00: return [0x66, 0x66]
    case 0xFB01: return [0x66, 0x69]
    case 0xFB02: return [0x66, 0x6C]
    case 0xFB03: return [0x66, 0x66, 0x69]
    case 0xFB04: return [0x66, 0x66, 0x6C]
    case 0xFB05, 0xFB06: return [0x73, 0x74]
    default: return nil
    }
  }

  /// Folds a single BMP UTF-16 code unit for search comparison: Latin (ASCII,
  /// Latin-1, and Latin Extended-A), Greek (monotonic, dialytika, and polytonic
  /// capitals plus NFC oxia equivalences), and Cyrillic capitals to lowercase;
  /// long s (`U+017F` `ſ`) to `s`; curly apostrophe (`U+2019` `’`) to straight
  /// apostrophe (`'`).
  public static func fold(_ unit: UInt16) -> UInt16 {
    switch unit {
    case 0x0041...0x005A: return unit + 0x20
    case 0x00C0...0x00DE where unit != 0x00D7: return unit + 0x20
    case 0x0100...0x012E where (unit & 1) == 0: return unit + 1
    case 0x0132...0x0136 where (unit & 1) == 0: return unit + 1
    case 0x0139...0x0147 where (unit & 1) == 1: return unit + 1
    case 0x014A...0x0176 where (unit & 1) == 0: return unit + 1
    case 0x0178: return 0x00FF
    case 0x0179...0x017D where (unit & 1) == 1: return unit + 1
    case 0x017F: return 0x0073
    // Latin Extended-B uppercase/titlecase folds
    case 0x0181: return 0x0253
    case 0x0182, 0x0184, 0x0187, 0x018B, 0x0191, 0x0198, 0x01A0, 0x01A2, 0x01A4, 0x01A7,
      0x01AC, 0x01AF, 0x01B3, 0x01B5, 0x01B8, 0x01BC: return unit + 1
    case 0x0186: return 0x0254
    case 0x0189: return 0x0256
    case 0x018A: return 0x0257
    case 0x018E: return 0x01DD
    case 0x018F: return 0x0259
    case 0x0190: return 0x025B
    case 0x0193: return 0x0260
    case 0x0194: return 0x0263
    case 0x0196: return 0x0269
    case 0x0197: return 0x0268
    case 0x019C: return 0x026F
    case 0x019D: return 0x0272
    case 0x019F: return 0x0275
    case 0x01A6: return 0x0280
    case 0x01A9: return 0x0283
    case 0x01AE: return 0x0288
    case 0x01B1: return 0x028A
    case 0x01B2: return 0x028B
    case 0x01B7: return 0x0292
    case 0x01C4, 0x01C5: return 0x01C6
    case 0x01C7, 0x01C8: return 0x01C9
    case 0x01CA, 0x01CB: return 0x01CC
    case 0x01CD...0x01DB where (unit & 1) == 1: return unit + 1
    case 0x01DE...0x01EE where (unit & 1) == 0: return unit + 1
    case 0x01F1, 0x01F2: return 0x01F3
    case 0x01F4: return 0x01F5
    case 0x01F6: return 0x0195
    case 0x01F7: return 0x01BF
    case 0x01F8...0x021E where (unit & 1) == 0: return unit + 1
    case 0x0220: return 0x019E
    case 0x0222...0x0232 where (unit & 1) == 0: return unit + 1
    case 0x023A: return 0x2C65
    case 0x023B: return 0x023C
    case 0x023D: return 0x019A
    case 0x023E: return 0x2C66
    case 0x0241: return 0x0242
    case 0x0243: return 0x0180
    case 0x0244: return 0x0289
    case 0x0245: return 0x028C
    case 0x0246...0x024E where (unit & 1) == 0: return unit + 1
    case 0x2019: return 0x0027
    case 0x0386: return 0x03AC
    case 0x0388: return 0x03AD
    case 0x0389: return 0x03AE
    case 0x038A: return 0x03AF
    case 0x038C: return 0x03CC
    case 0x038E: return 0x03CD
    case 0x038F: return 0x03CE
    case 0x0391...0x03A9 where unit != 0x03A2: return unit + 0x20
    case 0x03C2: return 0x03C3  // final sigma
    case 0x03AA: return 0x03CA
    case 0x03AB: return 0x03CB
    case 0x0400...0x040F: return unit + 0x50
    case 0x0410...0x042F: return unit + 0x20
    case 0x1E00...0x1E94 where (unit & 1) == 0: return unit + 1
    case 0x1E9B: return 0x1E61  // long s with dot above -> s with dot above
    case 0x1E9E: return 0x00DF
    case 0x1EA0...0x1EFE where (unit & 1) == 0: return unit + 1
    case 0x1F08...0x1F0F: return unit - 8
    case 0x1F18...0x1F1D: return unit - 8
    case 0x1F28...0x1F2F: return unit - 8
    case 0x1F38...0x1F3F: return unit - 8
    case 0x1F48...0x1F4D: return unit - 8
    case 0x1F59: return 0x1F51
    case 0x1F5B: return 0x1F53
    case 0x1F5D: return 0x1F55
    case 0x1F5F: return 0x1F57
    case 0x1F68...0x1F6F: return unit - 8
    case 0x1F71: return 0x03AC
    case 0x1F73: return 0x03AD
    case 0x1F75: return 0x03AE
    case 0x1F77: return 0x03AF
    case 0x1F79: return 0x03CC
    case 0x1F7B: return 0x03CD
    case 0x1F7D: return 0x03CE
    case 0x1F88...0x1F8F: return unit - 8
    case 0x1F98...0x1F9F: return unit - 8
    case 0x1FA8...0x1FAF: return unit - 8
    case 0x1FB8...0x1FB9: return unit - 8
    case 0x1FBA: return 0x1F70
    case 0x1FBB: return 0x03AC
    case 0x1FBC: return 0x1FB3
    case 0x1FBE: return 0x03B9
    case 0x1FC8: return 0x1F72
    case 0x1FC9: return 0x03AD
    case 0x1FCA: return 0x1F74
    case 0x1FCB: return 0x03AE
    case 0x1FCC: return 0x1FC3
    case 0x1FD3: return 0x0390
    case 0x1FD8...0x1FD9: return unit - 8
    case 0x1FDA: return 0x1F76
    case 0x1FDB: return 0x03AF
    case 0x1FE3: return 0x03B0
    case 0x1FE8...0x1FE9: return unit - 8
    case 0x1FEA: return 0x1F7A
    case 0x1FEB: return 0x03CD
    case 0x1FEC: return 0x1FE5
    case 0x1FF8: return 0x1F78
    case 0x1FF9: return 0x03CC
    case 0x1FFA: return 0x1F7C
    case 0x1FFB: return 0x03CE
    case 0x1FFC: return 0x1FF3
    default: return unit
    }
  }

  /// Canonical classes for combining diacritics, Hebrew, Arabic and Indic scripts.
  private static func combiningClass(_ unit: UInt16) -> UInt8 {
    switch unit {
    case 0x0334...0x0338: return 1
    case 0x0321...0x0322, 0x0327...0x0328: return 202
    case 0x031B: return 216
    case 0x0316...0x0319, 0x031C...0x0320, 0x0323...0x0326, 0x0329...0x0333, 0x0339...0x033C,
      0x0347...0x0349, 0x034D...0x034E, 0x0353...0x0356, 0x0359...0x035A: return 220
    case 0x0300...0x0314, 0x033D...0x0344, 0x0346, 0x034A...0x034C, 0x0350...0x0352, 0x0357, 0x035B,
      0x0363...0x036F: return 230
    case 0x0315, 0x031A, 0x0358: return 232
    case 0x035C, 0x035F, 0x0362: return 233
    case 0x035D...0x035E, 0x0360...0x0361: return 234
    case 0x0345: return 240
    // Hebrew and Arabic
    case 0x05B0: return 10
    case 0x05B1: return 11
    case 0x05B2: return 12
    case 0x05B3: return 13
    case 0x05B4: return 14
    case 0x05B5: return 15
    case 0x05B6: return 16
    case 0x05B7: return 17
    case 0x05B8, 0x05C7: return 18
    case 0x05B9...0x05BA: return 19
    case 0x05BB: return 20
    case 0x05BC: return 21
    case 0x05BD: return 22
    case 0x05BF: return 23
    case 0x05C1: return 24
    case 0x05C2: return 25
    case 0x064B: return 27
    case 0x064C: return 28
    case 0x064D: return 29
    case 0x0618, 0x064E: return 30
    case 0x0619, 0x064F: return 31
    case 0x061A, 0x0650: return 32
    case 0x0651: return 33
    case 0x0652: return 34
    case 0x0670: return 35
    case 0x0591, 0x0596, 0x059B, 0x05A2...0x05A7, 0x05AA, 0x05C5, 0x0655...0x0656, 0x065C, 0x065F,
      0x06E3, 0x06EA, 0x06ED: return 220
    case 0x059A, 0x05AD: return 222
    case 0x05AE: return 228
    case 0x0592...0x0595, 0x0597...0x0599, 0x059C...0x05A1, 0x05A8...0x05A9, 0x05AB...0x05AC, 0x05AF,
      0x05C4, 0x0610...0x0617, 0x0653...0x0654, 0x0657...0x065B, 0x065D...0x065E, 0x06D6...0x06DC,
      0x06DF...0x06E2, 0x06E4, 0x06E7...0x06E8, 0x06EB...0x06EC: return 230
    // Indic nukta, virama, length and tone marks
    case 0x093C, 0x09BC, 0x0A3C, 0x0ABC, 0x0B3C, 0x0C3C, 0x0CBC: return 7
    case 0x094D, 0x09CD, 0x0A4D, 0x0ACD, 0x0B4D, 0x0BCD, 0x0C4D, 0x0CCD, 0x0D3B...0x0D3C, 0x0D4D,
      0x0DCA: return 9
    case 0x0C55: return 84
    case 0x0C56: return 91
    case 0x0952: return 220
    case 0x0951, 0x0953...0x0954, 0x09FE: return 230
    // Japanese Hiragana / Katakana combining voiced & semi-voiced marks
    case 0x3099, 0x309A: return 8
    default: return 0
    }
  }

  /// Canonical Japanese Hiragana and Katakana voiced (`U+3099`) and
  /// semi-voiced (`U+309A`) compositions.
  private static func composeKanaPair(_ base: UInt16, _ mark: UInt16) -> UInt16? {
    if mark == 0x3099 {
      switch base {
      case 0x3046: return 0x3094
      case 0x30A6: return 0x30F4
      case 0x30EF...0x30F2: return base + 8
      case 0x304B...0x3061 where (base & 1) == 1,
        0x3064, 0x3066, 0x3068,
        0x306F, 0x3072, 0x3075, 0x3078, 0x307B,
        0x309D,
        0x30AB...0x30C1 where (base & 1) == 1,
        0x30C4, 0x30C6, 0x30C8,
        0x30CF, 0x30D2, 0x30D5, 0x30D8, 0x30DB,
        0x30FD:
        return base + 1
      default:
        return nil
      }
    }
    if mark == 0x309A {
      switch base {
      case 0x306F, 0x3072, 0x3075, 0x3078, 0x307B,
        0x30CF, 0x30D2, 0x30D5, 0x30D8, 0x30DB:
        return base + 2
      default:
        return nil
      }
    }
    return nil
  }

  /// Single canonical decomposition step for precomposed folded lowercase
  /// Latin starters so mixed-composition sequences (e.g. `é\u{0323}` vs
  /// `e\u{0323}\u{0301}` or `ê\u{0323}` vs `ệ`) sort marks by combining class
  /// and recompose to identical NFC keys.
  private static func decomposeLatinStep(_ unit: UInt16) -> (base: UInt16, mark: UInt16)? {
    switch unit {
    case 0x00E0: return (0x0061, 0x0300)
    case 0x00E1: return (0x0061, 0x0301)
    case 0x00E2: return (0x0061, 0x0302)
    case 0x00E3: return (0x0061, 0x0303)
    case 0x00E4: return (0x0061, 0x0308)
    case 0x00E5: return (0x0061, 0x030A)
    case 0x00E7: return (0x0063, 0x0327)
    case 0x00E8: return (0x0065, 0x0300)
    case 0x00E9: return (0x0065, 0x0301)
    case 0x00EA: return (0x0065, 0x0302)
    case 0x00EB: return (0x0065, 0x0308)
    case 0x00EC: return (0x0069, 0x0300)
    case 0x00ED: return (0x0069, 0x0301)
    case 0x00EE: return (0x0069, 0x0302)
    case 0x00EF: return (0x0069, 0x0308)
    case 0x00F1: return (0x006E, 0x0303)
    case 0x00F2: return (0x006F, 0x0300)
    case 0x00F3: return (0x006F, 0x0301)
    case 0x00F4: return (0x006F, 0x0302)
    case 0x00F5: return (0x006F, 0x0303)
    case 0x00F6: return (0x006F, 0x0308)
    case 0x00F9: return (0x0075, 0x0300)
    case 0x00FA: return (0x0075, 0x0301)
    case 0x00FB: return (0x0075, 0x0302)
    case 0x00FC: return (0x0075, 0x0308)
    case 0x00FD: return (0x0079, 0x0301)
    case 0x00FF: return (0x0079, 0x0308)
    case 0x0101: return (0x0061, 0x0304)
    case 0x0103: return (0x0061, 0x0306)
    case 0x0105: return (0x0061, 0x0328)
    case 0x0107: return (0x0063, 0x0301)
    case 0x0109: return (0x0063, 0x0302)
    case 0x010B: return (0x0063, 0x0307)
    case 0x010D: return (0x0063, 0x030C)
    case 0x010F: return (0x0064, 0x030C)
    case 0x0113: return (0x0065, 0x0304)
    case 0x0115: return (0x0065, 0x0306)
    case 0x0117: return (0x0065, 0x0307)
    case 0x0119: return (0x0065, 0x0328)
    case 0x011B: return (0x0065, 0x030C)
    case 0x011D: return (0x0067, 0x0302)
    case 0x011F: return (0x0067, 0x0306)
    case 0x0121: return (0x0067, 0x0307)
    case 0x0123: return (0x0067, 0x0327)
    case 0x0125: return (0x0068, 0x0302)
    case 0x0129: return (0x0069, 0x0303)
    case 0x012B: return (0x0069, 0x0304)
    case 0x012D: return (0x0069, 0x0306)
    case 0x012F: return (0x0069, 0x0328)
    case 0x0135: return (0x006A, 0x0302)
    case 0x0137: return (0x006B, 0x0327)
    case 0x013A: return (0x006C, 0x0301)
    case 0x013C: return (0x006C, 0x0327)
    case 0x013E: return (0x006C, 0x030C)
    case 0x0144: return (0x006E, 0x0301)
    case 0x0146: return (0x006E, 0x0327)
    case 0x0148: return (0x006E, 0x030C)
    case 0x014D: return (0x006F, 0x0304)
    case 0x014F: return (0x006F, 0x0306)
    case 0x0151: return (0x006F, 0x030B)
    case 0x0155: return (0x0072, 0x0301)
    case 0x0157: return (0x0072, 0x0327)
    case 0x0159: return (0x0072, 0x030C)
    case 0x015B: return (0x0073, 0x0301)
    case 0x015D: return (0x0073, 0x0302)
    case 0x015F: return (0x0073, 0x0327)
    case 0x0161: return (0x0073, 0x030C)
    case 0x0163: return (0x0074, 0x0327)
    case 0x0165: return (0x0074, 0x030C)
    case 0x0169: return (0x0075, 0x0303)
    case 0x016B: return (0x0075, 0x0304)
    case 0x016D: return (0x0075, 0x0306)
    case 0x016F: return (0x0075, 0x030A)
    case 0x0171: return (0x0075, 0x030B)
    case 0x0173: return (0x0075, 0x0328)
    case 0x0175: return (0x0077, 0x0302)
    case 0x0177: return (0x0079, 0x0302)
    case 0x017A: return (0x007A, 0x0301)
    case 0x017C: return (0x007A, 0x0307)
    case 0x017E: return (0x007A, 0x030C)
    case 0x01A1: return (0x006F, 0x031B)
    case 0x01B0: return (0x0075, 0x031B)
    case 0x01CE: return (0x0061, 0x030C)
    case 0x01D0: return (0x0069, 0x030C)
    case 0x01D2: return (0x006F, 0x030C)
    case 0x01D4: return (0x0075, 0x030C)
    case 0x01D6: return (0x00FC, 0x0304)
    case 0x01D8: return (0x00FC, 0x0301)
    case 0x01DA: return (0x00FC, 0x030C)
    case 0x01DC: return (0x00FC, 0x0300)
    case 0x01DF: return (0x00E4, 0x0304)
    case 0x01E1: return (0x0227, 0x0304)
    case 0x01E3: return (0x00E6, 0x0304)
    case 0x01E7: return (0x0067, 0x030C)
    case 0x01E9: return (0x006B, 0x030C)
    case 0x01EB: return (0x006F, 0x0328)
    case 0x01ED: return (0x01EB, 0x0304)
    case 0x01EF: return (0x0292, 0x030C)
    case 0x01F0: return (0x006A, 0x030C)
    case 0x01F5: return (0x0067, 0x0301)
    case 0x01F9: return (0x006E, 0x0300)
    case 0x01FB: return (0x00E5, 0x0301)
    case 0x01FD: return (0x00E6, 0x0301)
    case 0x01FF: return (0x00F8, 0x0301)
    case 0x0201: return (0x0061, 0x030F)
    case 0x0203: return (0x0061, 0x0311)
    case 0x0205: return (0x0065, 0x030F)
    case 0x0207: return (0x0065, 0x0311)
    case 0x0209: return (0x0069, 0x030F)
    case 0x020B: return (0x0069, 0x0311)
    case 0x020D: return (0x006F, 0x030F)
    case 0x020F: return (0x006F, 0x0311)
    case 0x0211: return (0x0072, 0x030F)
    case 0x0213: return (0x0072, 0x0311)
    case 0x0215: return (0x0075, 0x030F)
    case 0x0217: return (0x0075, 0x0311)
    case 0x0219: return (0x0073, 0x0326)
    case 0x021B: return (0x0074, 0x0326)
    case 0x021F: return (0x0068, 0x030C)
    case 0x0227: return (0x0061, 0x0307)
    case 0x0229: return (0x0065, 0x0327)
    case 0x022B: return (0x00F6, 0x0304)
    case 0x022D: return (0x00F5, 0x0304)
    case 0x022F: return (0x006F, 0x0307)
    case 0x0231: return (0x022F, 0x0304)
    case 0x0233: return (0x0079, 0x0304)
    case 0x1E01: return (0x0061, 0x0325)
    case 0x1E03: return (0x0062, 0x0307)
    case 0x1E05: return (0x0062, 0x0323)
    case 0x1E07: return (0x0062, 0x0331)
    case 0x1E09: return (0x00E7, 0x0301)
    case 0x1E0B: return (0x0064, 0x0307)
    case 0x1E0D: return (0x0064, 0x0323)
    case 0x1E0F: return (0x0064, 0x0331)
    case 0x1E11: return (0x0064, 0x0327)
    case 0x1E13: return (0x0064, 0x032D)
    case 0x1E15: return (0x0113, 0x0300)
    case 0x1E17: return (0x0113, 0x0301)
    case 0x1E19: return (0x0065, 0x032D)
    case 0x1E1B: return (0x0065, 0x0330)
    case 0x1E1D: return (0x0229, 0x0306)
    case 0x1E1F: return (0x0066, 0x0307)
    case 0x1E21: return (0x0067, 0x0304)
    case 0x1E23: return (0x0068, 0x0307)
    case 0x1E25: return (0x0068, 0x0323)
    case 0x1E27: return (0x0068, 0x0308)
    case 0x1E29: return (0x0068, 0x0327)
    case 0x1E2B: return (0x0068, 0x032E)
    case 0x1E2D: return (0x0069, 0x0330)
    case 0x1E2F: return (0x00EF, 0x0301)
    case 0x1E31: return (0x006B, 0x0301)
    case 0x1E33: return (0x006B, 0x0323)
    case 0x1E35: return (0x006B, 0x0331)
    case 0x1E37: return (0x006C, 0x0323)
    case 0x1E39: return (0x1E37, 0x0304)
    case 0x1E3B: return (0x006C, 0x0331)
    case 0x1E3D: return (0x006C, 0x032D)
    case 0x1E3F: return (0x006D, 0x0301)
    case 0x1E41: return (0x006D, 0x0307)
    case 0x1E43: return (0x006D, 0x0323)
    case 0x1E45: return (0x006E, 0x0307)
    case 0x1E47: return (0x006E, 0x0323)
    case 0x1E49: return (0x006E, 0x0331)
    case 0x1E4B: return (0x006E, 0x032D)
    case 0x1E4D: return (0x00F5, 0x0301)
    case 0x1E4F: return (0x00F5, 0x0308)
    case 0x1E51: return (0x014D, 0x0300)
    case 0x1E53: return (0x014D, 0x0301)
    case 0x1E55: return (0x0070, 0x0301)
    case 0x1E57: return (0x0070, 0x0307)
    case 0x1E59: return (0x0072, 0x0307)
    case 0x1E5B: return (0x0072, 0x0323)
    case 0x1E5D: return (0x1E5B, 0x0304)
    case 0x1E5F: return (0x0072, 0x0331)
    case 0x1E61: return (0x0073, 0x0307)
    case 0x1E63: return (0x0073, 0x0323)
    case 0x1E65: return (0x015B, 0x0307)
    case 0x1E67: return (0x0161, 0x0307)
    case 0x1E69: return (0x1E63, 0x0307)
    case 0x1E6B: return (0x0074, 0x0307)
    case 0x1E6D: return (0x0074, 0x0323)
    case 0x1E6F: return (0x0074, 0x0331)
    case 0x1E71: return (0x0074, 0x032D)
    case 0x1E73: return (0x0075, 0x0324)
    case 0x1E75: return (0x0075, 0x0330)
    case 0x1E77: return (0x0075, 0x032D)
    case 0x1E79: return (0x0169, 0x0301)
    case 0x1E7B: return (0x016B, 0x0308)
    case 0x1E7D: return (0x0076, 0x0303)
    case 0x1E7F: return (0x0076, 0x0323)
    case 0x1E81: return (0x0077, 0x0300)
    case 0x1E83: return (0x0077, 0x0301)
    case 0x1E85: return (0x0077, 0x0308)
    case 0x1E87: return (0x0077, 0x0307)
    case 0x1E89: return (0x0077, 0x0323)
    case 0x1E8B: return (0x0078, 0x0307)
    case 0x1E8D: return (0x0078, 0x0308)
    case 0x1E8F: return (0x0079, 0x0307)
    case 0x1E91: return (0x007A, 0x0302)
    case 0x1E93: return (0x007A, 0x0323)
    case 0x1E95: return (0x007A, 0x0331)
    case 0x1E96: return (0x0068, 0x0331)
    case 0x1E97: return (0x0074, 0x0308)
    case 0x1E98: return (0x0077, 0x030A)
    case 0x1E99: return (0x0079, 0x030A)
    case 0x1EA1: return (0x0061, 0x0323)
    case 0x1EA3: return (0x0061, 0x0309)
    case 0x1EA5: return (0x00E2, 0x0301)
    case 0x1EA7: return (0x00E2, 0x0300)
    case 0x1EA9: return (0x00E2, 0x0309)
    case 0x1EAB: return (0x00E2, 0x0303)
    case 0x1EAD: return (0x1EA1, 0x0302)
    case 0x1EAF: return (0x0103, 0x0301)
    case 0x1EB1: return (0x0103, 0x0300)
    case 0x1EB3: return (0x0103, 0x0309)
    case 0x1EB5: return (0x0103, 0x0303)
    case 0x1EB7: return (0x1EA1, 0x0306)
    case 0x1EB9: return (0x0065, 0x0323)
    case 0x1EBB: return (0x0065, 0x0309)
    case 0x1EBD: return (0x0065, 0x0303)
    case 0x1EBF: return (0x00EA, 0x0301)
    case 0x1EC1: return (0x00EA, 0x0300)
    case 0x1EC3: return (0x00EA, 0x0309)
    case 0x1EC5: return (0x00EA, 0x0303)
    case 0x1EC7: return (0x1EB9, 0x0302)
    case 0x1EC9: return (0x0069, 0x0309)
    case 0x1ECB: return (0x0069, 0x0323)
    case 0x1ECD: return (0x006F, 0x0323)
    case 0x1ECF: return (0x006F, 0x0309)
    case 0x1ED1: return (0x00F4, 0x0301)
    case 0x1ED3: return (0x00F4, 0x0300)
    case 0x1ED5: return (0x00F4, 0x0309)
    case 0x1ED7: return (0x00F4, 0x0303)
    case 0x1ED9: return (0x1ECD, 0x0302)
    case 0x1EDB: return (0x01A1, 0x0301)
    case 0x1EDD: return (0x01A1, 0x0300)
    case 0x1EDF: return (0x01A1, 0x0309)
    case 0x1EE1: return (0x01A1, 0x0303)
    case 0x1EE3: return (0x01A1, 0x0323)
    case 0x1EE5: return (0x0075, 0x0323)
    case 0x1EE7: return (0x0075, 0x0309)
    case 0x1EE9: return (0x01B0, 0x0301)
    case 0x1EEB: return (0x01B0, 0x0300)
    case 0x1EED: return (0x01B0, 0x0309)
    case 0x1EEF: return (0x01B0, 0x0303)
    case 0x1EF1: return (0x01B0, 0x0323)
    case 0x1EF3: return (0x0079, 0x0300)
    case 0x1EF5: return (0x0079, 0x0323)
    case 0x1EF7: return (0x0079, 0x0309)
    case 0x1EF9: return (0x0079, 0x0303)
    default: return nil
    }
  }

  /// Canonical Indic pairs include two spacing vowel signs (both class zero),
  /// which must be combined before the nonzero combining-class pass.
  private static func composeIndicPair(_ base: UInt16, _ mark: UInt16) -> UInt16? {
    switch (base, mark) {
    case (0x0928, 0x093C): return 0x0929
    case (0x0930, 0x093C): return 0x0931
    case (0x0933, 0x093C): return 0x0934
    case (0x09C7, 0x09BE): return 0x09CB
    case (0x09C7, 0x09D7): return 0x09CC
    case (0x0B47, 0x0B56): return 0x0B48
    case (0x0B47, 0x0B3E): return 0x0B4B
    case (0x0B47, 0x0B57): return 0x0B4C
    case (0x0B92, 0x0BD7): return 0x0B94
    case (0x0BC6, 0x0BBE): return 0x0BCA
    case (0x0BC7, 0x0BBE): return 0x0BCB
    case (0x0BC6, 0x0BD7): return 0x0BCC
    case (0x0C46, 0x0C56): return 0x0C48
    case (0x0CBF, 0x0CD5): return 0x0CC0
    case (0x0CC6, 0x0CD5): return 0x0CC7
    case (0x0CC6, 0x0CD6): return 0x0CC8
    case (0x0CC6, 0x0CC2): return 0x0CCA
    case (0x0CCA, 0x0CD5): return 0x0CCB
    case (0x0D46, 0x0D3E): return 0x0D4A
    case (0x0D47, 0x0D3E): return 0x0D4B
    case (0x0D46, 0x0D57): return 0x0D4C
    case (0x0DD9, 0x0DCA): return 0x0DDA
    case (0x0DD9, 0x0DCF): return 0x0DDC
    case (0x0DDC, 0x0DCA): return 0x0DDD
    case (0x0DD9, 0x0DDF): return 0x0DDE
    default: return nil
    }
  }

  private static func appendFoldedUnit(_ unit: UInt16, to out: inout [UInt16]) {
    if unit >= 0x0900 && unit < 0x0E00, combiningClass(unit) == 0, let last = out.last,
      let composed = composeIndicPair(last, unit)
    {
      out[out.count - 1] = composed
      return
    }
    switch unit {
    // Nukta letters excluded from NFC composition have decomposed search keys.
    case 0x0958: out.append(0x0915); out.append(0x093C)
    case 0x0959: out.append(0x0916); out.append(0x093C)
    case 0x095A: out.append(0x0917); out.append(0x093C)
    case 0x095B: out.append(0x091C); out.append(0x093C)
    case 0x095C: out.append(0x0921); out.append(0x093C)
    case 0x095D: out.append(0x0922); out.append(0x093C)
    case 0x095E: out.append(0x092B); out.append(0x093C)
    case 0x095F: out.append(0x092F); out.append(0x093C)
    case 0x09DC: out.append(0x09A1); out.append(0x09BC)
    case 0x09DD: out.append(0x09A2); out.append(0x09BC)
    case 0x09DF: out.append(0x09AF); out.append(0x09BC)
    case 0x0A33: out.append(0x0A32); out.append(0x0A3C)
    case 0x0A36: out.append(0x0A38); out.append(0x0A3C)
    case 0x0A59: out.append(0x0A16); out.append(0x0A3C)
    case 0x0A5A: out.append(0x0A17); out.append(0x0A3C)
    case 0x0A5B: out.append(0x0A1C); out.append(0x0A3C)
    case 0x0A5E: out.append(0x0A2B); out.append(0x0A3C)
    case 0x0B5C: out.append(0x0B21); out.append(0x0B3C)
    case 0x0B5D: out.append(0x0B22); out.append(0x0B3C)
    // Expose the subscript so a following breathing or tone sorts before it.
    case 0x1F80...0x1F87: out.append(unit - 0x80); out.append(0x0345)
    case 0x1F90...0x1F97: out.append(unit - 0x70); out.append(0x0345)
    case 0x1FA0...0x1FA7: out.append(unit - 0x40); out.append(0x0345)
    case 0x1FB3: out.append(0x03B1); out.append(0x0345)
    case 0x1FC3: out.append(0x03B7); out.append(0x0345)
    case 0x1FF3: out.append(0x03C9); out.append(0x0345)
    case 0x0340: out.append(0x0300)
    case 0x0341: out.append(0x0301)
    case 0x0343: out.append(0x0313)
    case 0x0344:
      out.append(0x0308)
      out.append(0x0301)
    default:
      out.append(unit)
    }
  }

  /// Pure WASI-safe NFC canonical composition for folded lowercase
  /// Latin, Kana, Greek, Cyrillic, Indic and Arabic starter + mark pairs.
  private static func composeFoldedPair(_ base: UInt16, _ mark: UInt16) -> UInt16? {
    if mark == 0x3099 || mark == 0x309A { return composeKanaPair(base, mark) }
    if base >= 0x0900 && base < 0x0E00 { return composeIndicPair(base, mark) }
    switch base {
    // Latin vowels & consonants (full BMP Latin lowercase canonical pairs)
    case 0x0061:
      switch mark {
      case 0x0300: return 0x00E0
      case 0x0301: return 0x00E1
      case 0x0302: return 0x00E2
      case 0x0303: return 0x00E3
      case 0x0304: return 0x0101
      case 0x0306: return 0x0103
      case 0x0307: return 0x0227
      case 0x0308: return 0x00E4
      case 0x0309: return 0x1EA3
      case 0x030A: return 0x00E5
      case 0x030C: return 0x01CE
      case 0x030F: return 0x0201
      case 0x0311: return 0x0203
      case 0x0323: return 0x1EA1
      case 0x0325: return 0x1E01
      case 0x0328: return 0x0105
      default: return nil
      }
    case 0x0062:
      switch mark {
      case 0x0307: return 0x1E03
      case 0x0323: return 0x1E05
      case 0x0331: return 0x1E07
      default: return nil
      }
    case 0x0063:
      switch mark {
      case 0x0301: return 0x0107
      case 0x0302: return 0x0109
      case 0x0307: return 0x010B
      case 0x030C: return 0x010D
      case 0x0327: return 0x00E7
      default: return nil
      }
    case 0x0064:
      switch mark {
      case 0x0307: return 0x1E0B
      case 0x030C: return 0x010F
      case 0x0323: return 0x1E0D
      case 0x0327: return 0x1E11
      case 0x032D: return 0x1E13
      case 0x0331: return 0x1E0F
      default: return nil
      }
    case 0x0065:
      switch mark {
      case 0x0300: return 0x00E8
      case 0x0301: return 0x00E9
      case 0x0302: return 0x00EA
      case 0x0303: return 0x1EBD
      case 0x0304: return 0x0113
      case 0x0306: return 0x0115
      case 0x0307: return 0x0117
      case 0x0308: return 0x00EB
      case 0x0309: return 0x1EBB
      case 0x030C: return 0x011B
      case 0x030F: return 0x0205
      case 0x0311: return 0x0207
      case 0x0323: return 0x1EB9
      case 0x0327: return 0x0229
      case 0x0328: return 0x0119
      case 0x032D: return 0x1E19
      case 0x0330: return 0x1E1B
      default: return nil
      }
    case 0x0066: return mark == 0x0307 ? 0x1E1F : nil
    case 0x0067:
      switch mark {
      case 0x0301: return 0x01F5
      case 0x0302: return 0x011D
      case 0x0304: return 0x1E21
      case 0x0306: return 0x011F
      case 0x0307: return 0x0121
      case 0x030C: return 0x01E7
      case 0x0327: return 0x0123
      default: return nil
      }
    case 0x0068:
      switch mark {
      case 0x0302: return 0x0125
      case 0x0307: return 0x1E23
      case 0x0308: return 0x1E27
      case 0x030C: return 0x021F
      case 0x0323: return 0x1E25
      case 0x0327: return 0x1E29
      case 0x032E: return 0x1E2B
      case 0x0331: return 0x1E96
      default: return nil
      }
    case 0x0069:
      switch mark {
      case 0x0300: return 0x00EC
      case 0x0301: return 0x00ED
      case 0x0302: return 0x00EE
      case 0x0303: return 0x0129
      case 0x0304: return 0x012B
      case 0x0306: return 0x012D
      case 0x0308: return 0x00EF
      case 0x0309: return 0x1EC9
      case 0x030C: return 0x01D0
      case 0x030F: return 0x0209
      case 0x0311: return 0x020B
      case 0x0323: return 0x1ECB
      case 0x0328: return 0x012F
      case 0x0330: return 0x1E2D
      default: return nil
      }
    case 0x006A:
      switch mark {
      case 0x0302: return 0x0135
      case 0x030C: return 0x01F0
      default: return nil
      }
    case 0x006B:
      switch mark {
      case 0x0301: return 0x1E31
      case 0x030C: return 0x01E9
      case 0x0323: return 0x1E33
      case 0x0327: return 0x0137
      case 0x0331: return 0x1E35
      default: return nil
      }
    case 0x006C:
      switch mark {
      case 0x0301: return 0x013A
      case 0x030C: return 0x013E
      case 0x0323: return 0x1E37
      case 0x0327: return 0x013C
      case 0x032D: return 0x1E3D
      case 0x0331: return 0x1E3B
      default: return nil
      }
    case 0x006D:
      switch mark {
      case 0x0301: return 0x1E3F
      case 0x0307: return 0x1E41
      case 0x0323: return 0x1E43
      default: return nil
      }
    case 0x006E:
      switch mark {
      case 0x0300: return 0x01F9
      case 0x0301: return 0x0144
      case 0x0303: return 0x00F1
      case 0x0307: return 0x1E45
      case 0x030C: return 0x0148
      case 0x0323: return 0x1E47
      case 0x0327: return 0x0146
      case 0x032D: return 0x1E4B
      case 0x0331: return 0x1E49
      default: return nil
      }
    case 0x006F:
      switch mark {
      case 0x0300: return 0x00F2
      case 0x0301: return 0x00F3
      case 0x0302: return 0x00F4
      case 0x0303: return 0x00F5
      case 0x0304: return 0x014D
      case 0x0306: return 0x014F
      case 0x0307: return 0x022F
      case 0x0308: return 0x00F6
      case 0x0309: return 0x1ECF
      case 0x030B: return 0x0151
      case 0x030C: return 0x01D2
      case 0x030F: return 0x020D
      case 0x0311: return 0x020F
      case 0x031B: return 0x01A1
      case 0x0323: return 0x1ECD
      case 0x0328: return 0x01EB
      default: return nil
      }
    case 0x0070:
      switch mark {
      case 0x0301: return 0x1E55
      case 0x0307: return 0x1E57
      default: return nil
      }
    case 0x0072:
      switch mark {
      case 0x0301: return 0x0155
      case 0x0307: return 0x1E59
      case 0x030C: return 0x0159
      case 0x030F: return 0x0211
      case 0x0311: return 0x0213
      case 0x0323: return 0x1E5B
      case 0x0327: return 0x0157
      case 0x0331: return 0x1E5F
      default: return nil
      }
    case 0x0073:
      switch mark {
      case 0x0301: return 0x015B
      case 0x0302: return 0x015D
      case 0x0307: return 0x1E61
      case 0x030C: return 0x0161
      case 0x0323: return 0x1E63
      case 0x0326: return 0x0219
      case 0x0327: return 0x015F
      default: return nil
      }
    case 0x0074:
      switch mark {
      case 0x0307: return 0x1E6B
      case 0x0308: return 0x1E97
      case 0x030C: return 0x0165
      case 0x0323: return 0x1E6D
      case 0x0326: return 0x021B
      case 0x0327: return 0x0163
      case 0x032D: return 0x1E71
      case 0x0331: return 0x1E6F
      default: return nil
      }
    case 0x0075:
      switch mark {
      case 0x0300: return 0x00F9
      case 0x0301: return 0x00FA
      case 0x0302: return 0x00FB
      case 0x0303: return 0x0169
      case 0x0304: return 0x016B
      case 0x0306: return 0x016D
      case 0x0308: return 0x00FC
      case 0x0309: return 0x1EE7
      case 0x030A: return 0x016F
      case 0x030B: return 0x0171
      case 0x030C: return 0x01D4
      case 0x030F: return 0x0215
      case 0x0311: return 0x0217
      case 0x031B: return 0x01B0
      case 0x0323: return 0x1EE5
      case 0x0324: return 0x1E73
      case 0x0328: return 0x0173
      case 0x032D: return 0x1E77
      case 0x0330: return 0x1E75
      default: return nil
      }
    case 0x0076:
      switch mark {
      case 0x0303: return 0x1E7D
      case 0x0323: return 0x1E7F
      default: return nil
      }
    case 0x0077:
      switch mark {
      case 0x0300: return 0x1E81
      case 0x0301: return 0x1E83
      case 0x0302: return 0x0175
      case 0x0307: return 0x1E87
      case 0x0308: return 0x1E85
      case 0x030A: return 0x1E98
      case 0x0323: return 0x1E89
      default: return nil
      }
    case 0x0078:
      switch mark {
      case 0x0307: return 0x1E8B
      case 0x0308: return 0x1E8D
      default: return nil
      }
    case 0x0079:
      switch mark {
      case 0x0300: return 0x1EF3
      case 0x0301: return 0x00FD
      case 0x0302: return 0x0177
      case 0x0303: return 0x1EF9
      case 0x0304: return 0x0233
      case 0x0307: return 0x1E8F
      case 0x0308: return 0x00FF
      case 0x0309: return 0x1EF7
      case 0x030A: return 0x1E99
      case 0x0323: return 0x1EF5
      default: return nil
      }
    case 0x007A:
      switch mark {
      case 0x0301: return 0x017A
      case 0x0302: return 0x1E91
      case 0x0307: return 0x017C
      case 0x030C: return 0x017E
      case 0x0323: return 0x1E93
      case 0x0331: return 0x1E95
      default: return nil
      }
    case 0x00E2:
      switch mark {
      case 0x0300: return 0x1EA7
      case 0x0301: return 0x1EA5
      case 0x0303: return 0x1EAB
      case 0x0309: return 0x1EA9
      default: return nil
      }
    case 0x00E4: return mark == 0x0304 ? 0x01DF : nil
    case 0x00E5: return mark == 0x0301 ? 0x01FB : nil
    case 0x00E6:
      switch mark {
      case 0x0301: return 0x01FD
      case 0x0304: return 0x01E3
      default: return nil
      }
    case 0x00E7: return mark == 0x0301 ? 0x1E09 : nil
    case 0x00EA:
      switch mark {
      case 0x0300: return 0x1EC1
      case 0x0301: return 0x1EBF
      case 0x0303: return 0x1EC5
      case 0x0309: return 0x1EC3
      default: return nil
      }
    case 0x00EF: return mark == 0x0301 ? 0x1E2F : nil
    case 0x00F4:
      switch mark {
      case 0x0300: return 0x1ED3
      case 0x0301: return 0x1ED1
      case 0x0303: return 0x1ED7
      case 0x0309: return 0x1ED5
      default: return nil
      }
    case 0x00F5:
      switch mark {
      case 0x0301: return 0x1E4D
      case 0x0304: return 0x022D
      case 0x0308: return 0x1E4F
      default: return nil
      }
    case 0x00F6: return mark == 0x0304 ? 0x022B : nil
    case 0x00F8: return mark == 0x0301 ? 0x01FF : nil
    case 0x00FC:
      switch mark {
      case 0x0300: return 0x01DC
      case 0x0301: return 0x01D8
      case 0x0304: return 0x01D6
      case 0x030C: return 0x01DA
      default: return nil
      }
    case 0x0103:
      switch mark {
      case 0x0300: return 0x1EB1
      case 0x0301: return 0x1EAF
      case 0x0303: return 0x1EB5
      case 0x0309: return 0x1EB3
      default: return nil
      }
    case 0x0113:
      switch mark {
      case 0x0300: return 0x1E15
      case 0x0301: return 0x1E17
      default: return nil
      }
    case 0x014D:
      switch mark {
      case 0x0300: return 0x1E51
      case 0x0301: return 0x1E53
      default: return nil
      }
    case 0x015B: return mark == 0x0307 ? 0x1E65 : nil
    case 0x0161: return mark == 0x0307 ? 0x1E67 : nil
    case 0x0169: return mark == 0x0301 ? 0x1E79 : nil
    case 0x016B: return mark == 0x0308 ? 0x1E7B : nil
    case 0x01A1:
      switch mark {
      case 0x0300: return 0x1EDD
      case 0x0301: return 0x1EDB
      case 0x0303: return 0x1EE1
      case 0x0309: return 0x1EDF
      case 0x0323: return 0x1EE3
      default: return nil
      }
    case 0x01B0:
      switch mark {
      case 0x0300: return 0x1EEB
      case 0x0301: return 0x1EE9
      case 0x0303: return 0x1EEF
      case 0x0309: return 0x1EED
      case 0x0323: return 0x1EF1
      default: return nil
      }
    case 0x01EB: return mark == 0x0304 ? 0x01ED : nil
    case 0x0227: return mark == 0x0304 ? 0x01E1 : nil
    case 0x0229: return mark == 0x0306 ? 0x1E1D : nil
    case 0x022F: return mark == 0x0304 ? 0x0231 : nil
    case 0x0292: return mark == 0x030C ? 0x01EF : nil
    case 0x1E37: return mark == 0x0304 ? 0x1E39 : nil
    case 0x1E5B: return mark == 0x0304 ? 0x1E5D : nil
    case 0x1E63: return mark == 0x0307 ? 0x1E69 : nil
    case 0x1EA1:
      switch mark {
      case 0x0302: return 0x1EAD
      case 0x0306: return 0x1EB7
      default: return nil
      }
    case 0x1EB9: return mark == 0x0302 ? 0x1EC7 : nil
    case 0x1ECD: return mark == 0x0302 ? 0x1ED9 : nil
    // Greek monotonic, dialytika & polytonic
    case 0x03B1:  // α
      switch mark {
      case 0x0300: return 0x1F70
      case 0x0301: return 0x03AC
      case 0x0304: return 0x1FB1
      case 0x0306: return 0x1FB0
      case 0x0313: return 0x1F00
      case 0x0314: return 0x1F01
      case 0x0342: return 0x1FB6
      case 0x0345: return 0x1FB3
      default: return nil
      }
    case 0x03B5:  // ε
      switch mark {
      case 0x0300: return 0x1F72
      case 0x0301: return 0x03AD
      case 0x0313: return 0x1F10
      case 0x0314: return 0x1F11
      default: return nil
      }
    case 0x03B7:  // η
      switch mark {
      case 0x0300: return 0x1F74
      case 0x0301: return 0x03AE
      case 0x0313: return 0x1F20
      case 0x0314: return 0x1F21
      case 0x0342: return 0x1FC6
      case 0x0345: return 0x1FC3
      default: return nil
      }
    case 0x03B9:  // ι
      switch mark {
      case 0x0300: return 0x1F76
      case 0x0301: return 0x03AF
      case 0x0304: return 0x1FD1
      case 0x0306: return 0x1FD0
      case 0x0308: return 0x03CA
      case 0x0313: return 0x1F30
      case 0x0314: return 0x1F31
      case 0x0342: return 0x1FD6
      default: return nil
      }
    case 0x03BF:  // ο
      switch mark {
      case 0x0300: return 0x1F78
      case 0x0301: return 0x03CC
      case 0x0313: return 0x1F40
      case 0x0314: return 0x1F41
      default: return nil
      }
    case 0x03C1:  // ρ
      switch mark {
      case 0x0313: return 0x1FE4
      case 0x0314: return 0x1FE5
      default: return nil
      }
    case 0x03C5:  // υ
      switch mark {
      case 0x0300: return 0x1F7A
      case 0x0301: return 0x03CD
      case 0x0304: return 0x1FE1
      case 0x0306: return 0x1FE0
      case 0x0308: return 0x03CB
      case 0x0313: return 0x1F50
      case 0x0314: return 0x1F51
      case 0x0342: return 0x1FE6
      default: return nil
      }
    case 0x03C9:  // ω
      switch mark {
      case 0x0300: return 0x1F7C
      case 0x0301: return 0x03CE
      case 0x0313: return 0x1F60
      case 0x0314: return 0x1F61
      case 0x0342: return 0x1FF6
      case 0x0345: return 0x1FF3
      default: return nil
      }
    case 0x03CA:  // ϊ
      switch mark {
      case 0x0300: return 0x1FD2
      case 0x0301: return 0x0390
      case 0x0342: return 0x1FD7
      default: return nil
      }
    case 0x03CB:  // ϋ
      switch mark {
      case 0x0300: return 0x1FE2
      case 0x0301: return 0x03B0
      case 0x0342: return 0x1FE7
      default: return nil
      }
    case 0x03AC: return mark == 0x0345 ? 0x1FB4 : nil
    case 0x03AE: return mark == 0x0345 ? 0x1FC4 : nil
    case 0x03CE: return mark == 0x0345 ? 0x1FF4 : nil
    case 0x1F70: return mark == 0x0345 ? 0x1FB2 : nil
    case 0x1F74: return mark == 0x0345 ? 0x1FC2 : nil
    case 0x1F7C: return mark == 0x0345 ? 0x1FF2 : nil
    case 0x1FB6: return mark == 0x0345 ? 0x1FB7 : nil
    case 0x1FC6: return mark == 0x0345 ? 0x1FC7 : nil
    case 0x1FF6: return mark == 0x0345 ? 0x1FF7 : nil
    case 0x1F00...0x1F01:
      switch mark {
      case 0x0300: return base + 2
      case 0x0301: return base + 4
      case 0x0342: return base + 6
      case 0x0345: return base + 0x80
      default: return nil
      }
    case 0x1F02...0x1F07:
      return mark == 0x0345 ? base + 0x80 : nil
    case 0x1F20...0x1F21:
      switch mark {
      case 0x0300: return base + 2
      case 0x0301: return base + 4
      case 0x0342: return base + 6
      case 0x0345: return base + 0x70
      default: return nil
      }
    case 0x1F22...0x1F27:
      return mark == 0x0345 ? base + 0x70 : nil
    case 0x1F30...0x1F31:
      switch mark {
      case 0x0300: return base + 2
      case 0x0301: return base + 4
      case 0x0342: return base + 6
      default: return nil
      }
    case 0x1F60...0x1F61:
      switch mark {
      case 0x0300: return base + 2
      case 0x0301: return base + 4
      case 0x0342: return base + 6
      case 0x0345: return base + 0x40
      default: return nil
      }
    case 0x1F62...0x1F67:
      return mark == 0x0345 ? base + 0x40 : nil
    case 0x1F10...0x1F11, 0x1F40...0x1F41:
      switch mark {
      case 0x0300: return base + 2
      case 0x0301: return base + 4
      default: return nil
      }
    case 0x1F50:
      switch mark {
      case 0x0300: return 0x1F52
      case 0x0301: return 0x1F54
      case 0x0342: return 0x1F56
      default: return nil
      }
    case 0x1F51:
      switch mark {
      case 0x0300: return 0x1F53
      case 0x0301: return 0x1F55
      case 0x0342: return 0x1F57
      default: return nil
      }
    // Arabic alef, waw and yeh with madda or hamza.
    case 0x0627:
      switch mark {
      case 0x0653: return 0x0622
      case 0x0654: return 0x0623
      case 0x0655: return 0x0625
      default: return nil
      }
    case 0x0648: return mark == 0x0654 ? 0x0624 : nil
    case 0x064A: return mark == 0x0654 ? 0x0626 : nil
    case 0x06D5: return mark == 0x0654 ? 0x06C0 : nil
    case 0x06C1: return mark == 0x0654 ? 0x06C2 : nil
    case 0x06D2: return mark == 0x0654 ? 0x06D3 : nil
    // Cyrillic
    case 0x0433: return mark == 0x0301 ? 0x0453 : nil  // г -> ѓ
    case 0x0435:  // е
      switch mark {
      case 0x0300: return 0x0450
      case 0x0308: return 0x0451
      default: return nil
      }
    case 0x0438:  // и
      switch mark {
      case 0x0300: return 0x045D
      case 0x0306: return 0x0439
      default: return nil
      }
    case 0x043A: return mark == 0x0301 ? 0x045C : nil  // к -> ќ
    case 0x0443: return mark == 0x0306 ? 0x045E : nil  // у -> ў
    case 0x0456: return mark == 0x0308 ? 0x0457 : nil  // і -> ї
    default: return nil
    }
  }

  /// Applies canonical combining-class ordering and NFC composition in place on
  /// a sequence of folded BMP UTF-16 code units.
  private static func composeInPlace(_ out: inout [UInt16]) {
    let count = out.count
    var result: [UInt16] = []
    result.reserveCapacity(count)
    var i = 0
    while i < count {
      let starter = out[i]
      let hasStarter = combiningClass(starter) == 0
      let markStart = hasStarter ? i + 1 : i
      var markEnd = markStart
      while markEnd < count && combiningClass(out[markEnd]) != 0 {
        markEnd += 1
      }
      if markEnd == markStart {
        result.append(starter)
        i += 1
        continue
      }
      var base = starter
      var marks: [UInt16] = []
      if hasStarter, let step = decomposeLatinStep(base) {
        var reversedMarks: [UInt16] = [step.mark]
        base = step.base
        while let next = decomposeLatinStep(base) {
          reversedMarks.append(next.mark)
          base = next.base
        }
        var r = reversedMarks.count
        while r > 0 {
          r -= 1
          marks.append(reversedMarks[r])
        }
      }
      var k = markStart
      while k < markEnd {
        marks.append(out[k])
        k += 1
      }
      // Stable insertion sort by canonical combining class (zero allocation,
      // WASI/Embedded Swift safe).
      if marks.count > 1 {
        var m = 1
        while m < marks.count {
          let current = marks[m]
          let currentCCC = combiningClass(current)
          var j = m
          while j > 0 && combiningClass(marks[j - 1]) > currentCCC {
            marks[j] = marks[j - 1]
            j -= 1
          }
          marks[j] = current
          m += 1
        }
      }
      if hasStarter {
        var lastCCC: UInt8 = 0
        var leftovers: [UInt16] = []
        var m = 0
        while m < marks.count {
          let mark = marks[m]
          let mc = combiningClass(mark)
          if lastCCC < mc, let composed = composeFoldedPair(base, mark) {
            base = composed
          } else {
            leftovers.append(mark)
            lastCCC = mc
          }
          m += 1
        }
        result.append(base)
        var l = 0
        while l < leftovers.count {
          result.append(leftovers[l])
          l += 1
        }
      } else {
        var m = 0
        while m < marks.count {
          result.append(marks[m])
          m += 1
        }
      }
      i = markEnd
    }
    out = result
  }

  /// Normalizes UTF-16 code units for search matching (collapsing runs of
  /// `isSearchSpace` to a single ASCII space `0x20`, trimming leading/trailing
  /// spaces, expanding `U+FB00...U+FB06` ligatures, folding case, long s, and
  /// curly apostrophes, and applying NFC composition for common combining marks).
  public static func normalizeSearchUnits(_ units: [UInt16]) -> [UInt16] {
    var out: [UInt16] = []
    out.reserveCapacity(units.count)
    var index = 0
    while index < units.count {
      let unit = units[index]
      // Preserve UTF-16 surrogate pairs without treating halves as BMP units.
      if unit >= 0xD800 && unit <= 0xDBFF, index + 1 < units.count {
        let low = units[index + 1]
        if low >= 0xDC00 && low <= 0xDFFF {
          out.append(unit)
          out.append(low)
          index += 2
          continue
        }
      }
      if isSearchSpace(unit) {
        if let last = out.last, last != 0x20 {
          out.append(0x20)
        }
      } else if let letters = ligatureLetters(unit) {
        for letter in letters {
          out.append(letter)
        }
      } else {
        let folded = fold(unit)
        appendFoldedUnit(folded, to: &out)
      }
      index += 1
    }
    if let last = out.last, last == 0x20 {
      out.removeLast()
    }
    composeInPlace(&out)
    return out
  }

  /// Counts non-overlapping occurrences of `needleFolded` inside `haystack`.
  /// Returns `0` when `needleFolded` is empty or longer than `haystack`.
  public static func countNonOverlappingMatches(needleFolded: [UInt16], inFolded haystack: [UInt16]) -> Int {
    let needleCount = needleFolded.count
    let hayCount = haystack.count
    guard needleCount > 0, needleCount <= hayCount else { return 0 }
    func splitsSurrogatePair(at index: Int) -> Bool {
      index > 0 && index < hayCount
        && haystack[index - 1] >= 0xD800 && haystack[index - 1] <= 0xDBFF
        && haystack[index] >= 0xDC00 && haystack[index] <= 0xDFFF
    }
    let limit = hayCount - needleCount
    let first = needleFolded[0]
    var count = 0
    var i = 0
    while i <= limit {
      if haystack[i] == first {
        var matched = true
        var j = 1
        while j < needleCount {
          if haystack[i + j] != needleFolded[j] {
            matched = false
            break
          }
          j += 1
        }
        // A truncated query must never match half of a supplementary scalar.
        if matched, !splitsSurrogatePair(at: i), !splitsSurrogatePair(at: i + needleCount) {
          count += 1
          i += needleCount
          continue
        }
      }
      i += 1
    }
    return count
  }

  /// Expands ligature presentation forms (`U+FB00...U+FB06`), folds case, long s
  /// (`ſ` -> `s`), and curly apostrophe (`’` -> `'`), applies NFC composition for
  /// common combining marks, and collapses runs of `isSearchSpace` to a single
  /// ASCII space (`0x20`) via pure UTF-8 decoding.
  public static func foldSearchText(_ text: String) -> String {
    let utf8 = Array(text.utf8)
    let count = utf8.count
    var rawOut: [UInt8] = []
    rawOut.reserveCapacity(count)
    // Decode UTF-8 into UTF-16 code units, preserving invalid bytes directly via
    // a parallel marker pass only when malformed bytes occur.
    var hasMalformed = false
    var units: [UInt16] = []
    units.reserveCapacity(count)
    var i = 0
    while i < count {
      let b0 = utf8[i]
      let scalar: UInt32
      let step: Int
      if b0 < 0x80 {
        scalar = UInt32(b0)
        step = 1
      } else if (b0 & 0xE0) == 0xC0, i + 1 < count, (utf8[i + 1] & 0xC0) == 0x80 {
        scalar = (UInt32(b0 & 0x1F) << 6) | UInt32(utf8[i + 1] & 0x3F)
        step = 2
      } else if (b0 & 0xF0) == 0xE0, i + 2 < count,
        (utf8[i + 1] & 0xC0) == 0x80, (utf8[i + 2] & 0xC0) == 0x80
      {
        scalar =
          (UInt32(b0 & 0x0F) << 12)
          | (UInt32(utf8[i + 1] & 0x3F) << 6)
          | UInt32(utf8[i + 2] & 0x3F)
        step = 3
      } else if (b0 & 0xF8) == 0xF0, b0 <= 0xF4, i + 3 < count,
        (utf8[i + 1] & 0xC0) == 0x80, (utf8[i + 2] & 0xC0) == 0x80, (utf8[i + 3] & 0xC0) == 0x80
      {
        let decoded =
          (UInt32(b0 & 0x07) << 18)
          | (UInt32(utf8[i + 1] & 0x3F) << 12)
          | (UInt32(utf8[i + 2] & 0x3F) << 6)
          | UInt32(utf8[i + 3] & 0x3F)
        if decoded >= 0x10000 && decoded <= 0x10FFFF {
          scalar = decoded
          step = 4
        } else {
          hasMalformed = true
          rawOut.append(b0)
          i += 1
          continue
        }
      } else {
        hasMalformed = true
        rawOut.append(b0)
        i += 1
        continue
      }
      i += step
      if scalar <= 0xFFFF {
        units.append(UInt16(scalar))
      } else {
        let adjusted = scalar - 0x10000
        units.append(UInt16(0xD800 + (adjusted >> 10)))
        units.append(UInt16(0xDC00 + (adjusted & 0x3FF)))
      }
    }
    if hasMalformed {
      // Fallback streaming path that preserves malformed raw bytes untouched.
      var out: [UInt8] = []
      out.reserveCapacity(count)
      var idx = 0
      while idx < count {
        let b0 = utf8[idx]
        let scalar: UInt32
        let step: Int
        if b0 < 0x80 {
          scalar = UInt32(b0)
          step = 1
        } else if (b0 & 0xE0) == 0xC0, idx + 1 < count, (utf8[idx + 1] & 0xC0) == 0x80 {
          scalar = (UInt32(b0 & 0x1F) << 6) | UInt32(utf8[idx + 1] & 0x3F)
          step = 2
        } else if (b0 & 0xF0) == 0xE0, idx + 2 < count,
          (utf8[idx + 1] & 0xC0) == 0x80, (utf8[idx + 2] & 0xC0) == 0x80
        {
          scalar =
            (UInt32(b0 & 0x0F) << 12)
            | (UInt32(utf8[idx + 1] & 0x3F) << 6)
            | UInt32(utf8[idx + 2] & 0x3F)
          step = 3
        } else if (b0 & 0xF8) == 0xF0, b0 <= 0xF4, idx + 3 < count,
          (utf8[idx + 1] & 0xC0) == 0x80, (utf8[idx + 2] & 0xC0) == 0x80, (utf8[idx + 3] & 0xC0) == 0x80
        {
          let decoded =
            (UInt32(b0 & 0x07) << 18)
            | (UInt32(utf8[idx + 1] & 0x3F) << 12)
            | (UInt32(utf8[idx + 2] & 0x3F) << 6)
            | UInt32(utf8[idx + 3] & 0x3F)
          if decoded >= 0x10000 && decoded <= 0x10FFFF {
            out.append(b0)
            out.append(utf8[idx + 1])
            out.append(utf8[idx + 2])
            out.append(utf8[idx + 3])
            idx += 4
            continue
          }
          out.append(b0)
          idx += 1
          continue
        } else {
          out.append(b0)
          idx += 1
          continue
        }
        idx += step
        if scalar <= 0xFFFF {
          let unit = UInt16(scalar)
          if isSearchSpace(unit) {
            if let last = out.last, last != 0x20 { out.append(0x20) }
          } else if let letters = ligatureLetters(unit) {
            for letter in letters { out.append(UInt8(letter)) }
          } else {
            appendUTF8(UInt32(fold(unit)), to: &out)
          }
        } else {
          appendUTF8(scalar, to: &out)
        }
      }
      if let last = out.last, last == 0x20 { out.removeLast() }
      return String(decoding: out, as: UTF8.self)
    }

    let normalized = normalizeSearchUnits(units)
    rawOut.removeAll(keepingCapacity: true)
    var n = 0
    while n < normalized.count {
      let unit = normalized[n]
      if unit >= 0xD800 && unit <= 0xDBFF, n + 1 < normalized.count {
        let low = normalized[n + 1]
        if low >= 0xDC00 && low <= 0xDFFF {
          let scalar = 0x10000 + ((UInt32(unit - 0xD800) << 10) | UInt32(low - 0xDC00))
          appendUTF8(scalar, to: &rawOut)
          n += 2
          continue
        }
      }
      appendUTF8(UInt32(unit), to: &rawOut)
      n += 1
    }
    return String(decoding: rawOut, as: UTF8.self)
  }

  private static func appendUTF8(_ scalar: UInt32, to bytes: inout [UInt8]) {
    if scalar < 0x80 {
      bytes.append(UInt8(scalar))
    } else if scalar < 0x800 {
      bytes.append(UInt8(0xC0 | (scalar >> 6)))
      bytes.append(UInt8(0x80 | (scalar & 0x3F)))
    } else if scalar < 0x10000 {
      bytes.append(UInt8(0xE0 | (scalar >> 12)))
      bytes.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
      bytes.append(UInt8(0x80 | (scalar & 0x3F)))
    } else {
      bytes.append(UInt8(0xF0 | (scalar >> 18)))
      bytes.append(UInt8(0x80 | ((scalar >> 12) & 0x3F)))
      bytes.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
      bytes.append(UInt8(0x80 | (scalar & 0x3F)))
    }
  }
}

/// Reads a TEI document as a document—pages, and the lines on them—rather
/// than as a tree. The search-folding helpers below are unguarded so the
/// server indexer and Embedded Swift browser Find share one exact definition.
public enum TEIRenderer {
  /// Folds a single BMP UTF-16 code unit using the canonical search-folding table.
  public static func fold(_ unit: UInt16) -> UInt16 {
    TEISearchNormalization.fold(unit)
  }

  /// Normalizes UTF-16 code units for search matching (spaces, ligatures, case,
  /// long s, curly apostrophes, and NFC composition for common combining marks).
  public static func normalizeSearchUnits(_ units: [UInt16]) -> [UInt16] {
    TEISearchNormalization.normalizeSearchUnits(units)
  }

  /// Normalizes UTF-8 text for search matching using the same rules as
  /// `normalizeSearchUnits(_:)`.
  public static func foldSearchText(_ text: String) -> String {
    TEISearchNormalization.foldSearchText(text)
  }

  /// Counts non-overlapping occurrences of `needleFolded` inside `haystack`.
  public static func countNonOverlappingMatches(needleFolded: [UInt16], inFolded haystack: [UInt16]) -> Int {
    TEISearchNormalization.countNonOverlappingMatches(needleFolded: needleFolded, inFolded: haystack)
  }
}

#if SERVER
  import Foundation

  /// One facsimile and the reading of it: the image the page was transcribed
  /// from, and the lines that transcription holds.
  public struct TEIPage: Sendable {
    public let label: String
    public let facsimileURL: String
    /// The lines a reader sees, read the first time they are asked for: a
    /// document's pages are listed whole far more often than read whole—a
    /// roster of a long book wants every page's label and markup, the
    /// reader one page's lines (user, 2026-10-11).
    public var lines: [TEILine] { reading.lines }
    /// The roster, reader, and progress indicator all ask this of the
    /// same immutable page. Keep the result for the lifetime of that page.
    public var hasMarkup: Bool { reading.hasMarkup(markup, ancestors: ancestors) }

    /// Faults depend on this exact page's label and zone IDs, as well as
    /// its markup. A different page always has a separate Reading.
    func faults(_ check: () -> [TEIFault]) -> [TEIFault] { reading.faults(check) }
    private let reading: Reading

    /// A highlighted reading has fresh lines, but the same printed words
    /// and measurements. Keep just these immutable values with the page.
    /// The XML nodes themselves are mutable during projection and stay local.
    struct Structure: Sendable {
      let projection = Once<TEIProjection>()
      let analysis = Once<TEIProjection.Analysis>()
      let wordIndex = Once<TEIProjection.PageWordIndex>()
      let layout = Once<[TEIFacsimile.LayoutZone]>()
      let wordZones = Once<[TEIFacsimile.WordZone]>()
      let elementZones = Once<[TEIElementZone]>()
    }

    /// Lightweight document-wide page descriptors shared across pages read from
    /// one TEI document, enabling cross-page broken-word resolution without
    /// creating retain cycles (`DocumentContext` holds `Structure`, never `TEIPage`).
    final class DocumentContext: Sendable {
      struct Entry: Sendable {
        let markup: String
        let ancestors: [TEIMarkup.Ancestor]
        let unclosedChoices: [TEIMarkup.ChoiceResolution]
        let joinsPrevious: Bool
        let joinsNext: Bool
        let structure: Structure
      }

      let entries: [Entry]

      init(entries: [Entry]) {
        self.entries = entries
      }
    }

    final class Once<Value: Sendable>: @unchecked Sendable {
      private let lock = NSLock()
      private var stored: Value?

      func value(_ read: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        if let stored { return stored }
        let result = read()
        stored = result
        return result
      }
    }

    let structure: Structure
    let ancestors: [TEIMarkup.Ancestor]
    let unclosedChoices: [TEIMarkup.ChoiceResolution]
    let exactRenditions: [[UInt8]: (id: String, tokens: String)]
    let effectiveMarkup: String
    let documentContext: DocumentContext?
    /// Absolute 0-based page ordinal within the parsed document, independent of
    /// IIIF service locator (`serviceID`).
    public let pageIndex: Int?
    /// Normalized IIIF service locator for this page's facsimile URL, kept
    /// separate from the page's unique ordinal `pageIndex`.
    public var serviceID: String { TEIRenderer.serviceID(ofFacsimile: facsimileURL) }
    /// Occurrence-aware identity of this page within its document.
    public var pageKey: TEIPageKey { TEIPageKey(serviceID: serviceID, pageIndex: pageIndex ?? 0) }
    /// Whether this page's opening `<pb facs="..." break="no"/>` continues the
    /// preceding page's word without introducing a word break.
    public let joinsPrevious: Bool
    /// Whether the following page's opening `<pb facs="..." break="no"/>`
    /// continues this page's final word without introducing a word break.
    let joinsNext: Bool
    /// Zone IDs belonging to this page's own `<surface>` (plus any referenced
    /// in its markup) when parsed from a multi-page document; `nil` when all
    /// entries in `zones` belong to this page.
    let ownZoneIDs: Set<String>?

    func parsedRoot() -> TEIMarkup.Element {
      TEIMarkup.document(
        TEIProjection.normalized(effectiveMarkup), ancestors: ancestors, unclosedChoices: unclosedChoices)
    }

    var projection: TEIProjection {
      structure.projection.value {
        TEIProjection.of(
          markup: effectiveMarkup, ancestors: ancestors, unclosedChoices: unclosedChoices)
      }
    }
    var analysis: TEIProjection.Analysis {
      structure.analysis.value {
        projection.analyze(joinsPrevious: joinsPrevious, joinsNext: joinsNext)
      }
    }
    var units: [TEIProjection.Unit] { analysis.units }
    var leadingContinuation: TEIProjection.LeadingContinuation { analysis.leadingContinuation }

    /// Cached page-local word, position, and sentence index.
    public var wordIndex: TEIProjection.PageWordIndex {
      structure.wordIndex.value { TEIProjection.PageWordIndex(projection: projection, units: units) }
    }

    func followingAnalysis(atOffset offset: Int) -> TEIProjection.Analysis? {
      guard offset > 0, let documentContext, let pageIndex else { return nil }
      let target = pageIndex + offset
      guard documentContext.entries.indices.contains(target) else { return nil }
      let entry = documentContext.entries[target]
      return entry.structure.analysis.value {
        entry.structure.projection.value {
          TEIProjection.of(
            markup: entry.markup, ancestors: entry.ancestors, unclosedChoices: entry.unclosedChoices)
        }.analyze(joinsPrevious: entry.joinsPrevious, joinsNext: entry.joinsNext)
      }
    }

    /// The page's own markup, for a reader who wants to see the tags.
    public let markup: String
    /// The document's zones (its `<facsimile>`'s, by `xml:id`): where the
    /// page's figures and decorated initials sit, which its markup names by
    /// `facs="#…"` but does not hold.
    public let zones: [String: TEIZone]
    /// The ids of every zone the document's facsimile holds, of any kind
    /// (`TEIFacsimile.zoneIDs`): the boxes in `zones`, the page's text block
    /// and the scan's measured layout, which a word's `@facs` names. What a
    /// `facs="#…"` must name (`TEIFault.Kind.zone`).
    public let zoneIDs: Set<String>
    public let renditions: [String: String]
    /// Its main text block as measured on its scan (its surface's
    /// `textblock` zone), nil where it was not measured.
    public let textBlock: TEITextBlock?
    /// The size of its work's pages' scans in pixels, its body pages'
    /// (`TEIFacsimile.workPage`): what tells a page genuinely larger (a
    /// plate, a foldout). Nil where it is not known.
    public let workPage: (width: Double, height: Double)?
    /// The page's own ink where it is no theme color (`ink(ofBreak:)`): the
    /// `color(NAME)` of its `<pb>`, the default ink of all it prints, which
    /// the reader draws as encoded (a cover's gilt, yellow); nil for black
    /// or white, the theme's (black on white in light mode, the inverse in
    /// dark; user, 2026-10-30), and where the page names none.
    public let ink: String?
    /// The document's baseline BCP 47 language tag (`TEIRenderer.language(in:)`),
    /// empty where none is declared. Preserved on cached pages so inline language
    /// isolation knows the document baseline even when rendered without the full XML.
    public let documentLanguage: String
    /// Effective inherited `xml:lang` active at the page's opening `<pb>` marker.
    public let inheritedLang: String?
    /// Effective inherited `xml:space` attribute (`"preserve"` or `"default"`) at the page's opening `<pb>` marker.
    public let inheritedSpace: String?
    /// Canonical sorted in-scope namespace bindings `(prefix, uri)` active at the page's opening `<pb>` marker.
    public let namespaceBindings: [(prefix: String, uri: String)]
    /// Ordered outer-to-inner ancestor rendering context stack at the page's opening `<pb>` marker.
    public let ancestorContext: [String]
    /// Whether `xml:space="preserve"` is effective at the start and end of the page slice.
    let leadingSpacePreserved: Bool
    let trailingSpacePreserved: Bool

    public init(
      label: String, facsimileURL: String, lines: [TEILine], markup: String, zones: [String: TEIZone] = [:],
      zoneIDs: Set<String>? = nil, renditions: [String: String] = [:], textBlock: TEITextBlock? = nil,
      workPage: (width: Double, height: Double)? = nil, ink: String? = nil, documentLanguage: String = "",
      inheritedLang: String? = nil, inheritedSpace: String? = nil,
      namespaceBindings: [(prefix: String, uri: String)] = [], ancestorContext: [String] = [],
      joinsPrevious: Bool = false
    ) {
      self.init(
        label: label, facsimileURL: facsimileURL, markup: markup, zones: zones, zoneIDs: zoneIDs,
        renditions: renditions, textBlock: textBlock, workPage: workPage, ink: ink,
        documentLanguage: documentLanguage, inheritedLang: inheritedLang, inheritedSpace: inheritedSpace,
        namespaceBindings: namespaceBindings, ancestorContext: ancestorContext,
        joinsPrevious: joinsPrevious
      ) { lines }
    }

    init(
      label: String, facsimileURL: String, markup: String, zones: [String: TEIZone], zoneIDs: Set<String>? = nil,
      renditions: [String: String] = [:], exactRenditions: [[UInt8]: (id: String, tokens: String)] = [:],
      textBlock: TEITextBlock? = nil,
      workPage: (width: Double, height: Double)? = nil, ink: String? = nil,
      documentLanguage: String = "",
      inheritedLang: String? = nil, inheritedSpace: String? = nil,
      namespaceBindings: [(prefix: String, uri: String)] = [], ancestorContext: [String] = [],
      leadingSpacePreserved: Bool = false, trailingSpacePreserved: Bool = false,
      joinsPrevious: Bool = false, joinsNext: Bool = false,
      structure: Structure = Structure(), ancestors: [TEIMarkup.Ancestor] = [],
      unclosedChoices: [TEIMarkup.ChoiceResolution] = [],
      effectiveMarkup: String? = nil, documentContext: DocumentContext? = nil, pageIndex: Int? = nil,
      ownZoneIDs: Set<String>? = nil,
      read: @escaping @Sendable () -> [TEILine]
    ) {
      self.structure = structure
      self.ancestors = ancestors
      self.unclosedChoices = unclosedChoices
      self.exactRenditions = exactRenditions
      self.effectiveMarkup = effectiveMarkup ?? markup
      self.documentContext = documentContext
      self.pageIndex = pageIndex
      self.joinsPrevious = joinsPrevious
      self.joinsNext = joinsNext
      self.ownZoneIDs = ownZoneIDs
      self.label = label
      self.facsimileURL = facsimileURL
      self.reading = Reading(read)
      self.markup = markup
      self.zones = zones
      self.zoneIDs = zoneIDs ?? Set(zones.keys)
      self.renditions = renditions
      self.textBlock = textBlock
      self.workPage = workPage
      self.ink = ink
      self.documentLanguage = documentLanguage
      self.inheritedLang = inheritedLang
      self.inheritedSpace = inheritedSpace
      self.namespaceBindings = namespaceBindings
      self.ancestorContext = ancestorContext
      self.leadingSpacePreserved = leadingSpacePreserved
      self.trailingSpacePreserved = trailingSpacePreserved
    }

    /// The ink a page break (`<pb …>`, its tag) names for its page: its
    /// rend's `color(NAME)` (gnorium-python `base_tei.page_pair`), unless
    /// NAME is black or white, which are the theme's.
    static func ink(ofBreak tag: String) -> String? {
      let named = XMLFormatter.attribute("rend", in: tag).split(whereSeparator: \.isWhitespace).compactMap {
        token -> String? in
        guard token.hasPrefix("color("), token.hasSuffix(")") else { return nil }
        let name = String(token.dropFirst(6).dropLast())
        return TEIRenderer.inks.contains(name) ? name : nil
      }.last
      guard let named, named != "black", named != "white" else { return nil }
      return named
    }

    /// The type area the page is set in (user, 2026-10-14): the work's
    /// (`TEIRendition.typeArea(in:)`, its header's), else the page's own
    /// measured main text block (`TEITextBlock.typeArea`), else none. The
    /// page is its type area and its marginalia with the type area's margin, equal,
    /// around them (`TEIView`), unless it is genuinely larger than its
    /// work's pages (a plate, a foldout, a manuscript leaf): its leaf
    /// larger than theirs by more than a margin either way. Then it is its
    /// leaf's own size, at the same scale (`TEIPageTypeArea.page`). Leaves,
    /// never photographs: a photograph of an opening, a ruler beside it, is
    /// no larger page, and every leaf of a size is one box, its blank's
    /// mark where every other blank's is (user, 2026-10-26).
    /// A page with no type of its own and no main text, but something its
    /// zones place on its kept leaf (Hamlet Q1's front cover), is its leaf
    /// (`leafTypeArea`), whatever type area its work declares: set in the
    /// work's under the integrated header (user, 2026-10-31), the cover's
    /// text block was the work's measure, which the reader's overlay and
    /// the structure check lay its scan's text block on, its gilt drawn
    /// off its lettering; as filed, before Integration, it is its leaf.
    public var typeArea: TEIPageTypeArea? {
      let read = lines
      if let leaf = Self.leafTypeArea(of: textBlock, lines: read) { return leaf }
      let direction = TEIRenderer.pageLayoutDirection(
        documentLanguage: documentLanguage, renditions: renditions, lines: read)
      return Self.typeArea(
        renditions: renditions, textBlock: textBlock, workPage: workPage, first: read.first, lines: read,
        writingMode: direction.writingMode, isRTL: direction.isRTL)
    }

    /// The page's scan's width in the em the page is set in (TEIView's
    /// `data-scan-em`, the reader's overlay's type scale), the type area's
    /// (`typeArea`) own rule: a page set in its leaf (`leafTypeArea`) at its
    /// leaf's width over `leafMeasure`, whatever type its work or its scan
    /// declares (user, 2026-11-03: Hamlet Q1's front cover was laid at its
    /// work's em, its text pages' photographs 80.61 em across, where its
    /// edition sets its leaf 38 em wide: the overlay drew the gilt border and
    /// corner ornaments at 0.63 of the scan's, hung from the board's top);
    /// else its scan's own body type (`TEITextBlock.typeArea`), else its work's
    /// type area's (`TEIRendition.typeArea(in:)`, `max-inline-size`). Nil where
    /// none gives a width.
    public var scanWidth: Double? {
      if let block = textBlock, case _? = Self.leafTypeArea(of: block, lines: lines), let leaf = block.leafBox {
        return Self.leafMeasure * block.frameWidth / (leaf.right - leaf.left)
      }
      if let own = textBlock?.typeArea, own.width > 0 { return own.width }
      if let work = TEIRendition.typeArea(in: renditions), work.width > 0 { return work.width }
      return nil
    }

    /// The width in em a page with no type of its own lays its leaf at
    /// (`leafTypeArea`): the canonical render's page (TEIView's, 640 px less
    /// its 16 px gutters, at its 16 px em).
    public static let leafMeasure = 38.0

    /// The edition face's cap height in its em (gnorium-python
    /// `edition_face.edition().cap_height`, Noto Serif's): the height of a
    /// line of capitals' ink, which a line placed by its zone is sized by
    /// (`placedByZone`).
    public static let capHeight = 0.714

    /// The type area of a page with no type area of its own (no work type area, no body
    /// type measured on its scan: a board lettered in gilt, Hamlet Q1's
    /// front cover, 2026-10-30) that sets no main text (`isMainText`) but
    /// a line or a figure its zone places: its leaf, `leafMeasure` em wide,
    /// at its own proportions, no margin around it, each line and figure
    /// set on it at its zone (`placedByZone`). Without it such a page was
    /// without a type area and nothing on it placed: its lettering ran at the top left
    /// at the reader's size, its crest at its drawing's own pixels. Nil
    /// where the page keeps no leaf or its scan's size is not given.
    static func leafTypeArea(of textBlock: TEITextBlock?, lines: [TEILine]) -> TEIPageTypeArea? {
      guard !lines.contains(where: isMainText),
        lines.contains(where: { line in
          if case .figure(_, _?, _) = line.kind { return true }
          if case _? = line.zone { return true }
          return false
        }),
        let block = textBlock, block.frameWidth > 0, block.frameHeight > 0, let leaf = block.leafBox
      else { return nil }
      return TEIPageTypeArea(
        measure: leafMeasure, height: leafMeasure * (leaf.bottom - leaf.top) / (leaf.right - leaf.left), head: 0,
        foot: 0, inner: 0, outer: 0)
    }

    static func typeArea(
      renditions: [String: String], textBlock: TEITextBlock?, workPage: (width: Double, height: Double)?,
      first: TEILine?, lines: [TEILine] = [],
      writingMode: TEIRenderer.PageWritingMode = .horizontalTB, isRTL: Bool? = nil
    ) -> TEIPageTypeArea? {
      guard let work = TEIRendition.typeArea(in: renditions) ?? textBlock?.typeArea else { return nil }
      var page: (width: Double, height: Double)?
      if let workPage, let textBlock, textBlock.frameWidth > 0, textBlock.frameHeight > 0,
        textBlock.paperWidth - workPage.width > work.leastMargin * work.body
          || textBlock.paperHeight - workPage.height > work.leastMargin * work.body
      {
        page = (textBlock.paperWidth / work.body, textBlock.paperHeight / work.body)
      }
      let inset = (page == nil && !writingMode.isVertical) ? firstLineInset(first, in: textBlock, work: work) : 0
      let recto = textBlock?.recto ?? true
      var inner = work.inner
      var outer = work.outer
      // When a page places marks into its left or right margin via hanging
      // `margin-inline-start` or `margin-left` (e.g. pothi marginal
      // abbreviations or folio numerals riding on a body row), widen the
      // corresponding physical page margin up to its own measured leaf's
      // margin so `.tei-page-text` (`overflow-x: auto`) never clips authentic
      // marginal ink that sits inside the leaf.
      let resolvedRTL = isRTL ?? (writingMode.isVertical ? false : TEIRenderer.isFirstStrongRTL(lines))
      let hanging = hangingMargins(in: lines, measure: work.measure, writingMode: writingMode, isRTL: resolvedRTL)
      if hanging.left > 0, let block = textBlock, !block.derived, let margins = block.margins, work.body > 0 {
        let leafLeft = margins.left / work.body
        let currentLeft = recto ? inner : outer
        let widened = min(hanging.left + 0.5, leafLeft)
        if widened > currentLeft {
          if recto { inner = widened } else { outer = widened }
        }
      }
      if hanging.right > 0, let block = textBlock, !block.derived, let margins = block.margins, work.body > 0 {
        let leafRight = margins.right / work.body
        let currentRight = recto ? outer : inner
        let widened = min(hanging.right + 0.5, leafRight)
        if widened > currentRight {
          if recto { outer = widened } else { inner = widened }
        }
      }
      return TEIPageTypeArea(
        measure: work.measure, height: work.height - inset, head: work.head + inset, foot: work.foot, inner: inner,
        outer: outer, recto: recto, pageWidth: page?.width ?? 0, pageHeight: page?.height ?? 0)
    }

    private static func hangingMargins(
      in lines: [TEILine], measure: Double, writingMode: TEIRenderer.PageWritingMode, isRTL: Bool
    ) -> (left: Double, right: Double) {
      var deepestLeft = 0.0
      var deepestRight = 0.0
      func lengthInRem(_ raw: String, scale: Double) -> Double? {
        guard let length = TEIRendition.Length(raw) else { return nil }
        if length.value == 0 { return 0 }
        if length.unit == "rem" { return length.value }
        if length.unit == "em" { return length.value * scale }
        return nil
      }
      for line in lines {
        let setting = TEIRendition.Setting(line.rend)
        let scale = TEIRendition.fontSize(of: line.rend) ?? 1.0
        let lineMode = TEIRenderer.writingMode(in: line.rend) ?? writingMode
        let lineIsRTL = lineMode.isVertical ? false : (TEIRenderer.direction(in: line.rend) ?? isRTL)
        var physicalLeft: Double?
        var physicalRight: Double?
        var explicitWidth: Double?
        // Resolve physical and logical margin declarations in source order onto
        // physical left/right edges under the line's effective writing-mode and direction.
        for entry in setting.entries where entry.key.hasPrefix("css:") {
          let property = String(entry.key.dropFirst(4))
          let rawValue = String(entry.token.dropFirst(5 + property.count))
          switch property {
          case "margin-left":
            if let rem = lengthInRem(rawValue, scale: scale) { physicalLeft = rem }
          case "margin-right":
            if let rem = lengthInRem(rawValue, scale: scale) { physicalRight = rem }
          case "margin-inline-start" where !lineMode.isVertical:
            if let rem = lengthInRem(rawValue, scale: scale) {
              if lineIsRTL { physicalRight = rem } else { physicalLeft = rem }
            }
          case "margin-inline-end" where !lineMode.isVertical:
            if let rem = lengthInRem(rawValue, scale: scale) {
              if lineIsRTL { physicalLeft = rem } else { physicalRight = rem }
            }
          case "inline-size" where !lineMode.isVertical, "width":
            if let rem = lengthInRem(rawValue, scale: scale), rem > 0 { explicitWidth = rem }
          default:
            break
          }
        }
        func widthEms() -> Double {
          if let explicitWidth { return explicitWidth }
          let chars = max(1, line.text.filter { !$0.isWhitespace }.count)
          return max(1.0, Double(chars) * 0.6 * scale)
        }
        if let left = physicalLeft {
          if left < 0 {
            let overhang = -left
            if overhang > deepestLeft { deepestLeft = overhang }
          } else if measure > 0, left >= measure {
            let overhang = (left - measure) + widthEms()
            if overhang > deepestRight { deepestRight = overhang }
          }
        }
        if let right = physicalRight {
          if right < 0 {
            let overhang = -right
            if overhang > deepestRight { deepestRight = overhang }
          } else if measure > 0, right >= measure {
            let overhang = (right - measure) + widthEms()
            if overhang > deepestLeft { deepestLeft = overhang }
          }
        }
      }
      return (deepestLeft, deepestRight)
    }

    /// A short text block may start well below the usual first
    /// line (Hamlet Q1 p. 3). Keep that space within the work's leaf only
    /// when the first line confirms the measured block. A leading
    /// <space> is already a line of its own, so it cannot count twice.
    private static func firstLineInset(_ first: TEILine?, in block: TEITextBlock?, work: TEIWorkTypeArea) -> Double {
      guard let first, isMainText(first), first.boxes.isEmpty, let zone = first.zone,
        let block, !block.derived, let leaf = block.leafBox, leaf.bottom > leaf.top,
        let margins = block.margins, let size = block.size,
        TEIRendition.css(from: first.rend, only: ["margin-block-start"]).isEmpty
      else { return 0 }
      let line = zone.percent
      let lineHeight = line.height / 100 * block.frameHeight
      let top = line.y / 100 * block.frameHeight - leaf.top
      guard lineHeight > 0, abs(top - margins.head) <= lineHeight else { return 0 }
      let scale = (work.head + work.height + work.foot) / (leaf.bottom - leaf.top)
      let inset = margins.head * scale - work.head
      guard inset > lineHeight * scale, size.height > 0, inset + size.height * scale <= work.height else { return 0 }
      return inset
    }

    /// A figure's setting (gnorium-python `base_tei._figure`): its size and
    /// its place across and down, in the body's em, as the scan has them.
    public static let figureSetting: Set<String> = [
      "inline-size", "block-size", "margin-inline-start", "margin-block-start",
    ]

    /// A line's setting by its zone (`placedByZone`): its box, its place
    /// across and down, its text centered in it.
    public static let lineSetting: Set<String> = [
      "inline-size", "block-size", "margin-inline-start", "margin-block-start",
    ]

    /// Properties that indicate a line already carries its own box or
    /// vertical placement (a witness-level `#mark-*` role placement with only
    /// `margin-inline-start` / `text-align` must not disable zone placement on
    /// a page with no main text).
    private static let ownLinePlacement: Set<String> = [
      "inline-size", "block-size", "margin-block-start",
    ]

    private static let overriddenHorizontalPrefixes: [String] = [
      "css:text-align=",
      "css:margin-inline-start=",
      "css:margin-inline-end=",
      "css:margin-left=",
      "css:margin-right=",
      "align(",
    ]

    private static func stripHorizontalPlacement(from rend: String) -> String {
      guard !rend.isEmpty else { return rend }
      return rend.split(whereSeparator: \.isWhitespace).filter { token in
        !overriddenHorizontalPrefixes.contains { token.hasPrefix($0) }
      }.joined(separator: " ")
    }

    /// Where a line set in a box of its own (`placedByZone`: its zone's
    /// width, centered in it) runs, reflowed (user, 2026-11-03): about its
    /// box's middle, as far either way as the nearer side of the type area's
    /// `measure` (in the page's em) lets it, never narrower than its box;
    /// its start and its size in its own em, as its setting writes its box.
    /// Its box is its ink's width, which the edition face fills to within a
    /// hair, and CSS spaces a tracked line after its last letter too: in its
    /// box alone, reflowed, a line wrapped (Hamlet Q1's front cover: "HAMLE"
    /// over its "T", "SHAKESPEAR" over its "E", "LONDON" over "1603"). Nil
    /// for a line with no box of its own, or one not centered in it.
    public static func reflowedBox(of rend: String, measure: Double) -> (start: Double, size: Double)? {
      // As its setting is drawn (`TEIRendition.css(from:)`): a value out of bounds is none.
      let setting = TEIRendition.Setting(rend)
      func drawn(_ property: String) -> TEIRendition.Length? {
        setting.value(property).flatMap { TEIRendition.valid(property: property, value: $0) ? TEIRendition.Length($0) : nil }
      }
      guard let size = drawn("inline-size"), size.unit == "em", size.value > 0,
        setting.value("text-align") == "center", let scale = TEIRendition.fontSize(of: rend), scale > 0
      else { return nil }
      let start = drawn("margin-inline-start").flatMap { $0.unit == "em" || $0.value == 0 ? $0.value : nil } ?? 0
      let middle = (start + size.value / 2) * scale
      let half = max(size.value / 2 * scale, min(middle, measure - middle))
      return ((middle - half) / scale, 2 * half / scale)
    }

    /// Whether `line` is of the page's main text: its text, a heading, a
    /// speaker or a stage direction, a table. A note (a binding's lettering,
    /// a marginal note), furniture, a figure, a rule, a space, a gap is not.
    static func isMainText(_ line: TEILine) -> Bool {
      switch line.kind {
      case .text, .heading, .speaker, .stage, .table: return true
      default: return false
      }
    }

    /// `lines` with each figure that has no setting of its own set by its
    /// zone (user, 2026-10-30), and on a page with no main text
    /// (`isMainText`) every line too. `base_tei._figure` writes a figure's
    /// setting where its page has its em; a page with no body type has
    /// none—a binding's board lettered in gilt (Hamlet Q1's front cover),
    /// whose lettering is copy evidence, set without a setting of its
    /// own—and its crest was drawn at the head of the pane, at its
    /// drawing's own pixels, its lettering at the top left. In a type area, such a
    /// page is its leaf laid at the type area's scale (`TEIPageTypeArea`: the
    /// leaf's width is the type area's measure and its side margins, or a
    /// larger page's own), so each is set as its zone has it on the leaf
    /// (a line's, its line break's: `TEILine.zone`): its size, its place
    /// across from the text block's left, and its place down from the text
    /// block's top, or from the line or figure so placed before it; a
    /// line's text centered in its box, so its middle stands at its ink's
    /// whatever the face sets it at, a line of capitals at its ink's size.
    /// A page with no type area of its own and no main text is set in its
    /// leaf (`leafTypeArea`). A line with a box or a place down of
    /// its own (`lineSetting`) keeps it. A page with no type area, or whose
    /// leaf is not kept, leaves its lines as they are.
    static func placedByZone(
      _ lines: [TEILine], typeArea: TEIPageTypeArea?, textBlock: TEITextBlock?,
      writingMode: TEIRenderer.PageWritingMode = .horizontalTB, isRTL: Bool = false
    ) -> [TEILine] {
      guard let typeArea, let block = textBlock, block.frameWidth > 0, block.frameHeight > 0, let leaf = block.leafBox,
        leaf.right > leaf.left, leaf.bottom > leaf.top
      else { return lines }
      let leafWidth = typeArea.pageWidth > 0 ? typeArea.pageWidth : typeArea.left + typeArea.measure + typeArea.right
      let scale = leafWidth / (leaf.right - leaf.left)
      let placesLines = !lines.contains(where: isMainText)
      var blockCursor: Double?
      var activeWritingMode = writingMode
      var lastPlaced = false
      return lines.map { line in
        let zone: TEIZone
        let isLine: Bool
        if case .figure(_, let figureZone?, _) = line.kind {
          guard TEIRendition.css(from: line.rend, only: figureSetting).isEmpty else {
            lastPlaced = false
            return line
          }
          (zone, isLine) = (figureZone, false)
        } else if placesLines, let lineZone = line.zone, TEIRendition.css(from: line.rend, only: ownLinePlacement).isEmpty {
          (zone, isLine) = (lineZone, true)
        } else {
          lastPlaced = false
          return line
        }
        let box = zone.percent
        guard box.width > 0, box.height > 0 else {
          lastPlaced = false
          return line
        }
        let lineMode = TEIRenderer.writingMode(in: line.rend) ?? writingMode
        let lineIsRTL = lineMode.isVertical ? false : (TEIRenderer.direction(in: line.rend) ?? isRTL)
        if lineMode != activeWritingMode {
          blockCursor = nil
          activeWritingMode = lineMode
        }
        let left = box.x / 100 * block.frameWidth
        let top = box.y / 100 * block.frameHeight
        let width = box.width / 100 * block.frameWidth
        let height = box.height / 100 * block.frameHeight
        let inlineSizeEm = (lineMode.isVertical ? height : width) * scale
        let blockSizeEm = (lineMode.isVertical ? width : height) * scale
        let inlineStartEm: Double
        let blockStartEm: Double
        switch lineMode {
        case .horizontalTB:
          inlineStartEm = lineIsRTL
            ? (leaf.right - (left + width)) * scale - typeArea.right
            : (left - leaf.left) * scale - typeArea.left
          blockStartEm = blockCursor.map { (top - $0) * scale } ?? ((top - leaf.top) * scale - typeArea.head)
          blockCursor = top + height
        case .verticalLR:
          inlineStartEm = (top - leaf.top) * scale - typeArea.head
          blockStartEm = blockCursor.map { (left - $0) * scale } ?? ((left - leaf.left) * scale - typeArea.left)
          blockCursor = left + width
        case .verticalRL:
          inlineStartEm = (top - leaf.top) * scale - typeArea.head
          blockStartEm = blockCursor.map { ($0 - (left + width)) * scale }
            ?? ((leaf.right - (left + width)) * scale - typeArea.right)
          blockCursor = left
        }
        // A line of cased capitals (gilt lettering) is set at its ink's size:
        // its cap height its box's cross-axis thickness (`capHeight`), its box
        // and place then in that size's em, its line its box's thickness (in
        // rem, the page's em); uncased scripts or out-of-range sizes stay at
        // the page's size.
        let size =
          isLine && TEIRendition.css(from: line.rend, only: ["font-size"]).isEmpty
            && line.text.contains(where: \.isUppercase) && !line.text.contains(where: \.isLowercase)
            && TEIRendition.fontSizes.contains(blockSizeEm / Self.capHeight)
          ? blockSizeEm / Self.capHeight : nil
        func length(_ value: Double) -> String { TEIRendition.Length(value: value, unit: "em").text }
        func em(_ value: Double) -> String { length(value / (size ?? 1)) }
        let blockStartEmText = em(blockStartEm)
        let blockStartLength =
          TEIRendition.valid(property: "margin-block-start", value: blockStartEmText)
          ? blockStartEmText : TEIRendition.Length(value: blockStartEm, unit: "rem").text
        let setting =
          (isLine ? "text-align:center;" : "") + (size.map {
            "font-size:\(length($0));line-height:\(TEIRendition.Length(value: blockSizeEm, unit: "rem").text);"
          } ?? "")
          + "inline-size:\(em(inlineSizeEm));block-size:\(em(blockSizeEm));"
          + "margin-inline-start:\(em(inlineStartEm));margin-block-start:\(blockStartLength)"
        let baseRend = isLine ? stripHorizontalPlacement(from: line.rend) : line.rend
        let keepOpensParagraph = (isLine || lastPlaced) ? false : line.opensParagraph
        lastPlaced = true
        var placed = TEILine(
          kind: line.kind, text: line.text,
          rend: [baseRend, TEIRendition.tokens(setting)].filter { !$0.isEmpty }.joined(separator: " "),
          runs: line.runs, opensBlock: line.opensBlock,
          // Consecutive zone-placed lines and figures share one `.tei-section`
          // so negative `margin-block-start` after an enclosing border never
          // hits a flex-item 0-height clamp, and no paragraph space is added.
          opensParagraph: keepOpensParagraph,
          sharesLine: line.sharesLine, joinsPrevious: line.joinsPrevious, element: line.element)
        placed.boxFrames = line.boxFrames
        placed.columnPath = line.columnPath
        placed.part = line.part
        placed.zone = line.zone
        placed.gapZone = line.gapZone
        placed.hang = line.hang
        placed.breaksReflow = line.breaksReflow
        return placed
      }
    }

    /// A page's lines, read once, by whichever thread asks first.
    private final class Reading: @unchecked Sendable {
      private let lock = NSLock()
      private var read: (@Sendable () -> [TEILine])?
      private var cached: [TEILine] = []
      private var marked: Bool?
      private var checked: [TEIFault]?

      init(_ read: @escaping @Sendable () -> [TEILine]) { self.read = read }

      func hasMarkup(_ markup: String, ancestors: [TEIMarkup.Ancestor]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let marked { return marked }
        let value = TEIRenderer.hasMarkup(markup, ancestors: ancestors)
        marked = value
        return value
      }

      func faults(_ check: () -> [TEIFault]) -> [TEIFault] {
        lock.lock()
        defer { lock.unlock() }
        if let checked { return checked }
        let value = check()
        checked = value
        return value
      }

      var lines: [TEILine] {
        lock.lock()
        defer { lock.unlock() }
        if let read {
          cached = read()
          self.read = nil
        }
        return cached
      }
    }
  }

  /// One physically anchored glossable element on a page (`TEIRenderer.elementZones(of:)`),
  /// holding its document-order element index and its independent normalized `[0, 1]`
  /// surface polygons without unioning disjoint zones.
  public struct TEIElementZone: Sendable, Equatable {
    /// Document-order element index from `TEIRenderer.elements(of:)`.
    public let element: Int
    /// Independent resolved zone polygons in normalized `[0, 1]` surface coordinates
    /// (`[x0, y0, x1, y1, ...]`, each polygon having ≥3 vertices = ≥6 finite doubles).
    /// Never unioned across disjoint zones.
    public let polygons: [[Double]]

    public init(element: Int, polygons: [[Double]]) {
      self.element = element
      self.polygons = polygons
    }
  }

  /// A line or structured block of a transcription, carrying what the markup said it was. Line
  /// breaks are kept because they are evidence—a diplomatic transcript says
  /// where the compositor broke the line.
  public struct TEILine: Sendable, Equatable {
    /// `mark` is a page turn inside the image: a source that photographs
    /// openings puts two sides of the book on one facsimile. `forme` is the
    /// work's own apparatus—running head, catchword, signature, printed page
    /// number—which the page carries but the text does not.
    public enum Kind: Sendable, Equatable {
      case text, heading, speaker, stage, mark
      /// Forme work, by the job it does on the page. A catchword sits at the
      /// foot under the last line and repeats the next page's first word; a
      /// signature is the binder's mark; a running head names the work. They
      /// are on the page, not in the work, and a reading that sets them in the
      /// flow makes the compositor's catchword look like a line of verse.
      case forme(FormeRole)
      /// Nothing was transcribed here, and the reason why: `<gap reason="blank"/>`
      /// for a surface with nothing on it, or a damaged one. It is a statement
      /// about the page, not a word on it.
      case gap(reason: String)
      /// Something drawn rather than set: an illustration, a printer's device,
      /// an ornament. `zone` is where it sits on the surface (the zone its
      /// `facs` names, `TEIZone`), so the region can be cut from the
      /// facsimile; nil where it names none. A decorated initial is not a
      /// figure: it is the first letter of its word (`<hi rend="initial">`,
      /// `Run.zone`).
      ///
      /// A figure is not a line of the text. Its `<figDesc>` describes the
      /// object—"gold-tooled dark leather binding"—and setting that in the
      /// reading says the cover bears those words, which it does not.
      ///
      /// `graphic` is its drawing: the URL of a `<graphic>` child whose
      /// `mimeType` is `image/svg+xml`, the figure's ink traced as vectors
      /// when its page was calibrated (gnorium-python
      /// `calibration.figure_trace`), which the reader shows in the text
      /// pane in the page's ink instead of a crop of the facsimile; nil
      /// where it has none.
      case figure(type: String, zone: TEIZone?, graphic: String?)
      /// Rows and cells must survive parsing; their order alone cannot recover
      /// the relationship between a heading and a value after flattening.
      case table(TEITable)
      case documentBoundary
      /// An original note, set apart from the text it annotates, and where
      /// the page puts it: TEI's `<note place="margin|foot|inline">`.
      case note(place: String)
      /// Vertical space the source leaves (`<space dim="vertical"/>`, or
      /// one whose unit is `lines`): so much of it, in its unit—`lines`
      /// where it names none, whole; a length (`em`, `mm`, `pt`…) may be
      /// a decimal (`quantity="1.5" unit="em"`). Drawn as that much blank
      /// height, never as text.
      case space(quantity: Double, unit: String)
      /// A printed rule across the measure (`<milestone unit="section"
      /// rend="rule"/>`): between two prefaces, above a footnote. Its
      /// measure and place are its rend's (`inline-size`, margins, an
      /// alignment); drawn as a line in the text's ink, never as text.
      case rule
    }

    public enum FormeRole: String, Sendable {
      case header, catchword, signature, pageNumber, other

      /// TEI writes these as `<fw type="…">`, and the abbreviations vary by
      /// transcriber: `catch` and `catchword`, `sig` and `signature`.
      public static func from(_ type: String) -> FormeRole {
        switch type.lowercased() {
        case "header", "head", "running-head", "runninghead": return .header
        case "catch", "catchword": return .catchword
        case "sig", "signature": return .signature
        case "pagenum", "pagenumber", "folio": return .pageNumber
        default: return .other
        }
      }
    }
    public let kind: Kind
    public let text: String
    /// How the type was set, when the transcription says: TEI's `rend`.
    ///
    /// A diplomatic transcription records what is on the surface, and how the
    /// compositor set it is part of that—a centered block on a title page is
    /// how an imprint statement or an epigraph is marked, and a reading that
    /// ranges it left has quietly dropped evidence.
    public internal(set) var rend: String
    /// The line's runs, each with the setting the transcription gave it.
    ///
    /// `<hi rend="…">` is inline—small caps in an author statement, an
    /// italic speaker prefix—so it cannot be a property of the whole line.
    /// The renderer used to drop `<hi>` and keep its text, which turned
    /// "By WILLIAM SHAKESPEARE" and every italicised speaker into plain prose.
    public internal(set) var runs: [Run]
    /// The initial a line above drops beside it (`TEIRenderer.dropped`):
    /// its letter and how many lines it spans, so the line's text begins
    /// after it as the print sets it ("2. Tis I." beside the S of "1. STand"
    /// in Hamlet Q1 p. 3). Nil for every other line.
    public internal(set) var hang: Hang?

    /// An initial a line stands beside (`hang`).
    public struct Hang: Sendable, Equatable {
      public let letter: String
      public let lines: Int

      public init(letter: String, lines: Int) {
        self.letter = letter
        self.lines = lines
      }
    }
    /// Whether the line opens a block—a paragraph, a verse line, a heading,
    /// anything set apart—rather than following an `<lb/>` inside one. A
    /// line break and a paragraph break are different evidence, and a diff
    /// that turned one into the other has changed the page.
    public let opensBlock: Bool
    /// Whether a paragraph's space stands before it, as a TEI reader sets a
    /// `<p>` (CETEIcean, TEI Boilerplate: about a line above and below):
    /// the first line of a paragraph or a stanza (`<p>`, `<lg>`), and the
    /// first line after one. A verse line, or a line after an `<lb/>`, has
    /// none.
    public internal(set) var opensParagraph: Bool
    /// One enclosing box container around this line (`TEILine.boxFrames`),
    /// carrying a monotonic instance identifier within the rendered page so
    /// distinct box containers with identical renditions never merge while
    /// lines sharing one enclosing box (such as a multi-column frame) keep a
    /// single shared outer `.tei-box`.
    public struct BoxFrame: Sendable, Equatable {
      public let id: Int
      public let rend: String

      public init(id: Int, rend: String) {
        self.id = id
        self.rend = rend
      }
    }

    /// One active column scope in this line's container ancestry
    /// (`TEILine.columnPath`), ordered outermost to innermost.
    public struct ColumnFrame: Sendable, Equatable {
      public let groupID: Int
      public let column: Int
      public let rend: String
      /// Number of enclosing `boxFrames` opened on or outside this column
      /// scope's container element. Boxes at indices `< boxDepth` wrap the
      /// `.tei-columns` container; boxes at indices `>= boxDepth` stay inside
      /// the `.tei-column` cell.
      public let boxDepth: Int

      public init(groupID: Int, column: Int, rend: String, boxDepth: Int = 0) {
        self.groupID = groupID
        self.column = column
        self.rend = rend
        self.boxDepth = boxDepth
      }
    }

    /// Structural column identity for comparing whether two lines belong to
    /// the exact same active column scope path.
    struct ColumnScopeKey: Hashable, Sendable {
      struct Frame: Hashable, Sendable {
        let groupID: Int
        let column: Int
      }
      let frames: [Frame]
    }

    var columnScopeKey: ColumnScopeKey {
      ColumnScopeKey(frames: columnPath.map { .init(groupID: $0.groupID, column: $0.column) })
    }

    /// The nested boxes it stands in, outermost to innermost, with per-container
    /// instance identity.
    public internal(set) var boxFrames: [BoxFrame] = []
    /// The nested boxes it stands in, outermost to innermost: each entry is the
    /// setting of an enclosing boxed container (e.g. a ruled `<div rendition="#frame-1">`
    /// wrapping a shaded `<ab rendition="#fill-1">`, or an `<epigraph rend="align(center)">`);
    /// empty elsewhere.
    public var boxes: [String] { boxFrames.map(\.rend) }
    /// The active column container ancestry, outermost to innermost.
    public internal(set) var columnPath: [ColumnFrame] = []
    /// Standard cb markers identify reading columns, without coordinates.
    public var column: Int { columnPath.last?.column ?? 0 }
    /// The setting of the element its columns are set in (the `<note>` or
    /// the division holding the `<cb/>`): the columns' gap and the margins
    /// they stand within are that element's (`TEIRendition.columnGap`).
    /// Empty outside columns.
    public var columnRend: String { columnPath.last?.rend ?? "" }
    /// Which part of a paragraph run on across a page break it stands in,
    /// as TEI's `<p part="…">` has it: `I` initial, `M` medial, `F` final;
    /// empty for a paragraph whole on its page. A paragraph that runs on
    /// sets its page's last line full, justified as the lines before it.
    public internal(set) var part = ""
    /// Whether it follows the line before with no line break between them:
    /// furniture set on one line (a page number, then a running head).
    public let sharesLine: Bool
    /// Whether the line break before it falls inside a word
    /// (`<lb break="no"/>`), so that read as running text it joins the line
    /// before with no space.
    public let joinsPrevious: Bool
    /// The element it is, where a page read word by word (`marksWords`)
    /// opens it as a whole: a gap, a figure, a side mark—its place among
    /// the page's elements in document order (`TEIRenderer.encoding(of:element:)`).
    /// Nil for every other line.
    public let element: Int?
    /// The zone of the line break that opens it (`<lb facs="#…"/>`): where
    /// the scan has the line, on its surface. Nil where its break names
    /// none, and for every line not opened by one (a figure, a rule).
    public internal(set) var zone: TEIZone?
    /// The scan zone of a gap-only line (`<lb facs="#…"/><gap/>` with no inked
    /// text sharing that line break): kept apart from `zone` so placement,
    /// dropped-initial checks, and reflow break logic never treat a gap as an
    /// inked line, while the structure overlay can suppress its scan row.
    public internal(set) var gapZone: TEIZone?
    /// Whether Reflow keeps a line break before this line within its block:
    /// true for a deliberate break (a verse line `<l>`, speech `<sp>`, or
    /// stage direction `<stage>` inside a measured block, or a line inside a
    /// calibrated `<ab>` whose preceding line ended short enough on the
    /// measure that this line's first token would have fit). False for
    /// margin-wrapped continuations so prose still flows continuously.
    public internal(set) var breaksReflow = false

    /// A stretch of one line set one way.
    public struct Run: Sendable, Equatable {
      public enum Kind: Sendable, Equatable {
        case text
        /// A formula, as the page keeps it: Presentation MathML. The run's
        /// text is the symbols it prints, run together.
        case math(TEIMath)
        /// Space the source leaves in the line (`<space/>`, horizontal by
        /// default): so much of it, in its unit—`chars` where it names
        /// none, a character's width; a length (`em`, `mm`, `pt`…) as
        /// written. A decimal too (`quantity="0.68" unit="em"`). Drawn as
        /// a gap that wide, inline; its text is the one space a reader
        /// copies.
        case space(quantity: Double, unit: String)
      }

      public let text: String
      public let rend: String
      public let kind: Kind
      /// What the transcription gives beside the reading, never in its
      /// place: a `<choice>`'s regularized spelling, expansion or
      /// correction ("the" for "yͤ"). Empty when there is none.
      public let alternative: String
      /// The highlight it falls in, when the reading has one: a quote's
      /// sentence, or its word (`TEIRenderer.quote`).
      public let highlight: TEIHighlight.Kind?
      /// Where a decorated initial sits on the surface (the zone its `<hi
      /// rend="initial" facs="#…">` names), so its decoration can be cut from
      /// the facsimile as a figure's is. Nil for every other run, and for an
      /// initial that names no zone.
      public let zone: TEIZone?
      /// The word it is of, where the page is read word by word
      /// (`marksWords`): its place as an anchor counts it. Nil for what
      /// stands between words, and for every run of a page read whole.
      public let word: TEIWordPlace?
      /// The innermost element it is set in that is not a block, where it is
      /// of no word and the page is read word by word (`marksWords`): a
      /// number, a date, a running head's page number, opened as a whole
      /// (`TEIRenderer.encoding(of:element:)`). Nil for a word's runs.
      public let element: Int?
      /// Whether its white space is the source's own, kept exactly: inside
      /// `xml:space="preserve"`, or a `<space/>`'s width. Drawn as written
      /// (`white-space: pre-wrap`), never collapsed.
      public let preserved: Bool
      /// The `@corresp` of the block its text is set in (the nearest
      /// element around it that is no phrase, `TEIParallel.inline`): in a
      /// translation, the source block it translates, as its segment names
      /// it (`TEIParallel.Segment.corresp`). "" where none says.
      public internal(set) var segment = ""
      /// How many lines an initial spans (`TEIRenderer.dropped`): its own
      /// and those its zone stands beside, as the print drops it; 1 for
      /// every other run, and for an initial no line stands beside.
      public internal(set) var drop = 1
      /// The effective BCP 47 language tag in scope for this run, inherited
      /// from the document/root and updated by ancestor `xml:lang` attributes
      /// (with explicit `xml:lang=""` resetting to the document root language);
      /// empty where no language is declared.
      public var language: String = ""

      /// The same run with other text: all else kept.
      func with(text: String, preserved: Bool) -> Run {
        var run = Run(
          text: text, rend: rend, kind: kind, alternative: alternative, highlight: highlight, word: word, zone: zone,
          element: element, preserved: preserved, language: language)
        run.segment = segment
        run.drop = drop
        return run
      }

      public init(
        text: String, rend: String = "", kind: Kind = .text, alternative: String = "",
        highlight: TEIHighlight.Kind? = nil, word: TEIWordPlace? = nil, zone: TEIZone? = nil, element: Int? = nil,
        preserved: Bool = false, language: String = ""
      ) {
        self.preserved = preserved
        self.element = element
        self.text = text
        self.rend = rend
        self.kind = kind
        self.alternative = alternative
        self.highlight = highlight
        self.word = word
        self.zone = zone
        self.language = language
      }
    }

    public init(
      kind: Kind, text: String, rend: String = "", runs: [Run] = [], opensBlock: Bool = true,
      opensParagraph: Bool = false, sharesLine: Bool = false, joinsPrevious: Bool = false, element: Int? = nil
    ) {
      self.opensParagraph = opensParagraph
      self.element = element
      self.kind = kind
      self.text = text
      self.rend = rend
      self.runs = runs.isEmpty ? [Run(text: text)] : runs
      self.opensBlock = opensBlock
      self.sharesLine = sharesLine
      self.joinsPrevious = joinsPrevious
    }
  }

  /// A formula as the page keeps it (gnorium-python recognition
  /// `formulas.py`): Presentation MathML, drawn as MathML Core, each symbol it
  /// prints a word of the page (`TEIProjection.symbols`), and the TeX it was
  /// written in beside it, never drawn.
  public struct TEIMath: Sendable, Equatable {
    public enum Node: Sendable, Equatable {
      /// A MathML element, its presentation attributes as written
      /// (`TEIMath.allowedAttributes`), and its children. An element outside
      /// MathML Core is read as an `mrow`.
      case element(name: String, attributes: [(name: String, value: String)], children: [Node])
      /// A token element (`mi`, `mn`, `mo`, `ms`, `mtext`), its text as runs,
      /// each with the word it is of and the highlight it falls in.
      case token(name: String, attributes: [(name: String, value: String)], runs: [TEILine.Run])
      /// A mark that could not be read: TEI's `<gap>` (its reason) in
      /// MathML's `<semantics>` (gnorium-python recognition `formulas.py`).
      /// Nothing was read there; no word.
      case gap(reason: String)
      /// A `<menclose notation="...">` enclosure preserved for lossless MathML
      /// serialization and pure-CSS MathML Core rendering.
      case enclose(notations: [String], attributes: [(name: String, value: String)], children: [Node])

      public static func == (lhs: Node, rhs: Node) -> Bool {
        switch (lhs, rhs) {
        case (.element(let ln, let la, let lc), .element(let rn, let ra, let rc)):
          return ln == rn && lc == rc && la.count == ra.count
            && zip(la, ra).allSatisfy { $0.name == $1.name && $0.value == $1.value }
        case (.token(let ln, let la, let lr), .token(let rn, let ra, let rr)):
          return ln == rn && lr == rr && la.count == ra.count
            && zip(la, ra).allSatisfy { $0.name == $1.name && $0.value == $1.value }
        case (.gap(let l), .gap(let r)):
          return l == r
        case (.enclose(let ln, let la, let lc), .enclose(let rn, let ra, let rc)):
          return ln == rn && lc == rc && la.count == ra.count
            && zip(la, ra).allSatisfy { $0.name == $1.name && $0.value == $1.value }
        default:
          return false
        }
      }

      /// Its tokens' runs, in reading order.
      public var runs: [TEILine.Run] {
        switch self {
        case .element(let name, _, _) where name == "mphantom": return []
        case .element(_, _, let children), .enclose(_, _, let children): return children.flatMap(\.runs)
        case .token(_, _, let runs): return runs
        case .gap: return []
        }
      }

      /// As MathML markup, its tokens' text escaped (`TEIMath.markup`).
      var markup: String {
        func opening(_ name: String, _ attributes: [(name: String, value: String)]) -> String {
          name + attributes.map { " \($0.name)=\"\(XMLFormatter.escapingAttribute($0.value))\"" }.joined()
        }
        switch self {
        case .element(let name, let attributes, let children):
          let inner = children.map(\.markup).joined()
          return inner.isEmpty ? "<\(opening(name, attributes))/>" : "<\(opening(name, attributes))>\(inner)</\(name)>"
        case .token(let name, let attributes, let runs):
          let text = XMLFormatter.escapingText(runs.map(\.text).joined())
          return "<\(opening(name, attributes))>\(text)</\(name)>"
        case .gap(let reason):
          return #"<semantics><mrow/><annotation-xml encoding="application/tei+xml">"#
            + #"<gap xmlns="http://www.tei-c.org/ns/1.0" reason=""# + XMLFormatter.escapingAttribute(reason)
            + #""/></annotation-xml></semantics>"#
        case .enclose(let notations, let attributes, let children):
          var allAttrs = attributes.filter { $0.name != "notation" }
          if !notations.isEmpty {
            allAttrs.insert((name: "notation", value: notations.joined(separator: " ")), at: 0)
          }
          let inner = children.map(\.markup).joined()
          return inner.isEmpty
            ? "<\(opening("menclose", allAttrs))/>"
            : "<\(opening("menclose", allAttrs))>\(inner)</menclose>"
        }
      }
    }

    /// The formula as MathML, drawn content only (no annotation): what a
    /// diff compares it by and draws it from (`TEIRenderer.math(markup:)`
    /// reads it back). Two formulas that draw alike compare alike, however
    /// their TeX was written.
    public var markup: String {
      let extraAttrs = attributes.keys.sorted().filter { $0 != "display" }
        .compactMap { key -> String? in
          guard let value = attributes[key] else { return nil }
          return " \(key)=\"\(XMLFormatter.escapingAttribute(value))\""
        }.joined()
      return #"<math xmlns="http://www.w3.org/1998/Math/MathML" display=""# + (display ? "block" : "inline")
        + #"""# + extraAttrs + ">" + content.map(\.markup).joined() + "</math>"
    }

    public init(display: Bool, content: [Node], source: String = "", attributes: [String: String] = [:]) {
      self.display = display
      self.content = content
      self.source = source
      self.attributes = attributes
    }

    /// Its tokens' runs, in reading order: the words it prints.
    public var runs: [TEILine.Run] { content.flatMap(\.runs) }

    /// Set on its own line (`display="block"`), not in the text's line.
    public let display: Bool
    /// Preserved root `<math>` presentation attributes (`dir`, `displaystyle`,
    /// `mathcolor`, `mathbackground`, `mathsize`, `xml:lang`, etc.), excluding
    /// `display` which is represented by `display: Bool`.
    public let attributes: [String: String]
    /// What the `<math>` draws: its `<semantics>`' first child, never its
    /// annotations.
    public let content: [Node]
    /// The TeX it was written in (its `application/x-tex` annotation); ""
    /// where it has none.
    public let source: String

    /// MathML Core's elements; any other is read as an `mrow`.
    static let elements: Set<String> = [
      "mrow", "mi", "mn", "mo", "ms", "mtext", "mspace", "mfrac", "msqrt", "mroot", "mstyle", "merror",
      "mpadded", "mphantom", "msub", "msup", "msubsup", "munder", "mover", "munderover", "mmultiscripts",
      "mprescripts", "none", "mtable", "mtr", "mtd",
    ]
    static let tokens: Set<String> = ["mi", "mn", "mo", "ms", "mtext"]
    /// The presentation attributes MathML Core reads; no other is kept.
    static let allowedAttributes: Set<String> = [
      "dir", "displaystyle", "scriptlevel", "mathvariant", "mathcolor", "mathbackground", "mathsize", "xml:lang",
      "stretchy", "symmetric", "largeop", "movablelimits", "fence", "separator", "form", "lspace", "rspace",
      "minsize", "maxsize", "accent", "accentunder", "linethickness", "width", "height", "depth", "voffset",
      "columnspan", "rowspan",
    ]
  }

  public struct TEITable: Sendable, Equatable {
    public struct Cell: Sendable, Equatable {
      public let lines: [TEILine]
      public let isLabel: Bool
      public let rows: Int
      public let columns: Int
    }

    public struct Row: Sendable, Equatable {
      public let cells: [Cell]
    }

    public let caption: [TEILine]
    public let rows: [Row]
    public let type: String
  }

  extension TEIRenderer {
    /// What names its words and never breaks a line or adds a block's space
    /// on a measured page (`rendering`): a speech, a speaker, a stage
    /// direction, a verse line, a stanza, a head. Its renditions place the
    /// lines it begins, as an `<ab>`'s do. Elsewhere each but a speech is a
    /// block of its own, as a TEI reader sets it.
    static let measuredWrappers: Set<String> = ["sp", "speaker", "stage", "l", "lg", "head"]

    /// The areas around the type area a note in a margin is set in, outside
    /// the type area where the scan has it (user, 2026-10-14), in reading order:
    /// above, beside, below, a corner where it stands beyond two sides.
    public static let marginalAreas = [
      "top-left", "top", "top-right", "margin-left", "margin-right", "bottom-left", "bottom", "bottom-right",
    ]

    /// The area around the type area (`marginalAreas`) a note's place (TEI's
    /// `place`, one or two of "top", "bottom", "margin-left",
    /// "margin-right": "top margin-left" a corner; gnorium-python
    /// `tei_encoding.MARGINAL_PLACES`) sets it in; nil for any other place.
    /// A note in the "margin", its side unknown, stays in the text.
    public static func marginalArea(of place: String) -> String? {
      let tokens = Set(place.split(whereSeparator: \.isWhitespace).map(String.init))
      let rows = tokens.intersection(["top", "bottom"])
      let columns = tokens.intersection(["margin-left", "margin-right"])
      guard !tokens.isEmpty, rows.count + columns.count == tokens.count, rows.count <= 1, columns.count <= 1 else {
        return nil
      }
      switch (rows.first, columns.first) {
      case (let row?, let column?): return row + "-" + (column == "margin-left" ? "left" : "right")
      case (let row?, nil): return row
      case (nil, let column?): return column
      default: return nil
      }
    }

    /// The page printed on the source the document cites, as its
    /// `<biblScope unit="page">` gives it (a quote's Source box's Page, user
    /// 2026-11-01); nil where it gives none.
    public static func printedPage(of teiXml: String) -> String? {
      PageIndex.read(\.printedPage, in: teiXml) {
        // One or two (user, 2026-11-02): "p. 23", or "p. 23–p. 24".
        var pages: [String] = []
        for fullRange in TEIMarkup.elementFullRanges(named: "biblScope", in: teiXml, teiOnly: true) {
          guard let openClose = TEIMarkup.tagCloseIndex(in: teiXml, from: fullRange.lowerBound) else { continue }
          let openEnd = teiXml.utf8.index(after: openClose)
          let openTag = teiXml[fullRange.lowerBound..<openEnd]
          guard !openTag.hasSuffix("/>"),
            TEIMarkup.attributes(in: openTag)["unit"] == "page"
          else { continue }
          guard let closeStart = teiXml.utf8[openEnd..<fullRange.upperBound].lastIndex(of: 0x3C) else { continue }
          let inner = String(teiXml[openEnd..<closeStart])
          let decoded = TEIMarkup.document(inner).textContent.trimmingCharacters(in: .whitespacesAndNewlines)
          if !decoded.isEmpty {
            pages.append(decoded)
          }
        }
        return pages.isEmpty ? nil : pages.joined(separator: "–")
      }
    }

    /// The `<teiHeader>` of a document as written, where it declares one:
    /// where its renditions declare the witness's type area or type scale
    /// (`TEIRendition.declarations`, as a session reads the declared type,
    /// gnorium-server `DeclaredType`)—a madrigal's or a book's TEI once
    /// Calibration froze it. Nil where the document has no header or one
    /// that declares none: a bare `fileDesc` describes a document, it does
    /// not declare its type. A testament's Header pane shows it as code,
    /// read-only, independent of the XML pane (user, 2026-10-21).
    public static func declaredHeader(of document: String) -> String? {
      PageIndex.read(\.header, in: document) {
        guard let span = TEIMarkup.elementSpans(named: "teiHeader", in: document, teiOnly: true).first else {
          return nil
        }
        let header = String(document[span.full])
        let root = TEIMarkup.document(header, exactInitialBindings: span.exactOuterBindings)
        return TEIRendition.exactDeclarations(in: root).isEmpty ? nil : XMLFormatter.prettified(header)
      }
    }

    /// Split the body at the page breaks that carry a facsimile.
    ///
    /// A document holds two kinds of `<pb>`: one per image, labeled for the
    /// opening ("F1 verso – F2 recto") and carrying `facs`, and one per side of
    /// the leaf, carrying only a label. Counting both made a 64-image quarto
    /// read as 162 pages. A page here is an image; the side marks are lines
    /// within it, where they belong.
    /// With `marksWords`, each run says which word it is of (`Run.word`).
    public static func pages(
      in xml: String, highlights: [String: [TEIHighlight]] = [:], marksWords: Bool = false
    ) -> [TEIPage] {
      // Read as native UTF-8: a document decoded by Foundation may arrive
      // bridged, where every index step is a call into it, and a long
      // book's pages took minutes to find (dev, 2026-10-11). The ranges
      // stay inside this function, so its own copy's indices are fine.
      var xml = xml
      xml.makeContiguousUTF8()
      // A long document's pages, once read, are read again from memory:
      // a page of a long book read its page list several times a request
      // (user, 2026-10-11). Its lines are read once too (`TEIPage.lines`).
      guard xml.utf8.count >= PageIndex.threshold else {
        return readPages(in: xml, highlights: highlights, pageHighlights: nil, marksWords: marksWords)
      }
      let pages: [TEIPage]
      if let found = PageIndex.shared.pages(of: xml, marksWords: marksWords) {
        pages = found
      } else {
        // The reading layer can change without changing a single page break,
        // zone or rendition. Share those immutable values across both layers.
        if let other = PageIndex.shared.pages(of: xml, marksWords: !marksWords) {
          pages = other.map { reading($0, highlights: [], marksWords: marksWords) }
        } else {
          pages = readPages(in: xml, highlights: [:], pageHighlights: nil, marksWords: marksWords)
        }
        PageIndex.shared.keep(pages, of: xml, marksWords: marksWords)
      }
      guard !highlights.isEmpty else { return pages }
      var serviceCounts: [String: Int] = [:]
      serviceCounts.reserveCapacity(pages.count)
      for page in pages {
        serviceCounts[serviceID(ofFacsimile: page.facsimileURL), default: 0] += 1
      }
      // Quote marks belong to this response alone. Only pages with marks
      // need a different lazy reading. Never put their lines in PageIndex.
      return pages.map { page in
        let count = serviceCounts[serviceID(ofFacsimile: page.facsimileURL)] ?? 1
        let marks = Self.highlights(for: page, in: highlights, serviceCount: count)
        guard !marks.isEmpty else { return page }
        return reading(page, highlights: marks, marksWords: marksWords)
      }
    }

    /// Occurrence-aware overload of `pages(in:)` accepting highlights keyed by
    /// `TEIPageKey`, preserving distinct targeting when cropped IIIF regions
    /// share one image service on both sides of the page-cache threshold.
    public static func pages(
      in xml: String, pageHighlights: [TEIPageKey: [TEIHighlight]], marksWords: Bool = false
    ) -> [TEIPage] {
      var xml = xml
      xml.makeContiguousUTF8()
      guard xml.utf8.count >= PageIndex.threshold else {
        return readPages(in: xml, highlights: [:], pageHighlights: pageHighlights, marksWords: marksWords)
      }
      let pages: [TEIPage]
      if let found = PageIndex.shared.pages(of: xml, marksWords: marksWords) {
        pages = found
      } else {
        if let other = PageIndex.shared.pages(of: xml, marksWords: !marksWords) {
          pages = other.map { reading($0, highlights: [], marksWords: marksWords) }
        } else {
          pages = readPages(in: xml, highlights: [:], pageHighlights: nil, marksWords: marksWords)
        }
        PageIndex.shared.keep(pages, of: xml, marksWords: marksWords)
      }
      guard !pageHighlights.isEmpty else { return pages }
      return pages.map { page in
        guard let marks = pageHighlights[page.pageKey], !marks.isEmpty else { return page }
        return reading(page, highlights: marks, marksWords: marksWords)
      }
    }

    /// The pages of the last few long documents read, by their whole text:
    /// a version's document is the same text however often it is read.
    final class PageIndex: @unchecked Sendable {
      static let shared = PageIndex()
      /// Below this many bytes a document is read again: quicker than held.
      static let threshold = 256 * 1024
      /// How many documents are held.
      static let capacity = 4

      private let lock = NSLock()
      /// Independent of highlights and whether words are marked. No extra
      /// document is retained. A short fragment or an unindexed document is
      /// read directly. Never parse XML under the shared index lock.
      struct Details: Sendable {
        let language = TEIPage.Once<String?>()
        let header = TEIPage.Once<String?>()
        let printedPage = TEIPage.Once<String?>()
        let surfaces = TEIPage.Once<TEIFacsimile.SurfaceIndex>()
      }
      private var entries: [(xml: String, marksWords: Bool, pages: [TEIPage], details: Details)] = []

      func details(of xml: String) -> Details? {
        guard xml.utf8.count >= Self.threshold else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return entries.first { Self.same($0.xml, xml) }?.details
      }

      static func read<Value: Sendable>(
        _ field: KeyPath<Details, TEIPage.Once<Value>>, in xml: String, _ compute: () -> Value
      ) -> Value {
        guard let details = shared.details(of: xml) else { return compute() }
        return details[keyPath: field].value(compute)
      }

      func pages(of xml: String, marksWords: Bool) -> [TEIPage]? {
        lock.lock()
        defer { lock.unlock() }
        guard let index = entries.firstIndex(where: { $0.marksWords == marksWords && Self.same($0.xml, xml) })
        else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.pages
      }

      func keep(_ pages: [TEIPage], of xml: String, marksWords: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if let existing = entries.firstIndex(where: { $0.marksWords == marksWords && Self.same($0.xml, xml) }) {
          entries.remove(at: existing)
        }
        let details = entries.first { Self.same($0.xml, xml) }?.details ?? Details()
        entries.append((xml, marksWords, pages, details))
        if entries.count > Self.capacity { entries.removeFirst() }
      }

      /// The same bytes, compared as memory.
      private static func same(_ a: String, _ b: String) -> Bool {
        guard a.utf8.count == b.utf8.count else { return false }
        let compared = a.utf8.withContiguousStorageIfAvailable { x in
          b.utf8.withContiguousStorageIfAvailable { y in
            memcmp(x.baseAddress!, y.baseAddress!, x.count) == 0
          }
        }
        return (compared ?? nil) ?? a.utf8.elementsEqual(b.utf8)
      }
    }

    private static func readPages(
      in xml: String, highlights: [String: [TEIHighlight]],
      pageHighlights: [TEIPageKey: [TEIHighlight]]?, marksWords: Bool
    ) -> [TEIPage] {
      let facsimile = TEIFacsimile.blocks(in: xml)
      let measured = TEIFacsimile.surfaceMeasurements(in: facsimile, for: .both)
      let boxes = measured.boxes
      let textBlocks = measured.blocks
      let zones = TEIFacsimile.indexed(boxes)
      let zoneIDs = TEIFacsimile.zoneIDs(in: facsimile)
      let workPage = TEIFacsimile.workPage(of: textBlocks)
      let exactRenditions = TEIRendition.exactDeclarations(of: xml)
      var renditions: [String: String] = [:]
      renditions.reserveCapacity(exactRenditions.count)
      for entry in exactRenditions.values {
        renditions[entry.id] = entry.tokens
      }
      let documentLanguage = Self.language(in: xml) ?? ""
      // Preserve the first unambiguous block for an image or an unillustrated label.
      // Walking the full list for every page normalized the same URLs O(n²) times.
      var byService: [String: TEITextBlock] = [:]
      var ambiguousServices: Set<String> = []
      var byLabel: [String: TEITextBlock] = [:]
      var ambiguousLabels: Set<String> = []
      for block in textBlocks {
        if block.frameURL.isEmpty {
          if !block.label.isEmpty {
            let expanded = expandedLeafLabel(block.label)
            let candidates = expanded == block.label ? [block.label] : [block.label, expanded]
            for key in candidates {
              if ambiguousLabels.contains(key) { continue }
              if byLabel[key] != nil {
                byLabel.removeValue(forKey: key)
                ambiguousLabels.insert(key)
              } else {
                byLabel[key] = block
              }
            }
          }
        } else {
          let id = serviceID(ofFacsimile: block.frameURL)
          if !id.isEmpty, !ambiguousServices.contains(id) {
            if byService[id] != nil {
              byService.removeValue(forKey: id)
              ambiguousServices.insert(id)
            } else {
              byService[id] = block
            }
          }
        }
      }
      let spans = pageSpans(in: xml)
      struct PreparedPage {
        let span: PageSpan
        let markup: String
        let effectiveMarkup: String
        let structure: TEIPage.Structure
      }
      let prepared: [PreparedPage] = spans.map { span in
        let rawSlice = String(xml[span.range])
        let markup = trimmingXMLWhitespace(rawSlice)
        let effectiveMarkup: String
        if !span.leadingPreserved && !span.trailingPreserved {
          effectiveMarkup = markup
        } else {
          let utf8 = rawSlice.utf8
          var start = utf8.startIndex
          var stop = utf8.endIndex
          if !span.leadingPreserved {
            while start < stop && isXMLWhitespaceByte(utf8[start]) {
              utf8.formIndex(after: &start)
            }
          }
          if !span.trailingPreserved {
            while stop > start {
              let prev = utf8.index(before: stop)
              if isXMLWhitespaceByte(utf8[prev]) {
                stop = prev
              } else {
                break
              }
            }
          }
          effectiveMarkup = String(decoding: utf8[start..<stop], as: UTF8.self)
        }
        return PreparedPage(span: span, markup: markup, effectiveMarkup: effectiveMarkup, structure: TEIPage.Structure())
      }
      let context = TEIPage.DocumentContext(
        entries: prepared.map {
          .init(
            markup: $0.effectiveMarkup, ancestors: $0.span.ancestors,
            unclosedChoices: $0.span.unclosedChoices, joinsPrevious: $0.span.joinsPrevious,
            joinsNext: $0.span.joinsNext, structure: $0.structure)
        })
      var serviceCounts: [String: Int] = [:]
      serviceCounts.reserveCapacity(prepared.count)
      for item in prepared {
        serviceCounts[serviceID(ofFacsimile: item.span.facsimileURL), default: 0] += 1
      }
      return prepared.enumerated().map { index, item in
        let id = serviceID(ofFacsimile: item.span.facsimileURL)
        let ownZoneIDs: Set<String>?
        let surfaceIDs =
          measured.boxIDsByService[id]
          ?? measured.boxIDsByLabel[item.span.label]
          ?? measured.boxIDsByLabel[item.span.rawLabel]
        if let surfaceIDs {
          var ids = surfaceIDs
          ids.formUnion(TEIFacsimile.references(in: item.markup[...], ancestors: item.span.ancestors))
          ownZoneIDs = ids
        } else if prepared.count == 1 && measured.boxIDsByService.isEmpty && measured.boxIDsByLabel.isEmpty {
          ownZoneIDs = nil
        } else {
          ownZoneIDs = Set(TEIFacsimile.references(in: item.markup[...], ancestors: item.span.ancestors))
        }
        let resolvedBlock = byService[id] ?? byLabel[item.span.label] ?? byLabel[item.span.rawLabel]
        let inheritedSpace = Self.inheritedSpaceValue(in: item.span.ancestors)
        let inheritedLang = Self.inheritedLangValue(in: item.span.ancestors)
        let ancestorContext = Self.renderedAncestorContext(of: item.span.ancestors)
        let pageMarks: [TEIHighlight]
        if let pageHighlights {
          pageMarks = pageHighlights[TEIPageKey(serviceID: id, pageIndex: index)] ?? []
        } else {
          pageMarks = Self.highlights(
            forService: id, pageIndex: index, facsimileURL: item.span.facsimileURL,
            in: highlights, serviceCount: serviceCounts[id] ?? 1)
        }
        return reading(
          label: item.span.label, facsimileURL: item.span.facsimileURL, markup: item.markup, zones: zones,
          zoneIDs: zoneIDs, renditions: renditions, exactRenditions: exactRenditions,
          textBlock: resolvedBlock, workPage: workPage, ink: TEIPage.ink(ofBreak: String(xml[item.span.tag])),
          documentLanguage: documentLanguage,
          inheritedLang: inheritedLang, inheritedSpace: inheritedSpace,
          namespaceBindings: item.span.namespaceBindings, ancestorContext: ancestorContext,
          leadingSpacePreserved: item.span.leadingPreserved, trailingSpacePreserved: item.span.trailingPreserved,
          joinsPrevious: item.span.joinsPrevious, joinsNext: item.span.joinsNext,
          highlights: pageMarks, marksWords: marksWords, structure: item.structure,
          ancestors: item.span.ancestors, unclosedChoices: item.span.unclosedChoices,
          effectiveMarkup: item.effectiveMarkup,
          documentContext: context, pageIndex: index, ownZoneIDs: ownZoneIDs)
      }
    }

    private static func reading(_ page: TEIPage, highlights: [TEIHighlight], marksWords: Bool) -> TEIPage {
      reading(
        label: page.label, facsimileURL: page.facsimileURL, markup: page.markup, zones: page.zones, zoneIDs: page.zoneIDs,
        renditions: page.renditions, exactRenditions: page.exactRenditions, textBlock: page.textBlock,
        workPage: page.workPage, ink: page.ink, documentLanguage: page.documentLanguage,
        inheritedLang: page.inheritedLang, inheritedSpace: page.inheritedSpace,
        namespaceBindings: page.namespaceBindings, ancestorContext: page.ancestorContext,
        leadingSpacePreserved: page.leadingSpacePreserved, trailingSpacePreserved: page.trailingSpacePreserved,
        joinsPrevious: page.joinsPrevious, joinsNext: page.joinsNext,
        highlights: highlights, marksWords: marksWords, structure: page.structure, ancestors: page.ancestors,
        unclosedChoices: page.unclosedChoices, effectiveMarkup: page.effectiveMarkup,
        documentContext: page.documentContext, pageIndex: page.pageIndex, ownZoneIDs: page.ownZoneIDs)
    }

    private static func reading(
      label: String, facsimileURL: String, markup: String, zones: [String: TEIZone], zoneIDs: Set<String>,
      renditions: [String: String], exactRenditions: [[UInt8]: (id: String, tokens: String)] = [:],
      textBlock: TEITextBlock?, workPage: (width: Double, height: Double)?,
      ink: String?, documentLanguage: String = "",
      inheritedLang: String? = nil, inheritedSpace: String? = nil,
      namespaceBindings: [(prefix: String, uri: String)] = [], ancestorContext: [String] = [],
      leadingSpacePreserved: Bool = false, trailingSpacePreserved: Bool = false,
      joinsPrevious: Bool = false, joinsNext: Bool = false,
      highlights: [TEIHighlight], marksWords: Bool,
      structure: TEIPage.Structure = .init(),
      ancestors: [TEIMarkup.Ancestor] = [], unclosedChoices: [TEIMarkup.ChoiceResolution] = [],
      effectiveMarkup: String? = nil,
      documentContext: TEIPage.DocumentContext? = nil, pageIndex: Int? = nil,
      ownZoneIDs: Set<String>? = nil
    ) -> TEIPage {
      let renderSource = effectiveMarkup ?? markup
      return TEIPage(
        label: label, facsimileURL: facsimileURL, markup: markup, zones: zones, zoneIDs: zoneIDs,
        renditions: renditions, exactRenditions: exactRenditions, textBlock: textBlock, workPage: workPage, ink: ink,
        documentLanguage: documentLanguage,
        inheritedLang: inheritedLang, inheritedSpace: inheritedSpace,
        namespaceBindings: namespaceBindings, ancestorContext: ancestorContext,
        leadingSpacePreserved: leadingSpacePreserved, trailingSpacePreserved: trailingSpacePreserved,
        joinsPrevious: joinsPrevious, joinsNext: joinsNext,
        structure: structure,
        ancestors: ancestors, unclosedChoices: unclosedChoices, effectiveMarkup: renderSource,
        documentContext: documentContext, pageIndex: pageIndex, ownZoneIDs: ownZoneIDs
      ) {
        let read = lines(
          in: renderSource, ancestors: ancestors, unclosedChoices: unclosedChoices,
          joinsPrevious: joinsPrevious, joinsNext: joinsNext,
          highlights: highlights, marksWords: marksWords, zones: zones,
          renditions: renditions, exactRenditions: exactRenditions,
          textBlock: textBlock, documentLanguage: documentLanguage)
        let direction = pageLayoutDirection(
          documentLanguage: documentLanguage, renditions: renditions, lines: read)
        let area = TEIPage.leafTypeArea(of: textBlock, lines: read)
          ?? TEIPage.typeArea(
            renditions: renditions, textBlock: textBlock, workPage: workPage, first: read.first, lines: read,
            writingMode: direction.writingMode, isRTL: direction.isRTL)
        return TEIPage.placedByZone(
          read, typeArea: area, textBlock: textBlock,
          writingMode: direction.writingMode, isRTL: direction.isRTL)
      }
    }

    /// Returns the cached page-local word, position, and sentence index for `page`.
    public static func wordIndex(of page: TEIPage) -> TEIProjection.PageWordIndex {
      page.wordIndex
    }

    /// One page break and body range inside a TEI document (`PageRangeIndex`).
    public struct PageRange: Sendable, Equatable {
      /// Range of the page's complete `<pb .../>` or `<pb ...></pb>` marker in the source XML.
      public let tag: Range<String.Index>
      /// Expanded leaf label (`n` attribute).
      public let label: String
      /// Raw `n` label attribute as written on `<pb>`.
      let rawLabel: String
      /// Raw `@facs` URL on the `<pb>` tag.
      public let facsimileURL: String
      /// Normalized IIIF service ID of `facsimileURL`.
      public let serviceID: String
      /// Page body content range in the source XML (matching `pageRanges(in:)`).
      public let range: Range<String.Index>
      /// Raw page slice range extending to the next `<pb>` or enclosing end boundary.
      let rawRange: Range<String.Index>
      let ancestors: [TEIMarkup.Ancestor]
      /// Balanced opening ancestor tags inside `<text>` immediately before `tag`.
      let openPrefixBeforeTag: String
      /// Balanced opening ancestor tags inside `<text>` immediately after `tag`.
      let openPrefix: String
      /// Balanced closing ancestor tags inside `<text>` at `rawRange.upperBound`.
      let closeSuffix: String
    }

    /// Reusable single-pass structural index of a TEI document: `<teiHeader>`,
    /// ordered `<pb>` page ranges, IIIF service map, and selective `<surface>`
    /// ranges.
    public struct PageRangeIndex: Sendable {
      /// The document's `<teiHeader>...</teiHeader>` block as written (`""` if absent).
      public let header: String
      /// Ordered `<pb>` and body slice ranges in the source XML.
      public let ranges: [PageRange]
      /// First 0-based page index for each non-empty IIIF service ID.
      public let serviceToIndex: [String: Int]
      /// Selective facsimile map: surface `xml:id` and descendant zone `xml:id` -> `<surface>` range.
      public let surfaceByID: [String: Range<String.Index>]
      /// Byte-exact selective facsimile ID lookup preventing canonical NFC/NFD collisions.
      let surfaceByIDBytes: [[UInt8]: Range<String.Index>]
      /// Selective facsimile map: surface `<graphic>` IIIF service ID -> `<surface>` range.
      public let surfaceByService: [String: Range<String.Index>]
      /// Surfaces without `<graphic>` uniquely indexed by raw and expanded `n` label.
      let surfaceByLabel: [String: Range<String.Index>]
      /// Effective namespace bindings active immediately outside each indexed `<surface>`.
      let surfaceBindingsByLower: [String.Index: [TEIMarkup.NamespaceBinding]]
      let rootOpen: String
      let rootClose: String
      let textOpen: String
      let textClose: String
      let facsimileOpen: String
      let facsimileClose: String
      let hasText: Bool
    }

    /// Builds a reusable single-pass index of `<teiHeader>`, `<facsimile>`
    /// surfaces, and `<text>` page ranges without mutating or copying `xml`.
    public static func buildPageRangeIndex(in xml: String) -> PageRangeIndex {
      var ns = TEIMarkup.NamespaceStack()

      var rootOpen = #"<TEI xmlns="http://www.tei-c.org/ns/1.0">"#
      var rootClose = "</TEI>"
      var foundRoot = false

      var header = ""
      var headerDepth = 0
      var headerStart: String.Index?
      var foundHeader = false

      var facsimileOpen = "<facsimile>"
      var facsimileClose = "</facsimile>"
      var foundFacsimile = false

      var surfaceByID: [String: Range<String.Index>] = [:]
      var surfaceByIDBytes: [[UInt8]: Range<String.Index>] = [:]
      var surfaceByService: [String: Range<String.Index>] = [:]
      var surfaceByLabel: [String: Range<String.Index>] = [:]
      var surfaceBindingsByLower: [String.Index: [TEIMarkup.NamespaceBinding]] = [:]
      var ambiguousSurfaceLabels: Set<String> = []
      var surfaceDepth = 0
      var surfaceStart: String.Index?
      var surfaceOuterBindings: [TEIMarkup.NamespaceBinding] = []
      var surfaceID = ""
      var surfaceLabel = ""
      var surfaceGraphic = ""
      var surfaceZoneIDs: [String] = []

      var textOpen = "<text>"
      var textClose = "</text>"
      var foundText = false
      var textClosed = false
      var textDepth = 0
      var textContentEnd: String.Index?

      struct RawBreak {
        let tag: Range<String.Index>
        let rawLabel: String
        let label: String
        let facsimileURL: String
        let serviceID: String
        let ancestors: [TEIMarkup.Ancestor]
        let openPrefixBeforeTag: String
        let openPrefix: String
        var rawEnd: String.Index?
        var closeSuffix: String = ""
      }

      var breaks: [RawBreak] = []
      var balanceStack: [(name: String, tag: String)] = []
      var lastBreakFrameCount = 0
      var trailingStart: String.Index?
      var trailingCloseSuffix = ""
      var prevTagEnd: String.Index?

      func recordSurface(_ fullRange: Range<String.Index>) {
        surfaceBindingsByLower[fullRange.lowerBound] = surfaceOuterBindings
        if !surfaceID.isEmpty {
          if surfaceByID[surfaceID] == nil { surfaceByID[surfaceID] = fullRange }
          let key = Array(surfaceID.utf8)
          if surfaceByIDBytes[key] == nil { surfaceByIDBytes[key] = fullRange }
        }
        for zid in surfaceZoneIDs {
          if surfaceByID[zid] == nil { surfaceByID[zid] = fullRange }
          let key = Array(zid.utf8)
          if surfaceByIDBytes[key] == nil { surfaceByIDBytes[key] = fullRange }
        }
        if !surfaceGraphic.isEmpty {
          let sid = serviceID(ofFacsimile: surfaceGraphic)
          if !sid.isEmpty, surfaceByService[sid] == nil {
            surfaceByService[sid] = fullRange
          }
        } else if !surfaceLabel.isEmpty {
          let expanded = expandedLeafLabel(surfaceLabel)
          let candidates = expanded == surfaceLabel ? [surfaceLabel] : [surfaceLabel, expanded]
          for key in candidates where !ambiguousSurfaceLabels.contains(key) {
            if surfaceByLabel[key] != nil {
              surfaceByLabel.removeValue(forKey: key)
              ambiguousSurfaceLabels.insert(key)
            } else {
              surfaceByLabel[key] = fullRange
            }
          }
        }
      }

      func updateBalanceStack(token: Substring, rawName: String, isClosing: Bool, isSelfClosing: Bool) {
        guard !isSelfClosing, !token.hasPrefix("<!"), !token.hasPrefix("<?") else { return }
        if isClosing {
          if let idx = balanceStack.lastIndex(where: { XMLFormatter.bytesEqual($0.name, rawName) }) {
            balanceStack.removeSubrange(idx...)
          }
        } else {
          balanceStack.append((rawName, String(token)))
        }
      }

      func emptyIndex() -> PageRangeIndex {
        PageRangeIndex(
          header: "", ranges: [], serviceToIndex: [:], surfaceByID: [:], surfaceByIDBytes: [:],
          surfaceByService: [:], surfaceByLabel: [:], surfaceBindingsByLower: [:],
          rootOpen: rootOpen, rootClose: rootClose, textOpen: textOpen,
          textClose: textClose, facsimileOpen: facsimileOpen, facsimileClose: facsimileClose, hasText: false)
      }

      let tags = TEIMarkup.tagRanges(in: xml)
      var tagCursor = 0
      while tagCursor < tags.count {
        let range = tags[tagCursor]
        let token = xml[range]
        if foundText && !textClosed && trailingStart != nil {
          if let prev = prevTagEnd, !isXMLWhitespaceOnly(xml[prev..<range.lowerBound]) {
            trailingStart = nil
            trailingCloseSuffix = ""
          } else if isTriviaOrEmptyCDATA(token) {
            prevTagEnd = range.upperBound
            tagCursor += 1
            continue
          }
        }
        guard let info = TEIMarkup.tagInfo(of: token) else {
          if foundText && !textClosed && trailingStart != nil {
            if !isTriviaOrEmptyCDATA(token) {
              trailingStart = nil
              trailingCloseSuffix = ""
            }
            prevTagEnd = range.upperBound
          }
          tagCursor += 1
          continue
        }
        if info.isClosing {
          let isTEI = ns.isTEI(prefix: info.prefix)
          if isTEI {
            if info.name == "teiHeader", headerDepth > 0 {
              headerDepth -= 1
              if headerDepth == 0, let start = headerStart, !foundHeader {
                header = String(xml[start..<range.upperBound])
                foundHeader = true
                headerStart = nil
              }
            } else if info.name == "surface", surfaceDepth > 0 {
              surfaceDepth -= 1
              if surfaceDepth == 0, let start = surfaceStart {
                recordSurface(start..<range.upperBound)
                surfaceStart = nil
                surfaceOuterBindings = []
                surfaceID = ""
                surfaceLabel = ""
                surfaceGraphic = ""
                surfaceZoneIDs.removeAll(keepingCapacity: true)
              }
            } else if foundText && !textClosed && info.name == "text" {
              textDepth -= 1
              if textDepth == 0 {
                textClosed = true
                textContentEnd = range.lowerBound
                if !breaks.isEmpty {
                  if let start = trailingStart {
                    breaks[breaks.count - 1].rawEnd = start
                    breaks[breaks.count - 1].closeSuffix = trailingCloseSuffix
                  } else {
                    breaks[breaks.count - 1].rawEnd = range.lowerBound
                    breaks[breaks.count - 1].closeSuffix = balanceStack.reversed().map { "</\($0.name)>" }.joined()
                  }
                }
                balanceStack.removeAll(keepingCapacity: false)
                ns.pop(rawName: info.rawName, localName: info.name)
                tagCursor += 1
                continue
              }
            }
          }
          if foundText && !textClosed && !breaks.isEmpty {
            if isTEI && documentContainers.contains(info.name) {
              if let matchIdx = ns.frames.lastIndex(where: { XMLFormatter.bytesEqual($0.rawName, info.rawName) }),
                matchIdx < lastBreakFrameCount
              {
                if trailingStart == nil {
                  trailingStart = range.lowerBound
                  trailingCloseSuffix = balanceStack.reversed().map { "</\($0.name)>" }.joined()
                }
                lastBreakFrameCount = matchIdx
              }
            } else if trailingStart != nil {
              trailingStart = nil
              trailingCloseSuffix = ""
            }
          }
          if foundText && !textClosed {
            updateBalanceStack(token: token, rawName: info.rawName, isClosing: true, isSelfClosing: false)
            prevTagEnd = range.upperBound
          }
          ns.pop(rawName: info.rawName, localName: info.name)
          tagCursor += 1
          continue
        }

        if ns.frames.count >= TEIMarkup.maxNestingDepth {
          return emptyIndex()
        }

        let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
        let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
        let needsAttrs =
          hasXML
          || info.name == "surface"
          || (surfaceDepth > 0 && (info.name == "graphic" || info.name == "zone"))
          || (foundText && !textClosed && info.name == "pb")
        let parsedAttrs = needsAttrs ? TEIMarkup.attributes(in: token) : nil
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)

        if isTEI {
          if !foundRoot && info.name == "TEI" {
            foundRoot = true
            rootOpen = String(token)
            rootClose = "</\(info.rawName)>"
          } else if !foundHeader && info.name == "teiHeader" {
            if info.isSelfClosing {
              header = String(token)
              foundHeader = true
            } else {
              if headerDepth == 0 { headerStart = range.lowerBound }
              headerDepth += 1
            }
          } else if !foundFacsimile && info.name == "facsimile" {
            foundFacsimile = true
            if info.isSelfClosing {
              var open = token.dropLast(2)
              while let last = open.last, last == " " || last == "\t" || last == "\n" || last == "\r" {
                open = open.dropLast()
              }
              facsimileOpen = String(open) + ">"
            } else {
              facsimileOpen = String(token)
            }
            facsimileClose = "</\(info.rawName)>"
          } else if info.name == "surface" {
            if info.isSelfClosing {
              if surfaceDepth == 0 {
                surfaceOuterBindings = ns.exactActiveBindings
                surfaceID = parsedAttrs?["xml:id"] ?? ""
                surfaceLabel = parsedAttrs?["n"] ?? ""
                surfaceGraphic = ""
                surfaceZoneIDs.removeAll(keepingCapacity: true)
                recordSurface(range)
                surfaceOuterBindings = []
                surfaceID = ""
                surfaceLabel = ""
              }
            } else {
              if surfaceDepth == 0 {
                surfaceStart = range.lowerBound
                surfaceOuterBindings = ns.exactActiveBindings
                surfaceID = parsedAttrs?["xml:id"] ?? ""
                surfaceLabel = parsedAttrs?["n"] ?? ""
                surfaceGraphic = ""
                surfaceZoneIDs.removeAll(keepingCapacity: true)
              }
              surfaceDepth += 1
            }
          } else if surfaceDepth > 0 {
            if info.name == "graphic", surfaceGraphic.isEmpty {
              surfaceGraphic = parsedAttrs?["url"] ?? ""
            } else if info.name == "zone", let zid = parsedAttrs?["xml:id"], !zid.isEmpty {
              surfaceZoneIDs.append(zid)
            }
          }
        }

        if !foundText {
          if isTEI && info.name == "text" {
            if info.isSelfClosing {
              foundText = true
              textClosed = true
              textOpen = String(token)
              textClose = "</\(info.rawName)>"
            } else {
              foundText = true
              textDepth = 1
              textOpen = String(token)
              textClose = "</\(info.rawName)>"
            }
          }
          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
          tagCursor += 1
          continue
        }

        if !textClosed {
          if isTEI && info.name == "text" && !info.isSelfClosing {
            textDepth += 1
          }
          if isTEI && info.name == "pb" {
            let facs = parsedAttrs?["facs"] ?? ""
            let (markerRange, nextIdx) = completePBMarker(
              tagRanges: tags, at: tagCursor, openInfo: info, in: xml[...])
            if !facs.isEmpty {
              if !breaks.isEmpty {
                breaks[breaks.count - 1].rawEnd = markerRange.lowerBound
                breaks[breaks.count - 1].closeSuffix = balanceStack.reversed().map { "</\($0.name)>" }.joined()
              }
              let beforePrefix = balanceStack.map(\.tag).joined()
              let rawLabel = parsedAttrs?["n"] ?? ""
              breaks.append(
                RawBreak(
                  tag: markerRange,
                  rawLabel: rawLabel,
                  label: expandedLeafLabel(rawLabel),
                  facsimileURL: facs,
                  serviceID: serviceID(ofFacsimile: facs),
                  ancestors: ns.ancestors,
                  openPrefixBeforeTag: beforePrefix,
                  openPrefix: beforePrefix))
              lastBreakFrameCount = ns.frames.count
              trailingStart = nil
              trailingCloseSuffix = ""
              prevTagEnd = markerRange.upperBound
              tagCursor = nextIdx
              continue
            }
            if trailingStart != nil {
              trailingStart = nil
              trailingCloseSuffix = ""
            }
            prevTagEnd = markerRange.upperBound
            tagCursor = nextIdx
            continue
          }
          if trailingStart != nil && !(isTEI && documentContainers.contains(info.name)) {
            trailingStart = nil
            trailingCloseSuffix = ""
          }
          updateBalanceStack(
            token: token, rawName: info.rawName, isClosing: false, isSelfClosing: info.isSelfClosing)
          prevTagEnd = range.upperBound
        }

        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
        tagCursor += 1
      }

      guard foundText, !breaks.isEmpty else {
        return PageRangeIndex(
          header: header, ranges: [], serviceToIndex: [:], surfaceByID: surfaceByID,
          surfaceByIDBytes: surfaceByIDBytes,
          surfaceByService: surfaceByService, surfaceByLabel: surfaceByLabel,
          surfaceBindingsByLower: surfaceBindingsByLower,
          rootOpen: rootOpen, rootClose: rootClose, textOpen: textOpen, textClose: textClose,
          facsimileOpen: facsimileOpen, facsimileClose: facsimileClose, hasText: foundText && textContentEnd != nil)
      }

      let endOfText = textContentEnd ?? xml.endIndex
      if breaks[breaks.count - 1].rawEnd == nil {
        if let start = trailingStart {
          breaks[breaks.count - 1].rawEnd = start
          breaks[breaks.count - 1].closeSuffix = trailingCloseSuffix
        } else {
          breaks[breaks.count - 1].rawEnd = endOfText
          breaks[breaks.count - 1].closeSuffix = balanceStack.reversed().map { "</\($0.name)>" }.joined()
        }
      }

      var ranges: [PageRange] = []
      ranges.reserveCapacity(breaks.count)
      var serviceToIndex: [String: Int] = [:]
      serviceToIndex.reserveCapacity(breaks.count)

      for i in breaks.indices {
        let item = breaks[i]
        let start = item.tag.upperBound
        let rawEnd = item.rawEnd ?? endOfText
        let bodyRange: Range<String.Index>
        if i + 1 < breaks.count {
          bodyRange = start..<breaks[i + 1].tag.lowerBound
        } else {
          bodyRange = start..<rawEnd
        }
        if !item.serviceID.isEmpty, serviceToIndex[item.serviceID] == nil {
          serviceToIndex[item.serviceID] = i
        }
        ranges.append(
          PageRange(
            tag: item.tag,
            label: item.label,
            rawLabel: item.rawLabel,
            facsimileURL: item.facsimileURL,
            serviceID: item.serviceID,
            range: bodyRange,
            rawRange: start..<rawEnd,
            ancestors: item.ancestors,
            openPrefixBeforeTag: item.openPrefixBeforeTag,
            openPrefix: item.openPrefix,
            closeSuffix: item.closeSuffix))
      }

      return PageRangeIndex(
        header: header,
        ranges: ranges,
        serviceToIndex: serviceToIndex,
        surfaceByID: surfaceByID,
        surfaceByIDBytes: surfaceByIDBytes,
        surfaceByService: surfaceByService,
        surfaceByLabel: surfaceByLabel,
        surfaceBindingsByLower: surfaceBindingsByLower,
        rootOpen: rootOpen,
        rootClose: rootClose,
        textOpen: textOpen,
        textClose: textClose,
        facsimileOpen: facsimileOpen,
        facsimileClose: facsimileClose,
        hasText: true)
    }

    /// Assembles a `<facsimile>...</facsimile>` containing ONLY the distinct
    /// `<surface>` elements referenced by `pages` (by IIIF service ID, local `#id`
    /// pointers on the `<pb>` marker itself, unique unillustrated surface label,
    /// or `facs="#..."` zone/surface pointers in page content), in document order,
    /// materializing any namespace bindings inherited from intermediate wrappers
    /// (such as `<surfaceGrp xmlns:t="...">`) that differ from destination scope.
    static func selectiveFacsimile(for pages: [PageRange], in xml: String, index: PageRangeIndex) -> String {
      guard !index.surfaceByService.isEmpty || !index.surfaceByID.isEmpty || !index.surfaceByLabel.isEmpty else {
        return ""
      }
      var selectedByLower: [String.Index: Range<String.Index>] = [:]
      for page in pages {
        var matchedDirect = false
        if !page.serviceID.isEmpty, let bySvc = index.surfaceByService[page.serviceID] {
          selectedByLower[bySvc.lowerBound] = bySvc
          matchedDirect = true
        }
        if !index.surfaceByIDBytes.isEmpty {
          for ref in TEIFacsimile.references(in: xml[page.tag], ancestors: page.ancestors) {
            if let byID = index.surfaceByIDBytes[Array(ref.utf8)] {
              selectedByLower[byID.lowerBound] = byID
              matchedDirect = true
            }
          }
        }
        if !matchedDirect {
          if !page.label.isEmpty, let byLbl = index.surfaceByLabel[page.label] {
            selectedByLower[byLbl.lowerBound] = byLbl
          } else if !page.rawLabel.isEmpty, let byRaw = index.surfaceByLabel[page.rawLabel] {
            selectedByLower[byRaw.lowerBound] = byRaw
          }
        }
        if !index.surfaceByIDBytes.isEmpty {
          for ref in TEIFacsimile.references(in: xml[page.rawRange], ancestors: page.ancestors) {
            if let byID = index.surfaceByIDBytes[Array(ref.utf8)] {
              selectedByLower[byID.lowerBound] = byID
            }
          }
        }
      }
      guard !selectedByLower.isEmpty else { return "" }
      // Compute the effective namespace bindings active inside the emitted
      // `<rootOpen><facsimileOpen>` destination container.
      var destNS = TEIMarkup.NamespaceStack()
      if let rootInfo = TEIMarkup.tagInfo(of: index.rootOpen[...]) {
        destNS.push(
          rawName: rootInfo.rawName, localName: rootInfo.name, prefix: rootInfo.prefix,
          token: index.rootOpen[...])
      }
      if let facInfo = TEIMarkup.tagInfo(of: index.facsimileOpen[...]) {
        destNS.push(
          rawName: facInfo.rawName, localName: facInfo.name, prefix: facInfo.prefix,
          token: index.facsimileOpen[...])
      }
      var destByBytes: [[UInt8]: TEIMarkup.NamespaceBinding] = [:]
      for binding in destNS.exactActiveBindings {
        destByBytes[Array(binding.prefix.utf8)] = binding
      }

      let ordered = selectedByLower.values.sorted { $0.lowerBound < $1.lowerBound }
      var capacity = index.facsimileOpen.utf8.count + index.facsimileClose.utf8.count
      for r in ordered { capacity += xml.utf8.distance(from: r.lowerBound, to: r.upperBound) }
      var out = ""
      out.reserveCapacity(capacity)
      out += index.facsimileOpen
      for r in ordered {
        let inherited = index.surfaceBindingsByLower[r.lowerBound] ?? []
        guard let openClose = TEIMarkup.tagCloseIndex(in: xml, from: r.lowerBound),
          openClose < r.upperBound
        else {
          out += xml[r]
          continue
        }
        let openEnd = xml.utf8.index(after: openClose)
        let openTag = xml[r.lowerBound..<openEnd]
        let ownBindings = TEIMarkup.NamespaceStack.exactNamespaceBindings(in: openTag)
        var ownKeys: Set<[UInt8]> = []
        ownKeys.reserveCapacity(ownBindings.count)
        for b in ownBindings { ownKeys.insert(Array(b.prefix.utf8)) }

        var toInject: [TEIMarkup.NamespaceBinding] = []
        var sawDefaultInInherited = false
        for binding in inherited {
          if binding.prefix.isEmpty { sawDefaultInInherited = true }
          if XMLFormatter.bytesEqual(binding.prefix, "xml") { continue }
          let key = Array(binding.prefix.utf8)
          if ownKeys.contains(key) { continue }
          if let dest = destByBytes[key] {
            if !XMLFormatter.bytesEqual(dest.uri, binding.uri) {
              toInject.append(binding)
            }
          } else if !binding.prefix.isEmpty || !binding.uri.isEmpty {
            toInject.append(binding)
          }
        }
        if !sawDefaultInInherited && !ownKeys.contains([]),
          let destDefault = destByBytes[[]], !destDefault.uri.isEmpty
        {
          toInject.append(TEIMarkup.NamespaceBinding(prefix: "", uri: ""))
        }
        if toInject.isEmpty {
          out += xml[r]
          continue
        }
        toInject.sort { lhs, rhs in
          if !XMLFormatter.bytesEqual(lhs.prefix, rhs.prefix) {
            return lhs.prefix.utf8.lexicographicallyPrecedes(rhs.prefix.utf8)
          }
          return lhs.uri.utf8.lexicographicallyPrecedes(rhs.uri.utf8)
        }
        var extra = ""
        for binding in toInject {
          let escaped = XMLFormatter.escapingAttribute(binding.uri)
          if binding.prefix.isEmpty {
            extra += " xmlns=\"\(escaped)\""
          } else {
            extra += " xmlns:\(binding.prefix)=\"\(escaped)\""
          }
        }
        let isSelfClosing = openTag.hasSuffix("/>")
        let insertAt = isSelfClosing ? xml.utf8.index(before: openClose) : openClose
        out += xml[r.lowerBound..<insertAt]
        out += extra
        out += xml[insertAt..<r.upperBound]
      }
      out += index.facsimileClose
      return out
    }

    /// Materializes ONE page document containing that page's balanced body and
    /// ONLY the `<surface>` element(s) referenced by that page (never the
    /// entire book's facsimile). The document's `<teiHeader>` is available
    /// separately via `index.header`.
    public static func pageDocument(at pageIndex: Int, in xml: String, index: PageRangeIndex) -> String? {
      guard index.hasText, index.ranges.indices.contains(pageIndex) else { return nil }
      let page = index.ranges[pageIndex]
      let slice = xml[page.rawRange]
      let facsimile = selectiveFacsimile(for: [page], in: xml, index: index)
      var out = ""
      out.reserveCapacity(
        index.rootOpen.utf8.count + facsimile.utf8.count + index.textOpen.utf8.count
          + page.openPrefix.utf8.count + slice.utf8.count + page.closeSuffix.utf8.count
          + index.textClose.utf8.count + index.rootClose.utf8.count)
      out += index.rootOpen
      out += facsimile
      out += index.textOpen
      out += page.openPrefix
      out += slice
      out += page.closeSuffix
      out += index.textClose
      out += index.rootClose
      return out
    }

    /// Single-pass ordered replacement of multiple pages `(index, fragment)`
    /// in `xml` using a prebuilt `PageRangeIndex`. Each replacement matches
    /// `replacingPage(_:with:in:)` byte for byte while scanning and allocating
    /// the document once.
    public static func replacingPages(
      _ edits: [(index: Int, fragment: String)], in xml: String, index: PageRangeIndex
    ) -> String {
      guard !edits.isEmpty, !index.ranges.isEmpty else { return xml }
      var deduplicated: [Int: String] = [:]
      deduplicated.reserveCapacity(edits.count)
      for edit in edits where index.ranges.indices.contains(edit.index) {
        deduplicated[edit.index] = edit.fragment
      }
      guard !deduplicated.isEmpty else { return xml }
      let ordered = deduplicated.sorted { $0.key < $1.key }
      let formattedEdits: [(pageIndex: Int, formatted: String)] = ordered.map {
        ($0.key, XMLFormatter.formatted($0.value, ancestors: index.ranges[$0.key].ancestors))
      }
      var delta = 0
      for item in formattedEdits {
        let range = index.ranges[item.pageIndex].range
        delta += item.formatted.utf8.count - xml.utf8.distance(from: range.lowerBound, to: range.upperBound)
      }
      var out = ""
      out.reserveCapacity(max(0, xml.utf8.count + delta))
      var cursor = xml.startIndex
      for item in formattedEdits {
        let range = index.ranges[item.pageIndex].range
        guard cursor <= range.lowerBound else { continue }
        if let trimmed = trimmedXMLRange(range, in: xml) {
          out += xml[cursor..<trimmed.lowerBound]
          out += item.formatted
          cursor = trimmed.upperBound
        } else {
          let at = afterFirstXMLNewlineIndex(in: range, of: xml) ?? range.lowerBound
          out += xml[cursor..<at]
          out += item.formatted
          cursor = at
        }
      }
      out += xml[cursor...]
      return out
    }

    /// Canonical outer-text (`<front>`, `<body>`, `<back>`) page span using
    /// UTF-8 byte offsets, shared identically by `TEIRenderer.pages(in:)` and
    /// `TEIParallel(source:)`.
    public struct OuterTextPageSpan: Sendable, Equatable {
      public let index: Int
      public let division: String
      public let markerRange: Range<Int>
      public let contentRange: Range<Int>
      public let facsimileURL: String
      public let label: String
      public let inheritedAncestors: [String]
      public let inheritedSpacePreserve: Bool
      public let inheritedLang: String?
    }

    /// Canonical outer-text (`<front>`, `<body>`, `<back>`) page partition shared
    /// identically by `TEIRenderer.pages(in:)` and `TEIParallel(source:)`,
    /// guaranteeing `parallel.pages.count == pages.count` across front/body/back
    /// matter.
    public static func outerTextPageSpans(in teiXml: String) -> [OuterTextPageSpan] {
      var xml = teiXml
      xml.makeContiguousUTF8()
      let spans = pageSpans(in: xml)
      guard !spans.isEmpty else { return [] }
      let utf8 = xml.utf8
      var cursor = utf8.startIndex
      var byteOffset = 0
      func offset(of target: String.Index) -> Int {
        byteOffset += utf8.distance(from: cursor, to: target)
        cursor = target
        return byteOffset
      }
      return spans.enumerated().map { index, span in
        let markerStart = offset(of: span.tag.lowerBound)
        let markerEnd = offset(of: span.tag.upperBound)
        let contentStart = offset(of: span.range.lowerBound)
        let contentEnd = offset(of: span.range.upperBound)
        return OuterTextPageSpan(
          index: index,
          division: span.division,
          markerRange: markerStart..<markerEnd,
          contentRange: contentStart..<contentEnd,
          facsimileURL: span.facsimileURL,
          label: span.label,
          inheritedAncestors: span.ancestors.map(\.rawName),
          inheritedSpacePreserve: span.leadingPreserved,
          inheritedLang: Self.inheritedLangValue(in: span.ancestors))
      }
    }

    private static let cdataOpenBytes: [UInt8] = Array("<![CDATA[".utf8)
    private static let cdataCloseBytes: [UInt8] = Array("]]>".utf8)
    private static let commentOpenBytes: [UInt8] = Array("<!--".utf8)
    private static let piOpenBytes: [UInt8] = Array("<?".utf8)

    private static func isXMLWhitespaceByte(_ byte: UInt8) -> Bool {
      byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    private static func isXMLWhitespaceOnly<S: StringProtocol>(_ text: S) -> Bool {
      text.utf8.allSatisfy(isXMLWhitespaceByte)
    }

    private static func trimmingXMLWhitespace<S: StringProtocol>(_ text: S) -> String
    where S.UTF8View: BidirectionalCollection {
      let utf8 = text.utf8
      var start = utf8.startIndex
      var stop = utf8.endIndex
      while start < stop && isXMLWhitespaceByte(utf8[start]) {
        utf8.formIndex(after: &start)
      }
      while stop > start {
        let prev = utf8.index(before: stop)
        if isXMLWhitespaceByte(utf8[prev]) {
          stop = prev
        } else {
          break
        }
      }
      return String(decoding: utf8[start..<stop], as: UTF8.self)
    }

    private static func trimmedXMLRange(_ range: Range<String.Index>, in source: String)
      -> Range<String.Index>?
    {
      let utf8 = source.utf8
      var start = range.lowerBound
      var stop = range.upperBound
      while start < stop && isXMLWhitespaceByte(utf8[start]) {
        utf8.formIndex(after: &start)
      }
      while stop > start {
        let prev = utf8.index(before: stop)
        if isXMLWhitespaceByte(utf8[prev]) {
          stop = prev
        } else {
          break
        }
      }
      return start < stop ? start..<stop : nil
    }

    private static func afterFirstXMLNewlineIndex(in range: Range<String.Index>, of source: String)
      -> String.Index?
    {
      let utf8 = source.utf8
      var i = range.lowerBound
      while i < range.upperBound {
        let b = utf8[i]
        if b == 0x0A {
          return utf8.index(after: i)
        }
        if b == 0x0D {
          let next = utf8.index(after: i)
          if next < range.upperBound && utf8[next] == 0x0A {
            return utf8.index(after: next)
          }
          return next
        }
        utf8.formIndex(after: &i)
      }
      return nil
    }

    private static func utf8HasPrefix(_ slice: Substring, _ prefix: [UInt8]) -> Bool {
      let utf8 = slice.utf8
      var i = utf8.startIndex
      for byte in prefix {
        guard i < utf8.endIndex, utf8[i] == byte else { return false }
        utf8.formIndex(after: &i)
      }
      return true
    }

    private static func utf8HasSuffix(_ slice: Substring, _ suffix: [UInt8]) -> Bool {
      let utf8 = slice.utf8
      guard utf8.count >= suffix.count else { return false }
      var i = utf8.index(utf8.endIndex, offsetBy: -suffix.count)
      for byte in suffix {
        if utf8[i] != byte { return false }
        utf8.formIndex(after: &i)
      }
      return true
    }

    private static func isTriviaOrEmptyCDATA(_ token: Substring) -> Bool {
      if utf8HasPrefix(token, commentOpenBytes) || utf8HasPrefix(token, piOpenBytes) {
        return true
      }
      if utf8HasPrefix(token, cdataOpenBytes) && utf8HasSuffix(token, cdataCloseBytes) {
        let utf8 = token.utf8
        let start = utf8.index(utf8.startIndex, offsetBy: cdataOpenBytes.count)
        let stop = utf8.index(utf8.endIndex, offsetBy: -cdataCloseBytes.count)
        return utf8[start..<stop].allSatisfy(isXMLWhitespaceByte)
      }
      return false
    }

    private static func completePBMarker(
      tagRanges: [Range<String.Index>],
      at index: Int,
      openInfo: (name: String, prefix: String?, rawName: String, isClosing: Bool, isSelfClosing: Bool),
      in xml: Substring
    ) -> (marker: Range<String.Index>, nextIndex: Int) {
      TEIMarkup.completeEmptyMilestone(tagRanges: tagRanges, at: index, openInfo: openInfo, in: xml)
    }

    private static func inheritedLangValue(in ancestors: [TEIMarkup.Ancestor]) -> String? {
      for ancestor in ancestors.reversed() {
        if let raw = ancestor.language {
          let trimmed = trimmingXMLWhitespace(raw)
          return trimmed.isEmpty ? nil : trimmed
        }
      }
      return nil
    }

    private static func inheritedSpaceValue(in ancestors: [TEIMarkup.Ancestor]) -> String? {
      for ancestor in ancestors.reversed() {
        if let space = ancestor.space {
          if space == "preserve" || space == "default" { return space }
        }
      }
      return nil
    }

    private static func canonicalBindings(of bindings: [TEIMarkup.NamespaceBinding]) -> [(prefix: String, uri: String)] {
      bindings.compactMap { binding -> (prefix: String, uri: String)? in
        guard !XMLFormatter.bytesEqual(binding.prefix, "xml") else { return nil }
        return (prefix: binding.prefix, uri: binding.uri)
      }
      .sorted { lhs, rhs in
        if !XMLFormatter.bytesEqual(lhs.prefix, rhs.prefix) {
          return lhs.prefix.utf8.lexicographicallyPrecedes(rhs.prefix.utf8)
        }
        return lhs.uri.utf8.lexicographicallyPrecedes(rhs.uri.utf8)
      }
    }

    private static func renderedAncestorContext(of ancestors: [TEIMarkup.Ancestor]) -> [String] {
      ancestors.map { ancestor in
        var entry = "\(ancestor.rawName)|ns=\(ancestor.namespaceURI ?? "")|tei=\(ancestor.isTEI ? "1" : "0")"
        if let language = ancestor.language { entry += "|lang=\(language)" }
        if let space = ancestor.space { entry += "|space=\(space)" }
        if let type = ancestor.type { entry += "|type=\(type)" }
        if let place = ancestor.place { entry += "|place=\(place)" }
        for key in TEIMarkup.NamespaceStack.preservedAttributeNames {
          if let value = ancestor.attributes[key] {
            entry += "|\(key)=\(value.utf8.count):\(value)"
          }
        }
        if let choice = ancestor.choiceResolution {
          let idxText = choice.selectedChildIndex.map(String.init) ?? "nil"
          entry += "|choice=\(idxText):\(ancestor.choiceChildOffset):\(choice.alternative.utf8.count):\(choice.alternative)"
        }
        return entry
      }
    }

    /// Where each page's own content stands in the whole document, in the
    /// order `pages` gives them: from the end of its facsimile page break to
    /// the next one, within the outer `<text>`. The document's own closing
    /// structure after the last page break (`</front>`, `<body>`, `</body>`)
    /// belongs to no page (user, 2026-10-09): on a work laid in blank past
    /// its reading, the last image would otherwise read as explicated. Each
    /// page's `markup` is its range's text, trimmed. The one definition a
    /// page is read, laid or spliced by: never a search for its text, which
    /// an empty page is not found by, and which finds identical markup on
    /// another page first (prod, 2026-10-10).
    public static func pageRanges(in xml: String) -> [Range<String.Index>] {
      pageSpans(in: xml).map(\.range)
    }

    private struct PageSpan {
      let tag: Range<String.Index>
      let rawLabel: String
      let label: String
      let facsimileURL: String
      let division: String
      let range: Range<String.Index>
      let ancestors: [TEIMarkup.Ancestor]
      let unclosedChoices: [TEIMarkup.ChoiceResolution]
      let namespaceBindings: [(prefix: String, uri: String)]
      let leadingPreserved: Bool
      let trailingPreserved: Bool
      let joinsPrevious: Bool
      let joinsNext: Bool
    }

    private static func pageSpans(in xml: String) -> [PageSpan] {
      var ns = TEIMarkup.NamespaceStack()
      var textDepth = 0
      var textContentEnd: String.Index?
      var foundText = false
      struct RawBreak {
        let tag: Range<String.Index>
        let rawLabel: String
        let label: String
        let facsimileURL: String
        let division: String
        var ancestors: [TEIMarkup.Ancestor]
        var unclosedChoiceEntries: [(frameIndex: Int, resolution: TEIMarkup.ChoiceResolution)] = []
        let namespaceBindings: [(prefix: String, uri: String)]
        let leadingPreserved: Bool
        var trailingPreserved = false
        let joinsPrevious: Bool
        var joinsNext = false
      }
      struct OpenChoice {
        let openStart: String.Index
        let frameIndex: Int
        let outerBindings: [TEIMarkup.NamespaceBinding]
        let openedOnBreakIndex: Int?
        var branchCount: Int = 0
        var insideDirectBranch: Bool = false
        var crossesPage: Bool = false
        var continuationEntries: [(breakIndex: Int, ancestorIndex: Int, childOffset: Int)] = []
      }
      var breaks: [RawBreak] = []
      var openChoices: [OpenChoice] = []
      var lastBreakFrameCount = 0
      var trailingStart: String.Index?
      var trailingPreservedState: Bool?
      var prevTagEnd: String.Index?

      func resolveClosedChoice(_ choice: OpenChoice, end: String.Index) {
        guard choice.crossesPage else { return }
        let slice = String(xml[choice.openStart..<end])
        let doc = TEIMarkup.document(slice, exactInitialBindings: choice.outerBindings)
        let resolution =
          doc.elements.first.map(TEIMarkup.resolveChoice)
          ?? TEIMarkup.ChoiceResolution(selectedChildIndex: nil, alternative: "")
        if let openBreak = choice.openedOnBreakIndex, breaks.indices.contains(openBreak) {
          breaks[openBreak].unclosedChoiceEntries.append((choice.frameIndex, resolution))
        }
        for entry in choice.continuationEntries where breaks.indices.contains(entry.breakIndex) {
          guard breaks[entry.breakIndex].ancestors.indices.contains(entry.ancestorIndex) else { continue }
          let existing = breaks[entry.breakIndex].ancestors[entry.ancestorIndex]
          breaks[entry.breakIndex].ancestors[entry.ancestorIndex] = TEIMarkup.Ancestor(
            name: existing.name, rawName: existing.rawName, namespaceURI: existing.namespaceURI,
            isTEI: existing.isTEI, bindings: existing.bindings, exactBindings: existing.exactBindings,
            language: existing.language, space: existing.space, type: existing.type, place: existing.place,
            attributes: existing.attributes, choiceResolution: resolution,
            choiceChildOffset: entry.childOffset)
        }
      }

      func unwindChoices(afterPoppingTo newFrameCount: Int, closeEnd: String.Index) {
        while let top = openChoices.last, top.frameIndex >= newFrameCount {
          let closed = openChoices.removeLast()
          resolveClosedChoice(closed, end: closeEnd)
        }
        if let topIdx = openChoices.indices.last, openChoices[topIdx].insideDirectBranch,
          newFrameCount <= openChoices[topIdx].frameIndex + 1
        {
          openChoices[topIdx].insideDirectBranch = false
        }
      }

      let tags = TEIMarkup.tagRanges(in: xml)
      var tagCursor = 0
      while tagCursor < tags.count {
        let range = tags[tagCursor]
        let token = xml[range]
        if foundText && trailingStart != nil {
          if let prev = prevTagEnd, !isXMLWhitespaceOnly(xml[prev..<range.lowerBound]) {
            trailingStart = nil
            trailingPreservedState = nil
          } else if isTriviaOrEmptyCDATA(token) {
            prevTagEnd = range.upperBound
            tagCursor += 1
            continue
          }
        }
        guard let info = TEIMarkup.tagInfo(of: token) else {
          if foundText && trailingStart != nil {
            if !isTriviaOrEmptyCDATA(token) {
              trailingStart = nil
              trailingPreservedState = nil
            }
            prevTagEnd = range.upperBound
          }
          tagCursor += 1
          continue
        }
        if info.isClosing {
          let isTEI = ns.isTEI(prefix: info.prefix)
          if foundText && info.name == "text" && isTEI {
            let preservedBeforeClose = ns.isPreservingSpace
            ns.pop(rawName: info.rawName, localName: info.name)
            unwindChoices(afterPoppingTo: ns.frames.count, closeEnd: range.lowerBound)
            textDepth -= 1
            if textDepth == 0 {
              textContentEnd = range.lowerBound
              if !breaks.isEmpty {
                if let start = trailingStart, let preserved = trailingPreservedState {
                  breaks[breaks.count - 1].trailingPreserved = preserved
                  _ = start
                } else {
                  breaks[breaks.count - 1].trailingPreserved = preservedBeforeClose
                }
              }
              break
            }
            prevTagEnd = range.upperBound
            tagCursor += 1
            continue
          }
          if foundText && !breaks.isEmpty {
            if isTEI && documentContainers.contains(info.name) {
              if let matchIdx = ns.frames.lastIndex(where: { XMLFormatter.bytesEqual($0.rawName, info.rawName) }),
                matchIdx < lastBreakFrameCount
              {
                if trailingStart == nil {
                  trailingStart = range.lowerBound
                  trailingPreservedState = ns.isPreservingSpace
                }
                lastBreakFrameCount = matchIdx
              }
            } else if trailingStart != nil {
              trailingStart = nil
              trailingPreservedState = nil
            }
          }
          ns.pop(rawName: info.rawName, localName: info.name)
          unwindChoices(afterPoppingTo: ns.frames.count, closeEnd: range.upperBound)
          prevTagEnd = range.upperBound
          tagCursor += 1
          continue
        }
        if ns.frames.count >= TEIMarkup.maxNestingDepth {
          return []
        }
        let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
        let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
        let parsedAttrs = hasXML ? TEIMarkup.attributes(in: token) : nil
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
        if !foundText {
          if info.name == "text" && isTEI {
            if info.isSelfClosing { return [] }
            foundText = true
            textDepth = 1
            prevTagEnd = range.upperBound
          }
          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
          tagCursor += 1
          continue
        }
        if info.name == "text" && isTEI && !info.isSelfClosing {
          textDepth += 1
        }
        if info.name == "pb" && isTEI {
          let attrs = parsedAttrs ?? TEIMarkup.attributes(in: token)
          let facs = attrs["facs"] ?? ""
          let (markerRange, nextIdx) = completePBMarker(
            tagRanges: tags, at: tagCursor, openInfo: info, in: xml[...])
          if !facs.isEmpty {
            let joins = trimmingXMLWhitespace(attrs["break"] ?? "") == "no"
            let newBreakIdx = breaks.count
            if !breaks.isEmpty {
              breaks[breaks.count - 1].trailingPreserved = ns.isPreservingSpace
              breaks[breaks.count - 1].joinsNext = joins
            }
            for choiceIdx in openChoices.indices {
              openChoices[choiceIdx].crossesPage = true
              let childOffset = openChoices[choiceIdx].insideDirectBranch
                ? max(0, openChoices[choiceIdx].branchCount - 1)
                : openChoices[choiceIdx].branchCount
              openChoices[choiceIdx].continuationEntries.append(
                (newBreakIdx, openChoices[choiceIdx].frameIndex, childOffset))
            }
            let rawLabel = attrs["n"] ?? ""
            let division = ns.frames.last(where: {
              $0.isTEI && ($0.localName == "front" || $0.localName == "body" || $0.localName == "back")
            })?.localName ?? "body"
            breaks.append(
              RawBreak(
                tag: markerRange,
                rawLabel: rawLabel,
                label: expandedLeafLabel(rawLabel),
                facsimileURL: facs,
                division: division,
                ancestors: ns.ancestors,
                namespaceBindings: canonicalBindings(of: ns.exactActiveBindings),
                leadingPreserved: ns.isPreservingSpace,
                joinsPrevious: joins))
            lastBreakFrameCount = ns.frames.count
            trailingStart = nil
            trailingPreservedState = nil
          } else if trailingStart != nil {
            trailingStart = nil
            trailingPreservedState = nil
          }
          prevTagEnd = markerRange.upperBound
          tagCursor = nextIdx
          continue
        }
        if trailingStart != nil && !(isTEI && documentContainers.contains(info.name)) {
          trailingStart = nil
          trailingPreservedState = nil
        }
        if let lastChoiceIdx = openChoices.indices.last,
          ns.frames.count == openChoices[lastChoiceIdx].frameIndex + 1,
          isTEI, !TEIMarkup.emptyElements.contains(info.name)
        {
          openChoices[lastChoiceIdx].branchCount += 1
          if !info.isSelfClosing {
            openChoices[lastChoiceIdx].insideDirectBranch = true
          }
        }
        let isOpenChoice = info.name == "choice" && isTEI && !info.isSelfClosing
        let choiceOuterBindings = isOpenChoice ? ns.exactActiveBindings : []
        let choiceFrameIndex = ns.frames.count
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
          if isOpenChoice {
            openChoices.append(
              OpenChoice(
                openStart: range.lowerBound, frameIndex: choiceFrameIndex,
                outerBindings: choiceOuterBindings,
                openedOnBreakIndex: breaks.isEmpty ? nil : breaks.count - 1))
          }
        }
        prevTagEnd = range.upperBound
        tagCursor += 1
      }
      guard foundText, !breaks.isEmpty else { return [] }
      if textContentEnd == nil {
        breaks[breaks.count - 1].trailingPreserved = trailingPreservedState ?? ns.isPreservingSpace
      }
      let endOfText = trailingStart ?? textContentEnd ?? xml.endIndex
      for choice in openChoices.reversed() {
        resolveClosedChoice(choice, end: textContentEnd ?? xml.endIndex)
      }
      return breaks.indices.map { index in
        let item = breaks[index]
        let start = item.tag.upperBound
        let range: Range<String.Index>
        if index + 1 < breaks.count {
          range = start..<breaks[index + 1].tag.lowerBound
        } else {
          range = start..<endOfText
        }
        let unclosedChoices = item.unclosedChoiceEntries
          .sorted { $0.frameIndex < $1.frameIndex }
          .map(\.resolution)
        return PageSpan(
          tag: item.tag, rawLabel: item.rawLabel, label: item.label, facsimileURL: item.facsimileURL,
          division: item.division, range: range, ancestors: item.ancestors,
          unclosedChoices: unclosedChoices,
          namespaceBindings: item.namespaceBindings, leadingPreserved: item.leadingPreserved,
          trailingPreserved: item.trailingPreserved, joinsPrevious: item.joinsPrevious,
          joinsNext: item.joinsNext)
      }
    }

    /// The image each page reads, in order (`pages(in:)`'s
    /// `facsimileURL`s), read from its page breaks alone.
    public static func pageFrames(in xml: String) -> [String] {
      pageSpans(in: xml).map(\.facsimileURL)
    }

    /// `xml` with page `index` (as `pageRanges` places it) holding `markup`
    /// in place of its own: its content between the white space at its
    /// edges replaced, or, on a page with none, set on the line after its
    /// page break. Stored formatted (`XMLFormatter.formatted`, user
    /// 2026-11-05). Nil when there is no such page.
    public static func replacingPage(_ index: Int, with markup: String, in xml: String) -> String? {
      let spans = pageSpans(in: xml)
      guard spans.indices.contains(index) else { return nil }
      let range = spans[index].range
      let markup = XMLFormatter.formatted(markup, ancestors: spans[index].ancestors)
      var out = xml
      if let trimmed = trimmedXMLRange(range, in: xml) {
        out.replaceSubrange(trimmed, with: markup)
      } else {
        let at = afterFirstXMLNewlineIndex(in: range, of: xml) ?? range.lowerBound
        out.insert(contentsOf: markup, at: at)
      }
      return out
    }

    /// The side's own page break opening a page's markup—a `<pb>` (or
    /// TEI-qualified `<tei:pb>`, including paired empty `<pb></pb>`) with no
    /// `facs`, which the explication prompt has every side open with—and the
    /// markup after it; no tag where it opens with none.
    public static func openingSideBreak(of markup: String) -> (tag: String?, rest: String) {
      openingSideBreak(of: markup, ancestors: [])
    }

    private static func openingSideBreak(
      of markup: String, ancestors: [TEIMarkup.Ancestor]
    ) -> (tag: String?, rest: String) {
      let trimmed = trimmingXMLWhitespace(markup)
      guard trimmed.utf8.first == 0x3C, !utf8HasPrefix(trimmed[...], Array("</".utf8)),
        !utf8HasPrefix(trimmed[...], Array("<!".utf8)), !utf8HasPrefix(trimmed[...], piOpenBytes)
      else { return (nil, trimmed) }
      guard let close = TEIMarkup.tagCloseIndex(in: trimmed, from: trimmed.startIndex) else { return (nil, trimmed) }
      let openEnd = trimmed.utf8.index(after: close)
      let openSlice = trimmed[trimmed.startIndex..<openEnd]
      guard let info = TEIMarkup.tagInfo(of: openSlice), !info.isClosing, info.name == "pb" else {
        return (nil, trimmed)
      }
      let attrs = TEIMarkup.attributes(in: openSlice)
      let exactOwn = TEIMarkup.NamespaceStack.exactNamespaceBindings(in: openSlice)
      guard TEIMarkup.NamespaceStack(ancestors: ancestors).isTEI(prefix: info.prefix, ownBindingList: exactOwn) else {
        return (nil, trimmed)
      }
      guard (attrs["facs"] ?? "").isEmpty else { return (nil, trimmed) }
      let markerEnd = info.isSelfClosing
        ? openEnd
        : TEIMarkup.emptyMilestoneEnd(after: openEnd, rawName: info.rawName, in: trimmed[...])
      return (String(trimmed[trimmed.startIndex..<markerEnd]), trimmingXMLWhitespace(trimmed[markerEnd...]))
    }

    /// `xml` with page `index` holding `markup`, as `replacingPage` lays it,
    /// one `<pb>` per page: the side's own page break opening `markup`
    /// (`openingSideBreak`) is the page's image break, carrying the image's
    /// `facs`, as the overture's assembly folds it (gnorium-python
    /// `own_page_break`). An opening's later sides keep their own breaks,
    /// without `facs`; `pages` reads them as marks within the image. Laying
    /// the side's break after the image's gave a single page two page
    /// beginnings at one point, and its label twice. The page's content is
    /// stored formatted (`XMLFormatter.formatted`, user 2026-11-05): one
    /// element a line where its containers hold elements only, its mixed
    /// content as written. Nil when there is no such page.
    public static func layingPage(_ index: Int, with markup: String, in xml: String) -> String? {
      layingPages([(index, markup)], in: xml)
    }

    /// `xml` with each page (`index`, as `pageRanges` places it) holding its
    /// `markup`, every one laid as `layingPage` lays one, in one pass over
    /// the document: laying a long book's pages one at a time read it whole
    /// for each (Hamlet's 81, dev 2026-10-26). Nil when a place holds no
    /// page, or is given twice.
    public static func layingPages(_ pages: [(index: Int, markup: String)], in xml: String) -> String? {
      let spans = pageSpans(in: xml)
      var out = ""
      out.reserveCapacity(xml.utf8.count)
      var cursor = xml.startIndex
      for (index, markup) in pages.sorted(by: { $0.index < $1.index }) {
        guard spans.indices.contains(index), cursor <= spans[index].tag.lowerBound else { return nil }
        let span = spans[index]
        let range = span.range
        out += xml[cursor..<span.tag.lowerBound]
        // The side's own break, where the markup opens with one, is the
        // image's break, carrying its `facs`.
        let (side, rest) = openingSideBreak(of: markup, ancestors: span.ancestors)
        if var folded = side {
          let frame = String(xml[span.tag])
          if let valueRange = TEIMarkup.attributeValueRanges(named: "facs", in: frame).last {
            let quote = Unicode.Scalar(frame.utf8[frame.utf8.index(before: valueRange.lowerBound)])
            let facsAttr = " facs=\(quote)\(frame[valueRange])\(quote)"
            if let openClose = TEIMarkup.tagCloseIndex(in: folded, from: folded.startIndex) {
              let openEnd = folded.utf8.index(after: openClose)
              var updatedOpen = TEIMarkup.strippingAttribute(
                "facs", from: String(folded[folded.startIndex..<openEnd]))
              let restPart = String(folded[openEnd...])
              var insertAt = updatedOpen.endIndex
              if updatedOpen.hasSuffix("/>") {
                insertAt = updatedOpen.index(insertAt, offsetBy: -2)
              } else if updatedOpen.hasSuffix(">") {
                insertAt = updatedOpen.index(before: insertAt)
              }
              while insertAt > updatedOpen.startIndex,
                isXMLWhitespaceByte(updatedOpen.utf8[updatedOpen.utf8.index(before: insertAt)])
              {
                insertAt = updatedOpen.index(before: insertAt)
              }
              updatedOpen.insert(contentsOf: facsAttr, at: insertAt)
              folded = updatedOpen + restPart
            }
          }
          out += folded
        } else {
          out += xml[span.tag]
        }
        // Stored formatted (`XMLFormatter.formatted`): every page a writer
        // lays in reads the same in Raw, the Diff and the Revise editor.
        let content = XMLFormatter.formatted(side == nil ? markup : rest, ancestors: span.ancestors)
        out += xml[span.tag.upperBound..<range.lowerBound]
        // Its content between the white space at its edges replaced, or, on
        // a page with none, set on the line after its page break
        // (`replacingPage`).
        if let trimmed = trimmedXMLRange(range, in: xml) {
          out += xml[range.lowerBound..<trimmed.lowerBound]
          out += content
          cursor = trimmed.upperBound
        } else {
          let at = afterFirstXMLNewlineIndex(in: range, of: xml) ?? range.lowerBound
          out += xml[range.lowerBound..<at]
          out += content
          cursor = at
        }
      }
      out += xml[cursor...]
      return out
    }

    /// `xml` with each page's content—its range (`pageRanges`) between the
    /// white space at its edges—formatted as stored TEI is
    /// (`XMLFormatter.formatted`, user 2026-11-05), every byte outside the
    /// pages as it was: the header, recorded byte for byte, the facsimile,
    /// the document's own structure. Given `since`, only the pages whose
    /// content differs, byte for byte, from the same image's page occurrence
    /// there: a writer formats what it wrote, never a page it left as it stood.
    /// A document whose breaks name no image (a calibrated frame's own TEI,
    /// `<pb n="1"/>`) is one page: its body's content.
    public static func formattingPages(in xml: String, since: String? = nil) -> String {
      if let since, since.utf8.elementsEqual(xml.utf8) { return xml }
      let spans = pageSpans(in: xml)
      guard !spans.isEmpty else {
        guard let body = TEIMarkup.elementContentWithContext(named: "body", in: xml, teiOnly: true),
          !body.isSelfClosing, body.range.lowerBound <= body.range.upperBound
        else { return xml }
        return formatting(xml, in: [(body.range, body.namespaces.ancestors)])
      }
      guard let since else {
        return formatting(xml, in: spans.map { ($0.range, $0.ancestors) })
      }
      struct ServiceOccurrence: Hashable {
        let service: String
        let occurrence: Int
      }
      var standingCounts: [String: Int] = [:]
      var standing: [ServiceOccurrence: [UInt8]] = [:]
      for span in pageSpans(in: since) {
        let service = serviceID(ofFacsimile: span.facsimileURL)
        let occurrence = standingCounts[service, default: 0]
        standingCounts[service] = occurrence + 1
        standing[ServiceOccurrence(service: service, occurrence: occurrence)] = Array(
          trimmingXMLWhitespace(since[span.range]).utf8)
      }
      var currentCounts: [String: Int] = [:]
      let changed = spans.compactMap { span -> (Range<String.Index>, [TEIMarkup.Ancestor])? in
        let service = serviceID(ofFacsimile: span.facsimileURL)
        let occurrence = currentCounts[service, default: 0]
        currentCounts[service] = occurrence + 1
        let now = Array(trimmingXMLWhitespace(xml[span.range]).utf8)
        return standing[ServiceOccurrence(service: service, occurrence: occurrence)] == now ? nil : (span.range, span.ancestors)
      }
      return formatting(xml, in: changed)
    }

    /// `xml` with the content of each range (ascending, disjoint) between
    /// the white space at its edges formatted (`XMLFormatter.formatted`).
    private static func formatting(
      _ xml: String, in ranges: [(Range<String.Index>, [TEIMarkup.Ancestor])]
    ) -> String {
      var out = ""
      var cursor = xml.startIndex
      for (range, ancestors) in ranges {
        guard cursor <= range.lowerBound,
          let trimmed = trimmedXMLRange(range, in: xml)
        else { continue }
        out += xml[cursor..<trimmed.lowerBound]
        out += XMLFormatter.formatted(String(xml[trimmed]), ancestors: ancestors)
        cursor = trimmed.upperBound
      }
      out += xml[cursor...]
      return out
    }

    /// Each image as a complete XML document, preserving front/body/back
    /// matter, containers crossing the page boundary, and ONLY the `<surface>`
    /// element(s) referenced by that page (never duplicating the entire book's
    /// facsimile across every page). The leading page break is omitted, as the
    /// quotes service's page anchors require.
    public static func pageDocuments(in xml: String) -> [(facsimileURL: String, xml: String)] {
      let index = buildPageRangeIndex(in: xml)
      guard index.hasText, !index.ranges.isEmpty else { return [] }
      var result: [(facsimileURL: String, xml: String)] = []
      result.reserveCapacity(index.ranges.count)
      for i in index.ranges.indices {
        if let doc = pageDocument(at: i, in: xml, index: index) {
          result.append((index.ranges[i].facsimileURL, doc))
        }
      }
      return result
    }

    /// The document's containers, whose bare open and close tags after a
    /// page's last content are the document's structure, not the page's.
    static let documentContainers: Set<String> = ["TEI", "text", "front", "body", "back", "group"]

    /// `markup` without the run of bare document-container tags (`</front>`,
    /// `<body>`, `</body>`, `</text>`) and their trailing comments, processing
    /// instructions, and XML whitespace at its end; empty when it held nothing else.
    public static func withoutTrailingStructure(_ markup: String) -> String {
      let tokens = TEIMarkup.tokenRanges(in: markup, includeText: true)
      guard !tokens.isEmpty else { return markup }
      var cut = markup.endIndex
      var idx = tokens.count - 1
      while idx >= 0 {
        let range = tokens[idx]
        let token = markup[range]
        if isXMLWhitespaceOnly(token) || isTriviaOrEmptyCDATA(token) {
          idx -= 1
          continue
        }
        guard let info = TEIMarkup.tagInfo(of: token), !info.isSelfClosing,
          documentContainers.contains(info.name)
        else {
          break
        }
        cut = range.lowerBound
        idx -= 1
      }
      if cut == markup.endIndex {
        return markup
      }
      return String(markup[..<cut])
    }

    /// Meaningful non-text elements whose presence indicates transcribed page
    /// content regardless of self-closing (`<gap/>`) or open/close (`<gap></gap>`) syntax.
    private static let emptyContentElements: Set<String> = [
      "gap", "graphic", "space", "figure", "formula", "g", "c",
      "damage", "unclear", "supplied", "handShift", "metamark", "media", "binaryObject", "mspace",
    ]

    /// Whether a page's markup holds anything of its own: text outside its
    /// tags, or an element beyond bare container open and close tags (a
    /// `<gap/>` or `<gap></gap>`, a `<figure>`'s graphic)—never a page, line
    /// or column break alone, nor the containers a page laid in blank is
    /// wrapped in (user, 2026-10-09). A page with none is unexplicated.
    public static func hasMarkup(_ markup: String) -> Bool {
      hasMarkup(markup, ancestors: [])
    }

    static func hasMarkup(_ markup: String, ancestors: [TEIMarkup.Ancestor]) -> Bool {
      var ns = TEIMarkup.NamespaceStack(ancestors: ancestors)
      for range in TEIMarkup.tokenRanges(in: markup, includeText: true) {
        let token = markup[range]
        if utf8HasPrefix(token, commentOpenBytes) || utf8HasPrefix(token, piOpenBytes) { continue }
        if utf8HasPrefix(token, cdataOpenBytes) {
          let utf8 = token.utf8
          let start = utf8.index(utf8.startIndex, offsetBy: cdataOpenBytes.count)
          let stop = utf8HasSuffix(token, cdataCloseBytes)
            ? utf8.index(utf8.endIndex, offsetBy: -cdataCloseBytes.count) : utf8.endIndex
          if utf8[start..<stop].contains(where: { !isXMLWhitespaceByte($0) }) { return true }
          continue
        }
        if token.utf8.first == 0x3C && token.utf8.last == 0x3E {
          if utf8HasPrefix(token, [0x3C, 0x21]) { continue }
          guard let info = TEIMarkup.tagInfo(of: token) else { return true }
          if info.isClosing {
            ns.pop(rawName: info.rawName, localName: info.name)
            continue
          }
          let parsedAttrs = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token) ? TEIMarkup.attributes(in: token) : nil
          let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)
          let uri = ns.resolve(prefix: info.prefix, ownBindings: ownBindings)
          if emptyContentElements.contains(info.name)
            && (isTEI || (info.name == "mspace" && uri == TEIMarkup.mathMLNamespace))
          {
            return true
          }
          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
          continue
        }
        if token.utf8.contains(0x26) {
          if !isXMLWhitespaceOnly(XMLFormatter.decodingEntities(String(token))) { return true }
        } else if !isXMLWhitespaceOnly(token) { return true }
      }
      return false
    }

    /// The page breaks of a body that carry a facsimile, each with where its
    /// tag stands, its label and its image. A side mark (a `<pb>` with no
    /// `facs`) is left in its page, where `lines(in:)` turns it into a line.
    static func pageBreaks(in body: String) -> [(tag: Range<String.Index>, label: String, facsimileURL: String)] {
      pageBreaks(in: body[...])
    }

    /// The same, for a stretch of a larger string, its ranges in that string.
    static func pageBreaks(
      in body: Substring, initialNamespaces: TEIMarkup.NamespaceStack = .init()
    ) -> [(tag: Range<String.Index>, label: String, facsimileURL: String)] {
      var ns = initialNamespaces
      var breaks: [(tag: Range<String.Index>, label: String, facsimileURL: String)] = []
      let tags = TEIMarkup.tagRanges(in: body)
      var tagCursor = 0
      while tagCursor < tags.count {
        let range = tags[tagCursor]
        let token = body[range]
        guard let info = TEIMarkup.tagInfo(of: token) else {
          tagCursor += 1
          continue
        }
        if info.isClosing {
          ns.pop(rawName: info.rawName, localName: info.name)
          tagCursor += 1
          continue
        }
        if ns.frames.count >= TEIMarkup.maxNestingDepth {
          return []
        }
        let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
        let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
        let parsedAttrs = hasXML ? TEIMarkup.attributes(in: token) : nil
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
        if info.name == "pb" && isTEI {
          let attrs = parsedAttrs ?? TEIMarkup.attributes(in: token)
          let facs = attrs["facs"] ?? ""
          let (markerRange, nextIdx) = completePBMarker(
            tagRanges: tags, at: tagCursor, openInfo: info, in: body)
          if !facs.isEmpty {
            breaks.append((markerRange, expandedLeafLabel(attrs["n"] ?? ""), facs))
          }
          tagCursor = nextIdx
          continue
        }
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
        tagCursor += 1
      }
      return breaks
    }

    /// One page's markup as the lines a reader sees; with `highlights`
    /// (counted in the page's projection, `TEIProjection`), each run says
    /// which it falls in; with `marksWords`, which word it is of, as an
    /// anchor counts the page's words (`words(of:)`). `zones` are the
    /// document's (`TEIPage.zones`); nil reads the markup's own facsimile.
    /// Returns no lines for invalid or excessive `<space>` quantities:
    /// at most 4,096 characters or 128 lines per element, and 65,536
    /// characters or 1,024 lines over the reading, or nesting exceeding
    /// `maxNestingDepth`. Source markup is unchanged.
    public static func lines(
      in markup: String, highlights: [TEIHighlight] = [], marksWords: Bool = false, zones: [String: TEIZone]? = nil,
      renditions: [String: String] = [:], textBlock: TEITextBlock? = nil, documentLanguage: String? = nil
    ) -> [TEILine] {
      lines(
        in: markup, ancestors: [], highlights: highlights, marksWords: marksWords, zones: zones,
        renditions: renditions, textBlock: textBlock, documentLanguage: documentLanguage)
    }

    static func lines(
      in markup: String, ancestors: [TEIMarkup.Ancestor],
      unclosedChoices: [TEIMarkup.ChoiceResolution] = [],
      joinsPrevious: Bool = false, joinsNext: Bool = false,
      highlights: [TEIHighlight] = [],
      marksWords: Bool = false, zones: [String: TEIZone]? = nil,
      renditions: [String: String] = [:],
      exactRenditions: [[UInt8]: (id: String, tokens: String)] = [:],
      textBlock: TEITextBlock? = nil, documentLanguage: String? = nil
    ) -> [TEILine] {
      let facsimile = zones == nil ? TEIFacsimile.blocks(in: markup) : ""
      let zones = zones ?? TEIFacsimile.zones(in: facsimile)
      let textBlock = textBlock ?? (facsimile.isEmpty ? nil : TEIFacsimile.textBlocks(in: facsimile).first)
      let root = TEIMarkup.document(
        TEIProjection.normalized(markup), ancestors: ancestors, unclosedChoices: unclosedChoices)
      // Check all expansions together before constructing any rendered
      // spaces or lines, including expansions in nested tables and figures.
      guard spacesAreBounded(in: root) else { return [] }
      var exactSettings = exactRenditions
      if exactSettings.isEmpty && !renditions.isEmpty {
        exactSettings.reserveCapacity(renditions.count)
        for (id, tokens) in renditions {
          exactSettings[Array(id.utf8)] = (id, tokens)
        }
      }
      for (key, entry) in TEIRendition.exactDeclarations(in: root) {
        exactSettings[key] = entry
      }
      var settings = renditions
      for entry in exactSettings.values {
        settings[entry.id] = entry.tokens
      }
      let rootLanguage = (documentLanguage ?? Self.language(in: markup) ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !highlights.isEmpty || marksWords else {
        return dropped(
          rendering(
            from: root, zones: zones, inheritedLanguage: rootLanguage, rootLanguage: rootLanguage,
            renditions: settings, exactRenditions: exactSettings, textBlock: textBlock,
            initialBreakInWord: joinsPrevious))
      }
      let projection = TEIProjection(root)
      let highlightMap = HighlightMap(highlights)
      let units = projection.analyze(joinsPrevious: joinsPrevious, joinsNext: joinsNext).units
      return dropped(
        rendering(
          from: root, highlights: highlightMap, words: marksWords ? Words(units, root: root) : nil,
          zones: zones, inheritedLanguage: rootLanguage, rootLanguage: rootLanguage,
          renditions: settings, exactRenditions: exactSettings, textBlock: textBlock,
          initialBreakInWord: joinsPrevious))
    }

    /// Maximum element nesting depth accepted by the preflight validator.
    /// Keeps traversal iterative and guards downstream passes from stack
    /// exhaustion on adversarial nesting.
    static let maxNestingDepth = TEIMarkup.maxNestingDepth

    /// Expansion limits apply to the complete reading, not separately to
    /// table cells. Oversized or invalid quantities (or excessive nesting
    /// depth) reject the reading; the source markup remains available
    /// unchanged on its page. Uses an explicit heap stack rather than recursion.
    private static func spacesAreBounded(in root: TEIMarkup.Element) -> Bool {
      guard !root.exceededNestingLimit else { return false }
      var charactersLeft = 65_536.0
      var linesLeft = 1_024.0
      var stack: [(element: TEIMarkup.Element, depth: Int)] = [(root, 0)]
      while let (element, depth) = stack.popLast() {
        if element.exceededNestingLimit || depth > maxNestingDepth { return false }
        if element.isTEI && element.name == "space" {
          let source = element.attribute("quantity")
          // A decimal, whichever way it runs: positive, but for a vertical
          // length, which may be negative (lines set closer than their
          // leading: a tuned "no gap" a hair below zero, user 2026-10-28),
          // never a reading rejected for it.
          let measure = spaceMeasure(of: element)
          var negativeAllowed = false
          if case .length(_, true) = measure { negativeAllowed = true }
          guard let quantity = source.isEmpty ? 1 : Double(source), quantity.isFinite,
            quantity > 0 || (negativeAllowed && quantity < 0)
          else {
            return false
          }
          switch measure {
          case .lines:
            guard quantity <= 128, quantity <= linesLeft else { return false }
            linesLeft -= quantity.rounded(.up)
          case .characters:
            guard quantity <= 4_096, quantity <= charactersLeft else { return false }
            charactersLeft -= quantity.rounded(.up)
          case .length(let unit, let vertical):
            // A CSS length's bound (gnorium-python's validator holds it
            // the same); a vertical one is a line of the page.
            guard abs(quantity) <= TEIRendition.lengthBound(unit: unit), !vertical || linesLeft >= 1 else {
              return false
            }
            if vertical { linesLeft -= 1 }
          }
        }
        let nextDepth = depth + 1
        for case .element(let child) in element.children.reversed() {
          stack.append((child, nextDepth))
        }
      }
      return true
    }

    /// What a `<space/>` measures: whole lines (`unit="lines"`, or a
    /// vertical one that names no unit), characters' widths
    /// (`unit="chars"`, or a horizontal one that names none), or a length
    /// in its own unit, either way.
    enum SpaceMeasure: Equatable {
      case lines, characters
      case length(unit: String, vertical: Bool)
    }

    static func spaceMeasure(of element: TEIMarkup.Element) -> SpaceMeasure {
      let unit = element.attribute("unit")
      let vertical = unit == "lines" || element.attribute("dim") == "vertical"
      switch unit {
      case "", "lines": return vertical ? .lines : .characters
      case "chars", "char": return vertical ? .length(unit: unit, vertical: true) : .characters
      default: return .length(unit: unit, vertical: vertical)
      }
    }

    /// Whether `element` is copy evidence—an owner's or library's mark
    /// (`<note type="provenance">`) or a copy's own binding lettering
    /// (`<note type="binding" subtype="copy">`)—which stands on the
    /// copy's scan (`elementZones(of:)`) and opens its gloss there. The
    /// lettering is set in the reading pane too, in its ink (user,
    /// 2026-10-30): the binder made it, as the printer made the text; an
    /// owner's mark sits on the page and never is (`isOwnersMark`).
    static func isCopyEvidence(_ element: TEIMarkup.Element) -> Bool {
      guard element.isTEI, element.name == "note" else { return false }
      let type = element.attribute("type")
      return type == "provenance" || (type == "binding" && element.attribute("subtype") == "copy")
    }

    /// Whether `element` is a mark an owner or a library added to the copy
    /// (`<note type="provenance">`): a stamp, a bookplate, a call number,
    /// shown on the scan with its gloss and never set in the reading pane.
    static func isOwnersMark(_ element: TEIMarkup.Element) -> Bool {
      element.isTEI && element.name == "note" && element.attribute("type") == "provenance"
    }

    /// Non-word glossable elements eligible for direct `@facs` element-zone
    /// targeting (excluding structural breaks and lexical tokens).
    private static let anchoredGlossableElements: Set<String> = [
      "note", "fw", "signed", "gap", "date", "num", "measure", "stamp", "seal", "add", "del",
    ]

    private static func isElementZoneCandidate(_ element: TEIMarkup.Element) -> Bool {
      guard element.isTEI else { return false }
      if isCopyEvidence(element) || element.name == "figure" { return true }
      return anchoredGlossableElements.contains(element.name) && !element.attribute("facs").isEmpty
    }

    /// Each physically anchored glossable element on `page` (copy evidence,
    /// `<figure>` with `@facs` or descendant `<graphic>`/`<zone>` `@facs`, and
    /// directly `@facs`-anchored non-word glossable elements) with its
    /// document-order index in `elements(of:)` and its independent normalized
    /// `[0, 1]` surface polygons (never unioned across disjoint zones).
    public static func elementZones(of page: TEIPage) -> [TEIElementZone] {
      page.structure.elementZones.value { readElementZones(of: page) }
    }

    private static func zonePointers(of element: TEIMarkup.Element) -> [String] {
      let own = element.zonePointers
      guard own.isEmpty, element.isTEI, element.name == "figure" else { return own }
      return elements(of: element).flatMap { child -> [String] in
        guard child.element.isTEI, child.element.name == "graphic" || child.element.name == "zone" else {
          return []
        }
        return child.element.zonePointers
      }
    }

    private static func readElementZones(of page: TEIPage) -> [TEIElementZone] {
      let root = page.parsedRoot()
      guard !root.exceededNestingLimit else { return [] }
      let all = elements(of: root)
      guard all.contains(where: { isElementZoneCandidate($0.element) }) else { return [] }
      var precedingLB: [ObjectIdentifier: TEIMarkup.Element] = [:]
      if all.contains(where: { isCopyEvidence($0.element) }) {
        var pending: [(element: TEIMarkup.Element, depth: Int)] = [(root, 0)]
        while let (parent, depth) = pending.popLast() {
          guard !parent.exceededNestingLimit, depth <= maxNestingDepth else { continue }
          let children = parent.elements
          for index in children.indices {
            if index > 0, children[index - 1].isTEI, children[index - 1].name == "lb" {
              precedingLB[ObjectIdentifier(children[index])] = children[index - 1]
            }
            pending.append((children[index], depth + 1))
          }
        }
      }
      var layoutByID: [String: [Double]] = [:]
      for zone in TEIFacsimile.layout(of: page)
      where !zone.id.isEmpty && zone.fractions.count >= 6 && zone.fractions.count % 2 == 0
        && zone.fractions.allSatisfy(\.isFinite)
      {
        let xs = stride(from: 0, to: zone.fractions.count, by: 2).map { zone.fractions[$0] }
        let ys = stride(from: 1, to: zone.fractions.count, by: 2).map { zone.fractions[$0] }
        if let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(),
          maxX > minX, maxY > minY, layoutByID[zone.id] == nil
        {
          layoutByID[zone.id] = zone.fractions
        }
      }
      func resolvePolygon(_ id: String) -> [Double]? {
        if let polygon = layoutByID[id] { return polygon }
        return page.zones[id]?.normalizedPolygon
      }
      return all.enumerated().compactMap { index, entry -> TEIElementZone? in
        let element = entry.element
        guard isElementZoneCandidate(element) else { return nil }
        let ids: [String]
        if isCopyEvidence(element) {
          let own = element.zonePointers
          // Without its own, its descendants' (`elements(of:)` holds them
          // alone, never the element itself), else the line it begins on.
          let descendants =
            own.isEmpty ? elements(of: element).flatMap { $0.element.zonePointers } : []
          ids = !own.isEmpty
            ? own
            : !descendants.isEmpty
              ? descendants : precedingLB[ObjectIdentifier(element)].map { $0.zonePointers } ?? []
        } else {
          ids = zonePointers(of: element)
        }
        var seen: Set<String> = []
        var polygons: [[Double]] = []
        for id in ids where seen.insert(id).inserted {
          if let polygon = resolvePolygon(id) {
            polygons.append(polygon)
          }
        }
        guard !polygons.isEmpty else { return nil }
        return TEIElementZone(element: index, polygons: polygons)
      }
    }

    /// A page's words by where they are in its projection: which word a
    /// point of the text is of.
    struct Words {
      let places: [TEIWordPlace]
      /// Each word's parts, by the word's index in `places`.
      let ranges: [[Range<Int>]]
      /// Flat sorted intervals for O(log W) binary-search lookup when parts are disjoint.
      let flatIntervals: [(range: Range<Int>, placeIndex: Int)]
      let isDisjoint: Bool
      /// Each element of the page by its place in document order
      /// (`TEIRenderer.elements(of:)`): what a line or a run that is no word
      /// is opened by.
      let elements: [ObjectIdentifier: Int]

      init(_ units: [TEIProjection.Unit], root: TEIMarkup.Element) {
        places = units.map { .init(line: $0.line, word: $0.number) }
        ranges = units.map(\.ranges)
        var intervals: [(range: Range<Int>, placeIndex: Int)] = []
        intervals.reserveCapacity(units.count)
        for (placeIndex, parts) in ranges.enumerated() {
          for part in parts where !part.isEmpty {
            intervals.append((part, placeIndex))
          }
        }
        intervals.sort {
          $0.range.lowerBound == $1.range.lowerBound
            ? $0.placeIndex < $1.placeIndex
            : $0.range.lowerBound < $1.range.lowerBound
        }
        var disjoint = true
        if intervals.count > 1 {
          for i in 1..<intervals.count {
            if intervals[i].range.lowerBound < intervals[i - 1].range.upperBound {
              disjoint = false
              break
            }
          }
        }
        self.flatIntervals = intervals
        self.isDisjoint = disjoint
        var elements: [ObjectIdentifier: Int] = [:]
        for (index, element) in TEIRenderer.elements(of: root).enumerated() {
          elements[ObjectIdentifier(element.element)] = index
        }
        self.elements = elements
      }

      /// An element's place in document order.
      func index(of element: TEIMarkup.Element) -> Int? { elements[ObjectIdentifier(element)] }

      private func candidateIndex(for offset: Int) -> Int? {
        guard !flatIntervals.isEmpty else { return nil }
        var low = 0
        var high = flatIntervals.count
        while low < high {
          let mid = low + (high - low) / 2
          if flatIntervals[mid].range.lowerBound <= offset {
            low = mid + 1
          } else {
            high = mid
          }
        }
        return low > 0 ? low - 1 : nil
      }

      /// The word a counted point is of.
      func at(_ offset: Int) -> TEIWordPlace? {
        if isDisjoint {
          guard let i = candidateIndex(for: offset), flatIntervals[i].range.contains(offset) else { return nil }
          return places[flatIntervals[i].placeIndex]
        }
        guard let index = ranges.firstIndex(where: { $0.contains { $0.contains(offset) } }) else { return nil }
        return places[index]
      }

      /// The word a text the projection leaves out stands inside (what an
      /// editor supplies in a word), not one it only borders.
      func inside(_ offset: Int) -> TEIWordPlace? {
        if isDisjoint {
          guard let i = candidateIndex(for: offset) else { return nil }
          let range = flatIntervals[i].range
          guard range.lowerBound < offset && offset < range.upperBound else { return nil }
          return places[flatIntervals[i].placeIndex]
        }
        guard
          let index = ranges.firstIndex(where: { parts in
            parts.contains { $0.lowerBound < offset && offset < $0.upperBound }
          })
        else { return nil }
        return places[index]
      }
    }

    /// Precomputed sorted disjoint highlight spans built via an `O(H log H)`
    /// endpoint sweep preserving `.title` precedence over `.sentence`.
    /// Maintains both half-open point membership (`spans`) and strict-interior
    /// membership (`interiorSpans`, using `(lowerBound + 1)..<upperBound` so
    /// uncounted elements such as `<supplied>` bordering adjacent highlights
    /// preserve exact strict-containment semantics).
    struct HighlightMap: Sendable {
      let spans: [(range: Range<Int>, kind: TEIHighlight.Kind)]
      let interiorSpans: [(range: Range<Int>, kind: TEIHighlight.Kind)]

      static let empty = HighlightMap([])

      var isEmpty: Bool { spans.isEmpty }

      init(_ highlights: [TEIHighlight]) {
        guard !highlights.isEmpty else {
          self.spans = []
          self.interiorSpans = []
          return
        }
        self.spans = Self.sweep(highlights.compactMap { h in
          h.range.isEmpty ? nil : (h.range, h.kind)
        })
        self.interiorSpans = Self.sweep(highlights.compactMap { h in
          let innerStart = h.range.lowerBound < Int.max ? h.range.lowerBound + 1 : h.range.lowerBound
          return innerStart < h.range.upperBound ? (innerStart..<h.range.upperBound, h.kind) : nil
        })
      }

      private static func sweep(
        _ raw: [(range: Range<Int>, kind: TEIHighlight.Kind)]
      ) -> [(range: Range<Int>, kind: TEIHighlight.Kind)] {
        guard !raw.isEmpty else { return [] }
        struct Event {
          let offset: Int
          let delta: Int
          let isTitle: Bool
        }
        var events: [Event] = []
        events.reserveCapacity(raw.count * 2)
        for item in raw {
          let isTitle = item.kind == .title
          events.append(Event(offset: item.range.lowerBound, delta: 1, isTitle: isTitle))
          events.append(Event(offset: item.range.upperBound, delta: -1, isTitle: isTitle))
        }
        events.sort { $0.offset < $1.offset }

        var out: [(range: Range<Int>, kind: TEIHighlight.Kind)] = []
        out.reserveCapacity(raw.count)
        var titleCount = 0
        var sentenceCount = 0
        var i = 0
        var prevX = events[0].offset
        while i < events.count {
          let x = events[i].offset
          if x > prevX, (titleCount > 0 || sentenceCount > 0) {
            let activeKind: TEIHighlight.Kind = titleCount > 0 ? .title : .sentence
            if let last = out.last, last.range.upperBound == prevX, last.kind == activeKind {
              out[out.count - 1].range = last.range.lowerBound..<x
            } else {
              out.append((prevX..<x, activeKind))
            }
          }
          while i < events.count && events[i].offset == x {
            if events[i].isTitle {
              titleCount += events[i].delta
            } else {
              sentenceCount += events[i].delta
            }
            i += 1
          }
          prevX = x
        }
        return out
      }

      /// Index of the first span in `list` with `range.upperBound > offset`.
      static func firstIndex(in list: [(range: Range<Int>, kind: TEIHighlight.Kind)], after offset: Int) -> Int {
        var lo = 0
        var hi = list.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if list[mid].range.upperBound <= offset {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        return lo
      }

      func at(_ offset: Int) -> TEIHighlight.Kind? {
        guard !spans.isEmpty else { return nil }
        let idx = Self.firstIndex(in: spans, after: offset)
        guard idx < spans.count, spans[idx].range.lowerBound <= offset else { return nil }
        return spans[idx].kind
      }

      func inside(_ offset: Int) -> TEIHighlight.Kind? {
        guard !interiorSpans.isEmpty else { return nil }
        let idx = Self.firstIndex(in: interiorSpans, after: offset)
        guard idx < interiorSpans.count, interiorSpans[idx].range.lowerBound <= offset else { return nil }
        return interiorSpans[idx].kind
      }
    }

    /// Exposes the swept disjoint highlight spans for direct verification tests.
    static func highlightSpans(for highlights: [TEIHighlight]) -> [(range: Range<Int>, kind: TEIHighlight.Kind)] {
      HighlightMap(highlights).spans
    }

    /// A text node cut where a highlight or a word begins or ends, resolved via
    /// sorted disjoint intervals in `O(log H + log W + len)` instead of per-scalar
    /// highlight filtering. A text the projection leaves out (what an editor
    /// supplies) takes the highlight and the word it stands inside, not one it
    /// only borders.
    private static func pieces(
      of text: String, at position: TEIProjection.Position?, in highlights: HighlightMap, words: Words? = nil
    ) -> [(text: String, highlight: TEIHighlight.Kind?, word: TEIWordPlace?)] {
      guard let position, !highlights.isEmpty || words != nil else { return [(text, nil, nil)] }
      guard position.counted else {
        return [(text, highlights.inside(position.start), words?.inside(position.start))]
      }
      let scalars = text.unicodeScalars
      let scalarCount = scalars.count
      guard scalarCount > 0 else { return [] }
      let start = position.start
      let end = start + scalarCount
      let hSpans = highlights.spans

      if let words, !words.isDisjoint {
        var hIdx = HighlightMap.firstIndex(in: hSpans, after: start)
        var out: [(text: String, highlight: TEIHighlight.Kind?, word: TEIWordPlace?)] = []
        var pendingStart = scalars.startIndex
        var pendingKind: TEIHighlight.Kind? = nil
        var pendingWord: TEIWordPlace? = nil
        var hasPending = false
        var scalarIndex = scalars.startIndex
        var pos = start
        while scalarIndex < scalars.endIndex {
          while hIdx < hSpans.count && hSpans[hIdx].range.upperBound <= pos { hIdx += 1 }
          let kind = (hIdx < hSpans.count && hSpans[hIdx].range.lowerBound <= pos) ? hSpans[hIdx].kind : nil
          let word = words.at(pos)
          if hasPending, kind != pendingKind || word != pendingWord {
            out.append((String(scalars[pendingStart..<scalarIndex]), pendingKind, pendingWord))
            pendingStart = scalarIndex
          }
          pendingKind = kind
          pendingWord = word
          hasPending = true
          scalarIndex = scalars.index(after: scalarIndex)
          pos += 1
        }
        if hasPending {
          out.append((String(scalars[pendingStart..<scalars.endIndex]), pendingKind, pendingWord))
        }
        return out
      }

      var hIdx = HighlightMap.firstIndex(in: hSpans, after: start)
      let wIntervals = words?.flatIntervals ?? []
      var wIdx: Int
      if wIntervals.isEmpty {
        wIdx = 0
      } else {
        var lo = 0
        var hi = wIntervals.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if wIntervals[mid].range.upperBound <= start { lo = mid + 1 } else { hi = mid }
        }
        wIdx = lo
      }

      // Fast path: uniform highlight and uniform word across the whole text node.
      let hCrosses =
        hIdx < hSpans.count
        && ((hSpans[hIdx].range.lowerBound > start && hSpans[hIdx].range.lowerBound < end)
          || (hSpans[hIdx].range.lowerBound <= start && hSpans[hIdx].range.upperBound < end))
      let wCrosses =
        wIdx < wIntervals.count
        && ((wIntervals[wIdx].range.lowerBound > start && wIntervals[wIdx].range.lowerBound < end)
          || (wIntervals[wIdx].range.lowerBound <= start && wIntervals[wIdx].range.upperBound < end))
      if !hCrosses && !wCrosses {
        let kind = (hIdx < hSpans.count && hSpans[hIdx].range.lowerBound <= start) ? hSpans[hIdx].kind : nil
        let word: TEIWordPlace? =
          (wIdx < wIntervals.count && wIntervals[wIdx].range.lowerBound <= start)
          ? words?.places[wIntervals[wIdx].placeIndex] : nil
        return [(text, kind, word)]
      }

      var out: [(text: String, highlight: TEIHighlight.Kind?, word: TEIWordPlace?)] = []
      var curOffset = start
      var scalarCursor = scalars.startIndex
      var pendingStart = scalars.startIndex
      var pendingKind: TEIHighlight.Kind? = nil
      var pendingWord: TEIWordPlace? = nil
      var hasPending = false

      while curOffset < end {
        while hIdx < hSpans.count && hSpans[hIdx].range.upperBound <= curOffset { hIdx += 1 }
        while wIdx < wIntervals.count && wIntervals[wIdx].range.upperBound <= curOffset { wIdx += 1 }

        let kind: TEIHighlight.Kind?
        let hNext: Int
        if hIdx < hSpans.count {
          let r = hSpans[hIdx].range
          if r.lowerBound <= curOffset {
            kind = hSpans[hIdx].kind
            hNext = r.upperBound
          } else {
            kind = nil
            hNext = r.lowerBound
          }
        } else {
          kind = nil
          hNext = end
        }

        let word: TEIWordPlace?
        let wNext: Int
        if wIdx < wIntervals.count {
          let r = wIntervals[wIdx].range
          if r.lowerBound <= curOffset {
            word = words?.places[wIntervals[wIdx].placeIndex]
            wNext = r.upperBound
          } else {
            word = nil
            wNext = r.lowerBound
          }
        } else {
          word = nil
          wNext = end
        }

        let segEnd = min(end, min(hNext, wNext))
        let step = segEnd - curOffset
        if hasPending, kind != pendingKind || word != pendingWord {
          out.append((String(scalars[pendingStart..<scalarCursor]), pendingKind, pendingWord))
          pendingStart = scalarCursor
        }
        pendingKind = kind
        pendingWord = word
        hasPending = true
        scalarCursor = scalars.index(scalarCursor, offsetBy: step)
        curOffset = segEnd
      }
      if hasPending {
        out.append((String(scalars[pendingStart..<scalars.endIndex]), pendingKind, pendingWord))
      }
      return out
    }

    private static func rendering(
      from owner: TEIMarkup.Element, highlights: HighlightMap = .empty, words: Words? = nil,
      zones: [String: TEIZone] = [:], inheritedPreservation: Bool = false,
      inheritedLanguage: String = "", rootLanguage: String = "",
      renditions: [String: String] = [:],
      exactRenditions: [[UInt8]: (id: String, tokens: String)] = [:],
      textBlock: TEITextBlock? = nil, initialRend: String = "",
      initialBreakInWord: Bool = false, nestingDepth: Int = 0
    ) -> [TEILine] {
      guard !owner.exceededNestingLimit, nestingDepth <= maxNestingDepth else { return [] }
      /// The zone an element names by `facs="#…"`.
      func zone(of element: TEIMarkup.Element) -> TEIZone? {
        // A rendered crop represents one zone. Keep disjoint polygons separate.
        let ids = zonePointers(of: element)
        guard let id = ids.first, ids.dropFirst().allSatisfy({ $0 == id }) else { return nil }
        return zones[id]
      }
      // Whether its lines are measured: a line break in it names its zone
      // on the scan (`<lb facs="#z-…"/>`), and each line is set where the
      // scan has it. Then a speech, a speaker, a stage direction, a verse
      // line, a stanza or a head names what its words are and never where
      // they stand (`measuredWrappers`).
      func hasMeasuredLines() -> Bool {
        guard !zones.isEmpty else { return false }
        var pending: [(element: TEIMarkup.Element, depth: Int)] = [(owner, 0)]
        while let (element, depth) = pending.popLast() {
          guard !element.exceededNestingLimit, depth <= maxNestingDepth else { continue }
          if element.isTEI && element.name == "lb", zone(of: element) != nil { return true }
          for case .element(let child) in element.children { pending.append((child, depth + 1)) }
        }
        return false
      }
      let measured = hasMeasuredLines()
      let pageDirection = Self.pageLayoutDirection(documentLanguage: rootLanguage, renditions: renditions)

      func preserves(_ element: TEIMarkup.Element, inheriting inherited: Bool) -> Bool {
        switch element.attribute("xml:space") {
        case "preserve": return true
        case "default": return false
        default: return inherited
        }
      }
      func effectiveLanguage(of element: TEIMarkup.Element, inheriting inherited: String) -> String {
        guard let raw = element.attributes["xml:lang"] else { return inherited }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? rootLanguage : trimmed
      }
      var lines: [TEILine] = []
      var runs: [TEILine.Run] = []
      var currentKind: TEILine.Kind = .text
      var currentRend = ""
      // Whether the next line opens a block: true until a line is set, and
      // again at every block's edge; an `<lb/>` leaves it false.
      var blockPending = true
      // Whether the next line opens a paragraph's space: at a paragraph's
      // or a stanza's start and after its end.
      var paragraphPending = false
      // The stack of enclosing boxes the lines set now stand in (`TEILine.boxFrames`).
      var nextBoxID = 0
      var boxStack: [TEILine.BoxFrame] = []
      func pushBox(_ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        nextBoxID += 1
        boxStack.append(.init(id: nextBoxID, rend: token))
        return true
      }
      var nextColumnGroupID = 0
      var columnStack: [TEILine.ColumnFrame] = []
      // Whether a line break (`<lb/>`, `<cb/>`, `<pb/>`) came since the last
      // line was set, and whether it fell inside a word.
      var lineBroken = true
      var breakInWord = false
      // Word-join continuation from an image-level `<pb facs="..." break="no"/>`
      // opening this page; preserved past non-synthetic running furniture and
      // any leading line-start `<lb/>` until the first continued line flushes.
      var pendingPageJoin = initialBreakInWord
      // Whether the next line flushed inside its block starts a deliberate
      // structural unit (e.g. a verse `<l>` or `<stage>` on a measured page)
      // that keeps its line break in Reflow (`TEILine.breaksReflow`).
      var breakReflow = false
      var reflowBreakOnNextLB = false
      // The zone the last line break named (`TEILine.zone`), until a line takes it.
      var breakZone: TEIZone?
      // The part the next block's lines stand in when a `<cb/>` broke the
      // block before it: `F`, the block run on from the column before.
      var columnPart = ""
      // The part the lines of the block set now stand in, so far.
      var blockPart = ""

      /// A block's margin after it, at the last block of those it holds
      /// (set from line `entry` on): its children's lines took none of it.
      func close(from entry: Int, _ setting: String) {
        guard let last = lines.indices.last(where: { $0 >= entry && lines[$0].opensBlock }),
          lines[last].rend != setting
        else { return }
        lines[last].rend = TEIRendition.closing(lines[last].rend, within: setting)
      }
      // The blocks a measured wrapper set that close once the line they
      // ended in is set: its end breaks no line (`measuredWrappers`). Set,
      // they close where the next printed line begins (`closingAtBreak`):
      // a part of that line set after them (`<seg facs>`, `sharesLine`)
      // is still that line, and opens no block (dev, 2026-11-10: Hamlet Q1
      // p. 6's "exit Ghoſt.", after its speech's "2. Tis heere.", was set a
      // line low and every line after it).
      var closingAfterLine: [(entry: Int, setting: String)] = []
      var closingAtBreak: [(entry: Int, setting: String)] = []
      func closeAtBreak() {
        guard !closingAtBreak.isEmpty else { return }
        for block in closingAtBreak { close(from: block.entry, block.setting) }
        closingAtBreak = []
        blockPending = true
      }
      // Whether the line being set has taken its setting (`begin`).
      var lineBegun = false

      func hasVisibleContent(_ candidate: [TEILine.Run]) -> Bool {
        candidate.contains { run in
          if !run.text.isEmpty { return true }
          if case .math(let math) = run.kind { return !math.content.isEmpty }
          return false
        }
      }

      func flush() {
        runs = TEIRenderer.spaced(runs)
        let text = runs.map(\.text).joined()
        if !text.isEmpty || hasVisibleContent(runs) {
          if lineBroken { closeAtBreak() }
          let isSyntheticForme = stack.contains {
            $0.owner.isSynthetic && $0.owner.isTEI && $0.owner.name == "fw"
          }
          let isNonSyntheticForme: Bool
          if case .forme = currentKind, !isSyntheticForme {
            isNonSyntheticForme = true
          } else {
            isNonSyntheticForme = false
          }
          let effectiveJoinsPrevious: Bool
          if breakInWord {
            effectiveJoinsPrevious = true
          } else if pendingPageJoin && !isNonSyntheticForme {
            effectiveJoinsPrevious = true
            pendingPageJoin = false
          } else {
            effectiveJoinsPrevious = false
          }
          if !isNonSyntheticForme {
            pendingPageJoin = false
          }
          var line = TEILine(
            kind: currentKind, text: text, rend: currentRend, runs: runs, opensBlock: blockPending,
            opensParagraph: paragraphPending, sharesLine: !lineBroken, joinsPrevious: effectiveJoinsPrevious)
          line.boxFrames = boxStack
          line.columnPath = columnStack
          if blockPending {
            blockPart = columnPart
            columnPart = ""
          }
          line.part = blockPart
          line.zone = breakZone
          line.breaksReflow = breakReflow && !blockPending && lineBroken && !effectiveJoinsPrevious
          breakZone = nil
          lines.append(line)
          blockPending = false
          paragraphPending = false
          lineBroken = false
          breakInWord = false
          breakReflow = false
          closingAtBreak += closingAfterLine
          closingAfterLine = []
        }
        runs = []
        lineBegun = false
      }

      /// Whether the line being set holds anything yet: white space alone
      /// between elements, markup laid out over lines, is none.
      func holdsText() -> Bool {
        hasVisibleContent(TEIRenderer.spaced(runs))
      }
      /// Whether an element's first content breaks the line: a line break,
      /// or a vertical space, which stands between lines.
      func opensWithBreak(_ element: TEIMarkup.Element) -> Bool {
        var first = element
        var steps = 0
        outer: while steps <= maxNestingDepth {
          steps += 1
          for node in first.children {
            switch node {
            case .text(let text):
              if text.contains(where: { !$0.isWhitespace }) { return false }
            case .element(let child):
              if child.isTEI {
                switch child.name {
                case "lb": return true
                case "space":
                  switch TEIRenderer.spaceMeasure(of: child) {
                  case .lines, .length(_, vertical: true): return true
                  case .characters, .length(_, vertical: false): return false
                  }
                default:
                  break
                }
              }
              first = child
              continue outer
            }
          }
          return false
        }
        return false
      }
      /// Whether an element's words begin a line: nothing set on the line
      /// before them, or a line break first in it.
      func beginsLine(_ element: TEIMarkup.Element) -> Bool {
        !holdsText() || opensWithBreak(element)
      }
      /// Whether the enclosing block (entered at `opened`) has already emitted
      /// an inked line, ignoring spaces, marks, and marginal notes.
      func hasOpenedBlock(since opened: Int) -> Bool {
        opened < lines.count
          && lines[opened...].contains { line in
            switch line.kind {
            case .space, .mark: return false
            case .note(let place) where place.hasPrefix("margin"): return false
            default: return true
            }
          }
      }
      /// The line's kind and setting, where it begins: a line is set as the
      /// setting it begins in, never one an element begun within it has
      /// (user, 2026-11-10: only a line break places a line). When an already-
      /// opened block reopens `blockPending` after a mid-block `<space
      /// dim="vertical"/>`, `<cb/>`, or `<figure>`, first-line-only properties
      /// (`margin-block-start`, `margin-top`, `text-indent`) are stripped so
      /// `#gap-k` / `#indent-k` are never applied a second time to later lines.
      func begin(_ kind: TEILine.Kind, _ rend: String) {
        guard !lineBegun else { return }
        currentKind = kind
        let opened = stack.last?.opened ?? 0
        currentRend = blockPending && hasOpenedBlock(since: opened) ? TEIRendition.laterLine(rend) : rend
        lineBegun = true
      }

      func append(_ line: TEILine) {
        closeAtBreak()
        var line = line
        line.opensParagraph = paragraphPending
        line.boxFrames = boxStack
        line.columnPath = columnStack
        paragraphPending = false
        lines.append(line)
        blockPending = true
        lineBroken = true
        breakInWord = false
        pendingPageJoin = false
        breakReflow = false
        reflowBreakOnNextLB = false
      }

      /// A bordered block's box (`TEILine.box`): its own setting
      /// (`TEIRendition.box(of:)`) and its ink, which its rule is drawn in.
      func boxRend(_ setting: String) -> String {
        let ink = setting.split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix("color(") }
        return ([TEIRendition.box(of: setting)] + ink.map(String.init)).filter { !$0.isEmpty }.joined(separator: " ")
      }

      func setting(of element: TEIMarkup.Element) -> String {
        let attributes = element.attributes
        guard attributes["rendition"] != nil || attributes["rend"] != nil || attributes["style"] != nil else {
          return ""
        }
        let referenced = element.attribute("rendition").split(whereSeparator: \.isWhitespace)
          .compactMap { pointer -> String? in
            let id = String(pointer.dropFirst())
            if !exactRenditions.isEmpty {
              return exactRenditions[Array(id.utf8)]?.tokens
            }
            return renditions[id]
          }.joined(separator: " ")
        let raw = element.attribute("rend").split(whereSeparator: \.isWhitespace)
          .filter { !$0.lowercased().hasPrefix("css:") }.joined(separator: " ")
        return [raw, referenced, TEIRendition.tokens(element.attribute("style"))]
          .filter { !$0.isEmpty }.joined(separator: " ")
      }

      // Keep the traversal on the heap. Each recursive call used to reserve
      // storage for every rendering branch, exhausting a worker's stack on
      // ordinary nested verse, even before reaching the innermost glyph.
      // Only open ancestors are retained. Closing actions run before the
      // parent's next child, including when an element has no children.
      struct Reading {
        let owner: TEIMarkup.Element
        let kind: TEILine.Kind
        let rend: String
        let inlineRend: String
        let alternative: String
        let zone: TEIZone?
        let gloss: Int?
        let opened: Int
        let preserved: Bool
        let language: String
        let segment: String
        let declaresColumns: Bool
        let boxDepth: Int
        var savedColumnStack: [TEILine.ColumnFrame]
        var savedColumnPart: String
        var ownsColumnScope = false
        let onExit: (() -> Void)?
        var next = 0
      }

      var stack: [Reading] = []
      func descend(
        _ element: TEIMarkup.Element, kind: TEILine.Kind = .text,
        rend: String = "", inlineRend: String = "", alternative: String = "", zone: TEIZone? = nil,
        gloss: Int? = nil, opened: Int? = nil, through choice: TEIMarkup.Element? = nil, onExit: (() -> Void)? = nil
      ) {
        let inherited = stack.last?.preserved ?? inheritedPreservation
        let preserved = preserves(element, inheriting: choice.map { preserves($0, inheriting: inherited) } ?? inherited)
        let parentLanguage = stack.last?.language ?? inheritedLanguage
        let language = effectiveLanguage(
          of: element,
          inheriting: choice.map { effectiveLanguage(of: $0, inheriting: parentLanguage) } ?? parentLanguage)
        let own = element.isTEI ? element.attribute("corresp") : ""
        let segment = !own.isEmpty && !TEIParallel.inline.contains(element.name) ? own : stack.last?.segment ?? ""
        let declaresColumns =
          element.isTEI
          && (element.attributes["style"] != nil || element.attributes["rendition"] != nil)
          && setting(of: element).split(whereSeparator: \.isWhitespace).contains { $0.hasPrefix("css:column-gap=") }
        stack.append(Reading(
          owner: element, kind: kind, rend: rend, inlineRend: inlineRend, alternative: alternative,
          zone: zone, gloss: gloss, opened: opened ?? stack.last?.opened ?? 0, preserved: preserved,
          language: language, segment: segment, declaresColumns: declaresColumns,
          boxDepth: boxStack.count, savedColumnStack: columnStack, savedColumnPart: columnPart,
          onExit: onExit))
      }

      /// Whether any visible content (non-whitespace text, `<supplied>`, or
      /// horizontal `<space>`) follows `childIndex` in the current line
      /// before a line break or block boundary (never crossing out of a
      /// `<seg facs>` or `<fw facs>` mate line).
      func hasVisibleTextOnCurrentLine(in owner: TEIMarkup.Element, after childIndex: Int) -> Bool {
        let breaks: Set<String> = [
          "lb", "pb", "cb", "p", "ab", "div", "lg", "l", "head", "sp", "speaker", "stage",
          "fw", "note", "figure", "table", "item", "entry", "milestone",
        ]
        func scan(_ element: TEIMarkup.Element, from start: Int) -> Bool? {
          var work: [(element: TEIMarkup.Element, next: Int, depth: Int)] = [(element, start, 0)]
          while !work.isEmpty {
            let topIndex = work.count - 1
            let current = work[topIndex].element
            let idx = work[topIndex].next
            let depth = work[topIndex].depth
            guard idx < current.children.count else {
              work.removeLast()
              continue
            }
            work[topIndex].next = idx + 1
            switch current.children[idx] {
            case .text(let text):
              if text.contains(where: { !$0.isWhitespace }) { return true }
            case .element(let child):
              if child.isTEI {
                if breaks.contains(child.name) { return false }
                if child.name == "supplied" { return true }
                if child.name == "space" {
                  switch TEIRenderer.spaceMeasure(of: child) {
                  case .lines, .length(_, vertical: true): return false
                  case .characters, .length(_, vertical: false): return true
                  }
                }
                if child.name == "seg" && !child.attribute("facs").isEmpty { continue }
                if child.name == "gap" || child.name == "figDesc" || child.name == "desc"
                  || child.name == "facsimile" || child.name == "teiHeader" || child.name == "tagsDecl"
                  || child.name == "rendition" || child.name == "standOff"
                {
                  continue
                }
              }
              if depth < maxNestingDepth {
                work.append((child, 0, depth + 1))
              }
            }
          }
          return nil
        }
        if let local = scan(owner, from: childIndex) { return local }
        // Walk enclosing inline elements until a block or `<seg facs>`/`<fw facs>` boundary.
        var cursor = stack.count - 1
        while cursor > 0 {
          let current = stack[cursor].owner
          if current.isTEI && (breaks.contains(current.name) || (current.name == "seg" && !current.attribute("facs").isEmpty)) {
            return false
          }
          cursor -= 1
          let parent = stack[cursor]
          if let found = scan(parent.owner, from: parent.next) { return found }
        }
        return false
      }

      func buildTable(
        from element: TEIMarkup.Element, inheritedRend: String, inheritedPreserved: Bool,
        inheritedLanguage: String, opened: Int, isSynthetic: Bool
      ) {
        flush()
        let tableOwnRend = setting(of: element)
        let tableSetting = isSynthetic
          ? TEIRendition.laterLine(TEIRendition.cascade(inheritedRend, tableOwnRend, .block(first: false)))
          : TEIRendition.cascade(
            inheritedRend, tableOwnRend, .block(first: lines.count == opened && runs.isEmpty))
        let tableInnerSetting = TEIRendition.inside(box: tableSetting)
        let tablePreserves = preserves(element, inheriting: inheritedPreserved)
        let tableLanguage = effectiveLanguage(of: element, inheriting: inheritedLanguage)
        let children = element.elements.filter(\.isTEI)
        var consumedJoin = false
        func takeJoinIfNeeded(for child: TEIMarkup.Element) -> Bool {
          guard pendingPageJoin, !consumedJoin, child.isSynthetic else { return false }
          consumedJoin = true
          pendingPageJoin = false
          return true
        }
        let caption: [TEILine] = children.filter { $0.name == "head" }.flatMap { head in
          let headOwn = setting(of: head)
          let headCascaded = TEIRendition.cascade(tableInnerSetting, headOwn, .block(first: !head.isSynthetic))
          let headRend = head.isSynthetic ? TEIRendition.laterLine(headCascaded) : headCascaded
          let headLines = rendering(
            from: head, highlights: highlights, words: words, zones: zones,
            inheritedPreservation: preserves(head, inheriting: tablePreserves),
            inheritedLanguage: effectiveLanguage(of: head, inheriting: tableLanguage),
            rootLanguage: rootLanguage, renditions: renditions, exactRenditions: exactRenditions,
            textBlock: textBlock, initialRend: headRend,
            initialBreakInWord: takeJoinIfNeeded(for: head), nestingDepth: nestingDepth + 1)
          return head.isSynthetic && headLines.isEmpty ? [] : headLines
        }
        var rows: [TEITable.Row] = []
        for row in children where row.name == "row" {
          let rowOwn = setting(of: row)
          let rowCascaded = TEIRendition.cascade(tableInnerSetting, rowOwn, .block(first: !row.isSynthetic))
          let rowRend = row.isSynthetic ? TEIRendition.laterLine(rowCascaded) : rowCascaded
          let rowPreserves = preserves(row, inheriting: tablePreserves)
          let rowLanguage = effectiveLanguage(of: row, inheriting: tableLanguage)
          var cells: [TEITable.Cell] = []
          for cell in row.elements where cell.isTEI && cell.name == "cell" {
            let cellOwn = setting(of: cell)
            let cellCascaded = TEIRendition.cascade(rowRend, cellOwn, .block(first: !cell.isSynthetic))
            let cellRend = cell.isSynthetic ? TEIRendition.laterLine(cellCascaded) : cellCascaded
            let cellLines = rendering(
              from: cell, highlights: highlights, words: words, zones: zones,
              inheritedPreservation: preserves(cell, inheriting: rowPreserves),
              inheritedLanguage: effectiveLanguage(of: cell, inheriting: rowLanguage),
              rootLanguage: rootLanguage, renditions: renditions, exactRenditions: exactRenditions,
              textBlock: textBlock, initialRend: cellRend,
              initialBreakInWord: takeJoinIfNeeded(for: cell), nestingDepth: nestingDepth + 1)
            if cell.isSynthetic && cellLines.isEmpty { continue }
            cells.append(
              TEITable.Cell(
                lines: cellLines,
                isLabel: row.attribute("role") == "label" || cell.attribute("role") == "label",
                rows: max(1, Int(cell.attribute("rows")) ?? 1),
                columns: max(1, Int(cell.attribute("cols")) ?? 1)))
          }
          if row.isSynthetic && cells.isEmpty { continue }
          rows.append(TEITable.Row(cells: cells))
        }
        if isSynthetic && caption.isEmpty && rows.isEmpty { return }
        let table = TEITable(caption: caption, rows: rows, type: element.attribute("type"))
        let text = (caption + rows.flatMap { $0.cells.flatMap(\.lines) }).map(\.text).joined(
          separator: " ")
        append(.init(kind: .table(table), text: text, rend: tableSetting))
      }

      descend(owner, rend: initialRend)
      while let frame = stack.last {
        let owner = frame.owner
        let index = frame.next
        guard index < owner.children.count else {
          stack.removeLast()
          frame.onExit?()
          if frame.ownsColumnScope {
            flush()
            columnStack = frame.savedColumnStack
            columnPart = frame.savedColumnPart
            blockPending = true
            lineBroken = true
          }
          continue
        }
        stack[stack.count - 1].next += 1
        let node = owner.children[index]
        let kind = frame.kind, rend = frame.rend, inlineRend = frame.inlineRend
        let alternative = frame.alternative, initialZone = frame.zone
        let gloss = frame.gloss, opened = frame.opened

        /// What a run of no word inside `element` is opened by: the element,
        /// unless it is a block, whose runs keep the one around it.
        func glossing(_ element: TEIMarkup.Element) -> Int? {
          (element.isTEI && TEIRenderer.blocks.contains(element.name)) ? gloss : words?.index(of: element) ?? gloss
        }
        /// A run's element: none for a word's runs, and none for pure whitespace
        /// between words (otherwise a space inside `<note>`/`<hi>` becomes an
        /// invisible `tei-gloss-element` hover/click target that bands the whole
        /// enclosing element on the image while highlighting nothing in Parse).
        func runElement(of word: TEIWordPlace?, text: String) -> Int? {
          word == nil && text.contains(where: { !$0.isWhitespace }) ? gloss : nil
        }
        func joined(_ extra: String) -> String {
          [inlineRend, extra].filter { !$0.isEmpty }.joined(separator: " ")
        }
        switch node {
        case .text(let text):
          let preserved = frame.preserved
          // White space alone between elements is no line's setting (a
          // speech's last line, the white space before the next speech
          // read after it, stays the speech's).
          if preserved || !isXMLWhitespaceOnly(text) { begin(kind, rend) }
          if !text.isEmpty {
            for piece in pieces(of: text, at: owner.projected[index], in: highlights, words: words) {
              var run = TEILine.Run(
                text: piece.text, rend: inlineRend, alternative: alternative, highlight: piece.highlight,
                word: piece.word, zone: initialZone, element: runElement(of: piece.word, text: piece.text),
                preserved: preserved, language: frame.language)
              run.segment = frame.segment
              runs.append(run)
            }
          }
        case .element(let element):
          if element.isSynthetic {
            if !element.isTEI {
              descend(
                element, kind: kind, rend: rend, inlineRend: inlineRend, alternative: alternative,
                zone: initialZone, gloss: gloss, opened: opened)
              continue
            }
            if isOwnersMark(element) { continue }
            switch element.name {
            case "standOff", "teiHeader", "facsimile", "tagsDecl", "rendition", "figDesc", "desc":
              continue
            default:
              break
            }
            let syntheticLineBlocks: Set<String> = [
              "p", "ab", "l", "lg", "head", "div", "item", "note", "fw", "speaker", "stage", "cell",
              "titlePart", "byline", "docImprint", "epigraph", "argument", "imprimatur", "entry",
            ]
            let closesBlock = element.closedInFragment && syntheticLineBlocks.contains(element.name)
            let ownRend = setting(of: element)
            switch element.name {
            case "choice":
              let choice = element.resolvedChoice()
              if choice.hasSelectedBranch {
                if let surface = choice.selected {
                  let alt = choice.alternative.isEmpty ? alternative : choice.alternative
                  descend(
                    surface, kind: kind, rend: rend, inlineRend: inlineRend,
                    alternative: alt, zone: initialZone, gloss: gloss, opened: opened, through: element)
                }
              } else {
                descend(
                  element, kind: kind, rend: rend, inlineRend: inlineRend, alternative: alternative,
                  zone: initialZone, gloss: gloss, opened: opened)
              }
            case "table":
              buildTable(
                from: element, inheritedRend: rend, inheritedPreserved: frame.preserved,
                inheritedLanguage: frame.language, opened: opened, isSynthetic: true)
            case "hi":
              let initial = ownRend.split(whereSeparator: \.isWhitespace).contains("initial")
              descend(
                element, kind: kind, rend: rend, inlineRend: joined(ownRend),
                alternative: alternative, zone: initial ? zone(of: element) : initialZone, gloss: gloss,
                opened: opened)
            case "del", "add":
              descend(
                element, kind: kind, rend: rend, inlineRend: joined(element.name),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: opened)
            case "supplied":
              descend(
                element, kind: kind, rend: rend, inlineRend: joined("supplied"),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: opened)
            case "unclear":
              let inline = TEIRendition.asInline(ownRend)
              descend(
                element, kind: kind, rend: rend,
                inlineRend: inline.isEmpty ? inlineRend : joined(inline),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: opened)
            case "pc":
              descend(
                element, kind: kind, rend: rend,
                inlineRend: ownRend.isEmpty ? inlineRend : joined(ownRend),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: opened)
            case "seg":
              let inline = element.attribute("facs").isEmpty ? ownRend : TEIRendition.asInline(ownRend)
              descend(
                element, kind: kind, rend: rend,
                inlineRend: inline.isEmpty ? inlineRend : joined(inline),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: opened)
            case "g" where TEIRenderer.ligatures.contains(String(element.attribute("ref").drop { $0 == "#" })):
              let inline = TEIRendition.asInline(ownRend)
              let extra = inline.isEmpty ? TEIRenderer.ligature : "\(inline) \(TEIRenderer.ligature)"
              descend(
                element, kind: kind, rend: rend, inlineRend: joined(extra),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: opened)
            case "ab":
              let entry = lines.count
              let cascaded = TEIRendition.cascade(rend, TEIRenderer.blockSetting(of: ownRend), .block(first: false))
              let continued = TEIRendition.laterLine(cascaded)
              let type = TEIRenderer.typeSetting(of: ownRend)
              let boxed = TEIRendition.drawsBox(continued)
              let pushedBox = pushBox(boxed ? boxRend(continued) : "")
              descend(
                element, kind: kind,
                rend: boxed ? TEIRendition.inside(box: continued) : continued,
                inlineRend: type.isEmpty ? inlineRend : joined(type),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: entry,
                onExit: {
                  flush()
                  Self.markReflowBreaks(
                    in: &lines, from: entry, setting: continued, textBlock: textBlock,
                    writingMode: pageDirection.writingMode, isRTL: pageDirection.isRTL)
                  if element.closedInFragment {
                    if !boxed { close(from: entry, continued) }
                    blockPending = true
                    lineBroken = true
                    breakReflow = false
                    reflowBreakOnNextLB = false
                    if pushedBox { boxStack.removeLast() }
                  }
                })
            case "sp":
              let entry = lines.count
              let cascaded = TEIRendition.cascade(rend, TEIRenderer.blockSetting(of: ownRend), .block(first: false))
              let continued = TEIRendition.laterLine(cascaded)
              let type = TEIRenderer.typeSetting(of: ownRend)
              let boxed = TEIRendition.drawsBox(continued)
              let pushedBox = pushBox(boxed ? boxRend(continued) : "")
              descend(
                element, kind: kind,
                rend: boxed ? TEIRendition.inside(box: continued) : continued,
                inlineRend: type.isEmpty ? inlineRend : joined(type),
                alternative: alternative, zone: initialZone, gloss: gloss, opened: entry,
                onExit: element.closedInFragment ? {
                  flush()
                  if !boxed { close(from: entry, continued) }
                  if pushedBox { boxStack.removeLast() }
                } : nil)
            case "note", "p", "lg", "l", "head", "div", "speaker", "stage", "fw", "item", "docTitle", "titlePart",
              "docImprint", "byline", "docAuthor", "docDate", "docEdition", "epigraph", "argument", "imprimatur",
              "entry":
              var inheritedKind = kind
              switch element.name {
              case "note": inheritedKind = .note(place: element.attribute("place"))
              case "fw": inheritedKind = .forme(.from(element.attribute("type")))
              case "head": inheritedKind = .heading
              case "speaker": inheritedKind = .speaker
              case "stage": inheritedKind = .stage
              default: break
              }
              let entry = lines.count
              let cascaded = TEIRendition.cascade(rend, ownRend, .block(first: false))
              let continued = TEIRendition.laterLine(cascaded)
              let epigraph = element.name == "epigraph"
              let bordered = !epigraph && TEIRendition.drawsBox(continued)
              let setsBox = epigraph || bordered
              let pushedBox = pushBox(epigraph ? TEIRendition.laterLine(ownRend) : (bordered ? boxRend(continued) : ""))
              let nextRend: String
              if epigraph {
                nextRend = rend
              } else if bordered {
                nextRend = TEIRendition.inside(box: continued)
              } else {
                nextRend = continued
              }
              let isPartCarrier = (element.name == "p" || element.name == "entry") && !element.attribute("part").isEmpty
              descend(
                element, kind: inheritedKind, rend: nextRend, inlineRend: inlineRend,
                alternative: alternative, zone: initialZone, gloss: gloss, opened: entry,
                onExit: (element.closedInFragment || isPartCarrier) ? {
                  flush()
                  if isPartCarrier {
                    let own = element.attribute("part")
                    for index in entry..<lines.count {
                      let column = lines[index].part
                      if column.isEmpty || own == column {
                        lines[index].part = column.isEmpty ? own : column
                      } else {
                        let runsOnFrom = [own, column].contains { $0 == "F" || $0 == "M" }
                        let runsOnTo = [own, column].contains { $0 == "I" || $0 == "M" }
                        lines[index].part = runsOnFrom && runsOnTo ? "M" : runsOnFrom ? "F" : "I"
                      }
                    }
                  }
                  if element.closedInFragment {
                    if !setsBox { close(from: entry, continued) }
                    if closesBlock {
                      blockPending = true
                      lineBroken = true
                    }
                    if element.name == "p" || element.name == "lg" || element.name == "note" {
                      paragraphPending = true
                    }
                    if pushedBox { boxStack.removeLast() }
                  }
                } : nil)
            default:
              let blockPart = TEIRenderer.blockSetting(of: ownRend)
              let typePart = TEIRenderer.typeSetting(of: ownRend)
              let nextRend =
                blockPart.isEmpty
                ? rend
                : TEIRendition.laterLine(TEIRendition.cascade(TEIRendition.laterLine(rend), blockPart, .inline))
              descend(
                element, kind: kind, rend: nextRend,
                inlineRend: typePart.isEmpty ? inlineRend : joined(typePart),
                alternative: alternative, zone: initialZone, gloss: gloss,
                opened: blockPart.isEmpty ? opened : lines.count,
                onExit: closesBlock ? {
                  flush()
                  blockPending = true
                  lineBroken = true
                } : nil)
            }
            continue
          }
          if !element.isTEI {
            // Foreign-namespace elements pass through transparently without
            // triggering TEI breaks, exclusions, or styling.
            descend(
              element, kind: kind, rend: rend, inlineRend: inlineRend, alternative: alternative,
              zone: initialZone, gloss: glossing(element), opened: opened)
            continue
          }
          if element.name == "figDesc" || element.name == "desc" { continue }
          let ownRend = setting(of: element)
          // Its setting as a block in the one around it (CSS's cascade,
          // `TEIRendition.cascade`), read once the text before it is set:
          // whether it is the first thing its parent opens.
          func blockRend() -> String {
            TEIRendition.cascade(rend, ownRend, .block(first: lines.count == opened && runs.isEmpty))
          }
          switch element.name {
          case "formula" where element.elements.contains(where: { $0.isMathML && $0.name == "math" }):
            let formulaLanguage = effectiveLanguage(of: element, inheriting: frame.language)
            let formula = math(
              element, highlights: highlights, words: words, language: formulaLanguage, rootLanguage: rootLanguage)
            if !formula.text.isEmpty || !formula.math.content.isEmpty {
              begin(kind, rend)
              let inline = TEIRendition.asInline(ownRend)
              var run = TEILine.Run(
                text: formula.text, rend: inline.isEmpty ? inlineRend : joined(inline),
                kind: .math(formula.math), language: formulaLanguage)
              run.segment = frame.segment
              runs.append(run)
            }
          case "hi":
            // Passing the inherited setting down the tree restores it when
            // a nested span closes, including across physical line breaks.
            // A decorated initial is the first letter of its word, and its
            // zone, where it names one, rides on the letter's run.
            let initial = ownRend.split(whereSeparator: \.isWhitespace).contains("initial")
            descend(
              element, kind: kind, rend: rend, inlineRend: joined(ownRend),
              alternative: alternative, zone: initial ? zone(of: element) : initialZone, gloss: glossing(element),
              opened: opened)
          case "seg" where !element.attribute("facs").isEmpty:
            // A line the print sets on another's row, naming its own zone
            // (gnorium-python `base_tei._rows`: a turnover beside the line
            // it stands on, Hamlet Q1 p. 58's "(ſir."): a line of its own
            // that shares the row of the line before it (`sharesLine`), set
            // at its own place across by its own setting alone (its type
            // is its block's, which it stands in). If its contents broke
            // out of the row (e.g. a `<gap/>` inside the `<seg>`), mark
            // `blockPending` so the next `<lb/>` reopens the parent's block
            // instead of inheriting the `<seg>`'s `margin-inline-start`.
            flush()
            lineBroken = false
            let segEntry = lines.count
            descend(
              element, kind: kind, rend: ownRend, inlineRend: inlineRend, alternative: alternative,
              zone: initialZone, gloss: glossing(element), opened: opened,
              onExit: {
                flush()
                if lines.count > segEntry, lines[segEntry..<lines.count].contains(where: { !$0.sharesLine }) {
                  blockPending = true
                }
              })
          case "pc" where !ownRend.isEmpty, "seg" where !ownRend.isEmpty:
            // A phrase's own setting is its words', as a <hi>'s is: a
            // contents leader's dots set at their printed pitch
            // (`<pc style="word-spacing:…">`), never the whole line's.
            descend(
              element, kind: kind, rend: rend, inlineRend: joined(ownRend), alternative: alternative,
              zone: initialZone, gloss: glossing(element), opened: opened)
          case "g" where TEIRenderer.ligatures.contains(String(element.attribute("ref").drop { $0 == "#" })):
            // A ligature as typeset (user, 2026-10-31): its letters, drawn
            // with the face's ligature where the face has one (`ligature`,
            // web-components `TEIView`); its text the plain letters.
            let inline = TEIRendition.asInline(ownRend)
            let extra = inline.isEmpty ? TEIRenderer.ligature : "\(inline) \(TEIRenderer.ligature)"
            descend(
              element, kind: kind, rend: rend, inlineRend: joined(extra), alternative: alternative,
              zone: initialZone, gloss: glossing(element), opened: opened)
          case "facsimile", "teiHeader", "tagsDecl", "rendition", "standOff":
            // Where the page's figures sit, not what it reads.
            continue
          case "choice":
            // The surface reading (orig, sic, abbr, or first competing unclear)
            // is the reading; the regularized, corrected, expanded, or competing
            // alternative readings ride beside it.
            let choice = element.resolvedChoice()
            if choice.hasSelectedBranch {
              if let surface = choice.selected {
                let alt = choice.alternative.isEmpty ? alternative : choice.alternative
                descend(
                  surface, kind: kind, rend: rend, inlineRend: inlineRend,
                  alternative: alt, zone: initialZone, gloss: glossing(surface), through: element)
              }
            } else {
              descend(
                element, kind: kind, rend: rend, inlineRend: inlineRend, alternative: alternative,
                zone: initialZone, gloss: glossing(element))
            }
          case "supplied":
            // Not on the surface: set apart in square brackets, as an
            // edition sets what it supplies.
            begin(kind, rend)
            let bracket = pieces(
              of: "[", at: element.projectedStart.map { .init(start: $0, counted: false) }, in: highlights,
              words: words
            ).first
            let supplied = words?.index(of: element) ?? gloss
            let suppliedLanguage = effectiveLanguage(of: element, inheriting: frame.language)
            runs.append(
              .init(
                text: "[", rend: joined("supplied"), highlight: bracket?.highlight, word: bracket?.word,
                element: bracket?.word == nil ? supplied : nil, language: suppliedLanguage))
            let closing = TEILine.Run(
              text: "]", rend: joined("supplied"), highlight: bracket?.highlight, word: bracket?.word,
              element: bracket?.word == nil ? supplied : nil, language: suppliedLanguage)
            descend(element, kind: kind, rend: rend, inlineRend: joined("supplied"), gloss: supplied) {
              runs.append(closing)
            }
          case "del", "add":
            // The makers' own deletions and additions, read in place.
            descend(
              element, kind: kind, rend: rend, inlineRend: joined(element.name),
              alternative: alternative, gloss: glossing(element))
          case "note":
            flush()
            // An owner's mark stands on the scan alone; a copy's binding
            // lettering is its binder's work, set in the reading as well
            // (`isOwnersMark`).
            if isOwnersMark(element) { continue }
            let setting = blockRend()
            blockPending = true
            // A note is set apart from the text it annotates by a
            // paragraph's space, before and after.
            paragraphPending = true
            let entry = lines.count
            let boxed = TEIRendition.drawsBox(setting)
            let pushedBox = pushBox(boxed ? boxRend(setting) : "")
            descend(
              element, kind: .note(place: element.attribute("place")),
              rend: boxed ? TEIRendition.inside(box: setting) : setting,
              inlineRend: inlineRend, gloss: glossing(element), opened: entry) {
              flush()
              if !boxed { close(from: entry, setting) }
              if pushedBox { boxStack.removeLast() }
              blockPending = true
              paragraphPending = true
            }
          case "space":
            // Space the source leaves, as much as it says, a decimal too
            // (bounded above, `spacesAreBounded`): so many blank lines, or
            // a gap in the line so many characters wide or that long.
            // Never collapsed.
            let quantity = Double(element.attribute("quantity")) ?? 1
            switch spaceMeasure(of: element) {
            case .lines:
              flush()
              append(.init(kind: .space(quantity: quantity, unit: "lines"), text: " "))
            case .length(let unit, vertical: true):
              flush()
              append(.init(kind: .space(quantity: quantity, unit: unit), text: " "))
            case .characters, .length(_, vertical: false):
              let unit = element.attribute("unit")
              begin(kind, rend)
              // Inside a quote it is the quote's (user, 2026-10-31): the
              // quote is its words and the space between them, one mark.
              let spaceLanguage = effectiveLanguage(of: element, inheriting: frame.language)
              runs.append(
                .init(
                  text: " ", rend: joined("space"), kind: .space(quantity: quantity, unit: unit.isEmpty ? "chars" : unit),
                  highlight: element.projectedStart.flatMap { highlights.at($0) },
                  element: gloss, preserved: true, language: spaceLanguage))
            }
          case "cb":
            flush()
            let priorColumnPart = columnPart
            // A block the column break falls inside runs on into the
            // next column, as a paragraph runs on across a page break:
            // its lines before the break its initial part, after it its
            // final one (`TEILine.part`), so its last line in the column
            // is set full and its first in the next takes no indent.
            if !blockPending, let start = lines.lastIndex(where: \.opensBlock) {
              for index in start..<lines.count {
                lines[index].part = lines[index].part == "F" ? "M" : lines[index].part.isEmpty ? "I" : lines[index].part
              }
              columnPart = "F"
            } else {
              columnPart = ""
            }
            // Scope column numbering and column rendition to the enclosing
            // column container so exiting `<div>`, `<note>`, `<p>`, `<lg>`,
            // etc. restores the prior column state (returning trailing
            // catchwords, signatures, and footers cleanly to column 0) while
            // cross-column children such as `<entry>` or `<s>` keep the outer
            // container's active column state until that container closes.
            let activeOwner = stack.lastIndex(where: \.ownsColumnScope)
            let searchStart = activeOwner.map { $0 + 1 } ?? 0
            let declaredOwner = searchStart < stack.count
              ? stack[searchStart...].lastIndex(where: \.declaresColumns)
              : nil
            let ownerIndex: Int
            let opensNewScope: Bool
            if let declaredOwner {
              ownerIndex = declaredOwner
              opensNewScope = true
            } else if let activeOwner {
              ownerIndex = activeOwner
              opensNewScope = false
            } else if let containerOwner = stack.lastIndex(where: {
              $0.owner.isTEI && TEIRenderer.columnContainers.contains($0.owner.name)
            }) {
              ownerIndex = containerOwner
              opensNewScope = true
            } else {
              ownerIndex = max(0, stack.count - 1)
              opensNewScope = true
            }
            if opensNewScope {
              if ownerIndex < stack.count {
                stack[ownerIndex].ownsColumnScope = true
                stack[ownerIndex].savedColumnStack = columnStack
                stack[ownerIndex].savedColumnPart = priorColumnPart
              }
              nextColumnGroupID += 1
              let containerRend = ownerIndex < stack.count ? stack[ownerIndex].rend : rend
              let containerBoxDepth = ownerIndex < stack.count ? stack[ownerIndex].boxDepth : boxStack.count
              let colRend = ownRend.isEmpty
                ? containerRend
                : TEIRendition.cascade(containerRend, ownRend, .inline)
              columnStack.append(
                .init(groupID: nextColumnGroupID, column: 1, rend: colRend, boxDepth: containerBoxDepth))
            } else if let active = columnStack.popLast() {
              let nextRend = ownRend.isEmpty ? active.rend : TEIRendition.cascade(active.rend, ownRend, .inline)
              columnStack.append(
                .init(groupID: active.groupID, column: active.column + 1, rend: nextRend, boxDepth: active.boxDepth))
            }
            blockPending = true
            lineBroken = true
            breakInWord = element.attribute("break") == "no"
            breakReflow = false
            reflowBreakOnNextLB = false
          case "lb":
            flush()
            breakZone = zone(of: element)
            lineBroken = true
            breakInWord = element.attribute("break") == "no"
            if reflowBreakOnNextLB {
              breakReflow = true
              reflowBreakOnNextLB = false
            }
          case "pb":
            // Its page-level renditions (gnorium-python `base_tei.page_pair`:
            // the page's ground and its default ink as the print has them)
            // are never a line's: the reader maps that pair to its theme
            // (user, 2026-10-25), save an ink that is no theme color, the
            // page's own (`TEIPage.ink`, user, 2026-10-30); every other ink
            // and fill is drawn as encoded.
            flush()
            columnStack = []
            columnPart = ""
            for idx in stack.indices {
              stack[idx].ownsColumnScope = false
              stack[idx].savedColumnStack = []
              stack[idx].savedColumnPart = ""
            }
            lineBroken = true
            breakReflow = false
            reflowBreakOnNextLB = false
            let label = expandedLeafLabel(element.attribute("n"))
            if !label.isEmpty { append(.init(kind: .mark, text: label, element: words?.index(of: element))) }
            pendingPageJoin = false
            breakInWord = element.attribute("break") == "no"
          case "gap":
            if holdsText() || hasVisibleTextOnCurrentLine(in: owner, after: frame.next) {
              continue
            }
            flush()
            let reason = element.attribute("reason")
            // The setting it stands in (a running head that is all gap is set where the head is: Hamlet
            // Q1's worn heads, user 2026-10-28, drawn at the measure's left). Keep `breakZone` on the
            // gap line (leaving `breakZone` intact in case text follows on the same line) so gap-only
            // lines carry their scan zone for the structure overlay to ignore (mirroring Python's
            // `structure_check._gap_only_zones`).
            var gapLine = TEILine(
              kind: .gap(reason: reason), text: reason.isEmpty ? "gap" : reason, rend: rend,
              element: words?.index(of: element))
            gapLine.gapZone = breakZone
            append(gapLine)
          case "milestone" where element.attribute("unit") == "document":
            flush()
            append(.init(kind: .documentBoundary, text: ""))
          case "milestone" where ownRend.split(whereSeparator: \.isWhitespace).contains("rule"):
            // A printed rule (`<milestone unit="section" rend="rule"/>`),
            // set as a block of its own.
            flush()
            append(.init(kind: .rule, text: "", rend: blockRend()))
          case let name where ["docAuthor", "docDate", "docEdition"].contains(name)
            && !(owner.isTEI && TEIRenderer.titlePageStructure.contains(owner.name)):
            // Within a byline, an imprint or a title, a phrase of it.
            descend(
              element, kind: kind, rend: rend, inlineRend: inlineRend, alternative: alternative,
              zone: initialZone, gloss: glossing(element))
          case let name where measured && TEIRenderer.measuredWrappers.contains(name):
            // On a measured page its words stand on the measured lines
            // they are printed on: a run-in speech prefix on its speech's
            // line, a verse line or a stanza on its lines, no line broken,
            // no block's space added—only a line break (`<lb/>`) places a
            // line (user, 2026-11-09: wrapping Hamlet Q1's speech prefixes
            // in `<speaker>` set every line after them a line low). Its
            // renditions are the measured settings an `<ab>`'s are:
            // beginning a line, it sets the lines it begins by them—their
            // leading, indent, alignment and margins (user, 2026-11-10:
            // Hamlet Q1 p. 5's `<ab rendition>` moved onto its speeches'
            // `<sp>` set every line at the default leading, 13 em past the
            // type area), and its block closes after the line it ends in.
            // Begun within a line, only its type and ink are its words'
            // (`TEIRendition.asInline`).
            let atStart = beginsLine(element)
            if atStart, TEIRendition.placesLines(ownRend) {
              flush()
              let entry = lines.count
              // Begun on a later line of the block it is in, it takes none
              // of that block's first-line indent (`TEIRendition.laterLine`).
              let first = lines.count == opened
              let setting = TEIRendition.cascade(
                first ? rend : TEIRendition.laterLine(rend), TEIRenderer.blockSetting(of: ownRend),
                .block(first: first))
              let type = TEIRenderer.typeSetting(of: ownRend)
              blockPending = true
              descend(
                element, kind: kind, rend: setting, inlineRend: type.isEmpty ? inlineRend : joined(type),
                alternative: alternative, zone: initialZone, gloss: glossing(element), opened: entry) {
                if holdsText() {
                  closingAfterLine.append((entry, setting))
                } else {
                  close(from: entry, setting)
                  blockPending = true
                }
              }
            } else {
              let breaks = atStart && name != "speaker"
              if breaks {
                if holdsText() {
                  reflowBreakOnNextLB = true
                } else {
                  breakReflow = true
                }
              }
              descend(
                element, kind: kind, rend: rend, inlineRend: joined(TEIRendition.asInline(ownRend)),
                alternative: alternative, zone: initialZone, gloss: glossing(element), opened: opened) {
                if breaks && (name == "stage" || name == "head") {
                  if holdsText() {
                    reflowBreakOnNextLB = true
                  } else {
                    breakReflow = true
                  }
                }
              }
            }
          case let name where measured && (name == "p" || name == "ab") && !beginsLine(element):
            // On a measured page a speech's block that begins in the line
            // its run-in prefix opened (`<sp><lb/><speaker>Fort.</speaker>
            // <ab>Where is…</ab></sp>`) continues that line: only a line
            // break places a line (user, 2026-11-09: Hamlet Q1 p. 8's prose
            // speeches set each prefix on a line of its own). Its own type
            // and ink are its words' (`TEIRendition.asInline`).
            descend(
              element, kind: kind, rend: rend, inlineRend: joined(TEIRendition.asInline(ownRend)),
              alternative: alternative, zone: initialZone, gloss: glossing(element), opened: opened)
          case "p", "lg", "l", "head", "div", "speaker", "stage", "fw", "item", "docTitle", "titlePart",
            "docImprint", "byline", "docAuthor", "docDate", "docEdition", "epigraph", "argument", "imprimatur", "entry":
            flush()
            // A marginal `<fw facs>` set on a text line's row (`base_tei._rows`)
            // stays on that row as a shared `.forme` mate without breaking the
            // enclosing block (unlike a standalone `<fw>` or pure furniture row).
            // Check the row's opener (`!$0.sharesLine`) rather than `lines.last`
            // so multiple marginals on the same text row (e.g. left `<fw>` +
            // right `<fw>` or `<seg>` + `<fw>`) stay together on that row.
            let sharesTextRow: Bool
            if element.name == "fw", !element.attribute("facs").isEmpty, !lineBroken,
              let opener = lines.last(where: { !$0.sharesLine })
            {
              switch opener.kind {
              case .text, .heading, .speaker, .stage: sharesTextRow = true
              default: sharesTextRow = false
              }
            } else {
              sharesTextRow = false
            }
            if sharesTextRow {
              let fwEntry = lines.count
              descend(
                element, kind: .forme(.from(element.attribute("type"))), rend: ownRend,
                inlineRend: inlineRend, alternative: alternative, zone: initialZone,
                gloss: glossing(element), opened: opened,
                onExit: {
                  flush()
                  if lines.count > fwEntry, lines[fwEntry..<lines.count].contains(where: { !$0.sharesLine }) {
                    blockPending = true
                  }
                })
              continue
            }
            let setting = blockRend()
            let entry = lines.count
            blockPending = true
            let isParagraph = element.name == "p" || element.name == "lg"
            if isParagraph { paragraphPending = true }
            // An epigraph boxes its lines: set as a whole by its rend,
            // its lines by their own. A block with a printed box
            // (`border-style`) sets its lines in it: the box's own setting
            // is the box's, the rest of its setting its lines'.
            let epigraph = element.name == "epigraph"
            let bordered = !epigraph && TEIRendition.drawsBox(setting)
            let setsBox = epigraph || bordered
            let pushedBox = pushBox(epigraph ? ownRend : (bordered ? boxRend(setting) : ""))
            // A block begins a line of its own; only furniture set beside
            // furniture (a page number, then a running head) shares one.
            if element.name != "fw" { lineBroken = true }
            let blockKind: TEILine.Kind
            switch element.name {
            case "head": blockKind = .heading
            case "speaker": blockKind = .speaker
            case "stage": blockKind = .stage
            case "fw": blockKind = .forme(.from(element.attribute("type")))
            default: blockKind = kind
            }
            descend(
              element, kind: blockKind,
              rend: epigraph ? rend : bordered ? TEIRendition.inside(box: setting) : setting,
              inlineRend: inlineRend, gloss: glossing(element), opened: entry) {
              flush()
              if !setsBox { close(from: entry, setting) }
              if element.name == "p" || element.name == "entry" {
                // Its own part, with the parts a column break gave its
                // lines: a paragraph run on from the page before is final
                // in its last column only, one run on to the next initial
                // in its first only.
                let own = element.attribute("part")
                for index in entry..<lines.count {
                  let column = lines[index].part
                  if column.isEmpty || own.isEmpty || own == column {
                    lines[index].part = column.isEmpty ? own : column
                  } else {
                    // Whether its lines run on from before them, and on after.
                    let runsOnFrom = [own, column].contains { $0 == "F" || $0 == "M" }
                    let runsOnTo = [own, column].contains { $0 == "I" || $0 == "M" }
                    lines[index].part = runsOnFrom && runsOnTo ? "M" : runsOnFrom ? "F" : "I"
                  }
                }
              }
              blockPending = true
              if isParagraph { paragraphPending = true }
              if pushedBox { boxStack.removeLast() }
              if element.name != "fw" { lineBroken = true }
            }
          case "table":
            buildTable(
              from: element, inheritedRend: rend, inheritedPreserved: frame.preserved,
              inheritedLanguage: frame.language, opened: opened, isSynthetic: false)
          case "figure":
            flush()
            let figureLanguage = effectiveLanguage(of: element, inheriting: frame.language)
            let descriptions = element.elements.filter {
              $0.isTEI && ($0.name == "figDesc" || $0.name == "desc")
            }
            let description = descriptions.flatMap {
              rendering(
                from: $0, inheritedPreservation: preserves(element, inheriting: frame.preserved),
                inheritedLanguage: figureLanguage, rootLanguage: rootLanguage,
                renditions: renditions, exactRenditions: exactRenditions,
                nestingDepth: nestingDepth + 1)
            }.map(\.text)
              .joined(separator: " ")
            let drawing = element.elements.first {
              $0.isTEI && $0.name == "graphic" && $0.attribute("mimeType") == TEIRenderer.drawingMIMEType
            }
            // Its own setting (gnorium-python `base_tei._figure`: its size and its place across, in
            // the body's em, as the scan has them), which a page set in its type area draws it at.
            append(
              .init(
                kind: .figure(
                  type: element.attribute("type"), zone: zone(of: element),
                  graphic: drawing.map { $0.attribute("url") }.flatMap {
                    Self.isSafeURL($0, allowFragment: false) ? $0 : nil
                  }),
                text: description, rend: blockRend(), element: words?.index(of: element)))
            // Captions, tables, and diagram labels remain readable even when
            // the graphic has no usable crop. figDesc is descriptive metadata.
            // Its caption's text that is no word opens the figure's gloss.
            descend(element, kind: kind, rend: rend, inlineRend: inlineRend, gloss: words?.index(of: element) ?? gloss) {
              flush()
              blockPending = true
            }
          case "ab":
            // An anonymous block (gnorium-python `base_tei`: a run of
            // lines set alike, or one on a ground of its own—a shaded box,
            // a tinted panel, user, 2026-10-25: `background-color`,
            // `base_tei.fills`—or in a printed rule): a block of its own;
            // boxed, its box draws the ground as encoded, in every
            // theme, and its inset, and its lines are set inside it. Its
            // ink and its type's size are its words' own.
            flush()
            let entry = lines.count
            blockPending = true
            lineBroken = true
            let setting = TEIRendition.cascade(
              rend, TEIRenderer.blockSetting(of: ownRend), .block(first: lines.count == opened && runs.isEmpty))
            let type = TEIRenderer.typeSetting(of: ownRend)
            let boxed = TEIRendition.drawsBox(setting)
            let pushedBox = pushBox(boxed ? boxRend(setting) : "")
            descend(
              element, kind: kind, rend: boxed ? TEIRendition.inside(box: setting) : setting,
              inlineRend: type.isEmpty ? inlineRend : joined(type), alternative: alternative, zone: initialZone,
              gloss: glossing(element), opened: entry) {
              flush()
              if !boxed { close(from: entry, setting) }
              Self.markReflowBreaks(
                in: &lines, from: entry, setting: setting, textBlock: textBlock,
                writingMode: pageDirection.writingMode, isRTL: pageDirection.isRTL)
              blockPending = true
              lineBroken = true
              breakReflow = false
              reflowBreakOnNextLB = false
              if pushedBox { boxStack.removeLast() }
            }
          default:
            // Words, punctuation, sentences, glyphs, names, dates, numbers,
            // quotes and references add nothing to the reading but
            // their text. How an element around a block's text is set
            // (a title page's, a closer's: align, indent, hanging) is
            // its lines' setting; its inline rendition is none of it.
            let setting = TEIRenderer.blockSetting(of: ownRend)
            // Its ink and its type's size (a stamp's blue, a byline's
            // smaller type) are its words' own, as a <hi>'s would be.
            let type = TEIRenderer.typeSetting(of: ownRend)
            let parentOpened = !setting.isEmpty && hasOpenedBlock(since: opened)
            let nextRend =
              setting.isEmpty
              ? rend
              : TEIRendition.cascade(parentOpened ? TEIRendition.laterLine(rend) : rend, setting, .inline)
            descend(
              element, kind: kind, rend: nextRend,
              inlineRend: type.isEmpty ? inlineRend : joined(type),
              alternative: alternative, zone: initialZone, gloss: glossing(element),
              opened: setting.isEmpty ? opened : lines.count)
          }
        }
      }
      flush()
      closeAtBreak()
      // Only gap-only lines keep their scan zone; a line that holds both a gap and transcribed text
      // renders ink and must still pair with its scan row in the structure overlay.
      let inkedZones = lines.compactMap(\.zone)
      if !inkedZones.isEmpty {
        for index in lines.indices {
          if let z = lines[index].gapZone, inkedZones.contains(z) {
            lines[index].gapZone = nil
          }
        }
      }
      return lines
    }

    /// Effective CSS writing mode for a TEI page's physical-to-logical layout
    /// geometry (`TEIPage.placedByZone`, `TEIPage.hangingMargins`,
    /// `TEIRenderer.markReflowBreaks`, and `TEIFacsimile.isVerticalPage`).
    enum PageWritingMode: String, Sendable, Equatable {
      case horizontalTB = "horizontal-tb"
      case verticalLR = "vertical-lr"
      case verticalRL = "vertical-rl"

      var isVertical: Bool {
        self != .horizontalTB
      }
    }

    private static let verticalLRScripts: Set<String> = [
      "Mong", "Phag", "Soyo", "Zanb",
    ]

    private static let verticalLRPrimaryLanguages: Set<String> = [
      "mnc", "sjo",
    ]

    private static let rightToLeftScripts: Set<String> = [
      "Adlm", "Arab", "Aran", "Armi", "Avst", "Chrs", "Cprt", "Elym", "Gara", "Hatr", "Hebr", "Hung",
      "Khar", "Lydi", "Mand", "Mani", "Mend", "Merc", "Mero", "Narb", "Nbat", "Nkoo", "Orkh", "Ougr",
      "Palm", "Phli", "Phlp", "Phnx", "Prti", "Rohg", "Samr", "Sarb", "Sidt", "Sogd", "Sogo", "Syrc",
      "Syre", "Syrj", "Syrn", "Thaa", "Yezi",
    ]

    private static let rightToLeftPrimaryLanguages: Set<String> = [
      "ar", "ara", "arb", "arc", "ckb", "dv", "div", "fa", "fas", "he", "heb", "iw", "ku", "ps", "pus",
      "syr", "ur", "urd", "yi", "yid",
    ]

    private static func bcp47Parts(of tag: String) -> (primary: String, script: String?) {
      let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
      let parts = trimmed.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "-" || $0 == "_" })
      guard let first = parts.first, first.count >= 2, first.allSatisfy({ $0.isASCII && $0.isLetter }) else {
        return ("", nil)
      }
      var script: String?
      for subtag in parts.dropFirst() {
        if subtag.count <= 1 { break }
        if subtag.count == 4 && subtag.allSatisfy({ $0.isASCII && $0.isLetter }) {
          script = subtag.prefix(1).uppercased() + subtag.dropFirst().lowercased()
          break
        }
      }
      return (first.lowercased(), script)
    }

    /// Returns the last valid `writing-mode` declared in `value` (supporting
    /// tokenized `css:writing-mode=...` and raw CSS `writing-mode:...;`),
    /// including explicit `horizontal-tb`.
    static func writingMode(in value: String) -> PageWritingMode? {
      guard !value.isEmpty else { return nil }
      let lower = value.lowercased()
      guard lower.contains("writing-mode") else { return nil }
      var resolved: PageWritingMode?
      for segment in lower.split(separator: ";") {
        var matchedToken = false
        for token in segment.split(whereSeparator: \.isWhitespace) where token.hasPrefix("css:writing-mode=") {
          matchedToken = true
          switch token.dropFirst("css:writing-mode=".count) {
          case "vertical-rl": resolved = .verticalRL
          case "vertical-lr": resolved = .verticalLR
          case "horizontal-tb": resolved = .horizontalTB
          default: break
          }
        }
        if !matchedToken {
          let pair = segment.split(separator: ":", maxSplits: 1)
          if pair.count == 2,
            pair[0].trimmingCharacters(in: .whitespacesAndNewlines) == "writing-mode"
          {
            switch pair[1].trimmingCharacters(in: .whitespacesAndNewlines) {
            case "vertical-rl": resolved = .verticalRL
            case "vertical-lr": resolved = .verticalLR
            case "horizontal-tb": resolved = .horizontalTB
            default: break
            }
          }
        }
      }
      return resolved
    }

    /// Returns the last valid `direction` declared in `value` (`true` for
    /// `rtl`, `false` for `ltr`, `nil` if absent).
    static func direction(in value: String) -> Bool? {
      guard !value.isEmpty else { return nil }
      let lower = value.lowercased()
      guard lower.contains("direction") else { return nil }
      var resolved: Bool?
      for segment in lower.split(separator: ";") {
        var matchedToken = false
        for token in segment.split(whereSeparator: \.isWhitespace) where token.hasPrefix("css:direction=") {
          matchedToken = true
          switch token.dropFirst("css:direction=".count) {
          case "rtl": resolved = true
          case "ltr": resolved = false
          default: break
          }
        }
        if !matchedToken {
          let pair = segment.split(separator: ":", maxSplits: 1)
          if pair.count == 2,
            pair[0].trimmingCharacters(in: .whitespacesAndNewlines) == "direction"
          {
            switch pair[1].trimmingCharacters(in: .whitespacesAndNewlines) {
            case "rtl": resolved = true
            case "ltr": resolved = false
            default: break
            }
          }
        }
      }
      return resolved
    }

    private static func writingModeInRenditions(_ renditions: [String: String]) -> PageWritingMode? {
      if let textBlock = renditions[TEIRendition.typeAreaID],
        let explicit = writingMode(in: textBlock)
      {
        return explicit
      }
      var resolved: PageWritingMode?
      for key in renditions.keys.sorted(by: { $0.utf8.lexicographicallyPrecedes($1.utf8) }) {
        guard let value = renditions[key], let mode = writingMode(in: value) else { continue }
        resolved = mode
      }
      return resolved
    }

    private static func directionInRenditions(_ renditions: [String: String]) -> Bool? {
      if let textBlock = renditions[TEIRendition.typeAreaID],
        let explicit = direction(in: textBlock)
      {
        return explicit
      }
      var resolved: Bool?
      for key in renditions.keys.sorted(by: { $0.utf8.lexicographicallyPrecedes($1.utf8) }) {
        guard let value = renditions[key], let isRTL = direction(in: value) else { continue }
        resolved = isRTL
      }
      return resolved
    }

    /// Resolves a page's `(writingMode, isRTL)` from its explicit renditions,
    /// BCP 47 `documentLanguage`, and first-strong directional text in `lines`.
    /// Shared across `TEIPage.placedByZone`, `TEIPage.typeArea`,
    /// `TEIPage.hangingMargins`, `TEIRenderer.markReflowBreaks`, and
    /// `TEIFacsimile.isVerticalPage`.
    static func pageLayoutDirection(
      documentLanguage: String, renditions: [String: String], lines: [TEILine] = []
    ) -> (writingMode: PageWritingMode, isRTL: Bool) {
      let parts = bcp47Parts(of: documentLanguage)
      var lineWritingMode: PageWritingMode?
      var lineDirection: Bool?
      for line in lines {
        if case .note(let place) = line.kind, place.hasPrefix("margin") { continue }
        if let wm = writingMode(in: line.rend) { lineWritingMode = wm }
        if let dir = direction(in: line.rend) { lineDirection = dir }
      }
      let writingMode: PageWritingMode
      if let explicitLine = lineWritingMode {
        writingMode = explicitLine
      } else if let explicit = writingModeInRenditions(renditions) {
        writingMode = explicit
      } else if let script = parts.script, verticalLRScripts.contains(script) {
        writingMode = .verticalLR
      } else if parts.script == nil, verticalLRPrimaryLanguages.contains(parts.primary) {
        writingMode = .verticalLR
      } else {
        writingMode = .horizontalTB
      }
      if writingMode.isVertical {
        return (writingMode, false)
      }
      let isRTL: Bool
      if let explicitLineDir = lineDirection {
        isRTL = explicitLineDir
      } else if let explicitRendDir = directionInRenditions(renditions) {
        isRTL = explicitRendDir
      } else if let script = parts.script {
        isRTL = rightToLeftScripts.contains(script) || isFirstStrongRTL(lines)
      } else if rightToLeftPrimaryLanguages.contains(parts.primary) {
        isRTL = true
      } else {
        isRTL = isFirstStrongRTL(lines)
      }
      return (writingMode, isRTL)
    }

    /// Whether a block's setting narrows its inline measure below the page's
    /// main text block (so the text block's far edge is not this block's).
    private static func hasNarrowedMeasure(
      _ setting: String, isVertical: Bool = false, isRTL: Bool = false
    ) -> Bool {
      let s = TEIRendition.Setting(setting)
      if s.value("inline-size") != nil || s.value(isVertical ? "height" : "width") != nil { return true }
      var endMargin: Double?
      var endPadding: Double?
      for entry in s.entries where entry.key.hasPrefix("css:") {
        let property = String(entry.key.dropFirst(4))
        let rawValue = String(entry.token.dropFirst(5 + property.count))
        guard let length = TEIRendition.Length(rawValue) else { continue }
        if isVertical {
          if property == "margin-inline-end" || property == "margin-bottom" {
            endMargin = length.value
          } else if property == "padding-inline-end" || property == "padding-bottom" {
            endPadding = length.value
          }
        } else if isRTL {
          if property == "margin-inline-end" || property == "margin-left" {
            endMargin = length.value
          } else if property == "padding-inline-end" || property == "padding-left" {
            endPadding = length.value
          }
        } else {
          if property == "margin-inline-end" || property == "margin-right" {
            endMargin = length.value
          } else if property == "padding-inline-end" || property == "padding-right" {
            endPadding = length.value
          }
        }
      }
      return (endMargin ?? 0) > 0.5 || (endPadding ?? 0) > 0.5
    }

    /// Returns `true` when the first strong directional letter or explicit
    /// directional mark (RLM / ALM / LRM) across `lines` is RTL, skipping
    /// digits (including Arabic-Indic digits), punctuation, combining marks,
    /// symbols, whitespace, and BOM (`U+FEFF`).
    static func isFirstStrongRTL<C: Collection>(_ lines: C) -> Bool where C.Element == TEILine {
      for line in lines {
        // Surface labels and descriptions are metadata, even when they contain letters.
        switch line.kind {
        case .mark, .figure, .documentBoundary, .gap, .space, .rule: continue
        default: break
        }
        for scalar in line.text.unicodeScalars {
          let dir = strongDirection(of: scalar)
          if dir < 0 { return true }
          if dir > 0 { return false }
        }
      }
      return false
    }

    /// Strong directional class of a Unicode scalar: `-1` for strong RTL
    /// letters and explicit RLM (`U+200F`) / ALM (`U+061C`) marks, `+1` for
    /// strong LTR letters and explicit LRM (`U+200E`), and `0` for digits,
    /// punctuation, combining marks, symbols, whitespace, and control/format
    /// scalars (including BOM `U+FEFF`).
    static func strongDirection(of scalar: Unicode.Scalar) -> Int {
      let v = scalar.value
      if v == 0x200F || v == 0x061C { return -1 }  // RLM, ALM
      if v == 0x200E { return 1 }  // LRM
      switch scalar.properties.generalCategory {
      case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
        if (0x0590...0x08FF).contains(v)
          || (0xFB1D...0xFDFF).contains(v)
          || (0xFE70...0xFEFC).contains(v)
          || (0x10800...0x10FFF).contains(v)
          || (0x1E800...0x1EFFF).contains(v)
        {
          return -1
        }
        return 1
      default:
        return 0
      }
    }

    /// Marks deliberate printed line breaks inside a measured anonymous block
    /// (`<ab>`) so Reflow keeps verse, dramatic turns, and short lines on their
    /// own lines while genuine margin-wrapped prose continuations still flow
    /// continuously.
    ///
    /// In unjustified setting, a compositor breaks a line short of the measure
    /// only when the break is deliberate: when the next line's first token plus
    /// a word space would have fit in the unused room on the measure, that
    /// line opens on its own line in Reflow (`TEILine.breaksReflow`).
    private static func markReflowBreaks(
      in lines: inout [TEILine], from entry: Int, setting: String, textBlock: TEITextBlock?,
      writingMode: PageWritingMode = .horizontalTB, isRTL: Bool = false
    ) {
      guard lines.count - entry >= 2 else { return }
      enum BlockAlignment { case start, end, left, right, center, justify }
      var alignment: BlockAlignment?
      for token in setting.split(whereSeparator: \.isWhitespace) {
        switch token {
        case "align(justify)", "css:text-align=justify": alignment = .justify
        case "align(center)", "css:text-align=center": alignment = .center
        case "align(right)", "css:text-align=right": alignment = .right
        case "align(left)", "css:text-align=left": alignment = .left
        case "css:text-align=start": alignment = .start
        case "css:text-align=end": alignment = .end
        default: break
        }
      }
      if alignment == .justify { return }
      let effectiveWritingMode = Self.writingMode(in: setting) ?? writingMode
      let isVertical = effectiveWritingMode.isVertical
      // Explicit CSS `direction` on the block overrides page/script defaults;
      // otherwise detect strong RTL script so horizontal trailing room is measured on the left.
      let blockIsRTL: Bool
      if isVertical {
        blockIsRTL = false
      } else if let explicitDirection = Self.direction(in: setting) {
        blockIsRTL = explicitDirection
      } else {
        blockIsRTL = isRTL || Self.isFirstStrongRTL(lines[entry..<lines.count])
      }
      let narrowed = hasNarrowedMeasure(setting, isVertical: isVertical, isRTL: blockIsRTL)

      let blockCorners: [Double]? = {
        guard !narrowed, let tb = textBlock, !tb.derived else { return nil }
        let fractions = tb.fractions
        return fractions.count == 8 ? fractions : nil
      }()

      // Per-column inline extents (0..1 surface fractions) from this block's non-shared lines,
      // used for multi-column blocks, narrowed boxes, or pages without a measured text block.
      var colMinStart: [TEILine.ColumnScopeKey: Double] = [:]
      var colMaxEnd: [TEILine.ColumnScopeKey: Double] = [:]
      for index in entry..<lines.count where !lines[index].sharesLine {
        guard let z = lines[index].zone else { continue }
        let p = z.percent
        guard p.width > 0, p.height > 0 else { continue }
        let start = (isVertical ? p.y : p.x) / 100
        let end = (isVertical ? (p.y + p.height) : (p.x + p.width)) / 100
        let col = lines[index].columnScopeKey
        colMinStart[col] = min(colMinStart[col] ?? start, start)
        colMaxEnd[col] = max(colMaxEnd[col] ?? end, end)
      }

      func edges(
        at crossCoord: Double, column: TEILine.ColumnScopeKey, lineStart: Double, lineEnd: Double
      ) -> (start: Double, end: Double)? {
        if column.frames.isEmpty, let f = blockCorners {
          if isVertical {
            let leftX = min(f[0], f[6])
            let rightX = max(f[2], f[4])
            if crossCoord >= leftX - 0.05 && crossCoord <= rightX + 0.05 {
              let dxT = f[2] - f[0]
              let tT = abs(dxT) > 1e-6 ? (crossCoord - f[0]) / dxT : 0
              let topEdge = f[1] + tT * (f[3] - f[1])
              let dxB = f[4] - f[6]
              let tB = abs(dxB) > 1e-6 ? (crossCoord - f[6]) / dxB : 0
              let bottomEdge = f[7] + tB * (f[5] - f[7])
              if bottomEdge > topEdge && lineStart >= topEdge - 0.05 && lineEnd <= bottomEdge + 0.05 {
                return (topEdge, bottomEdge)
              }
            }
          } else {
            let topY = min(f[1], f[3])
            let botY = max(f[5], f[7])
            if crossCoord >= topY - 0.05 && crossCoord <= botY + 0.05 {
              let dyL = f[7] - f[1]
              let tL = abs(dyL) > 1e-6 ? (crossCoord - f[1]) / dyL : 0
              let leftEdge = f[0] + tL * (f[6] - f[0])
              let dyR = f[5] - f[3]
              let tR = abs(dyR) > 1e-6 ? (crossCoord - f[3]) / dyR : 0
              let rightEdge = f[2] + tR * (f[4] - f[2])
              if rightEdge > leftEdge && lineStart >= leftEdge - 0.05 && lineEnd <= rightEdge + 0.05 {
                return (leftEdge, rightEdge)
              }
            }
          }
        }
        guard let start = colMinStart[column], let end = colMaxEnd[column], end > start else { return nil }
        return (start, end)
      }

      func endsWithHyphen(_ text: String) -> Bool {
        guard let last = text.unicodeScalars.last(where: { !$0.properties.isWhitespace }) else { return false }
        return TEISearchNormalization.isLineBreakHyphen(last.value)
      }

      func firstTokenCount(in text: String) -> Int {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstScalar = trimmed.unicodeScalars.first else { return 0 }
        let v = firstScalar.value
        if (0x3040...0x30FF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v)
          || (0xAC00...0xD7AF).contains(v) || (0xF900...0xFAFF).contains(v)
        {
          return 1
        }
        return trimmed.prefix { !$0.isWhitespace }.count
      }

      var prevRowIndex: Int? = !lines[entry].sharesLine ? entry : nil
      for index in (entry + 1)..<lines.count {
        let cur = lines[index]
        if cur.sharesLine { continue }
        defer { prevRowIndex = index }
        guard let prevIndex = prevRowIndex else { continue }
        let prev = lines[prevIndex]
        guard !cur.opensBlock, !cur.joinsPrevious, cur.columnScopeKey == prev.columnScopeKey,
          !endsWithHyphen(prev.text),
          let prevZone = prev.zone, let curZone = cur.zone
        else { continue }
        let pp = prevZone.percent
        let cp = curZone.percent
        guard pp.width > 0, pp.height > 0, cp.width > 0, cp.height > 0 else { continue }
        let prevStart = (isVertical ? pp.y : pp.x) / 100
        let prevEnd = (isVertical ? (pp.y + pp.height) : (pp.x + pp.width)) / 100
        let prevSpan = (isVertical ? pp.height : pp.width) / 100
        let curSpan = (isVertical ? cp.height : cp.width) / 100
        let prevMidCross = (isVertical ? (pp.x + pp.width / 2) : (pp.y + pp.height / 2)) / 100
        guard let measure = edges(at: prevMidCross, column: prev.columnScopeKey, lineStart: prevStart, lineEnd: prevEnd) else {
          continue
        }
        let remaining: Double
        switch alignment {
        case .center:
          remaining = (measure.end - measure.start) - prevSpan
        case .left:
          remaining = measure.end - prevEnd
        case .right:
          remaining = prevStart - measure.start
        case .end:
          remaining = blockIsRTL ? (measure.end - prevEnd) : (prevStart - measure.start)
        case .start, nil:
          remaining = blockIsRTL ? (prevStart - measure.start) : (measure.end - prevEnd)
        case .justify:
          continue
        }
        let totalChars = prev.text.count + cur.text.count
        let tokenCount = firstTokenCount(in: cur.text)
        guard totalChars > 0, tokenCount > 0 else { continue }
        let charExtent = (prevSpan + curSpan) / Double(totalChars)
        let needed = (Double(tokenCount) + 1.5) * charExtent
        if remaining >= needed {
          lines[index].breaksReflow = true
        }
      }
    }

    /// A line's runs as XML text is displayed (HTML's `white-space:
    /// normal`, as TEI prose is read): each stretch of white space—space,
    /// tab, line feed, carriage return—one space, across the runs' edges
    /// too, and none at the line's start or end. A run that is white space
    /// alone after white space is gone. So markup laid out over lines and
    /// indented reads as the same markup on one line; a no-break space is
    /// no white space here, as it is none in HTML. Only what is drawn
    /// changes: a word's surface and the projection anchors count in
    /// (`TEIProjection`) are read from the markup, not from these runs.
    static func spaced(_ runs: [TEILine.Run]) -> [TEILine.Run] {
      func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r"
      }
      var out: [TEILine.Run] = []
      // Whether what was last kept ends in white space, or nothing was kept.
      var afterSpace = true
      for run in runs {
        switch run.kind {
        case .text: break
        case .space:
          // A gap is white space: a space after it is none.
          out.append(run)
          afterSpace = true
          continue
        case .math:
          out.append(run)
          afterSpace = false
          continue
        }
        // The source's own white space, kept as it is.
        if run.preserved {
          out.append(run)
          afterSpace = run.text.unicodeScalars.last.map(isSpace) ?? afterSpace
          continue
        }
        var text = String.UnicodeScalarView()
        for scalar in run.text.unicodeScalars {
          if isSpace(scalar) {
            if !afterSpace { text.append(" ") }
            afterSpace = true
          } else {
            text.append(scalar)
            afterSpace = false
          }
        }
        guard !text.isEmpty else { continue }
        out.append(run.with(text: String(text), preserved: false))
      }
      // None at the end: the last text run's trailing space, unless it is
      // the source's own.
      if let index = out.lastIndex(where: { if case .text = $0.kind { return true } else { return false } }),
        index == out.count - 1, !out[index].preserved, out[index].text.unicodeScalars.last == " "
      {
        let run = out[index]
        var text = run.text.unicodeScalars
        text.removeLast()
        out.remove(at: index)
        if !text.isEmpty {
          out.insert(run.with(text: String(text), preserved: run.preserved), at: index)
        }
      }
      return out
    }

    /// The block setting in a `rend`, TEI's rendition style as the
    /// explication writes it: `align(…)`, `indent(…)` and `hanging`, in
    /// the order written; nothing of an inline rendition (`italic`).
    /// How the type of what a rend sets is drawn, on its words: its ink
    /// (`color(NAME)`, `inks`), its size (`larger`, `smaller`) and its
    /// typeface class (`typefaces`).
    public static func typeSetting(of rend: String) -> String {
      rend.split(whereSeparator: \.isWhitespace).filter {
        $0.hasPrefix("color(") || $0 == "larger" || $0 == "smaller" || typefaces.contains(String($0))
      }.joined(separator: " ")
    }

    /// The inks a rend's `color(NAME)` may name (user, 2026-10-11): exactly
    /// the 13 ISCC–NBS basic color names (Kelly & Judd, NBS SP 440, 1976),
    /// so a transcription names the ink it sees in the system's own words.
    /// Yellow green is written `yellow-green`: a rend's words are separated
    /// by spaces.
    public static let inks = [
      "pink", "red", "orange", "brown", "yellow", "olive", "yellow-green", "green", "blue", "purple",
      "white", "gray", "black",
    ]

    /// The ligatures a `<g ref>` names (user, 2026-10-31): gnorium-python
    /// `glyphs.LIGATURES`, the same refs. Its run carries `ligature`, so its
    /// letters are drawn as one sort where the face has the ligature.
    public static let ligatures: Set<String> = [
      "ff", "fi", "fl", "ffi", "ffl", "slongslong", "slongi", "slongl", "slongh", "slongk", "slongb", "slongslongi",
      "slongslongl", "ct", "st", "slongt",
    ]
    /// The rend a ligature's run carries.
    public static let ligature = "ligature"

    /// The ligatures Unicode encodes, by their letters (user, 2026-10-31):
    /// a marked ligature among them is drawn and copied as its presentation
    /// form (web-components `TEIView`); one Unicode lacks (ct, ſi, ſſ…) as
    /// its letters. The TEI keeps the letters.
    public static let presentationForms: [String: String] = [
      "ff": "\u{FB00}", "fi": "\u{FB01}", "fl": "\u{FB02}", "ffi": "\u{FB03}", "ffl": "\u{FB04}",
      "ſt": "\u{FB05}", "st": "\u{FB06}",
    ]

    /// `text` with each ligature presentation form as its letters: what a
    /// search compares, so a ligature copied from a reader finds the letters
    /// (ﬁ is fi, ﬅ is ſt). Expands each presentation-form scalar individually
    /// so combining marks following a ligature (e.g. `ﬁ\u{0301}`) are preserved.
    public static func unligatured(_ text: String) -> String {
      guard text.unicodeScalars.contains(where: { (0xFB00...0xFB06).contains($0.value) }) else { return text }
      var out = String.UnicodeScalarView()
      out.reserveCapacity(text.unicodeScalars.count)
      for scalar in text.unicodeScalars {
        switch scalar.value {
        case 0xFB00: out.append(contentsOf: "ff".unicodeScalars)
        case 0xFB01: out.append(contentsOf: "fi".unicodeScalars)
        case 0xFB02: out.append(contentsOf: "fl".unicodeScalars)
        case 0xFB03: out.append(contentsOf: "ffi".unicodeScalars)
        case 0xFB04: out.append(contentsOf: "ffl".unicodeScalars)
        case 0xFB05: out.append(contentsOf: "ſt".unicodeScalars)
        case 0xFB06: out.append(contentsOf: "st".unicodeScalars)
        default: out.append(scalar)
        }
      }
      return String(out)
    }

    /// The typeface classes a rend may name, never a font's name (user,
    /// 2026-10-11).
    public static let typefaces: Set<String> = ["roman", "italic", "blackletter", "script", "sans-serif", "typewriter"]

    public static func blockSetting(of rend: String) -> String {
      rend.split(whereSeparator: \.isWhitespace).filter {
        $0.hasPrefix("align(") || $0.hasPrefix("indent(") || $0.hasPrefix("css:") || $0 == "hanging"
      }.joined(separator: " ")
    }

    /// TEI structural containers that can own a `<cb/>` column scope when no
    /// enclosing ancestor explicitly declares `column-gap`.
    private static let columnContainers: Set<String> = [
      "div", "div1", "div2", "div3", "div4", "div5", "div6", "div7",
      "note", "p", "ab", "lg", "sp", "entry", "superEntry", "list", "item",
      "figure", "epigraph", "argument", "titlePage", "castList",
      "front", "body", "back", "floatingText", "group", "text",
    ]

    /// What a title page's parts can stand in as blocks of their own: a
    /// `docAuthor`, `docDate` or `docEdition` here starts its own line, and
    /// within a byline, an imprint or a title it is a phrase of it.
    static let titlePageStructure: Set<String> = [
      "root", "titlePage", "front", "back", "body", "div", "text",
    ]

    /// A `<formula>`'s MathML as a view draws it, and the symbols it prints
    /// run together (the run's text).
    private static func math(
      _ formula: TEIMarkup.Element, highlights: HighlightMap, words: Words?,
      language: String = "", rootLanguage: String = ""
    ) -> (math: TEIMath, text: String) {
      math(
        of: formula.elements.first { $0.isMathML && $0.name == "math" }, highlights: highlights, words: words,
        language: language, rootLanguage: rootLanguage)
    }

    /// A formula's MathML as `TEIMath.markup` writes it, read back to be
    /// drawn (a diff's formula); nil where it holds no `<math>`.
    public static func math(markup: String) -> TEIMath? {
      let root = TEIMarkup.document(markup)
      guard !root.exceededNestingLimit,
        let element = root.elements.first(where: { $0.isMathML && $0.name == "math" })
      else { return nil }
      return math(of: element, highlights: .empty, words: nil).math
    }

    private static func math(
      of math: TEIMarkup.Element?, highlights: HighlightMap, words: Words?,
      language: String = "", rootLanguage: String = ""
    ) -> (math: TEIMath, text: String) {
      var text = ""
      var source = ""
      func effectiveLanguage(of element: TEIMarkup.Element, inheriting inherited: String) -> String {
        guard let raw = element.attributes["xml:lang"] else { return inherited }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? rootLanguage : trimmed
      }
      func node(
        _ element: TEIMarkup.Element, depth: Int, language currentLanguage: String, inPhantom: Bool = false
      ) -> TEIMath.Node? {
        guard !element.exceededNestingLimit, depth <= maxNestingDepth, element.isMathML else { return nil }
        let nextLanguage = effectiveLanguage(of: element, inheriting: currentLanguage)
        let attributes = element.attributes.filter { TEIMath.allowedAttributes.contains($0.key) }
          .sorted { $0.key < $1.key }.map { (name: $0.key, value: $0.value) }
        switch element.name {
        case "annotation", "annotation-xml":
          if element.attribute("encoding") == "application/x-tex" { source = element.textContent }
          return nil
        case "semantics" where TEIProjection.isMathGap(element):
          let gap = element.elements.first { $0.isMathML && $0.name == "annotation-xml" }?
            .elements.first { $0.isTEI && $0.name == "gap" }
          return .gap(reason: gap?.attribute("reason") ?? "")
        case "semantics":
          for annotation in element.elements.dropFirst() {
            _ = node(annotation, depth: depth + 1, language: nextLanguage, inPhantom: inPhantom)
          }
          return element.elements.first.flatMap {
            node($0, depth: depth + 1, language: nextLanguage, inPhantom: inPhantom)
          }
        case "mfenced":
          let open = (element.attributes["open"] ?? "(").trimmingCharacters(in: .whitespacesAndNewlines)
          let close = (element.attributes["close"] ?? ")").trimmingCharacters(in: .whitespacesAndNewlines)
          let separatorsAttr = element.attributes["separators"] ?? ","
          let separators = separatorsAttr.filter { !$0.isWhitespace }.map(String.init)
          var lowered: [TEIMath.Node] = []
          if !open.isEmpty {
            if !inPhantom { text += open }
            lowered.append(
              .token(
                name: "mo",
                attributes: [(name: "fence", value: "true"), (name: "stretchy", value: "true")],
                runs: [.init(text: open, language: nextLanguage)]))
          }
          var emittedChildren = 0
          for childElement in element.elements {
            let textInsertOffset = text.utf8.count
            guard let rendered = node(childElement, depth: depth + 1, language: nextLanguage, inPhantom: inPhantom)
            else { continue }
            if emittedChildren > 0 && !separators.isEmpty {
              let sep = separators[min(emittedChildren - 1, separators.count - 1)]
              if !inPhantom {
                let insertIndex = text.utf8.index(text.startIndex, offsetBy: textInsertOffset)
                text.insert(contentsOf: sep, at: insertIndex)
              }
              lowered.append(
                .token(
                  name: "mo",
                  attributes: [(name: "separator", value: "true")],
                  runs: [.init(text: sep, language: nextLanguage)]))
            }
            lowered.append(rendered)
            emittedChildren += 1
          }
          if !close.isEmpty {
            if !inPhantom { text += close }
            lowered.append(
              .token(
                name: "mo",
                attributes: [(name: "fence", value: "true"), (name: "stretchy", value: "true")],
                runs: [.init(text: close, language: nextLanguage)]))
          }
          return .element(name: "mrow", attributes: attributes, children: lowered)
        case "menclose":
          let rawNotations = (element.attributes["notation"] ?? "longdiv")
            .split(whereSeparator: \.isWhitespace)
            .map { $0.lowercased() }
          var notations: [String] = []
          for token in rawNotations where !notations.contains(token) {
            notations.append(token)
          }
          if notations.isEmpty { notations = ["longdiv"] }
          let renderedChildren = element.elements.compactMap {
            node($0, depth: depth + 1, language: nextLanguage, inPhantom: inPhantom)
          }
          if notations == ["radical"] {
            return .element(name: "msqrt", attributes: attributes, children: renderedChildren)
          }
          if notations.contains("radical") {
            let remaining = notations.filter { $0 != "radical" }
            let radicalNode = TEIMath.Node.element(name: "msqrt", attributes: [], children: renderedChildren)
            return .enclose(notations: remaining, attributes: attributes, children: [radicalNode])
          }
          return .enclose(notations: notations, attributes: attributes, children: renderedChildren)
        case let name where TEIMath.tokens.contains(name):
          var runs: [TEILine.Run] = []
          for (index, child) in element.children.enumerated() {
            guard case .text(let value) = child, !value.isEmpty else { continue }
            if inPhantom {
              runs.append(.init(text: value, highlight: nil, word: nil, language: nextLanguage))
            } else {
              text += value
              for piece in pieces(of: value, at: element.projected[index], in: highlights, words: words) {
                runs.append(
                  .init(text: piece.text, highlight: piece.highlight, word: piece.word, language: nextLanguage))
              }
            }
          }
          return .token(name: name, attributes: attributes, runs: runs)
        case let name:
          let childPhantom = inPhantom || name == "mphantom"
          return .element(
            name: TEIMath.elements.contains(name) ? name : "mrow", attributes: attributes,
            children: element.elements.compactMap {
              node($0, depth: depth + 1, language: nextLanguage, inPhantom: childPhantom)
            })
        }
      }
      let mathLanguage = math.map { effectiveLanguage(of: $0, inheriting: language) } ?? language
      var rootAttributes: [String: String] = [:]
      if let math {
        for (key, value) in math.attributes where key != "display" && TEIMath.allowedAttributes.contains(key) {
          rootAttributes[key] = value
        }
      }
      let content = math?.elements.compactMap { node($0, depth: 1, language: mathLanguage) } ?? []
      return (
        TEIMath(
          display: math?.attribute("display") == "block", content: content, source: source,
          attributes: rootAttributes),
        text
      )
    }

    /// The facsimile at the size the scan actually is.
    ///
    /// Documents carry their pages at `/full/1300,/`, which is what the first
    /// pass reads: a whole quarto page scaled to 1300 pixels puts a line of
    /// type at about fifteen pixels tall, and the last letters of a word are
    /// two or three of them. That is where "Ophelia." comes back as "Ophel."
    /// and "ſleepe" as "ſleep"—the model is not misreading, it cannot see
    /// them. Reading one page is cheap enough to do at native size.
    /// Allowlists safe HTTP(S) and same-origin relative URLs for `<use href>` and `<img src>`,
    /// rejecting `javascript:`, `data:`, protocol-relative `//`, backslashes, and control bytes.
    private static let httpsSchemeBytes: [UInt8] = Array("https://".utf8)
    private static let httpSchemeBytes: [UInt8] = Array("http://".utf8)

    private static func hasASCIICaseInsensitivePrefix(
      _ bytes: [UInt8],
      _ lowercaseASCIIPrefix: [UInt8]
    ) -> Bool {
      guard bytes.count >= lowercaseASCIIPrefix.count else { return false }
      for i in 0..<lowercaseASCIIPrefix.count {
        let b = bytes[i]
        let lower = (b >= 0x41 && b <= 0x5A) ? (b &+ 0x20) : b
        if lower != lowercaseASCIIPrefix[i] {
          return false
        }
      }
      return true
    }

    private static func hasNonEmptyHTTPAuthority(_ bytes: [UInt8], prefixLength: Int) -> Bool {
      guard bytes.count > prefixLength else { return false }
      let first = bytes[prefixLength]
      return first != 0x2F && first != 0x3F && first != 0x23  // '/', '?', '#'
    }

    public static func isSafeURL(_ url: String, allowFragment: Bool = true) -> Bool {
      let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
      let bytes = Array(url.utf8)
      guard !bytes.isEmpty, trimmed.utf8.elementsEqual(bytes) else { return false }
      for byte in bytes {
        if byte <= 0x20 || byte == 0x7F || byte == 0x5C { return false }
        if !allowFragment && byte == 0x23 { return false }  // '#'
      }
      if hasASCIICaseInsensitivePrefix(bytes, httpsSchemeBytes) {
        return hasNonEmptyHTTPAuthority(bytes, prefixLength: httpsSchemeBytes.count)
      }
      if hasASCIICaseInsensitivePrefix(bytes, httpSchemeBytes) {
        return hasNonEmptyHTTPAuthority(bytes, prefixLength: httpSchemeBytes.count)
      }
      if bytes[0] == 0x2F {
        return !(bytes.count >= 2 && (bytes[1] == 0x2F || bytes[1] == 0x5C))
      }
      return false
    }

    public static func fullResolutionURL(ofFacsimile url: String) -> String {
      let service = serviceID(ofFacsimile: url)
      guard isSafeURL(service, allowFragment: false) else {
        return isSafeURL(url, allowFragment: false) ? url : ""
      }
      return "\(service)/full/max/0/default.jpg"
    }

    /// The region of a facsimile a zone names, as a IIIF Image API request.
    ///
    /// A zone is in its surface's coordinates, and IIIF takes a region as a
    /// percentage of the full image—so the two meet as a fraction of the
    /// surface (`TEIZone.percent`; the recognition's 0–1000 surface divides
    /// by ten), and nothing needs to know how many pixels wide the scan is.
    /// That matters: the pixel dimensions live in the manifest, which only
    /// the viewer loads, and a reading that had to wait for it could not be
    /// rendered on the server at all.
    ///
    /// Nil where the facsimile is not an image service.
    /// The media type of a figure's drawing (`TEILine.Kind.figure`'s
    /// `graphic`): SVG, the figure's inks traced as vectors.
    public static let drawingMIMEType = "image/svg+xml"

    public static func regionURL(ofFacsimile url: String, zone: TEIZone, fitting: Int = 600) -> String? {
      guard fitting > 0 else { return nil }
      let service = serviceID(ofFacsimile: url)
      guard isSafeURL(service, allowFragment: false), let crop = region(zone) else { return nil }
      // Best fit inside a square, not a fixed width. A spine ornament is a
      // narrow slice of a very tall scan, and asking for 600 wide returned it
      // 1500 high—a thumbnail taller than the column it sits in.
      return "\(service)/\(crop)/!\(fitting),\(fitting)/0/default.jpg"
    }

    /// A region at the size the scan actually is, for reading rather than
    /// showing. An argument about one word should carry the pixels that settle
    /// it, not a thumbnail of the page it sits on.
    public static func fullResolutionRegionURL(ofFacsimile url: String, zone: TEIZone) -> String? {
      let service = serviceID(ofFacsimile: url)
      guard isSafeURL(service, allowFragment: false), let crop = region(zone) else { return nil }
      return "\(service)/\(crop)/full/0/default.jpg"
    }

    /// A zone as a IIIF `pct:` region, formatted with non-scientific decimal
    /// precision (3–9 decimal places) so valid tiny positive extents never
    /// round to zero; nil when the zone is invalid.
    static func region(_ zone: TEIZone) -> String? {
      guard let box = TEIZone.validPercent(
        ulx: zone.ulx, uly: zone.uly, lrx: zone.lrx, lry: zone.lry,
        surfaceULX: zone.surfaceULX, surfaceULY: zone.surfaceULY,
        surfaceLRX: zone.surfaceLRX, surfaceLRY: zone.surfaceLRY)
      else { return nil }
      let posix = Locale(identifier: "en_US_POSIX")
      func format(_ value: Double, places: Int) -> String {
        var out = String(format: "%.\(places)f", locale: posix, value)
        if out.contains(".") {
          while out.hasSuffix("0") { out.removeLast() }
          if out.hasSuffix(".") { out.removeLast() }
        }
        if out == "-0" { out = "0" }
        return out
      }
      func neededPlaces(for value: Double) -> Int {
        guard value > 0, value < 0.001 else { return 3 }
        let magnitude = Int(ceil(-log10(value)))
        return min(9, max(3, magnitude + 2))
      }
      func formatAxis(_ origin: Double, _ extent: Double) -> (origin: String, extent: String)? {
        let startPlaces = max(neededPlaces(for: origin), neededPlaces(for: extent))
        for places in startPlaces...9 {
          let sOrigin = format(origin, places: places)
          let sExtent = format(extent, places: places)
          guard let pOrigin = Double(sOrigin), let pExtent = Double(sExtent),
            pOrigin.isFinite, pExtent.isFinite,
            pOrigin >= 0, pExtent > 0, pExtent <= 100,
            pOrigin + pExtent <= 100 + 1e-6
          else { continue }
          return (sOrigin, sExtent)
        }
        return nil
      }
      guard let horizontal = formatAxis(box.x, box.width),
        let vertical = formatAxis(box.y, box.height)
      else { return nil }
      return "pct:\(horizontal.origin),\(vertical.origin),\(horizontal.extent),\(vertical.extent)"
    }

    /// Builds canonical searchable plain text for a parsed `TEIPage`, preserving
    /// inherited ancestor context and pre-resolved cross-page `<choice>` branches.
    public static func searchablePageText(of page: TEIPage) -> String {
      searchablePageText(root: page.parsedRoot(), estimatedUTF8Count: page.effectiveMarkup.utf8.count)
    }

    /// Builds canonical searchable plain text for a TEI page fragment using the
    /// shared TEI XML tokenizer (`TEIMarkup.document`) and original-reading
    /// `<choice>` selection logic (`orig`/`sic`/`abbr`, else first TEI child),
    /// decoding named and numeric character references, respecting spaced
    /// `break = "no"` attributes, stripping at most one trailing line-break
    /// hyphen before joining, preserving explicit `<space/>` boundaries, and
    /// distinguishing `</p>` from `</pc>`.
    public static func searchablePageText(of teiFragment: String) -> String {
      searchablePageText(root: TEIMarkup.document(teiFragment), estimatedUTF8Count: teiFragment.utf8.count)
    }

    private static func searchablePageText(root: TEIMarkup.Element, estimatedUTF8Count: Int) -> String {
      guard !root.exceededNestingLimit else { return "" }
      var out: [UInt8] = []
      out.reserveCapacity(estimatedUTF8Count / 2)
      let space = UInt8(ascii: " ")
      let ignoredElements: Set<String> = [
        "facsimile", "teiHeader", "tagsDecl", "rendition", "standOff", "figDesc", "desc",
      ]
      let blockBoundaryElements: Set<String> = [
        "p", "l", "head", "div", "ab", "sp", "speaker", "stage", "item", "note", "fw",
        "cell", "row", "table", "figure", "entry", "titlePart", "byline", "docImprint",
        "epigraph", "argument", "imprimatur",
      ]
      var joiningWord = false
      // Byte floor placed after an explicit TEI `<space/>` so a following
      // nonbreaking milestone never erases the explicit space or strips a
      // hyphen across it.
      var explicitSpaceFloor = 0
      func putSpace() {
        joiningWord = false
        if let last = out.last, last != space { out.append(space) }
      }
      func appendText(_ raw: String) {
        guard !raw.isEmpty else { return }
        let bytes = Array(raw.utf8)
        var i = 0
        while i < bytes.count {
          let spaceLen = TEISearchNormalization.searchSpaceUTF8Length(in: bytes, at: i)
          if spaceLen > 0 {
            if !joiningWord { putSpace() }
            i += spaceLen
          } else {
            joiningWord = false
            out.append(bytes[i])
            i += 1
          }
        }
      }
      func visitMath(_ element: TEIMarkup.Element, depth: Int) {
        guard depth <= maxNestingDepth, !element.exceededNestingLimit else { return }
        if element.isMathML
          && (element.name == "annotation" || element.name == "annotation-xml" || element.name == "mphantom")
        {
          return
        }
        if element.isMathML && element.name == "semantics" && TEIProjection.isMathGap(element) {
          return
        }
        if element.isMathML && TEIMath.tokens.contains(element.name) {
          putSpace()
          for child in element.children {
            if case .text(let value) = child {
              var visible = value.unicodeScalars
              visible.removeAll { TEIProjection.invisible.contains($0) }
              appendText(String(visible))
            }
          }
          putSpace()
          return
        }
        for child in element.elements { visitMath(child, depth: depth + 1) }
      }
      func visit(_ element: TEIMarkup.Element, depth: Int) {
        guard depth <= maxNestingDepth, !element.exceededNestingLimit else { return }
        if element.isTEI && ignoredElements.contains(element.name) { return }
        if element.isTEI {
          switch element.name {
          case "lb", "pb", "cb":
            let brk = element.attribute("break").trimmingCharacters(in: .whitespacesAndNewlines)
            if brk == "no" {
              while out.count > explicitSpaceFloor, let last = out.last, last == space {
                out.removeLast()
              }
              if !joiningWord && out.count > explicitSpaceFloor {
                TEISearchNormalization.stripTrailingLineBreakHyphen(from: &out)
              }
              joiningWord = true
            } else {
              putSpace()
            }
            return
          case "space":
            putSpace()
            explicitSpaceFloor = out.count
            return
          case "choice":
            let choice = element.resolvedChoice()
            if choice.hasSelectedBranch {
              if let chosen = choice.selected {
                visit(chosen, depth: depth + 1)
              }
              return
            }
          case "formula":
            if let math = element.elements.first(where: { $0.isMathML && $0.name == "math" }) {
              visitMath(math, depth: depth + 1)
            }
            return
          default:
            break
          }
        }
        let isBlock = element.isTEI && blockBoundaryElements.contains(element.name)
        if isBlock { putSpace() }
        for node in element.children {
          switch node {
          case .text(let value):
            appendText(value)
          case .element(let child):
            visit(child, depth: depth + 1)
          }
        }
        if isBlock { putSpace() }
      }
      visit(root, depth: 0)
      while let last = out.last, last == space { out.removeLast() }
      return unligatured(String(decoding: out, as: UTF8.self))
    }

    /// Resolves a TEI document's effective baseline BCP 47 language tag,
    /// tracking inherited `xml:lang` from `<TEI>` through `<text>` (including
    /// explicit `xml:lang=""` resets) and restricting `<langUsage>` fallback
    /// strictly to `<teiHeader>`. Returns `fallback` (trimmed, if non-empty)
    /// when the document declares no effective language.
    public static func documentLanguage(of teiXML: String, fallback: String? = nil) -> String? {
      if let found = language(in: teiXML) { return found }
      guard let fallback else { return nil }
      let trimmed = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }

    /// The language a document says its text is in: its `<text>`'s effective
    /// `xml:lang` (inheriting from `<TEI>` / enclosing ancestors and honoring
    /// explicit `xml:lang=""` resets), else the first `<language ident>` of
    /// its `<teiHeader>`'s `<langUsage>` (gnorium-python `tei_header`, the
    /// work's language). Never matches `<langUsage>` outside `<teiHeader>`.
    /// A tag as TEI writes it ("heb", "san-Latn"); nil where it says none.
    public static func language(in xml: String) -> String? {
      PageIndex.read(\.language, in: xml) {
        var ns = TEIMarkup.NamespaceStack()
        var headerFrameIndices: [Int] = []
        var langUsageFrameIndices: [Int] = []
        var headerLanguage: String?
        var rootInheritedLanguage: String?
        var seenText = false

        func inheritedLanguage() -> (present: Bool, value: String?) {
          for frame in ns.frames.reversed() {
            if let raw = frame.language {
              let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
              return (true, trimmed.isEmpty ? nil : trimmed)
            }
          }
          return (false, nil)
        }

        for range in TEIMarkup.tagRanges(in: xml) {
          let token = xml[range]
          guard let info = TEIMarkup.tagInfo(of: token) else { continue }
          if info.isClosing {
            ns.pop(rawName: info.rawName, localName: info.name)
            while let last = langUsageFrameIndices.last, last >= ns.frames.count {
              langUsageFrameIndices.removeLast()
            }
            while let last = headerFrameIndices.last, last >= ns.frames.count {
              headerFrameIndices.removeLast()
            }
            continue
          }

          let needsAttrs =
            TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
            || (headerLanguage == nil && !headerFrameIndices.isEmpty && !langUsageFrameIndices.isEmpty && info.name == "language")
          let parsedAttrs = needsAttrs ? TEIMarkup.attributes(in: token) : nil
          let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)

          if !seenText && info.name == "TEI" && isTEI, rootInheritedLanguage == nil,
            let raw = parsedAttrs?["xml:lang"]
          {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { rootInheritedLanguage = trimmed }
          }

          if !seenText && info.name == "text" && isTEI {
            seenText = true
            let ancestor = inheritedLanguage()
            if let raw = parsedAttrs?["xml:lang"] {
              let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
              if !trimmed.isEmpty { return trimmed }
              // Explicit `xml:lang=""` resets an inherited ancestor language.
              if ancestor.value != nil { return nil }
              return headerLanguage
            }
            if ancestor.present {
              return ancestor.value
            }
            return headerLanguage
          } else if !seenText && headerLanguage == nil && !headerFrameIndices.isEmpty
            && !langUsageFrameIndices.isEmpty && info.name == "language" && isTEI
          {
            let ident = (parsedAttrs?["ident"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !ident.isEmpty { headerLanguage = ident }
          }

          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            if !seenText && info.name == "teiHeader" && isTEI {
              headerFrameIndices.append(ns.frames.count)
            } else if !seenText && !headerFrameIndices.isEmpty && info.name == "langUsage" && isTEI {
              langUsageFrameIndices.append(ns.frames.count)
            }
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        }
        return headerLanguage ?? rootInheritedLanguage
      }
    }

    /// The image service a facsimile URL is a request against: strips recognized
    /// trailing 4-segment IIIF Image API request parameters
    /// (`/{region}/{size}/{rotation}/{quality}.{format}`) from the end of the URL
    /// while leaving bare service IDs (including those containing `/full/`) intact.
    public static func serviceID(ofFacsimile url: String) -> String {
      let pathEnd = url.firstIndex(where: { $0 == "?" || $0 == "#" }) ?? url.endIndex
      let path = url[..<pathEnd]
      guard let s4 = path.lastIndex(of: "/") else { return url }
      let filename = path[path.index(after: s4)...]
      guard isValidIIIFQualityFormat(filename),
        let s3 = path[..<s4].lastIndex(of: "/")
      else { return url }
      let rotation = path[path.index(after: s3)..<s4]
      guard isValidIIIFRotation(rotation),
        let s2 = path[..<s3].lastIndex(of: "/")
      else { return url }
      let size = path[path.index(after: s2)..<s3]
      guard isValidIIIFSize(size),
        let s1 = path[..<s2].lastIndex(of: "/")
      else { return url }
      let region = path[path.index(after: s1)..<s2]
      guard isValidIIIFRegion(region), s1 > url.startIndex else { return url }
      if let scheme = url.range(of: "://") {
        guard s1 > scheme.upperBound else { return url }
      }
      return String(url[..<s1])
    }

    private static func parsePlainNonNegativeInt(_ raw: Substring) -> Int? {
      guard !raw.isEmpty, raw.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
      return Int(raw)
    }

    private static func parsePlainNonNegativeDecimal(_ raw: Substring) -> Double? {
      guard !raw.isEmpty else { return nil }
      var dotSeen = false
      var digitSeen = false
      for byte in raw.utf8 {
        if byte >= 0x30 && byte <= 0x39 {
          digitSeen = true
        } else if byte == 0x2E && !dotSeen {
          dotSeen = true
        } else {
          return nil
        }
      }
      guard digitSeen, let value = Double(raw), value.isFinite, value >= 0 else { return nil }
      return value
    }

    private static func isValidIIIFQualityFormat(_ segment: Substring) -> Bool {
      guard let dot = segment.firstIndex(of: ".") else { return false }
      let quality = segment[..<dot]
      let format = segment[segment.index(after: dot)...]
      switch quality {
      case "default", "color", "gray", "bitonal", "native": break
      default: return false
      }
      switch format {
      case "jpg", "tif", "png", "gif", "jp2", "pdf", "webp": return true
      default: return false
      }
    }

    private static func isValidIIIFRotation(_ segment: Substring) -> Bool {
      let body = segment.hasPrefix("!") ? segment.dropFirst() : segment
      guard let angle = parsePlainNonNegativeDecimal(body) else { return false }
      return angle <= 360
    }

    private static func isValidIIIFSize(_ segment: Substring) -> Bool {
      if segment == "full" || segment == "max" || segment == "^max" { return true }
      let body = segment.hasPrefix("^") ? segment.dropFirst() : segment
      if body.hasPrefix("pct:") {
        guard let pct = parsePlainNonNegativeDecimal(body.dropFirst(4)) else { return false }
        return pct > 0
      }
      if body.hasPrefix("!") {
        let dims = body.dropFirst().split(separator: ",", omittingEmptySubsequences: false)
        guard dims.count == 2,
          let w = parsePlainNonNegativeInt(dims[0]), w > 0,
          let h = parsePlainNonNegativeInt(dims[1]), h > 0
        else { return false }
        return true
      }
      let dims = body.split(separator: ",", omittingEmptySubsequences: false)
      guard dims.count == 2 else { return false }
      let wPart = dims[0]
      let hPart = dims[1]
      if wPart.isEmpty && hPart.isEmpty { return false }
      if !wPart.isEmpty {
        guard let w = parsePlainNonNegativeInt(wPart), w > 0 else { return false }
      }
      if !hPart.isEmpty {
        guard let h = parsePlainNonNegativeInt(hPart), h > 0 else { return false }
      }
      return true
    }

    private static func isValidIIIFRegion(_ segment: Substring) -> Bool {
      if segment == "full" || segment == "square" { return true }
      if segment.hasPrefix("pct:") {
        let coords = segment.dropFirst(4).split(separator: ",", omittingEmptySubsequences: false)
        guard coords.count == 4,
          let x = parsePlainNonNegativeDecimal(coords[0]), x >= 0,
          let y = parsePlainNonNegativeDecimal(coords[1]), y >= 0,
          let w = parsePlainNonNegativeDecimal(coords[2]), w > 0,
          let h = parsePlainNonNegativeDecimal(coords[3]), h > 0
        else { return false }
        return true
      }
      let coords = segment.split(separator: ",", omittingEmptySubsequences: false)
      guard coords.count == 4,
        let x = parsePlainNonNegativeInt(coords[0]), x >= 0,
        let y = parsePlainNonNegativeInt(coords[1]), y >= 0,
        let w = parsePlainNonNegativeInt(coords[2]), w > 0,
        let h = parsePlainNonNegativeInt(coords[3]), h > 0
      else { return false }
      return true
    }

    /// `A1v` is how a cataloger writes it and not how a reader reads it.
    /// A trailing r or v after a digit is the side of the leaf; spell it.
    public static func expandedLeafLabel(_ label: String) -> String {
      let lowered = label.lowercased()
      if lowered.hasSuffix(" recto") || lowered.hasSuffix(" verso") { return label }
      guard let last = label.last, last == "r" || last == "v" else { return label }
      let stem = String(label.dropLast())
      guard let previous = stem.last, previous.isNumber else { return label }
      return stem + (last == "r" ? " recto" : " verso")
    }
  }
#endif
