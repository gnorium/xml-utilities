#if SERVER
  import Foundation

  /// A multi-word unit of a page (user, 2026-09-29): a `<phr>` (an idiom, a
  /// phrase, …) and the words in it, as a quote's anchor counts them,
  /// so the words a reader opens can open the phrase they are in.
  public struct TEIPhrase: Sendable, Equatable {
    /// Its words in reading order, each by its place on the page.
    public let words: [TEIWordPlace]
    /// Its class (`@class`: "idiom", "phrase", …); "" where none is written.
    public let wordClass: String
    /// Its dictionary form (`@lemma`); "" where none is written.
    public let lemma: String
    /// Its words as written, one space between them.
    public let surface: String
    /// Its language, as the nearest `xml:lang` over it names it; "" where
    /// none does.
    public let language: String
    /// Its `xml:id`: what its sentiment assignment names it by; "" where it
    /// has none.
    public let id: String
    /// 0-based ordinal among phrases on the page sharing the exact same word span.
    public let occurrenceIndex: Int

    /// Stable unique identity for this phrase: its non-empty `xml:id`, or its
    /// full member range plus occurrence ordinal (`firstLine:firstWord-lastLine:lastWord#ordinal`).
    /// Prevents nested expressions `(A B) C` sharing a first word from colliding.
    public var stableKey: String {
      if !id.isEmpty { return id }
      guard let first = words.first, let last = words.last else {
        return "empty#\(occurrenceIndex)"
      }
      return "\(first.line):\(first.word)-\(last.line):\(last.word)#\(occurrenceIndex)"
    }

    public init(
      words: [TEIWordPlace], wordClass: String, lemma: String, surface: String, language: String,
      id: String = "", occurrenceIndex: Int = 0
    ) {
      self.id = id
      self.occurrenceIndex = occurrenceIndex
      self.words = words
      self.wordClass = wordClass
      self.lemma = lemma
      self.surface = surface
      self.language = language
    }

    public func contains(_ place: TEIWordPlace) -> Bool { words.contains(place) }
  }

  extension TEIRenderer {
    /// A page's phrases, each with the words it holds (a TEI `<w>` or `<m>`
    /// with a non-empty counted projection span inside a TEI `<phr>`, its
    /// split parts counted once); a phrase none of whose words is counted on
    /// the page is left out. Nested phrases are each listed.
    public static func phrases(of page: TEIPage) -> [TEIPhrase] {
      let root = page.parsedRoot()
      guard !root.exceededNestingLimit else { return [] }
      let units = TEIProjection(root).units
      guard !units.isEmpty else { return [] }
      var spans: [ObjectIdentifier: Range<Int>] = [:]
      TEIProjection.measureElementSpans(root, into: &spans)

      struct TokenKey: Hashable {
        let range: Range<Int>
        let element: String
      }
      var unitIndicesByToken: [TokenKey: [Int]] = [:]
      unitIndicesByToken.reserveCapacity(units.count)
      for (idx, unit) in units.enumerated() where unit.element == "w" || unit.element == "m" {
        for part in unit.ranges where !part.isEmpty {
          unitIndicesByToken[TokenKey(range: part, element: unit.element), default: []].append(idx)
        }
      }
      guard !unitIndicesByToken.isEmpty else { return [] }

      var found: [TEIPhrase] = []
      var spanCounts: [String: Int] = [:]

      func memberIndices(under element: TEIMarkup.Element) -> [Int] {
        var matched: Set<Int> = []
        var stack: [(node: TEIMarkup.Element, depth: Int)] = []
        stack.reserveCapacity(element.elements.count)
        for child in element.elements.reversed() {
          stack.append((child, 1))
        }
        while let (current, depth) = stack.popLast() {
          guard !current.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else { continue }
          if current.isTEI && (current.name == "w" || current.name == "m"),
            let span = spans[ObjectIdentifier(current)], !span.isEmpty,
            let indices = unitIndicesByToken[TokenKey(range: span, element: current.name)]
          {
            for index in indices { matched.insert(index) }
          }
          for child in current.elements.reversed() {
            stack.append((child, depth + 1))
          }
        }
        return matched.sorted()
      }

      var stack: [(element: TEIMarkup.Element, languages: [String], depth: Int)] = [(root, [], 0)]
      while let (element, languages, depth) = stack.popLast() {
        guard !element.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else { continue }
        let langAttr = element.attributes["xml:lang"]
        let nextLanguages = langAttr.map { languages + [$0] } ?? languages
        if !element.isSynthetic, element.isTEI, element.name == "phr" {
          let indices = memberIndices(under: element)
          if !indices.isEmpty, let first = units[safe: indices[0]], let last = units[safe: indices[indices.count - 1]] {
            let members = indices.map { units[$0] }
            let spanKey = "\(first.line):\(first.number)-\(last.line):\(last.number)"
            let occurrenceIndex = spanCounts[spanKey, default: 0]
            spanCounts[spanKey] = occurrenceIndex + 1
            found.append(
              TEIPhrase(
                words: members.map { .init(line: $0.line, word: $0.number) },
                wordClass: element.attribute("class"), lemma: element.attribute("lemma"),
                surface: members.map(\.surface).joined(separator: " "), language: nextLanguages.last ?? "",
                id: element.attribute("xml:id"), occurrenceIndex: occurrenceIndex))
          }
        }
        for child in element.elements.reversed() {
          stack.append((child, nextLanguages, depth + 1))
        }
      }
      return found
    }

    /// The smallest phrase of a page holding the word at `place`; nil where
    /// none does.
    public static func phrase(of page: TEIPage, at place: TEIWordPlace) -> TEIPhrase? {
      phrases(of: page).filter { $0.contains(place) }.min { $0.words.count < $1.words.count }
    }
  }

  private extension Array {
    subscript(safe index: Int) -> Element? {
      indices.contains(index) ? self[index] : nil
    }
  }
#endif
