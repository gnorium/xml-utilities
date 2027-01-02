#if SERVER
  import Foundation

  /// XML as syntax, with no knowledge of any vocabulary: read one attribute,
  /// decode the five entities, lay a document out for a person to read.
  ///
  /// ``TEIRenderer`` reads TEI with these; anything else that has to look at
  /// markup can too.
  public enum XMLFormatter {
    /// XML as a person can read it, for display only: the stored text is
    /// never rewritten with it (a model's output stands as it was written).
    ///
    /// As an XML editor's "format and indent" lays out mixed content
    /// (user, 2026-10-11): an element whose TEI P5 content model holds no
    /// text (`PrettyNode.elementOnly`: `body`, `div`, `lg`, `titlePage`…)
    /// sets each child on a line of its own, two spaces deeper; every other
    /// element—mixed content (`p`, `l`, `s`, `head`, `note`, `cell`…) or
    /// one this list does not name—stands one printed line a row (user,
    /// 2026-10-12; `PrettyNode.printedLines`): a line break follows each
    /// `<lb/>`, `<pb/>` and `<cb/>`, and any other run of white space in it
    /// that breaks a line (a model's soft wrap and its indent) becomes one
    /// space, which reads the same, since white space in mixed content
    /// collapses; any other white space is kept as written, and so is
    /// everything under `xml:space="preserve"` and in a word or a formula
    /// (`PrettyNode.whole`), whose surface is what an anchor names. The
    /// white space between an
    /// element-only container's children is replaced by the line break: it
    /// is insignificant there, so the page reads the same. Where there was
    /// none, a break is put in only where it changes neither the reading nor
    /// any anchor's word (`PrettyItem.breakable`)—so `<w>word</w><pc>,</pc>`
    /// stays together: a break there would put a space before the comma.
    /// A word (`<w>`, `<m>`, `<pc>`) is always one line: its surface is what
    /// an anchor names. Comments, processing
    /// instructions, CDATA and entities are kept as written; a fragment cut
    /// out of a document (a page) keeps its stray closing tags and unclosed
    /// elements. `prettified(prettified(x)) == prettified(x)`.
    public static func prettified(_ markup: String) -> String {
      laidOut(markup, keepingMixedContent: false)
    }

    /// TEI as it is stored, one element a line (user, 2026-11-05: "store it
    /// formatted"): laid out as `prettified` lays out an element-only
    /// container—each child on a line of its own, two spaces deeper, the
    /// white space between them replaced, a break put where there was none
    /// only where `PrettyItem.breakable` allows it—and nothing else touched.
    /// Mixed content (`p`, `ab`, `l`, `head`, `titlePart`, `note`, `fw`, `hi`,
    /// `w`, any element whose children include text, or one `elementOnly`
    /// does not name) is kept byte for byte, its white space with it: TEI
    /// white space in mixed content is significant, so not one space in it
    /// is added, removed or changed. A fragment whose top level holds text
    /// is returned as given. The reading, the words, the `xml:id`s and the
    /// rendered page stay the same; `formatted(formatted(x)) == formatted(x)`.
    ///
    /// The one formatter for stored TEI: every writer stores a page's
    /// fragment through it (`TEIRenderer.layingPages`,
    /// `TEIRenderer.formattingPages`), Raw, the Diff and the Revise editor
    /// show a page through it (`TEIView.shownCode`), and the one-time
    /// reformat of stored rows runs it. A model's output is never edited
    /// with it: its trace keeps the page as it was written; only the
    /// document the page is laid into is formatted.
    public static func formatted(_ markup: String) -> String {
      laidOut(markup, keepingMixedContent: true)
    }

    /// UTF-8 byte-exact equality (never Unicode canonically normalized), preserving
    /// NFC vs NFD editorial edits across whole-page, surface, and batch gates.
    public static func bytesEqual(_ lhs: String, _ rhs: String) -> Bool {
      lhs.utf8.elementsEqual(rhs.utf8)
    }

    /// True when `lhs` and `rhs` match byte-for-byte either raw or after
    /// `XMLFormatter.formatted(_:)` layout normalization.
    public static func equalsFormattedOrRaw(_ lhs: String, _ rhs: String) -> Bool {
      bytesEqual(lhs, rhs) || bytesEqual(formatted(lhs), formatted(rhs))
    }

    /// `prettified` and `formatted`: element-only containers laid out alike;
    /// mixed content one printed line a row (`PrettyNode.printedLines`), or,
    /// `keepingMixedContent`, as written.
    static func formatted(_ markup: String, ancestors: [TEIMarkup.Ancestor]) -> String {
      let namespaces = TEIMarkup.NamespaceStack(ancestors: ancestors)
      guard !namespaces.isPreservingSpace else { return markup }
      return laidOut(markup, keepingMixedContent: true, namespaces: namespaces)
    }

    private static func laidOut(
      _ markup: String, keepingMixedContent: Bool, namespaces: TEIMarkup.NamespaceStack = .init()
    ) -> String {
      let root = PrettyNode.tree(of: markup, namespaces: namespaces)
      // Text at the top level, nesting beyond the depth limit, or any remaining
      // unclosed inherited mixed-content / whole / non-TEI ancestor: leave as given.
      guard !root.exceededNestingLimit, !root.holdsText, !root.preservesInheritedMixedContent else {
        return markup
      }
      var items: [PrettyItem] = []
      var pending = ""
      root.lay(at: -1, in: "root", keepingMixedContent: keepingMixedContent, into: &items, pending: &pending)
      guard !items.isEmpty else { return markup }
      let canBreak = PrettyItem.breakability(in: items)
      var out = items[0].text
      out.reserveCapacity(markup.utf8.count)
      for index in 1..<items.count {
        let item = items[index]
        if !item.space.isEmpty || canBreak[index] {
          out += "\n" + String(repeating: "  ", count: max(item.indent, 0))
        }
        out += item.text
      }
      return out
    }

    /// `n="A3 recto"` out of a `<pb …>` tag. Empty when the tag has no such
    /// attribute, which is a meaningful answer: a page break without `facs`
    /// is a different thing from one with it.
    public static func attribute(_ name: String, in tag: String) -> String {
      TEIMarkup.attributes(in: tag)[name] ?? ""
    }

    /// XML 1.0 character validation error thrown by strict escaping helpers.
    public struct XMLCharacterError: Error, Sendable, Equatable {
      public let scalarValue: UInt32
      public let byteOffset: Int
    }

    /// Returns true iff `scalar` conforms to XML 1.0 Fifth Edition `Char` production:
    /// `#x9 | #xA | #xD | [#x20-#xD7FF] | [#xE000-#xFFFD] | [#x10000-#x10FFFF]`.
    public static func isValidXML10Scalar(_ scalar: Unicode.Scalar) -> Bool {
      let v = scalar.value
      return v == 0x09 || v == 0x0A || v == 0x0D
        || (v >= 0x20 && v <= 0xD7FF)
        || (v >= 0xE000 && v <= 0xFFFD)
        || (v >= 0x10000 && v <= 0x10FFFF)
    }

    /// Escapes XML text content, strictly encoding U+000D as `&#13;` (preserving CR under xml:space="preserve")
    /// and rejecting XML-illegal scalars with `XMLCharacterError`.
    public static func escapeXMLTextStrict(_ text: String) throws -> String {
      var out: [UInt8] = []
      out.reserveCapacity(text.utf8.count)
      var byteOffset = 0
      for scalar in text.unicodeScalars {
        guard isValidXML10Scalar(scalar) else {
          throw XMLCharacterError(scalarValue: scalar.value, byteOffset: byteOffset)
        }
        switch scalar.value {
        case 0x26: out.append(contentsOf: "&amp;".utf8)
        case 0x3C: out.append(contentsOf: "&lt;".utf8)
        case 0x3E: out.append(contentsOf: "&gt;".utf8)
        case 0x0D: out.append(contentsOf: "&#13;".utf8)
        default: out.append(contentsOf: scalar.utf8)
        }
        byteOffset += scalar.utf8.count
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Escapes XML attribute values, encoding U+0009 (`&#9;`), U+000A (`&#10;`), U+000D (`&#13;`),
    /// `&`, `<`, `>`, `"`, `'` and rejecting XML-illegal scalars.
    public static func escapeXMLAttributeStrict(_ value: String) throws -> String {
      var out: [UInt8] = []
      out.reserveCapacity(value.utf8.count)
      var byteOffset = 0
      for scalar in value.unicodeScalars {
        guard isValidXML10Scalar(scalar) else {
          throw XMLCharacterError(scalarValue: scalar.value, byteOffset: byteOffset)
        }
        switch scalar.value {
        case 0x26: out.append(contentsOf: "&amp;".utf8)
        case 0x3C: out.append(contentsOf: "&lt;".utf8)
        case 0x3E: out.append(contentsOf: "&gt;".utf8)
        case 0x22: out.append(contentsOf: "&quot;".utf8)
        case 0x27: out.append(contentsOf: "&apos;".utf8)
        case 0x09: out.append(contentsOf: "&#9;".utf8)
        case 0x0A: out.append(contentsOf: "&#10;".utf8)
        case 0x0D: out.append(contentsOf: "&#13;".utf8)
        default: out.append(contentsOf: scalar.utf8)
        }
        byteOffset += scalar.utf8.count
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Normalizes literal XML 1.0 §2.11 line endings (`\r\n` and standalone `\r`)
    /// to `\n` in a single UTF-8 byte pass without altering numeric character
    /// references or fusing adjacent combining marks.
    static func normalizingLineEndings(_ text: String) -> String {
      guard text.utf8.contains(0x0D) else { return text }
      let bytes = Array(text.utf8)
      let count = bytes.count
      var out: [UInt8] = []
      out.reserveCapacity(count)
      var i = 0
      while i < count {
        if bytes[i] == 0x0D {
          out.append(0x0A)
          i += (i + 1 < count && bytes[i + 1] == 0x0A) ? 2 : 1
        } else {
          let start = i
          while i < count && bytes[i] != 0x0D { i += 1 }
          out.append(contentsOf: bytes[start..<i])
        }
      }
      return String(decoding: out, as: UTF8.self)
    }

    private enum EntityDecodeMode {
      case entitiesOnly
      case textContent
      case attributeValue
    }

    /// The five XML named entities plus numeric character references (`&#DDD;`
    /// and `&#xHHH;`, lowercase `x` only per XML 1.0 §4.1), decoded in a single
    /// UTF-8 byte pass so `&amp;lt;` becomes `&lt;`, combining marks following
    /// `;` (e.g. `&#101;\u{0301}`) never fuse with the terminator, arbitrarily
    /// zero-padded numeric references decode without artificial length cutoffs,
    /// and numeric references outside the XML 1.0 `Char` production are left
    /// undecoded.
    public static func decodingEntities(_ text: String) -> String {
      decodeEntities(text, mode: .entitiesOnly)
    }

    /// Decodes XML element character data per XML 1.0 §2.11: literal `\r\n` and
    /// standalone `\r` normalize to `\n` before entity decoding, while numeric
    /// character references such as `&#13;` preserve their referenced scalars.
    static func decodingTextContent(_ text: String) -> String {
      decodeEntities(text, mode: .textContent)
    }

    /// Decodes an XML attribute value per XML 1.0 §2.11 and §3.3.3:
    /// literal `\r\n`, `\r`, `\n`, and `\t` normalize to single `0x20` spaces
    /// while numeric character references (`&#9;`, `&#10;`, `&#13;`) preserve
    /// their referenced scalars, and illegal XML 1.0 numeric refs are rejected.
    static func decodingAttributeValue(_ text: String) -> String {
      decodeEntities(text, mode: .attributeValue)
    }

    private static func decodeEntities(_ text: String, mode: EntityDecodeMode) -> String {
      let needsScan: Bool
      switch mode {
      case .entitiesOnly:
        needsScan = text.utf8.contains(0x26)
      case .textContent:
        needsScan = text.utf8.contains { $0 == 0x26 || $0 == 0x0D }
      case .attributeValue:
        needsScan = text.utf8.contains { $0 == 0x26 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
      }
      guard needsScan else { return text }
      let bytes = Array(text.utf8)
      let count = bytes.count
      var out: [UInt8] = []
      out.reserveCapacity(count)
      var i = 0
      while i < count {
        let b = bytes[i]
        if mode == .attributeValue && (b == 0x09 || b == 0x0A || b == 0x0D) {
          if b == 0x0D && i + 1 < count && bytes[i + 1] == 0x0A {
            i += 2
          } else {
            i += 1
          }
          out.append(0x20)
          continue
        }
        if mode == .textContent && b == 0x0D {
          if i + 1 < count && bytes[i + 1] == 0x0A {
            i += 2
          } else {
            i += 1
          }
          out.append(0x0A)
          continue
        }
        if b != 0x26 {
          let start = i
          switch mode {
          case .attributeValue:
            while i < count {
              let c = bytes[i]
              if c == 0x26 || c == 0x09 || c == 0x0A || c == 0x0D { break }
              i += 1
            }
          case .textContent:
            while i < count {
              let c = bytes[i]
              if c == 0x26 || c == 0x0D { break }
              i += 1
            }
          case .entitiesOnly:
            while i < count && bytes[i] != 0x26 { i += 1 }
          }
          out.append(contentsOf: bytes[start..<i])
          continue
        }
        let entityStart = i + 1
        if entityStart < count && bytes[entityStart] == 0x23 {  // '#'
          var p = entityStart + 1
          let isHex = p < count && bytes[p] == 0x78  // 'x'
          if isHex { p += 1 }
          let radix: UInt32 = isHex ? 16 : 10
          var code: UInt32 = 0
          var overflow = false
          var digitCount = 0
          while p < count {
            let d = bytes[p]
            let digit: UInt32
            if d >= 0x30 && d <= 0x39 {
              digit = UInt32(d - 0x30)
            } else if isHex && d >= 0x41 && d <= 0x46 {
              digit = UInt32(d - 0x41 + 10)
            } else if isHex && d >= 0x61 && d <= 0x66 {
              digit = UInt32(d - 0x61 + 10)
            } else {
              break
            }
            digitCount += 1
            if !overflow {
              let candidate = code * radix + digit
              if candidate > 0x10FFFF {
                overflow = true
              } else {
                code = candidate
              }
            }
            p += 1
          }
          if digitCount > 0 && !overflow && p < count && bytes[p] == 0x3B,  // ';'
            let scalar = UnicodeScalar(code),
            isValidXML10Scalar(scalar)
          {
            out.append(contentsOf: scalar.utf8)
            i = p + 1
            continue
          }
        } else {
          // Predefined XML entities are at most 4 ASCII bytes ("quot"/"apos").
          let maxEnd = min(count, entityStart + 5)
          var semi = entityStart
          while semi < maxEnd && bytes[semi] != 0x3B { semi += 1 }
          if semi < maxEnd && bytes[semi] == 0x3B {
            let len = semi - entityStart
            var decoded: UInt8?
            if len == 2 {
              if bytes[entityStart] == 0x6C && bytes[entityStart + 1] == 0x74 {
                decoded = 0x3C  // lt -> '<'
              } else if bytes[entityStart] == 0x67 && bytes[entityStart + 1] == 0x74 {
                decoded = 0x3E  // gt -> '>'
              }
            } else if len == 3 {
              if bytes[entityStart] == 0x61 && bytes[entityStart + 1] == 0x6D
                && bytes[entityStart + 2] == 0x70
              {
                decoded = 0x26  // amp -> '&'
              }
            } else if len == 4 {
              if bytes[entityStart] == 0x71 && bytes[entityStart + 1] == 0x75
                && bytes[entityStart + 2] == 0x6F && bytes[entityStart + 3] == 0x74
              {
                decoded = 0x22  // quot -> '"'
              } else if bytes[entityStart] == 0x61 && bytes[entityStart + 1] == 0x70
                && bytes[entityStart + 2] == 0x6F && bytes[entityStart + 3] == 0x73
              {
                decoded = 0x27  // apos -> '\''
              }
            }
            if let decoded {
              out.append(decoded)
              i = semi + 1
              continue
            }
          }
        }
        out.append(0x26)
        i = entityStart
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Text made safe to stand in an attribute value: the five XML entities
    /// plus `\t` (`&#9;`), `\n` (`&#10;`), and `\r` (`&#13;`) so XML attribute
    /// whitespace normalization preserves them verbatim.
    public static func escapingAttribute(_ text: String) -> String {
      guard text.utf8.contains(where: {
        $0 == 0x26 || $0 == 0x3C || $0 == 0x3E || $0 == 0x22 || $0 == 0x27
          || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D
      }) else {
        return text
      }
      var out: [UInt8] = []
      out.reserveCapacity(text.utf8.count + 16)
      for byte in text.utf8 {
        switch byte {
        case 0x26: out.append(contentsOf: "&amp;".utf8)
        case 0x3C: out.append(contentsOf: "&lt;".utf8)
        case 0x3E: out.append(contentsOf: "&gt;".utf8)
        case 0x22: out.append(contentsOf: "&quot;".utf8)
        case 0x27: out.append(contentsOf: "&apos;".utf8)
        case 0x09: out.append(contentsOf: "&#9;".utf8)
        case 0x0A: out.append(contentsOf: "&#10;".utf8)
        case 0x0D: out.append(contentsOf: "&#13;".utf8)
        default: out.append(byte)
        }
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Text made safe to stand in XML element character data: escapes `&`, `<`,
    /// `>`, and `\r` (`&#13;`) while preserving `\t` and `\n`.
    public static func escapingText(_ text: String) -> String {
      guard text.utf8.contains(where: { $0 == 0x26 || $0 == 0x3C || $0 == 0x3E || $0 == 0x0D }) else {
        return text
      }
      var out: [UInt8] = []
      out.reserveCapacity(text.utf8.count + 16)
      for byte in text.utf8 {
        switch byte {
        case 0x26: out.append(contentsOf: "&amp;".utf8)
        case 0x3C: out.append(contentsOf: "&lt;".utf8)
        case 0x3E: out.append(contentsOf: "&gt;".utf8)
        case 0x0D: out.append(contentsOf: "&#13;".utf8)
        default: out.append(byte)
        }
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Clip immutable markup without losing its structural ancestors. The
    /// selected characters are unchanged; only ancestor tags are repeated and
    /// closed at the boundary, so a page split inside a div remains XML.
    static func balancedSlice(of markup: String, range selected: Range<String.Index>) -> String {
      balancedSlices(of: markup, ranges: [selected])[0]
    }

    /// Ordered, disjoint slices share one tokenization and one ancestor walk,
    /// so indexing a large book does not parse the whole book once per page.
    static func balancedSlices(of markup: String, ranges selected: [Range<String.Index>]) -> [String] {
      let tokens = TEIMarkup.tagRanges(in: markup)
      var stack: [(name: String, tag: String)] = []
      func read(_ range: Range<String.Index>) {
        let tag = String(markup[range])
        guard !tag.hasPrefix("<!"), !tag.hasPrefix("<?"), !tag.hasSuffix("/>") else { return }
        let closing = tag.hasPrefix("</")
        let name = String(tag.dropFirst(closing ? 2 : 1).prefix { !$0.isWhitespace && $0 != "/" && $0 != ">" })
        if closing {
          if let index = stack.lastIndex(where: { $0.name == name }) { stack.removeSubrange(index...) }
        } else { stack.append((name, tag)) }
      }
      var index = 0
      return selected.map { range in
        while index < tokens.count && tokens[index].upperBound <= range.lowerBound {
          read(tokens[index])
          index += 1
        }
        let prefix = stack.map(\.tag).joined()
        while index < tokens.count && tokens[index].lowerBound < range.upperBound {
          read(tokens[index])
          index += 1
        }
        return prefix + markup[range] + stack.reversed().map { "</\($0.name)>" }.joined()
      }
    }

    /// Returns the opening tag and raw qualified name of the first TEI element
    /// matching `name`, ignoring comments, processing instructions, CDATA, and
    /// non-TEI namespaces while preserving namespace declarations on the tag.
    static func openingElement(_ name: String, in markup: String) -> (tag: String, rawName: String)? {
      var ns = TEIMarkup.NamespaceStack()
      for range in TEIMarkup.tagRanges(in: markup) {
        let token = markup[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if info.isClosing {
          ns.pop(rawName: info.rawName, localName: info.name)
          continue
        }
        if ns.frames.count >= TEIMarkup.maxNestingDepth { return nil }
        let parsedAttrs = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token) ? TEIMarkup.attributes(in: token) : nil
        let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)
        if info.name == name && isTEI {
          return (String(token), info.rawName)
        }
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
      }
      return nil
    }

    static func opening(_ name: String, in markup: String) -> String? {
      openingElement(name, in: markup)?.tag
    }

    /// The outer text, including title pages and other front/back matter.
    /// Nested floating texts remain within their containing page.
    public static func text(of xml: String) -> String? {
      textRange(of: xml).map { String(xml[$0]) }
    }

    /// Where the outer text's content stands in `xml`: after its opening
    /// tag, up to its closing one (or the end); nil without one.
    public static func textRange(of xml: String) -> Range<String.Index>? {
      guard let found = TEIMarkup.elementContentRange(named: "text", in: xml, teiOnly: true),
        !found.isSelfClosing, found.range.lowerBound < found.range.upperBound
      else { return nil }
      return found.range
    }
  }
  /// A line of `XMLFormatter.prettified`'s layout, before it is joined: a
  /// tag or a whole element kept on one line, its depth, the white space
  /// that stood before it, and what stands at each of its edges for a
  /// reading (`TEIRenderer`) and for the projection anchors count words in
  /// (`TEIProjection`).
  struct PrettyItem {
    /// For a reading.
    enum Reading {
      /// A line starts here: a block's tag, a line break.
      case block
      /// Prints nothing: an inline element's tag, a comment.
      case silent
      /// Prints text.
      case text
    }

    /// For the projection: what the character beside the edge is.
    enum Projection {
      /// Not a letter: a line end (after a line-starting block, at a line
      /// break), a gap's mark.
      case separator
      /// Nothing.
      case silent
      /// A word's own (`<w>`, `<m>`): its letters are its word, whatever
      /// stands beside them.
      case word
      /// Text that may be a letter.
      case text
    }

    let text: String
    let indent: Int
    let space: String
    let reading: (left: Reading, right: Reading)
    let projection: (left: Projection, right: Projection)

    /// Whether a break may be put before `index` where the markup had no
    /// white space: only where it changes neither the reading nor any
    /// anchor's word. A reading starts a line on one side (a block or the
    /// fragment's edge reached across what prints
    /// nothing), so the space is no space; and the projection has no letter
    /// on one side—or a word's own on both—so no word is split or joined.
    static func breakable(before index: Int, in items: [PrettyItem]) -> Bool {
      // Leftward, the right edges; rightward, the left edges. Existing white
      // space separates words but cannot move across an inline style boundary.
      var readingLeft = Reading.block
      var projectionLeft = Projection.separator
      var resolvedReading = false
      var resolvedProjection = false
      var left = index - 1
      while left >= 0, !(resolvedReading && resolvedProjection) {
        let item = items[left]
        if !resolvedReading, item.reading.right != .silent {
          readingLeft = item.reading.right
          resolvedReading = true
        }
        if !resolvedProjection, item.projection.right != .silent {
          projectionLeft = item.projection.right
          resolvedProjection = true
        }
        if !item.space.isEmpty {
          if !resolvedReading { readingLeft = .text }
          if !resolvedProjection { projectionLeft = .separator }
          break
        }
        left -= 1
      }
      var readingRight = Reading.block
      var projectionRight = Projection.separator
      resolvedReading = false
      resolvedProjection = false
      var right = index
      while right < items.count, !(resolvedReading && resolvedProjection) {
        let item = items[right]
        if right > index, !item.space.isEmpty {
          if !resolvedReading { readingRight = .text }
          break
        }
        if !resolvedReading, item.reading.left != .silent {
          readingRight = item.reading.left
          resolvedReading = true
        }
        if !resolvedProjection, item.projection.left != .silent {
          projectionRight = item.projection.left
          resolvedProjection = true
        }
        right += 1
      }
      let reading = readingLeft == .block || readingRight == .block
      let projection =
        projectionLeft == .separator || projectionRight == .separator
        || (projectionLeft == .word && projectionRight == .word)
      return reading && projection
    }

    /// Precomputes `breakable(before: index, in: items)` for every index in
    /// `items` in two O(N) passes so long runs of `.silent` items (such as
    /// consecutive XML comments) never trigger quadratic rescanning.
    static func breakability(in items: [PrettyItem]) -> [Bool] {
      let count = items.count
      guard count > 0 else { return [] }
      var leftReading = [Reading](repeating: .block, count: count)
      var leftProjection = [Projection](repeating: .separator, count: count)
      var rPrev = Reading.block
      var pPrev = Projection.separator
      for index in 0..<count {
        let item = items[index]
        let incomingR: Reading = item.space.isEmpty ? rPrev : .text
        let incomingP: Projection = item.space.isEmpty ? pPrev : .separator
        let rOut = item.reading.right != .silent ? item.reading.right : incomingR
        let pOut = item.projection.right != .silent ? item.projection.right : incomingP
        leftReading[index] = rOut
        leftProjection[index] = pOut
        rPrev = rOut
        pPrev = pOut
      }
      var result = [Bool](repeating: false, count: count)
      result[0] = true
      var rAfter = Reading.block
      var pAfter = Projection.separator
      for index in stride(from: count - 1, through: 1, by: -1) {
        let item = items[index]
        let rHere = item.reading.left != .silent ? item.reading.left : rAfter
        let pHere = item.projection.left != .silent ? item.projection.left : pAfter
        let lr = leftReading[index - 1]
        let lp = leftProjection[index - 1]
        let reading = lr == .block || rHere == .block
        let projection = lp == .separator || pHere == .separator || (lp == .word && pHere == .word)
        result[index] = reading && projection
        if !item.space.isEmpty {
          rAfter = .text
          pAfter = .separator
        } else {
          rAfter = rHere
          pAfter = pHere
        }
      }
      return result
    }
  }

  /// The markup as a tree for `XMLFormatter.prettified`, every token kept
  /// as written.
  final class PrettyNode {
    enum Kind {
      case element
      case text
      /// CDATA: text as a reader reads it.
      case cdata
      /// A comment, a processing instruction, a declaration.
      case other
    }

    /// Elements a reading starts a new line at (`TEIRenderer`'s blocks and
    /// line breaks), or reads apart (a table's cells, a figure's
    /// description), or does not read at all (the facsimile, the header).
    /// An anonymous block (`ab`) is one (`TEIRenderer`'s `case "ab"`): a
    /// line starts at it, so Hamlet Q1's pages, a run of `<ab>`s, lay out
    /// one a line.
    static let blocks: Set<String> = [
      "p", "ab", "lg", "l", "head", "div", "speaker", "stage", "fw", "item", "note", "lb", "cb", "pb", "gap", "table",
      "row", "cell", "figure", "figDesc", "desc", "facsimile", "teiHeader", "standOff", "docTitle", "titlePart",
      "docImprint", "byline", "epigraph", "argument", "imprimatur",
    ]
    /// A title page's parts that are blocks only standing in its structure
    /// (`TEIRenderer.titlePageStructure`), phrases within a byline or an
    /// imprint.
    static let titlePageParts: Set<String> = ["docAuthor", "docDate", "docEdition"]
    /// What the projection ends a line after (`TEIProjection.lineStarts`):
    /// after one closes, the next character is no letter.
    static let lineStarts: Set<String> = ["l", "p", "head", "item", "note", "fw", "cell", "ab"]
    /// What the projection leaves out: nothing in it is a word.
    static let unprojected: Set<String> = [
      "teiHeader", "facsimile", "standOff", "supplied", "reg", "expan", "corr", "ex", "figDesc", "desc",
    ]
    /// Elements whose content model in the TEI P5 Guidelines holds no text
    /// (no `textNode` in it, directly or through `macro.paraContent`,
    /// `macro.phraseSeq` or `macro.specialPara`): their white space is
    /// insignificant, so each child may stand on a line of its own. The
    /// structural ones; phrase-level element-only elements (`choice`,
    /// `app`, `subst`) stand inside mixed content, which is kept as
    /// written, so they are never laid out.
    static let elementOnly: Set<String> = [
      // The document and its divisions.
      "TEI", "teiCorpus", "text", "front", "body", "back", "group", "floatingText",
      "div", "div1", "div2", "div3", "div4", "div5", "div6", "div7",
      // Verse, drama, title pages, quotes, lists, tables, figures.
      "lg", "sp", "spGroup", "castList", "castGroup", "titlePage", "docTitle", "epigraph", "argument", "cit",
      "list", "listBibl", "listPerson", "listPlace", "table", "row", "figure", "entry", "superEntry",
      // The facsimile and stand-off markup.
      "facsimile", "surface", "surfaceGrp", "zone", "standOff",
      // The header.
      "teiHeader", "fileDesc", "titleStmt", "editionStmt", "publicationStmt", "seriesStmt", "notesStmt",
      "sourceDesc", "encodingDesc", "tagsDecl", "profileDesc", "revisionDesc", "respStmt", "langUsage", "textClass",
      "biblStruct", "analytic", "monogr", "imprint", "listChange",
    ]
    /// Elements kept whole whatever they hold: a formula reads as its
    /// MathML, white space and all, and a word's surface is everything in
    /// it, white space too, as an anchor names it. A choice stays whole so
    /// an unselected reading cannot introduce breaks into its surface.
    static let whole: Set<String> = ["formula", "math", "w", "m", "pc", "choice"]

    let kind: Kind
    let name: String
    /// The text as written: a text node's, or an element's opening tag
    /// (empty for one whose opening the fragment cut off; for a paired empty
    /// milestone, the full opening-through-closing token span).
    let raw: String
    /// The opening tag alone (excluding any comments or closing tag fused into
    /// a paired empty milestone), used for attribute inspection.
    let openTag: String
    /// The closing tag; nil for an empty element or one left open.
    var close: String?
    var children: [PrettyNode] = []
    let selfClosing: Bool
    let isTEI: Bool
    /// Maximum element subtree height beneath this node (0 for a leaf).
    var height = 0
    /// True when parsing stopped because element nesting (including repeated
    /// unmatched closing tags) exceeded `TEIMarkup.maxNestingDepth`.
    var exceededNestingLimit = false
    /// True when at least one inherited open ancestor remains unclosed at the
    /// end of the fragment and is non-TEI, in `PrettyNode.whole`, or outside
    /// `PrettyNode.elementOnly`, so top-level inter-word whitespace is
    /// significant mixed content and must be preserved verbatim.
    var preservesInheritedMixedContent = false
    /// Cached bottom-up subtree metrics: eliminates O(2^depth) edge recursion.
    private var cachedPrintsText: Bool?
    private var cachedEdges: (PrettyItem.Projection, PrettyItem.Projection)?

    init(
      kind: Kind, name: String = "", raw: String, openTag: String? = nil,
      selfClosing: Bool = false, isTEI: Bool = true
    ) {
      self.kind = kind
      self.name = name
      self.raw = raw
      self.openTag = openTag ?? raw
      self.selfClosing = selfClosing
      self.isTEI = isTEI
    }

    /// The name without its prefix (`tei:p` is `p`).
    var localName: String {
      guard isTEI else { return "" }
      return name.split(separator: ":").last.map(String.init) ?? name
    }

    /// Whether this node holds text of its own, not only XML whitespace.
    /// Nonbreaking spaces remain text, just as the renderer reads them.
    var holdsText: Bool {
      children.contains {
        ($0.kind == .text && $0.raw.contains { !PrettyNode.isSpace($0) }) || $0.kind == .cdata
      }
    }

    /// Computes and caches `printsText` and `edges` for this node and all
    /// descendants in one iterative bottom-up post-order pass (`O(N)` visits).
    func computeSubtreeMetrics() {
      var stack: [(node: PrettyNode, expanded: Bool)] = [(self, false)]
      while let entry = stack.popLast() {
        let node = entry.node
        if node.cachedEdges != nil && node.cachedPrintsText != nil { continue }
        if entry.expanded || node.kind != .element || node.children.isEmpty {
          let prints: Bool
          let computedEdges: (PrettyItem.Projection, PrettyItem.Projection)
          switch node.kind {
          case .other:
            prints = false
            computedEdges = (.silent, .silent)
          case .cdata:
            prints = true
            computedEdges = (.text, .text)
          case .text:
            prints = true
            let space: (Character) -> Bool = PrettyNode.isSpace
            if let first = node.raw.first, let last = node.raw.last {
              computedEdges = (space(first) ? .separator : .text, space(last) ? .separator : .text)
            } else {
              computedEdges = (.silent, .silent)
            }
          case .element:
            var anyPrints = false
            for child in node.children {
              if child.cachedPrintsText == true {
                anyPrints = true
                break
              }
            }
            prints = anyPrints
            let local = node.localName
            if node.breaksLine || local == "gap" || local == "figure" {
              computedEdges = (.separator, .separator)
            } else if PrettyNode.unprojected.contains(local) || !prints {
              computedEdges = (.silent, .silent)
            } else if local == "w" || local == "m" {
              computedEdges = (.word, .word)
            } else {
              var left = PrettyItem.Projection.silent
              for child in node.children {
                let edge = child.cachedEdges?.0 ?? .silent
                if edge != .silent { left = edge; break }
              }
              var right = PrettyItem.Projection.silent
              for child in node.children.reversed() {
                let edge = child.cachedEdges?.1 ?? .silent
                if edge != .silent { right = edge; break }
              }
              if PrettyNode.lineStarts.contains(local) { right = .separator }
              computedEdges = (left, right)
            }
          }
          node.cachedPrintsText = prints
          node.cachedEdges = computedEdges
        } else {
          stack.append((node, true))
          for child in node.children.reversed() where child.cachedEdges == nil || child.cachedPrintsText == nil {
            stack.append((child, false))
          }
        }
      }
    }

    /// Whether it prints any text, white space included, anywhere in it.
    var printsText: Bool {
      if let cachedPrintsText { return cachedPrintsText }
      computeSubtreeMetrics()
      return cachedPrintsText ?? false
    }

    /// A stretch of mixed content as `printedLines` lays it out.
    enum Piece {
      /// Text: its white space is laid out.
      case text(String)
      /// What may print, kept as written: an opening tag (whether a reading
      /// starts a line at it), CDATA, a comment, a word, a formula,
      /// anything under `xml:space="preserve"`.
      case content(String, block: Bool)
      /// A closing tag, and whether a reading starts a line after it.
      case close(String, block: Bool)
      /// `<lb/>`, `<pb/>`, `<cb/>`; whether a line break may be put after it
      /// where none stands (`PrettyNode.opensRow`).
      case lineBreak(String, opensRow: Bool)

      /// Whether a reading starts a line at it: a block's tag. A break
      /// starts one only after it, which `printedLines` keeps as pending.
      var startsLine: Bool {
        switch self {
        case .content(_, let block), .close(_, let block): return block
        case .lineBreak, .text: return false
        }
      }
    }

    /// Kept as written: a word or a formula (`whole`), or what says its
    /// white space is its own.
    var keepsItsSpace: Bool {
      !isTEI || PrettyNode.whole.contains(localName) || XMLFormatter.attribute("xml:space", in: openTag) == "preserve"
    }

    /// Whether a line break may be put after this break where none stands:
    /// one that changes neither the reading nor any anchor's word. A reading
    /// starts a line after every `<lb/>`, `<pb/>` and `<cb/>`, so white space
    /// there is no space (`TEIRenderer.spaced`), as TEI reads white space
    /// beside a break; the projection anchors count in (`TEIProjection`)
    /// counts it as written, though, and ends a line only at an `<lb/>` or
    /// a `<pb/>` without `break="no"`, so only there is a put line break
    /// not inside a word.
    var opensRow: Bool {
      ["lb", "pb"].contains(localName) && XMLFormatter.attribute("break", in: openTag) != "no"
    }

    /// Its content as pieces, in document order; `parent` the local name of
    /// the element it stands in.
    func flattened(in parent: String, into pieces: inout [Piece]) {
      switch kind {
      case .text: pieces.append(.text(raw))
      case .cdata, .other: pieces.append(.content(raw, block: false))
      case .element:
        let block = isBlock(in: parent)
        if ["lb", "pb", "cb"].contains(localName), selfClosing {
          pieces.append(.lineBreak(verbatim, opensRow: opensRow))
        } else if keepsItsSpace {
          pieces.append(.content(verbatim, block: block))
        } else {
          if !raw.isEmpty { pieces.append(.content(raw, block: block)) }
          for child in children { child.flattened(in: localName, into: &pieces) }
          if let close { pieces.append(.close(close, block: block)) }
        }
      }
    }

    /// Mixed content laid out one printed line a row (user, 2026-10-12):
    /// a line break follows each `<lb/>`, `<pb/>` and `<cb/>` (after the
    /// tags that close there): the white space standing there becomes one,
    /// and one is put where none stands if `opensRow`. A run of white space
    /// that breaks a line where a reading starts one anyway (beside a
    /// block's tag: a verse line's, a paragraph's) stays one line break;
    /// every other—a model's soft wrap within a printed line—becomes one
    /// space. Rows start at the margin; the element's closing tag, on a row
    /// of its own, stands at `depth`, as design-notes/canvas-5-markup.xml
    /// lays a title page out. Other white space is kept as written, and so
    /// is everything under `xml:space="preserve"` and in a word or a
    /// formula (`whole`). A reading reads the same: white space at a line's
    /// edge is none, and a line break is white space as a space is.
    func printedLines(at depth: Int, in parent: String) -> String {
      guard kind == .element, !keepsItsSpace else { return verbatim }
      var pieces: [Piece] = []
      for child in children { child.flattened(in: localName, into: &pieces) }
      let block = isBlock(in: parent)
      let closing = "\n" + String(repeating: "  ", count: max(depth, 0))
      let breaks: (Character) -> Bool = { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
      var out = raw
      // After a break: whether a line break may be put where none stands;
      // nil where no break is pending.
      var pending: Bool?
      for (index, piece) in pieces.enumerated() {
        switch piece {
        case .close(let tag, _):
          out += tag
        case .content(let text, _):
          if pending == true { out += "\n" }
          pending = nil
          out += text
        case .lineBreak(let tag, let opensRow):
          if pending == true { out += "\n" }
          out += tag
          pending = opensRow
        case .text(let text):
          // Whether a reading starts a line before it and after it: at a
          // block's tag, or at this element's edge if it is one.
          let before = index == 0 ? block : pieces[index - 1].startsLine
          let last = index == pieces.count - 1
          let after = last ? block : pieces[index + 1].startsLine
          let lead = text.prefix(while: PrettyNode.isSpace)
          let rest = text.dropFirst(lead.count)
          let body = rest.reversed().drop(while: PrettyNode.isSpace).reversed()
          let trail = rest.dropFirst(body.count)
          // A run of white space alone ends where the text does.
          let ends = body.isEmpty && last
          let breaking = lead.contains(where: breaks)
          if pending == true || (breaking && (pending == false || before || (body.isEmpty && after))) {
            out += ends ? closing : "\n"
          } else {
            out += PrettyNode.joiningLines(String(lead))
          }
          pending = nil
          guard !body.isEmpty else { continue }
          out += PrettyNode.joiningLines(String(body))
          if trail.contains(where: breaks) && after {
            out += last ? closing : "\n"
          } else {
            out += PrettyNode.joiningLines(String(trail))
          }
        }
      }
      return out + (close ?? "")
    }

    /// XML white space. Each a Character of its own: `" \t\r\n"` holds
    /// "\r\n" as one Character, and no "\n" alone.
    static func isSpace(_ character: Character) -> Bool {
      character == " " || character == "\t" || character == "\n" || character == "\r" || character == "\r\n"
    }

    /// `text` with each run of XML white space holding a line break made one
    /// space; runs with none are kept.
    static func joiningLines(_ text: String) -> String {
      let breaks: (Character) -> Bool = { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
      guard text.contains(where: breaks) else { return text }
      var out = ""
      var run = ""
      func flush() {
        out += run.contains(where: breaks) ? " " : run
        run = ""
      }
      for character in text {
        if isSpace(character) {
          run.append(character)
        } else {
          flush()
          out.append(character)
        }
      }
      flush()
      return out
    }

    /// Exactly as written (iterative to prevent stack exhaustion on deep subtrees).
    var verbatim: String {
      enum Work {
        case node(PrettyNode, Int)
        case text(String)
      }
      var out = ""
      var stack: [Work] = [.node(self, 0)]
      while let item = stack.popLast() {
        switch item {
        case .text(let s):
          out += s
        case .node(let node, let depth):
          guard node.kind == .element else {
            out += node.raw
            continue
          }
          out += node.raw
          if let close = node.close {
            stack.append(.text(close))
          }
          if depth <= TEIMarkup.maxNestingDepth {
            for child in node.children.reversed() {
              stack.append(.node(child, depth + 1))
            }
          }
        }
      }
      return out
    }

    /// Whether a reading starts a line at it, standing in `parent`.
    func isBlock(in parent: String) -> Bool {
      PrettyNode.blocks.contains(localName)
        || (PrettyNode.titlePageParts.contains(localName) && TEIRenderer.titlePageStructure.contains(parent))
        || (localName == "milestone" && XMLFormatter.attribute("unit", in: openTag) == "document")
    }

    /// A line break the projection ends a line at: not one inside a word.
    var breaksLine: Bool {
      ["lb", "pb"].contains(localName) && XMLFormatter.attribute("break", in: openTag) != "no"
    }

    /// Kept exactly as written: its content model is not element-only (the
    /// fragment's root aside), it holds text anyway, or nothing to lay out,
    /// or says its white space is its own (`xml:space="preserve"`).
    var isWhole: Bool {
      selfClosing || holdsText || PrettyNode.whole.contains(localName)
        || !(name.isEmpty || PrettyNode.elementOnly.contains(localName))
        || XMLFormatter.attribute("xml:space", in: openTag) == "preserve"
        || !children.contains { $0.kind == .element || $0.kind == .other }
    }

    /// This node's lines, children one deeper; `pending` is the white space
    /// read since the last line; `parent` the local name of the element it
    /// stands in ("root" at the top, as `TEIMarkup` names it).
    func lay(
      at depth: Int, in parent: String, firstOfSpeech: Bool = false, unread: Bool = false,
      keepingMixedContent: Bool = false, into items: inout [PrettyItem], pending: inout String
    ) {
      func add(
        _ text: String, _ indent: Int, reading: (PrettyItem.Reading, PrettyItem.Reading),
        projection: (PrettyItem.Projection, PrettyItem.Projection)
      ) {
        items.append(.init(text: text, indent: indent, space: pending, reading: reading, projection: projection))
        pending = ""
      }
      switch kind {
      case .text: pending += raw
      case .cdata: add(raw, depth, reading: (.text, .text), projection: (.text, .text))
      case .other: add(raw, depth, reading: (.silent, .silent), projection: (.silent, .silent))
      case .element:
        let name = localName
        let unread = unread || ["teiHeader", "facsimile", "standOff", "tagsDecl", "rendition"].contains(name)
        let block = unread || isBlock(in: parent)
        let figure = name == "figure"
        if isWhole {
          let prints = printsText
          let reading: PrettyItem.Reading = block ? .block : (prints ? .text : .silent)
          var projection = unread ? (.separator, .separator) : edges
          if firstOfSpeech { projection.1 = .separator }
          // Mixed content as written (`XMLFormatter.formatted`), or one
          // printed line a row (`prettified`).
          add(
            keepingMixedContent ? verbatim : printedLines(at: depth, in: parent), depth,
            reading: (reading, reading), projection: projection)
          return
        }
        let reading: PrettyItem.Reading = block ? .block : .silent
        if !raw.isEmpty {
          let edge: PrettyItem.Projection = figure || unread ? .separator : .silent
          add(raw, depth, reading: (reading, reading), projection: (edge, edge))
        }
        // A speech's first child ends a line too (`TEIProjection`).
        let first = name == "sp" ? children.firstIndex { $0.kind == .element } : nil
        for (index, child) in children.enumerated() {
          child.lay(
            at: depth + 1, in: name.isEmpty ? "root" : name, firstOfSpeech: index == first, unread: unread,
            keepingMixedContent: keepingMixedContent, into: &items, pending: &pending)
        }
        if let close {
          let edge: PrettyItem.Projection =
            figure || unread || firstOfSpeech || PrettyNode.lineStarts.contains(name) ? .separator : .silent
          add(close, depth, reading: (reading, reading), projection: (edge, edge))
        }
      }
    }

    /// What stands at each edge of this node kept whole, for the
    /// projection: cached in one bottom-up post-order pass.
    var edges: (PrettyItem.Projection, PrettyItem.Projection) {
      if let cachedEdges { return cachedEdges }
      computeSubtreeMetrics()
      return cachedEdges ?? (.silent, .silent)
    }

    private static func isXMLComment(_ slice: Substring) -> Bool {
      let utf8 = slice.utf8
      guard utf8.count >= 7 else { return false }
      let open: [UInt8] = [0x3C, 0x21, 0x2D, 0x2D]  // <!--
      let close: [UInt8] = [0x2D, 0x2D, 0x3E]       // -->
      var cur = utf8.startIndex
      for b in open {
        guard utf8[cur] == b else { return false }
        utf8.formIndex(after: &cur)
      }
      var tail = utf8.endIndex
      for b in close.reversed() {
        utf8.formIndex(before: &tail)
        guard utf8[tail] == b else { return false }
      }
      return true
    }

    /// The markup's tree, under a root of no name. A closing tag of nothing
    /// open closes an element whose opening the fragment cut off: what came
    /// before it in its parent is its content.
    static func tree(of markup: String, namespaces: TEIMarkup.NamespaceStack = .init()) -> PrettyNode {
      let root = PrettyNode(kind: .element, raw: "")
      var stack = [root]
      var ns = namespaces
      var openAncestors = namespaces.frames
      let ranges = TEIMarkup.tokenRanges(in: markup)
      var cursor = 0
      while cursor < ranges.count {
        let parent = stack[stack.count - 1]
        let range = ranges[cursor]
        cursor += 1
        let token = markup[range]
        guard let info = TEIMarkup.tagInfo(of: token) else {
          let kind: Kind
          if token.utf8.starts(with: "<![CDATA[".utf8) {
            kind = .cdata
          } else if token.utf8.starts(with: "<!".utf8) || token.utf8.starts(with: "<?".utf8) {
            kind = .other
          } else {
            kind = .text
          }
          parent.children.append(PrettyNode(kind: kind, raw: String(token)))
          continue
        }
        let tei = ns.consume(info, token: token)
        let name = info.rawName
        var tag = String(token)
        if info.isClosing {
          if let index = stack.lastIndex(where: { $0.name == name }), index > 0 {
            stack[index].close = tag
            for k in stride(from: stack.count - 1, through: index, by: -1) {
              let childHeight = stack[k].height + 1
              if childHeight > stack[k - 1].height {
                stack[k - 1].height = childHeight
              }
            }
            stack.removeSubrange(index...)
          } else {
            let newParentHeight = parent.height + 1
            if (stack.count - 1) + newParentHeight > TEIMarkup.maxNestingDepth {
              root.exceededNestingLimit = true
              root.children = []
              return root
            }
            let cut = PrettyNode(kind: .element, name: name, raw: "", isTEI: tei)
            cut.children = parent.children
            cut.close = tag
            cut.height = parent.height
            parent.children = [cut]
            parent.height = newParentHeight
            if stack.count == 1, let ancestorIdx = openAncestors.lastIndex(where: { $0.rawName == name }) {
              openAncestors.removeSubrange(ancestorIdx...)
            }
          }
          continue
        }
        if stack.count > TEIMarkup.maxNestingDepth {
          root.exceededNestingLimit = true
          root.children = []
          return root
        }
        let empty = tei && TEIMarkup.emptyElements.contains(info.name)
        let selfClosing = info.isSelfClosing || empty
        let openTag = tag
        // A paired milestone is one printed break. Consume any intervening XML
        // whitespace and comments through the matching qualified closing tag so
        // its close never captures preceding siblings as an unmatched boundary.
        if empty && !info.isSelfClosing {
          var next = cursor
          while next < ranges.count {
            let candidate = markup[ranges[next]]
            if candidate.utf8.allSatisfy(TEIMarkup.isXMLSpace) || Self.isXMLComment(candidate) {
              next += 1
            } else {
              break
            }
          }
          if next < ranges.count, let close = TEIMarkup.tagInfo(of: markup[ranges[next]]),
            close.isClosing, close.rawName == name
          {
            tag = String(markup[range.lowerBound..<ranges[next].upperBound])
            cursor = next + 1
          }
        }
        let element = PrettyNode(
          kind: .element, name: name, raw: tag, openTag: openTag, selfClosing: selfClosing, isTEI: tei)
        parent.children.append(element)
        if selfClosing {
          if parent.height < 1 { parent.height = 1 }
        } else {
          stack.append(element)
        }
      }
      root.preservesInheritedMixedContent = openAncestors.contains { frame in
        !frame.isTEI || PrettyNode.whole.contains(frame.localName) || !PrettyNode.elementOnly.contains(frame.localName)
      }
      root.computeSubtreeMetrics()
      return root
    }
  }
#endif
