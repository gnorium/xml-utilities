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

    /// Reusable single-pass document index answering bulk sibling encoding
    /// queries in O(log E + depth + subtree) without per-word document scans
    /// or full-document intermediate arrays.
    private struct DocumentIndex {
      let all: [ElementEntry]
      let subtreeEnds: [Int]
      let owningChoiceIDs: [Int?]
      let isTEIChoice: [Bool]
      let isBlock: [Bool]
      let isCaption: [Bool]
      let tokenIndicesByRange: [Range<Int>: [Int]]
      let projectedStarts: [(start: Int, index: Int)]
      let spanEntries: [(range: Range<Int>, index: Int)]
      let maxUpperTree: [Int]
      let treeSize: Int

      init?(root: TEIMarkup.Element) {
        guard !root.exceededNestingLimit else { return nil }
        let teiTokens: Set<String> = ["w", "m", "pc"]
        let mathTokens: Set<String> = ["mi", "mn", "mo", "ms", "mtext"]
        var all: [ElementEntry] = []
        var subtreeEnds: [Int] = []
        var owningChoiceIDs: [Int?] = []
        var isTEIChoice: [Bool] = []
        var isBlock: [Bool] = []
        var isCaption: [Bool] = []
        var hasTokenAncestor: [Bool] = []
        var tokenIndicesByRange: [Range<Int>: [Int]] = [:]
        var projectedStarts: [(start: Int, index: Int)] = []
        var spanEntries: [(range: Range<Int>, index: Int)] = []

        var spans: [ObjectIdentifier: Range<Int>] = [:]
        TEIProjection.measureElementSpans(root, into: &spans)

        struct Frame {
          let element: TEIMarkup.Element
          let parentIndex: Int?
          let parentChoiceID: Int?
          let inheritedTokenAncestor: Bool
          let depth: Int
          let exitIndex: Int?
        }
        var stack: [Frame] = []
        for child in root.elements.reversed() {
          stack.append(
            Frame(
              element: child, parentIndex: nil, parentChoiceID: nil,
              inheritedTokenAncestor: false, depth: 1, exitIndex: nil))
        }
        while let frame = stack.popLast() {
          if let exitIndex = frame.exitIndex {
            subtreeEnds[exitIndex] = all.count
            continue
          }
          let el = frame.element
          guard !el.exceededNestingLimit, frame.depth <= TEIMarkup.maxNestingDepth else { return nil }
          let childParent: Int?
          let childChoiceID: Int?
          let childHasTokenAncestor: Bool
          if el.isSynthetic {
            childParent = frame.parentIndex
            childChoiceID = frame.parentChoiceID
            childHasTokenAncestor = frame.inheritedTokenAncestor
          } else {
            let index = all.count
            all.append(ElementEntry(element: el, parentIndex: frame.parentIndex))
            subtreeEnds.append(index + 1)
            let isChoice = el.isTEI && el.name == "choice"
            let choiceID = isChoice ? index : frame.parentChoiceID
            owningChoiceIDs.append(choiceID)
            isTEIChoice.append(isChoice)
            let parentEl = frame.parentIndex.map { all[$0].element }
            isCaption.append(el.isTEI && el.name == "head" && parentEl?.isTEI == true && parentEl?.name == "figure")
            isBlock.append(el.isTEI && TEIRenderer.blocks.contains(el.name))
            hasTokenAncestor.append(frame.inheritedTokenAncestor)
            let isToken =
              (el.isTEI && teiTokens.contains(el.name)) || (el.isMathML && mathTokens.contains(el.name))
            if let span = spans[ObjectIdentifier(el)] {
              spanEntries.append((span, index))
              if isToken && !frame.inheritedTokenAncestor {
                if el.isMathML && mathTokens.contains(el.name) {
                  for symbol in el.projectedSymbols {
                    tokenIndicesByRange[symbol, default: []].append(index)
                  }
                } else {
                  tokenIndicesByRange[span, default: []].append(index)
                }
              }
            } else if let start = el.projectedStart {
              projectedStarts.append((start, index))
            }
            stack.append(
              Frame(
                element: el, parentIndex: frame.parentIndex, parentChoiceID: frame.parentChoiceID,
                inheritedTokenAncestor: frame.inheritedTokenAncestor, depth: frame.depth, exitIndex: index))
            childParent = index
            childChoiceID = choiceID
            childHasTokenAncestor = frame.inheritedTokenAncestor || isToken
          }
          for child in el.elements.reversed() {
            stack.append(
              Frame(
                element: child, parentIndex: childParent, parentChoiceID: childChoiceID,
                inheritedTokenAncestor: childHasTokenAncestor, depth: frame.depth + 1, exitIndex: nil))
          }
        }

        spanEntries.sort {
          if $0.range.lowerBound != $1.range.lowerBound {
            return $0.range.lowerBound < $1.range.lowerBound
          }
          if $0.range.upperBound != $1.range.upperBound {
            return $0.range.upperBound > $1.range.upperBound
          }
          return $0.index < $1.index
        }
        projectedStarts.sort {
          if $0.start != $1.start { return $0.start < $1.start }
          return $0.index < $1.index
        }

        // Segment tree over `spanEntries` for worst-case O(k log E) enclosing-interval queries.
        var size = 1
        while size < spanEntries.count { size <<= 1 }
        var tree = Array(repeating: Int.min, count: max(size << 1, 2))
        for i in spanEntries.indices {
          tree[size + i] = spanEntries[i].range.upperBound
        }
        if size > 1 {
          for node in stride(from: size - 1, through: 1, by: -1) {
            tree[node] = max(tree[node << 1], tree[(node << 1) | 1])
          }
        }

        self.all = all
        self.subtreeEnds = subtreeEnds
        self.owningChoiceIDs = owningChoiceIDs
        self.isTEIChoice = isTEIChoice
        self.isBlock = isBlock
        self.isCaption = isCaption
        self.tokenIndicesByRange = tokenIndicesByRange
        self.projectedStarts = projectedStarts
        self.spanEntries = spanEntries
        self.maxUpperTree = tree
        self.treeSize = size
      }

      func enclosingIndices(for whole: Range<Int>) -> [Int] {
        guard !spanEntries.isEmpty else { return [] }
        // First entry with `range.lowerBound > whole.lowerBound`.
        var lo = 0
        var hi = spanEntries.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if spanEntries[mid].range.lowerBound <= whole.lowerBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        guard lo > 0 else { return [] }
        var result: [Int] = []
        var stack: [(node: Int, segL: Int, segR: Int)] = [(1, 0, treeSize)]
        while let (node, segL, segR) = stack.popLast() {
          if segL >= lo || maxUpperTree[node] < whole.upperBound { continue }
          if segR - segL == 1 {
            let entry = spanEntries[segL]
            if entry.range.upperBound >= whole.upperBound {
              result.append(entry.index)
            }
            continue
          }
          let mid = segL + ((segR - segL) >> 1)
          if mid < lo && maxUpperTree[(node << 1) | 1] >= whole.upperBound {
            stack.append(((node << 1) | 1, mid, segR))
          }
          if maxUpperTree[node << 1] >= whole.upperBound {
            stack.append((node << 1, segL, mid))
          }
        }
        return result
      }

      func containedIndices(within whole: Range<Int>) -> [Int] {
        guard !spanEntries.isEmpty else { return [] }
        var lo = 0
        var hi = spanEntries.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if spanEntries[mid].range.lowerBound < whole.lowerBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        var result: [Int] = []
        var i = lo
        while i < spanEntries.count && spanEntries[i].range.lowerBound < whole.upperBound {
          if spanEntries[i].range.upperBound <= whole.upperBound {
            result.append(spanEntries[i].index)
          }
          i += 1
        }
        return result
      }

      func projectedStartIndices(strictlyInside whole: Range<Int>) -> [Int] {
        guard !projectedStarts.isEmpty else { return [] }
        var lo = 0
        var hi = projectedStarts.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if projectedStarts[mid].start <= whole.lowerBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        var result: [Int] = []
        var i = lo
        while i < projectedStarts.count && projectedStarts[i].start < whole.upperBound {
          result.append(projectedStarts[i].index)
          i += 1
        }
        return result
      }

      func encodings(of unit: TEIProjection.Unit) -> [TEIEncoding] {
        var relByIndex: [Int: TEIEncoding.Relation] = [:]
        var ownIndices: [Int] = []
        for r in unit.ranges {
          if let matches = tokenIndicesByRange[r] {
            for idx in matches where relByIndex[idx] == nil {
              relByIndex[idx] = .own
              ownIndices.append(idx)
            }
          }
        }
        for idx in ownIndices {
          var cursor = all[idx].parentIndex
          while let parent = cursor, relByIndex[parent] == nil {
            relByIndex[parent] = .around
            cursor = all[parent].parentIndex
          }
          for desc in (idx + 1)..<subtreeEnds[idx] where relByIndex[desc] == nil {
            relByIndex[desc] = .within
          }
        }
        let whole = unit.range
        for idx in enclosingIndices(for: whole) where relByIndex[idx] == nil {
          relByIndex[idx] = .around
        }
        if ownIndices.isEmpty {
          var extraWithin: [Int] = []
          for idx in containedIndices(within: whole) where relByIndex[idx] == nil {
            relByIndex[idx] = .within
            extraWithin.append(idx)
          }
          for idx in projectedStartIndices(strictlyInside: whole) where relByIndex[idx] == nil {
            relByIndex[idx] = .within
            extraWithin.append(idx)
          }
          for idx in extraWithin {
            for desc in (idx + 1)..<subtreeEnds[idx] where relByIndex[desc] == nil {
              relByIndex[desc] = .within
            }
          }
        }
        return materialize(relByIndex)
      }

      func encodings(ofElement index: Int) -> [TEIEncoding]? {
        guard index >= 0, index < all.count else { return nil }
        var relByIndex: [Int: TEIEncoding.Relation] = [:]
        relByIndex[index] = .own
        var cursor = all[index].parentIndex
        while let parent = cursor {
          relByIndex[parent] = .around
          cursor = all[parent].parentIndex
        }
        for desc in (index + 1)..<subtreeEnds[index] {
          relByIndex[desc] = .within
        }
        return materialize(relByIndex)
      }

      private func materialize(_ initial: [Int: TEIEncoding.Relation]) -> [TEIEncoding] {
        var relByIndex = initial
        let relatedChoices = relByIndex.keys.filter { isTEIChoice[$0] }.sorted()
        for choiceIdx in relatedChoices {
          guard let choiceRel = relByIndex[choiceIdx] else { continue }
          let propagated: TEIEncoding.Relation = choiceRel == .own ? .within : choiceRel
          for desc in (choiceIdx + 1)..<subtreeEnds[choiceIdx] where relByIndex[desc] == nil {
            relByIndex[desc] = propagated
          }
        }
        let ordered = relByIndex.keys.sorted()
        var out: [TEIEncoding] = []
        out.reserveCapacity(ordered.count)
        for index in ordered {
          guard let relation = relByIndex[index] else { continue }
          let entry = all[index]
          let element = entry.element
          let parentName = entry.parentIndex.map { all[$0].element.name } ?? ""
          let text =
            isBlock[index] && !isCaption[index]
            ? "" : element.textContent.split(whereSeparator: \.isWhitespace).joined(separator: " ")
          out.append(
            TEIEncoding(
              element: element.name,
              attributes: element.attributes.keys.sorted().map {
                TEIAttribute(name: $0, value: element.attributes[$0] ?? "")
              },
              text: text, relation: relation, parent: parentName, choiceID: owningChoiceIDs[index]))
        }
        return out
      }
    }

    /// What the markup encodes of the word at `place` on `page`, as an
    /// anchor counts its words: every element around it, the word's own
    /// element, and every element within it, in document order; a
    /// `<choice>`'s every reading with it. Nil where no word is there.
    public static func encoding(of page: TEIPage, at place: TEIWordPlace) -> [TEIEncoding]? {
      encodings(of: page, at: [place])[place]
    }

    /// A sentence's words share the same document, projection and element index.
    public static func encodings(of page: TEIPage, at places: Set<TEIWordPlace>) -> [TEIWordPlace: [TEIEncoding]] {
      guard !places.isEmpty else { return [:] }
      let root = page.parsedRoot()
      guard !root.exceededNestingLimit else { return [:] }
      let projection = TEIProjection(root)
      guard let index = DocumentIndex(root: root) else { return [:] }
      var result: [TEIWordPlace: [TEIEncoding]] = [:]
      result.reserveCapacity(places.count)
      for unit in projection.units {
        let place = TEIWordPlace(line: unit.line, word: unit.number)
        if places.contains(place), result[place] == nil {
          result[place] = index.encodings(of: unit)
        }
      }
      return result
    }

    /// What the markup encodes of the element at `index` among the page's
    /// elements in document order (`elements(of:)`): the elements around
    /// it, it, and the elements within it. Nil where there is none.
    public static func encoding(of page: TEIPage, element index: Int) -> [TEIEncoding]? {
      let root = page.parsedRoot()
      guard let docIndex = DocumentIndex(root: root) else { return nil }
      return docIndex.encodings(ofElement: index)
    }
  }
#endif
