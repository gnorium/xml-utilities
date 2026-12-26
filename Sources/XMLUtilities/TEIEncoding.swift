#if SERVER
  import Foundation

  /// An attribute as the transcription writes it: `xml:lang`, `rend`, `when`.
  public struct TEIAttribute: Sendable, Equatable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
      self.name = name
      self.value = value
    }
  }

  /// An element of a page's markup that bears on what a reader opened (a
  /// gloss, user 2026-10-08): the element itself, its attributes as
  /// written, its text, and how it stands to what was opened—around it (a
  /// `<persName>` around a word, the `<note>` it is in), the element opened
  /// (its `<w>`, a `<gap>`), or within it (the `<hi>`, the `<choice>` inside
  /// a word). Nothing encoded is left out: a reader sees in the rendered
  /// text all the markup says of what they opened.
  public struct TEIEncoding: Sendable, Equatable {
    public enum Relation: String, Sendable {
      case around, own, within
    }

    /// Its name, without a namespace prefix: "w", "hi", "persName".
    public let element: String
    /// Its attributes, by name.
    public let attributes: [TEIAttribute]
    /// Its text, white space single and trimmed; "" for a block (a
    /// paragraph, a sentence), whose text is not what was opened—but a
    /// figure's heading, its caption.
    public let text: String
    public let relation: Relation
    /// The element it is directly in: a `<choice>` names its readings'.
    public let parent: String
    /// Document-order index of the nearest enclosing `<choice>` element
    /// from `TEIRenderer.elements(of:)`, or `nil` outside any `<choice>`.
    public let choiceID: Int?

    public init(
      element: String, attributes: [TEIAttribute], text: String, relation: Relation, parent: String,
      choiceID: Int? = nil
    ) {
      self.element = element
      self.attributes = attributes
      self.text = text
      self.relation = relation
      self.parent = parent
      self.choiceID = choiceID
    }

    public func attribute(_ name: String) -> String {
      attributes.first { $0.name == name }?.value ?? ""
    }
  }

  extension TEIRenderer {
    /// What sets a page's text out in blocks rather than marks a stretch of
    /// it: a run of text in one is opened by an element around the block,
    /// never by the block, and a block's text is not a gloss's.
    public static let blocks: Set<String> = [
      "root", "TEI", "text", "body", "front", "back", "group", "div", "div1", "div2", "div3", "div4", "div5",
      "p", "s", "ab", "l", "lg", "sp", "table", "row", "cell", "list", "item", "head", "figure", "speaker",
      "stage", "floatingText", "opener", "closer", "titlePage", "docTitle", "titlePart", "argument", "epigraph",
      "trailer", "byline", "docImprint", "salute", "signed", "dateline", "postscript", "castList",
    ]

    /// One non-synthetic element in document order together with the index of
    /// its nearest non-synthetic parent in the same flat array (`O(N)` storage).
    struct ElementEntry {
      let element: TEIMarkup.Element
      let parentIndex: Int?
    }

    /// A page's elements in document order, each linked to its parent by index
    /// (the document's root and synthetic wrappers left out): an element's
    /// place in this order is what a reader opens it by (`TEILine.element`,
    /// `TEILine.Run.element`). Iterative and bounded by `TEIMarkup.maxNestingDepth`.
    static func elements(of root: TEIMarkup.Element) -> [ElementEntry] {
      guard !root.exceededNestingLimit else { return [] }
      var found: [ElementEntry] = []
      var stack: [(element: TEIMarkup.Element, parentIndex: Int?, depth: Int)] = []
      for child in root.elements.reversed() {
        stack.append((child, nil, 1))
      }
      while let (element, parentIndex, depth) = stack.popLast() {
        guard !element.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else { return [] }
        let childParent: Int?
        if element.isSynthetic {
          childParent = parentIndex
        } else {
          let index = found.count
          found.append(ElementEntry(element: element, parentIndex: parentIndex))
          childParent = index
        }
        for child in element.elements.reversed() {
          stack.append((child, childParent, depth + 1))
        }
      }
      return found
    }

    /// What the markup encodes of the word at `place` on `page`, as an
    /// anchor counts its words: every element around it, the word's own
    /// element, and every element within it, in document order; a
    /// `<choice>`'s every reading with it. Nil where no word is there.
    public static func encoding(of page: TEIPage, at place: TEIWordPlace) -> [TEIEncoding]? {
      encodings(of: page, at: [place])[place]
    }

    /// A sentence's words share the same document, projection and element spans.
    public static func encodings(of page: TEIPage, at places: Set<TEIWordPlace>) -> [TEIWordPlace: [TEIEncoding]] {
      guard !places.isEmpty else { return [:] }
      let root = page.parsedRoot()
      guard !root.exceededNestingLimit else { return [:] }
      let projection = TEIProjection(root)
      var spans: [ObjectIdentifier: Range<Int>] = [:]
      measure(root, into: &spans)
      let all = elements(of: root)
      var result: [TEIWordPlace: [TEIEncoding]] = [:]
      for unit in projection.units {
        let place = TEIWordPlace(line: unit.line, word: unit.number)
        if places.contains(place), result[place] == nil {
          result[place] = encodings(of: unit, among: all, spans: spans)
        }
      }
      return result
    }

    private static func encodings(
      of unit: TEIProjection.Unit,
      among all: [ElementEntry],
      spans: [ObjectIdentifier: Range<Int>]
    ) -> [TEIEncoding] {
      let teiTokens: Set<String> = ["w", "m", "pc"]
      let mathTokens: Set<String> = ["mi", "mn", "mo", "ms", "mtext"]
      var own = Array(repeating: false, count: all.count)
      var hasOwnAncestor = Array(repeating: false, count: all.count)
      var ownCount = 0
      for index in all.indices {
        let entry = all[index]
        let inheritedOwn = entry.parentIndex.map { own[$0] || hasOwnAncestor[$0] } ?? false
        hasOwnAncestor[index] = inheritedOwn
        guard !inheritedOwn else { continue }
        let el = entry.element
        let isToken = (el.isTEI && teiTokens.contains(el.name)) || (el.isMathML && mathTokens.contains(el.name))
        guard isToken, let span = spans[ObjectIdentifier(el)], unit.ranges.contains(span) else { continue }
        own[index] = true
        ownCount += 1
      }
      // Every part owns its ancestors, even when an annotation encloses
      // only one component of a word continued across a line break.
      var around = Array(repeating: false, count: all.count)
      for index in all.indices where own[index] {
        var cursor = all[index].parentIndex
        while let parent = cursor, !around[parent] {
          around[parent] = true
          cursor = all[parent].parentIndex
        }
      }
      let whole = unit.range
      var relations = Array<TEIEncoding.Relation?>(repeating: nil, count: all.count)
      for index in all.indices {
        let entry = all[index]
        let id = ObjectIdentifier(entry.element)
        if own[index] {
          relations[index] = .own
        } else if let parent = entry.parentIndex, relations[parent] == .own || relations[parent] == .within {
          relations[index] = .within
        } else if around[index] {
          relations[index] = .around
        } else if let span = spans[id] {
          if span.lowerBound <= whole.lowerBound, whole.upperBound <= span.upperBound {
            relations[index] = .around
          } else if ownCount == 0, whole.lowerBound <= span.lowerBound, span.upperBound <= whole.upperBound {
            relations[index] = .within
          }
        } else if ownCount == 0, let start = entry.element.projectedStart, whole.lowerBound < start,
          start < whole.upperBound
        {
          // What an editor adds inside a token no element covers.
          relations[index] = .within
        }
      }
      return encodings(all, relations: relations)
    }

    /// What the markup encodes of the element at `index` among the page's
    /// elements in document order (`elements(of:)`): the elements around
    /// it, it, and the elements within it. Nil where there is none.
    public static func encoding(of page: TEIPage, element index: Int) -> [TEIEncoding]? {
      let root = page.parsedRoot()
      let all = elements(of: root)
      guard index >= 0, index < all.count else { return nil }
      var relations = Array<TEIEncoding.Relation?>(repeating: nil, count: all.count)
      relations[index] = .own
      var cursor = all[index].parentIndex
      while let parent = cursor {
        relations[parent] = .around
        cursor = all[parent].parentIndex
      }
      for i in (index + 1)..<all.count {
        if let parent = all[i].parentIndex, relations[parent] == .own || relations[parent] == .within {
          relations[i] = .within
        }
      }
      return encodings(all, relations: relations)
    }

    /// The elements related, in document order, with every reading of a
    /// `<choice>` among them and what those readings hold.
    private static func encodings(
      _ all: [ElementEntry],
      relations: [TEIEncoding.Relation?]
    ) -> [TEIEncoding] {
      var relations = relations
      var inRelatedChoice = Array(repeating: false, count: all.count)
      var owningChoiceID = Array<Int?>(repeating: nil, count: all.count)
      for index in all.indices {
        let entry = all[index]
        let el = entry.element
        if el.isTEI && el.name == "choice" {
          owningChoiceID[index] = index
        } else {
          owningChoiceID[index] = entry.parentIndex.flatMap { owningChoiceID[$0] }
        }
        let parentInChoice = entry.parentIndex.map { inRelatedChoice[$0] } ?? false
        if relations[index] == nil, let parent = entry.parentIndex, let parentRelation = relations[parent] {
          let parentEl = all[parent].element
          if (parentEl.isTEI && parentEl.name == "choice") || parentInChoice {
            relations[index] = parentRelation == .own ? .within : parentRelation
          }
        }
        inRelatedChoice[index] = parentInChoice || (el.isTEI && el.name == "choice" && relations[index] != nil)
      }
      return all.indices.compactMap { index in
        guard let relation = relations[index] else { return nil }
        let entry = all[index]
        let element = entry.element
        let parentElement = entry.parentIndex.map { all[$0].element }
        // A figure's heading is its caption, read as its description is.
        let caption =
          element.isTEI && element.name == "head"
          && parentElement?.isTEI == true && parentElement?.name == "figure"
        let isBlock = element.isTEI && blocks.contains(element.name)
        let text = isBlock && !caption
          ? "" : element.textContent.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return TEIEncoding(
          element: element.name,
          attributes: element.attributes.keys.sorted().map { TEIAttribute(name: $0, value: element.attributes[$0] ?? "") },
          text: text, relation: relation, parent: parentElement?.name ?? "", choiceID: owningChoiceID[index])
      }
    }

    /// The stretch of the projection each element's counted text covers;
    /// none for an element the projection leaves out. Iterative post-order
    /// traversal bounded by `TEIMarkup.maxNestingDepth`.
    private static func measure(_ root: TEIMarkup.Element, into spans: inout [ObjectIdentifier: Range<Int>]) {
      guard !root.exceededNestingLimit else { return }
      var stack: [(element: TEIMarkup.Element, depth: Int, visited: Bool)] = [(root, 0, false)]
      while let frame = stack.popLast() {
        let element = frame.element
        guard !element.exceededNestingLimit, frame.depth <= TEIMarkup.maxNestingDepth else { continue }
        if !frame.visited {
          stack.append((element, frame.depth, true))
          for case .element(let child) in element.children.reversed() {
            stack.append((child, frame.depth + 1, false))
          }
          continue
        }
        var low = element.projectedSynthetic?.lowerBound
        var high = element.projectedSynthetic?.upperBound
        for (index, node) in element.children.enumerated() {
          let range: Range<Int>?
          switch node {
          case .text(let text):
            if let position = element.projected[index], position.counted, !text.isEmpty {
              range = position.start..<(position.start + text.unicodeScalars.count)
            } else {
              range = nil
            }
          case .element(let child):
            range = spans[ObjectIdentifier(child)]
          }
          if let range {
            low = min(low ?? range.lowerBound, range.lowerBound)
            high = max(high ?? range.upperBound, range.upperBound)
          }
        }
        if let low, let high {
          spans[ObjectIdentifier(element)] = low..<high
        }
      }
    }
  }
#endif
