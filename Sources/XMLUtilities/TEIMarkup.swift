#if SERVER
  import Foundation

  /// A tolerant fragment reader. A facsimile boundary can split an outer div,
  /// so an XML document parser would reject otherwise usable page fragments.
  /// Only text and attributes are retained; declarations never load resources.
  enum TEIMarkup {
    enum Node {
      case text(String)
      case element(Element)
    }

    final class Element {
      let name: String
      let attributes: [String: String]
      var children: [Node] = []
      /// Where each text child starts in the page's projection
      /// (`TEIProjection`), by its index among the children, and whether the
      /// projection counts it; filled only when a reading is highlighted.
      var projected: [Int: TEIProjection.Position] = [:]
      /// Where the element starts in the projection, likewise.
      var projectedStart: Int?
      /// Counted characters synthesized by the projection, such as a gap.
      var projectedSynthetic: Range<Int>?

      init(name: String, attributes: [String: String] = [:]) {
        self.name = name
        self.attributes = attributes
      }

      func attribute(_ name: String) -> String { attributes[name] ?? "" }

      var textContent: String {
        children.map { node in
          switch node {
          case .text(let text): return text
          case .element(let child): return child.textContent
          }
        }.joined()
      }

      var elements: [Element] {
        children.compactMap {
          if case .element(let element) = $0 { return element }
          return nil
        }
      }
    }

    /// Quoted XML attributes, including whitespace around `=`. Both the
    /// fragment reader and formatter use these boundaries and entity rules.
    static func attributes(in tag: String) -> [String: String] {
      attributes(in: tag[...])
    }

    private static func isXMLSpace(_ byte: UInt8) -> Bool {
      byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C || byte == 0x0B
    }

    private static func isAttributeKeyStop(_ byte: UInt8) -> Bool {
      isXMLSpace(byte) || byte == 0x3D || byte == 0x3C || byte == 0x3E || byte == 0x2F
    }

    private static func attributes(in tag: Substring) -> [String: String] {
      let utf8 = tag.utf8
      var i = utf8.startIndex
      let end = utf8.endIndex
      var values: [String: String] = [:]
      while i < end {
        while i < end && isAttributeKeyStop(utf8[i]) { utf8.formIndex(after: &i) }
        guard i < end else { break }
        let keyStart = i
        while i < end && !isAttributeKeyStop(utf8[i]) { utf8.formIndex(after: &i) }
        let keyEnd = i
        while i < end && isXMLSpace(utf8[i]) { utf8.formIndex(after: &i) }
        guard i < end, utf8[i] == 0x3D else { continue }
        utf8.formIndex(after: &i)
        while i < end && isXMLSpace(utf8[i]) { utf8.formIndex(after: &i) }
        guard i < end else { break }
        let quote = utf8[i]
        guard quote == 0x22 || quote == 0x27 else { continue }
        utf8.formIndex(after: &i)
        let valueStart = i
        while i < end && utf8[i] != quote { utf8.formIndex(after: &i) }
        guard i < end else { break }
        let valueEnd = i
        utf8.formIndex(after: &i)
        let key = String(tag[keyStart..<keyEnd])
        values[key] = XMLFormatter.decodingEntities(String(tag[valueStart..<valueEnd]))
      }
      return values
    }

    /// Ranges of every comment, CDATA section, and XML tag in `markup`,
    /// scanned in one linear UTF-8 pass without regex backtracking.
    static func tagRanges(in markup: String) -> [Range<String.Index>] {
      tokenRanges(in: markup, includeText: false)
    }

    /// Ranges of every comment, CDATA section, XML tag, and optionally text
    /// run in `markup`, scanned in one linear UTF-8 pass without regex
    /// backtracking.
    static func tokenRanges(in markup: String, includeText: Bool = true) -> [Range<String.Index>] {
      let utf8 = markup.utf8
      var i = utf8.startIndex
      let end = utf8.endIndex
      var ranges: [Range<String.Index>] = []

      func hasPrefix(_ bytes: [UInt8], at pos: String.UTF8View.Index) -> Bool {
        var cur = pos
        for byte in bytes {
          guard cur < end, utf8[cur] == byte else { return false }
          utf8.formIndex(after: &cur)
        }
        return true
      }

      func find(_ needle: [UInt8], from pos: String.UTF8View.Index) -> String.UTF8View.Index? {
        var cur = pos
        let first = needle[0]
        while cur < end {
          if utf8[cur] == first && hasPrefix(needle, at: cur) { return cur }
          utf8.formIndex(after: &cur)
        }
        return nil
      }

      let commentOpen: [UInt8] = [0x3C, 0x21, 0x2D, 0x2D]
      let commentClose: [UInt8] = [0x2D, 0x2D, 0x3E]
      let cdataOpen: [UInt8] = [0x3C, 0x21, 0x5B, 0x43, 0x44, 0x41, 0x54, 0x41, 0x5B]
      let cdataClose: [UInt8] = [0x5D, 0x5D, 0x3E]

      // Precompute last positions of `>`, `"`, `'` once in O(n) so malformed
      // unclosed `<` or unclosed quotes never trigger O(n^2) rescanning.
      var lastClose: String.UTF8View.Index?
      var lastDoubleQuote: String.UTF8View.Index?
      var lastSingleQuote: String.UTF8View.Index?
      var scan = utf8.startIndex
      while scan < end {
        let b = utf8[scan]
        if b == 0x3E {
          lastClose = scan
        } else if b == 0x22 {
          lastDoubleQuote = scan
        } else if b == 0x27 {
          lastSingleQuote = scan
        }
        utf8.formIndex(after: &scan)
      }

      while i < end {
        if utf8[i] != 0x3C {
          let textStart = i
          while i < end && utf8[i] != 0x3C { utf8.formIndex(after: &i) }
          if includeText { ranges.append(textStart..<i) }
          continue
        }
        let start = i
        if hasPrefix(commentOpen, at: i) {
          let afterOpen = utf8.index(i, offsetBy: 4)
          if let closeAt = find(commentClose, from: afterOpen) {
            let afterClose = utf8.index(closeAt, offsetBy: 3)
            ranges.append(start..<afterClose)
            i = afterClose
            continue
          }
          if includeText { ranges.append(start..<end) }
          i = end
          break
        }
        if hasPrefix(cdataOpen, at: i) {
          let afterOpen = utf8.index(i, offsetBy: 9)
          if let closeAt = find(cdataClose, from: afterOpen) {
            let afterClose = utf8.index(closeAt, offsetBy: 3)
            ranges.append(start..<afterClose)
            i = afterClose
            continue
          }
          if includeText { ranges.append(start..<end) }
          i = end
          break
        }
        guard let finalClose = lastClose, i < finalClose else {
          if includeText { ranges.append(start..<end) }
          i = end
          break
        }
        var cursor = utf8.index(after: i)
        var closed = false
        var hitBareOpen = false
        while cursor < end {
          let byte = utf8[cursor]
          if byte == 0x3E {
            closed = true
            break
          }
          if byte == 0x3C {
            hitBareOpen = true
            break
          }
          if byte == 0x22 || byte == 0x27 {
            let quote = byte
            let lastQ = quote == 0x22 ? lastDoubleQuote : lastSingleQuote
            guard let lastQ, cursor < lastQ else { break }
            utf8.formIndex(after: &cursor)
            while cursor < end && utf8[cursor] != quote { utf8.formIndex(after: &cursor) }
            guard cursor < end else { break }
          }
          utf8.formIndex(after: &cursor)
        }
        guard closed else {
          let next = hitBareOpen ? cursor : utf8.index(after: i)
          if includeText { ranges.append(start..<next) }
          i = next
          continue
        }
        let afterClose = utf8.index(after: cursor)
        ranges.append(start..<afterClose)
        i = afterClose
      }
      return ranges
    }

    /// The markup under one root element, which holds it as its children.
    /// Scanned in one linear UTF-8 pass rather than via `NSRegularExpression`
    /// so monolithic SVG `<path d="..."/>` attributes (500 KB–1 MB) parse in
    /// milliseconds instead of stalling ICU backtracking for tens of seconds.
    static func document(_ markup: String) -> Element {
      let root = Element(name: "root")
      var stack = [root]
      let emptyElements: Set<String> = ["pb", "cb", "lb", "gap", "milestone", "graphic"]
      let utf8 = markup.utf8
      var i = utf8.startIndex
      let end = utf8.endIndex

      func hasPrefix(_ bytes: [UInt8], at pos: String.UTF8View.Index) -> Bool {
        var cur = pos
        for byte in bytes {
          guard cur < end, utf8[cur] == byte else { return false }
          utf8.formIndex(after: &cur)
        }
        return true
      }

      func find(_ needle: [UInt8], from pos: String.UTF8View.Index) -> String.UTF8View.Index? {
        var cur = pos
        let first = needle[0]
        while cur < end {
          if utf8[cur] == first && hasPrefix(needle, at: cur) { return cur }
          utf8.formIndex(after: &cur)
        }
        return nil
      }

      let commentOpen: [UInt8] = [0x3C, 0x21, 0x2D, 0x2D]
      let commentClose: [UInt8] = [0x2D, 0x2D, 0x3E]
      let cdataOpen: [UInt8] = [0x3C, 0x21, 0x5B, 0x43, 0x44, 0x41, 0x54, 0x41, 0x5B]
      let cdataClose: [UInt8] = [0x5D, 0x5D, 0x3E]

      var lastClose: String.UTF8View.Index?
      var lastDoubleQuote: String.UTF8View.Index?
      var lastSingleQuote: String.UTF8View.Index?
      var scan = utf8.startIndex
      while scan < end {
        let b = utf8[scan]
        if b == 0x3E {
          lastClose = scan
        } else if b == 0x22 {
          lastDoubleQuote = scan
        } else if b == 0x27 {
          lastSingleQuote = scan
        }
        utf8.formIndex(after: &scan)
      }

      while i < end {
        if utf8[i] != 0x3C {
          let textStart = i
          while i < end && utf8[i] != 0x3C { utf8.formIndex(after: &i) }
          stack.last?.children.append(.text(XMLFormatter.decodingEntities(String(markup[textStart..<i]))))
          continue
        }
        if hasPrefix(commentOpen, at: i) {
          let afterOpen = utf8.index(i, offsetBy: 4)
          if let closeAt = find(commentClose, from: afterOpen) {
            i = utf8.index(closeAt, offsetBy: 3)
            continue
          }
          i = end
          break
        }
        if hasPrefix(cdataOpen, at: i) {
          let contentStart = utf8.index(i, offsetBy: 9)
          if let closeAt = find(cdataClose, from: contentStart) {
            stack.last?.children.append(.text(String(markup[contentStart..<closeAt])))
            i = utf8.index(closeAt, offsetBy: 3)
            continue
          }
          i = end
          break
        }
        guard let finalClose = lastClose, i < finalClose else {
          stack.last?.children.append(.text(XMLFormatter.decodingEntities(String(markup[i..<end]))))
          i = end
          break
        }
        let tagStart = i
        var cursor = utf8.index(after: i)
        var closed = false
        var hitBareOpen = false
        while cursor < end {
          let byte = utf8[cursor]
          if byte == 0x3E {
            closed = true
            break
          }
          if byte == 0x3C {
            hitBareOpen = true
            break
          }
          if byte == 0x22 || byte == 0x27 {
            let quote = byte
            let lastQ = quote == 0x22 ? lastDoubleQuote : lastSingleQuote
            guard let lastQ, cursor < lastQ else { break }
            utf8.formIndex(after: &cursor)
            while cursor < end && utf8[cursor] != quote { utf8.formIndex(after: &cursor) }
            guard cursor < end else { break }
          }
          utf8.formIndex(after: &cursor)
        }
        guard closed else {
          if hitBareOpen {
            stack.last?.children.append(.text(XMLFormatter.decodingEntities(String(markup[tagStart..<cursor]))))
            i = cursor
          } else {
            stack.last?.children.append(.text("<"))
            utf8.formIndex(after: &i)
          }
          continue
        }
        let tagEnd = cursor
        i = utf8.index(after: tagEnd)
        let nextIdx = utf8.index(after: tagStart)
        guard nextIdx < tagEnd else { continue }
        let second = utf8[nextIdx]
        if second == 0x21 || second == 0x3F { continue }
        let closing = second == 0x2F
        let nameStart = closing ? utf8.index(after: nextIdx) : nextIdx
        var nameEnd = nameStart
        while nameEnd < tagEnd && !isXMLSpace(utf8[nameEnd]) && utf8[nameEnd] != 0x2F {
          utf8.formIndex(after: &nameEnd)
        }
        guard nameStart < nameEnd else { continue }
        let qualifiedName = markup[nameStart..<nameEnd]
        let name = String(qualifiedName.split(separator: ":").last ?? qualifiedName)
        guard !name.isEmpty else { continue }
        if closing {
          if let index = stack.lastIndex(where: { $0.name == name }), index > 0 {
            stack.removeSubrange(index...)
          }
          continue
        }
        let selfClosing = utf8[utf8.index(before: tagEnd)] == 0x2F
        let attrEnd = selfClosing ? utf8.index(before: tagEnd) : tagEnd
        let attrs = nameEnd < attrEnd ? attributes(in: markup[nameEnd..<attrEnd]) : [:]
        let element = Element(name: name, attributes: attrs)
        stack.last?.children.append(.element(element))
        if !selfClosing && !emptyElements.contains(name) { stack.append(element) }
      }
      return root
    }
  }
#endif
