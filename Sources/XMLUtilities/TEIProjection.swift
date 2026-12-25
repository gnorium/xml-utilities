#if SERVER
  import Foundation

  /// A stretch of a page's reading to set apart, counted as the quotes service
  /// counts a page (`TEIProjection`): a quote's sentence, and its word.
  public struct TEIHighlight: Sendable, Equatable {
    public enum Kind: String, Sendable {
      /// The sentence a quote is: an `<s>`, or the passage an anchor
      /// names where no `<s>` holds its word.
      case sentence
      /// The quote's own word: the anchor's title.
      case title
    }

    /// Unicode scalar offsets in the page's projection, half-open.
    public let range: Range<Int>
    public let kind: Kind

    public init(_ range: Range<Int>, kind: Kind) {
      self.range = range
      self.kind = kind
    }
  }

  /// A page's text as the quotes service counts it (`diplomatic-codepoints-v8`,
  /// gnorium-python `quotes/text.py` `diplomatic_text`), so that an
  /// quote's anchor, which counts in it, can be found in the page's
  /// markup: Unicode scalars, not normalized; a `<choice>` reads its orig,
  /// sic or abbr (else its first child); what an editor adds beside the
  /// surface (supplied, reg, expan, corr, ex), the encoder's descriptions
  /// (figDesc, desc: gnorium-python `DESCRIPTIONS`) and the header, facsimile
  /// and standoff are left out; `<lb/>` and `<pb/>` are a line end unless
  /// `break="no"`; a gap is one U+FFFC; a `<space>` within a line (any but
  /// a vertical one, `TEIRenderer.spaceMeasure`) one space, so the words it
  /// parts are two (Hamlet Q1's title, "Tragicall<space/>Hiſtorie"); a line-starting element (l, p, head,
  /// item, note, fw, cell, ab) and a speech's first child end with a line end
  /// if they have none; a figure has one before and after it (it is set
  /// apart: a line starts at it and after it); a `<formula>` is its
  /// Presentation MathML's token elements' text (`mathTokens`), without its
  /// TeX `<annotation>` or the white space between its elements, one space
  /// between two symbols it prints ("sin x = a + b c", the space no word),
  /// each symbol it prints a word (`symbols`), a mark that could not be read
  /// (TEI's gap in a MathML `<semantics>`, `isMathGap`) one U+FFFC as a gap
  /// is; a `<formula>` without MathML is left out.
  struct TEIProjection: Sendable {
    /// Where a text node starts, and whether the projection counts it: one it
    /// leaves out stands at the point where it would be.
    struct Position {
      let start: Int
      let counted: Bool
    }

    /// An `<s>`: its span, its `part` ("I", "M" or "F" for a sentence split
    /// across pages; "" when whole) and its `xml:id` ("" where it has none).
    struct Sentence: Equatable {
      let range: Range<Int>
      let part: String
      var id = ""
    }

    /// A `<w>`, or a form cited as a form (an `<m>` outside any `<w>`): its
    /// span, its `part` ("I", "M" or "F" for a word broken over lines or
    /// pages; "" when whole), its element, and what the transcription says
    /// of it: its lemma, its word class and its morphology (`@lemma`,
    /// `@class`, `@msd`; "" when it says nothing).
    struct Word: Equatable {
      let range: Range<Int>
      let part: String
      var element = "w"
      var lemma = ""
      var msd = ""
      /// The language it is in, as the nearest `xml:lang` over it (its own
      /// included) names it; "" where none does.
      var language = ""
      /// Its word class (`@class`, a gnorium-shared PartOfSpeech raw value:
      /// "noun", "preposition", "suffix"); "" where none is written.
      var wordClass = ""
      /// The zones its `@facs` names (their ids, without `#`): its ink on the
      /// scan, the tools' word zones (gnorium-python
      /// `facsimile.with_word_links`); empty where it names none.
      var zones: [String] = []
      /// Its `xml:id`, as the first pass's code writes it; "" where it has none.
      var id = ""
    }

    /// A word as an anchor counts it (gnorium-python `quotes/text.py`
    /// `units`): its line (`breaks`), its place among
    /// the words starting on that line, its parts on this page, its surface
    /// as written here, and whether it runs on to the next page.
    struct Unit: Equatable {
      let line: Int
      let number: Int
      var ranges: [Range<Int>]
      var surface: String
      var runsOn: Bool
      /// Its `<w>`'s (or cited form's `<m>`) element, lemma, word class,
      /// morphology and language, as its first part carries them; "" for a
      /// token neither covers.
      var element = ""
      var lemma = ""
      var msd = ""
      var language = ""
      var wordClass = ""
      /// The zones its parts' `@facs` name, in order (`Word.zones`).
      var zones: [String] = []
      /// Its first part's `xml:id` (`Word.id`); "" for none.
      var id = ""
      var range: Range<Int> { ranges[0].lowerBound..<ranges[ranges.count - 1].upperBound }
    }

    private static let excluded: Set<String> = [
      "teiHeader", "facsimile", "standOff", "supplied", "reg", "expan", "corr", "ex",
      // What the encoder writes about the page, never on it: a figure's
      // description, a sound's or an event's. Never a word of an anchor.
      "figDesc", "desc",
    ]
    /// Words on the page that are not its text (gnorium-python `FURNITURE`):
    /// speech prefixes, running heads, catchwords, signatures, page numbers,
    /// labels, plus `<note type="provenance">` and `<note type="binding">`.
    private static let furnitureElements: Set<String> = ["speaker", "fw", "label"]
    private static let furnitureNoteTypes: Set<String> = ["provenance", "binding"]
    /// What starts a line (gnorium-python `LINE_STARTS`): a verse line and a
    /// block; the first child of an `<sp>` too.
    private static let lineStarts: Set<String> = ["l", "p", "head", "item", "note", "fw", "cell", "ab"]
    /// What is set apart from the text around it (gnorium-python
    /// `SET_APART`): a line starts at it and after it, so a figure's caption
    /// keeps its own lines and the text after the whole figure starts a new one.
    private static let setApart: Set<String> = ["figure"]
    /// MathML's token elements, what a formula prints (gnorium-python
    /// `MATH_TOKENS`): each an `mi`, `mn`, `mo` or `ms` one word ("sin",
    /// "3.14", "∫", "×", a fence "(" too), an `mtext`'s words its runs
    /// between white space.
    private static let mathTokens: Set<String> = ["mi", "mn", "mo", "ms", "mtext"]
    /// A formula's source (its TeX), never read (gnorium-python `MATH_SOURCES`).
    private static let mathSources: Set<String> = ["annotation", "annotation-xml"]
    /// Operators that print nothing (function application, invisible times,
    /// separator, plus): no word (gnorium-python `INVISIBLE`).
    private static let invisible: Set<Unicode.Scalar> = ["\u{2061}", "\u{2062}", "\u{2063}", "\u{2064}"]

    /// Whether a MathML `<semantics>` is a mark of a formula that could not
    /// be read: its `annotation-xml` holds TEI's `<gap>` (gnorium-python
    /// `is_math_gap`, recognition `formulas.py`).
    static func isMathGap(_ element: TEIMarkup.Element) -> Bool {
      element.name == "semantics"
        && element.elements.contains { $0.name == "annotation-xml" && $0.elements.contains { $0.name == "gap" } }
    }

    /// Whether a MathML token's text prints anything: not only white space
    /// and invisible operators (gnorium-python `prints`).
    private static func prints(_ text: String) -> Bool {
      text.unicodeScalars.contains { !$0.properties.isWhitespace && !invisible.contains($0) }
    }

    private(set) var size = 0
    private(set) var sentences: [Sentence] = []
    private(set) var words: [Word] = []
    /// A named part of a printed word is selectable without taking a
    /// separate word number. Its range counts the same scalars as the word.
    private(set) var morphemes: [String: Range<Int>] = [:]
    /// Each `<formula>`'s span: its text is its symbols, one space between
    /// two (gnorium-python `Projection.formulas`).
    private(set) var formulas: [Range<Int>] = []
    /// Each word a formula prints, its span and its MathML token element, in
    /// document order: a word as anchors count it (`units`; gnorium-python
    /// `Projection.symbols`).
    private(set) var symbols: [Word] = []
    /// Each `<pc>` outside any `<w>` or `<formula>` whose text has no white
    /// space (a single mark, never a spaced contents leader), in document order.
    private(set) var marks: [Word] = []
    /// Spans of page furniture (`FURNITURE`, provenance/binding `<note>`).
    private(set) var furniture: [Range<Int>] = []
    /// Spans of `<note>` elements, used to avoid severing intra-page broken words.
    private(set) var noteSpans: [Range<Int>] = []
    /// Where each line after the first starts, in document order
    /// (`tei-line-word-v7`, gnorium-python `ANCHOR_VERSION`): after each
    /// `<lb/>` (`break="no"` too) and at the start of each verse line, block
    /// and first child of an `<sp>`, once text has been read since the last
    /// start, so an `<lb/>` at a block's start is the same line.
    private(set) var breaks: [Int] = []
    /// Whether text has been read since the last line start.
    private var read = false
    /// The `xml:lang` of each element being visited that names one.
    private var languages: [String] = []
    /// The text, scalar by scalar.
    private(set) var scalars: [Unicode.Scalar] = []
    /// Whether what was last added ends a line; nil before anything is.
    private var endsLine: Bool?
    /// Whether the formula being read has printed a symbol yet: the next one
    /// is set after a space.
    private var symbolPrinted = false

    /// A page's markup, as XML reads it: its line ends are line feeds.
    static func normalized(_ markup: String) -> String {
      markup.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Projects the markup under `root`, noting each text node's place on
    /// its element (`TEIMarkup.Element.projected`).
    init(_ root: TEIMarkup.Element) {
      visit(root)
    }

    /// A page's projection, from its markup.
    static func of(markup: String) -> TEIProjection {
      TEIProjection(TEIMarkup.document(normalized(markup)))
    }

    private mutating func append(_ text: String) {
      guard let last = text.unicodeScalars.last else { return }
      size += text.unicodeScalars.count
      scalars.append(contentsOf: text.unicodeScalars)
      endsLine = last == "\n"
      if text.unicodeScalars.contains(where: { !$0.properties.isWhitespace }) { read = true }
    }

    private mutating func endLine() {
      if endsLine == false { append("\n") }
    }

    /// A space before a formula's symbol, unless it is the first.
    private mutating func separate() {
      if symbolPrinted { append(" ") }
      symbolPrinted = true
    }

    private mutating func startLine() {
      guard read else { return }
      breaks.append(size)
      read = false
    }

    private mutating func visit(_ element: TEIMarkup.Element, firstOfSpeech: Bool = false, inMath: Bool = false) {
      if Self.excluded.contains(element.name) || (inMath && Self.mathSources.contains(element.name))
        || (element.name == "formula" && !element.elements.contains { $0.name == "math" })
      {
        leaveOut(element)
        return
      }
      if Self.setApart.contains(element.name) { endLine() }
      if Self.lineStarts.contains(element.name) || Self.setApart.contains(element.name) || firstOfSpeech {
        startLine()
      }
      let language = element.attribute("xml:lang")
      if !language.isEmpty { languages.append(language) }
      defer { if !language.isEmpty { languages.removeLast() } }
      var start = size
      element.projectedStart = start
      if element.name == "formula" { symbolPrinted = false }
      switch element.name {
      case "gap":
        append("\u{FFFC}")
        element.projectedSynthetic = start..<size
      case "space" where element.attribute("dim") != "vertical" && element.attribute("unit") != "lines":
        append(" ")
        element.projectedSynthetic = start..<size
      case "semantics" where inMath && Self.isMathGap(element):
        separate()
        start = size
        element.projectedStart = start
        append("\u{FFFC}")
        element.projectedSynthetic = start..<size
        leaveOut(element, at: start)
      case "lb", "pb":
        if element.name == "lb" { startLine() }
        if element.attribute("break") != "no" { append("\n") }
      case "choice":
        let children = element.elements
        let chosen =
          ["orig", "sic", "abbr"].lazy.compactMap { name in children.first { $0.name == name } }.first
          ?? children.first
        if let chosen {
          visit(chosen)
        } else {
          for (index, node) in element.children.enumerated() {
            if case .text(let text) = node {
              element.projected[index] = .init(start: size, counted: true)
              append(text)
            }
          }
        }
      default:
        // Inside a formula's MathML, only its tokens' text is read.
        let math = inMath || element.name == "math"
        let readsText = !math || Self.mathTokens.contains(element.name)
        if math, readsText, Self.prints(element.textContent) {
          separate()
          start = size
          element.projectedStart = start
        }
        var first = true
        for (index, node) in element.children.enumerated() {
          switch node {
          case .text(let text):
            element.projected[index] = .init(start: size, counted: readsText)
            if readsText { append(text) }
          case .element(let child):
            visit(child, firstOfSpeech: first && element.name == "sp", inMath: math)
            first = false
          }
        }
      }
      if element.name == "s", size > start {
        sentences.append(.init(range: start..<size, part: element.attribute("part"), id: element.attribute("xml:id")))
      }
      if size > start,
        Self.furnitureElements.contains(element.name)
          || (element.name == "note" && Self.furnitureNoteTypes.contains(element.attribute("type")))
      {
        furniture.append(start..<size)
      }
      if element.name == "note", size > start {
        noteSpans.append(start..<size)
      }
      if element.name == "formula", size > start {
        formulas.append(start..<size)
      }
      if inMath, Self.mathTokens.contains(element.name), size > start {
        symbols += mathWords(element.name, in: start..<size)
      }
      if element.name == "w" || element.name == "m", size > start {
        let word = Word(
          range: start..<size, part: element.attribute("part"), element: element.name,
          lemma: element.attribute("lemma"), msd: element.attribute("msd"), language: languages.last ?? "",
          wordClass: element.attribute("class"),
          zones: element.attribute("facs").split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix("#") }
            .map { String($0.dropFirst()) }, id: element.attribute("xml:id"))
        if element.name == "w" {
          // Descendants close immediately before their word. Take just
          // those parts, without walking every preceding word on the page.
          while let part = words.last, part.element == "m", word.range.contains(part.range.lowerBound) {
            words.removeLast()
            if !part.id.isEmpty {
              // An ambiguous ID must never resolve to an arbitrary occurrence.
              morphemes[part.id] = morphemes[part.id] == nil ? part.range : 0..<0
            }
          }
          while let mark = marks.last, word.range.contains(mark.range.lowerBound) {
            marks.removeLast()
          }
        }
        words.append(word)
      }
      if element.name == "pc", !inMath, size > start,
        !scalars[start..<size].contains(where: { $0.properties.isWhitespace })
      {
        marks.append(
          Word(
            range: start..<size, part: "", element: "pc", lemma: element.attribute("lemma"),
            msd: element.attribute("msd"), language: languages.last ?? "", wordClass: element.attribute("class"),
            zones: element.attribute("facs").split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix("#") }
              .map { String($0.dropFirst()) }, id: element.attribute("xml:id")))
      }
      // A line-starting element (and a speech's first child) ends its line,
      // so its last word never runs into the next line's first.
      if Self.lineStarts.contains(element.name) || Self.setApart.contains(element.name) || firstOfSpeech {
        endLine()
      }
      // What follows a figure starts a new line.
      if Self.setApart.contains(element.name) { startLine() }
    }

    /// The words a MathML token element prints, over its text (gnorium-python
    /// `math_words`): an `mtext`'s runs between white space; any other
    /// token's text, white space trimmed, as one word, unless it prints
    /// nothing (`invisible`).
    private func mathWords(_ name: String, in range: Range<Int>) -> [Word] {
      var runs: [Range<Int>] = []
      var begun: Int?
      for index in range {
        if scalars[index].properties.isWhitespace {
          if let start = begun { runs.append(start..<index) }
          begun = nil
        } else if begun == nil {
          begun = index
        }
      }
      if let start = begun { runs.append(start..<range.upperBound) }
      guard let firstRun = runs.first, let lastRun = runs.last else { return [] }
      if name == "mtext" { return runs.map { Word(range: $0, part: "", element: name) } }
      let printed = firstRun.lowerBound..<lastRun.upperBound
      if scalars[printed].allSatisfy({ Self.invisible.contains($0) }) { return [] }
      return [Word(range: printed, part: "", element: name)]
    }

    /// The line a point of the text is on: 1 + the line starts at or before it.
    func line(at offset: Int) -> Int {
      1 + breaks.filter { $0 <= offset }.count
    }

    func text(_ range: Range<Int>) -> String {
      var text = ""
      text.unicodeScalars.append(contentsOf: scalars[range])
      return text
    }

    /// Every printed Unicode unit in the text: letter runs (with internal
    /// apostrophes), number runs (with internal decimal/group marks), and each
    /// punctuation mark, symbol (excluding U+FFFC gap placeholders) or
    /// standalone combining mark with any trailing combining marks
    /// (gnorium-python `tokens`).
    var tokens: [Range<Int>] {
      enum Mode { case letter, number, mark }
      func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
      }
      func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: return true
        default: return false
        }
      }
      func isNumber(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .decimalNumber, .letterNumber, .otherNumber: return true
        default: return false
        }
      }
      func isPunctuationOrSymbol(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar != "\u{FFFC}" else { return false }
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
          .initialPunctuation, .finalPunctuation, .otherPunctuation,
          .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
          return true
        default: return false
        }
      }
      var found: [Range<Int>] = []
      var start: Int?
      var mode: Mode?
      func flush(_ index: Int) {
        if let begun = start {
          found.append(begun..<index)
          start = nil
          mode = nil
        }
      }
      for (index, scalar) in scalars.enumerated() {
        if isMark(scalar) {
          if start == nil {
            start = index
            mode = .mark
          }
        } else if isLetter(scalar) {
          if mode != .letter {
            flush(index)
            start = index
            mode = .letter
          }
        } else if isNumber(scalar) {
          if mode != .number {
            flush(index)
            start = index
            mode = .number
          }
        } else if (scalar == "'" || scalar == "\u{2019}" || scalar == "\u{200C}" || scalar == "\u{200D}")
          && mode == .letter && index + 1 < scalars.count
          && (isLetter(scalars[index + 1]) || isMark(scalars[index + 1]))
        {
          continue
        } else if (scalar == "." || scalar == "," || scalar == "\u{066B}" || scalar == "\u{066C}")
          && mode == .number && index + 1 < scalars.count
          && isNumber(scalars[index + 1])
        {
          continue
        } else if isPunctuationOrSymbol(scalar) {
          flush(index)
          start = index
          mode = .mark
        } else {
          flush(index)
        }
      }
      flush(scalars.count)
      return found
    }

    /// Whether `range` lies inside page furniture (`FURNITURE` or provenance/binding note).
    private func isFurniture(_ range: Range<Int>) -> Bool {
      furniture.contains { $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound }
    }

    /// The first `<note>` span enclosing `range`, if any.
    private func enclosingNote(_ range: Range<Int>) -> Range<Int>? {
      noteSpans.first { $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound }
    }

    /// The page's words as anchors count them (`tei-line-word-v7`), in order:
    /// its `<w>`s, its single-mark `<pc>`s, the symbols each `<formula>` prints
    /// (`symbols`), and any token of text none of them covers. The parts of a
    /// word broken over lines are one word; a page's leading continuation
    /// (`<w part="M|F">` before any non-furniture word of its own) is the
    /// previous page's word.
    var units: [Unit] {
      func mergeRanges(_ input: [Range<Int>]) -> [Range<Int>] {
        let nonEmpty: [Range<Int>] = input.filter { !$0.isEmpty }.sorted { (a: Range<Int>, b: Range<Int>) -> Bool in
          if a.lowerBound != b.lowerBound { return a.lowerBound < b.lowerBound }
          return a.upperBound < b.upperBound
        }
        var merged: [Range<Int>] = []
        merged.reserveCapacity(nonEmpty.count)
        for r in nonEmpty {
          if let last = merged.last, r.lowerBound <= last.upperBound {
            merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound)
          } else {
            merged.append(r)
          }
        }
        return merged
      }
      func overlapsAny(_ range: Range<Int>, in merged: [Range<Int>]) -> Bool {
        guard !range.isEmpty, !merged.isEmpty else { return false }
        var low = 0
        var high = merged.count
        while low < high {
          let mid = low + (high - low) / 2
          if merged[mid].upperBound <= range.lowerBound {
            low = mid + 1
          } else {
            high = mid
          }
        }
        return low < merged.count && merged[low].lowerBound < range.upperBound
      }
      // Keep only non-dominated word ranges so lowerBound and upperBound are both strictly increasing.
      let rawWordRanges: [Range<Int>] = words.map(\.range)
      let sortedWordRanges: [Range<Int>] = rawWordRanges.sorted { (a: Range<Int>, b: Range<Int>) -> Bool in
        if a.lowerBound != b.lowerBound { return a.lowerBound < b.lowerBound }
        return a.upperBound > b.upperBound
      }
      var wordEnvelope: [Range<Int>] = []
      wordEnvelope.reserveCapacity(sortedWordRanges.count)
      var maxUpper = Int.min
      for r in sortedWordRanges {
        if r.upperBound > maxUpper {
          wordEnvelope.append(r)
          maxUpper = r.upperBound
        }
      }
      func containedInAnyWord(_ range: Range<Int>) -> Bool {
        guard !wordEnvelope.isEmpty else { return false }
        var low = 0
        var high = wordEnvelope.count
        while low < high {
          let mid = low + (high - low) / 2
          if wordEnvelope[mid].lowerBound <= range.lowerBound {
            low = mid + 1
          } else {
            high = mid
          }
        }
        let idx = low - 1
        return idx >= 0 && wordEnvelope[idx].upperBound >= range.upperBound
      }
      let mergedFormulas = mergeRanges(formulas)
      var activeMarks: [Word] = []
      activeMarks.reserveCapacity(marks.count)
      for mark in marks {
        if !containedInAnyWord(mark.range) && !overlapsAny(mark.range, in: mergedFormulas) {
          activeMarks.append(mark)
        }
      }
      let activeMarkRanges: [Range<Int>] = activeMarks.map(\.range)
      let mergedCovered = mergeRanges(rawWordRanges + activeMarkRanges + formulas)
      var loose: [Range<Int>] = []
      loose.reserveCapacity(tokens.count)
      for token in tokens {
        if !overlapsAny(token, in: mergedCovered) {
          loose.append(token)
        }
      }
      let items =
        (words.map { ($0.range, Optional($0.part), Optional($0)) }
        + activeMarks.map { ($0.range, String?.none, Optional($0)) }
        + symbols.map { ($0.range, String?.none, Optional($0)) }
        + loose.map { ($0, String?.none, Word?.none) })
        .sorted { $0.0.lowerBound < $1.0.lowerBound }
      var found: [Unit] = []
      var perLine: [Int: Int] = [:]
      @inline(__always)
      func add(_ range: Range<Int>, _ part: String?, _ word: Word?) -> Int {
        let line = line(at: range.lowerBound)
        perLine[line, default: 0] += 1
        found.append(
          .init(
            line: line, number: perLine[line]!, ranges: [range], surface: text(range),
            runsOn: part == "I" || part == "M", element: word?.element ?? "", lemma: word?.lemma ?? "",
            msd: word?.msd ?? "", language: word?.language ?? "", wordClass: word?.wordClass ?? "",
            zones: word?.zones ?? [], id: word?.id ?? ""))
        return found.count - 1
      }
      var openBody: Int? = nil
      var openFurniture: Int? = nil
      var seenBody = false
      for (range, part, word) in items {
        let isFurn = isFurniture(range)
        if let part, part == "M" || part == "F" {
          let openIdx = isFurn ? openFurniture : openBody
          if let openIdx {
            var prev = found[openIdx]
            let stillOpen = part == "M"
            prev.ranges.append(range)
            prev.surface += text(range)
            prev.runsOn = stillOpen
            prev.zones += word?.zones.filter { !prev.zones.contains($0) } ?? []
            found[openIdx] = prev
            if !stillOpen {
              if isFurn { openFurniture = nil } else { openBody = nil }
            }
            continue
          }
          if (!isFurn && !seenBody) || (isFurn && found.isEmpty) { continue }
        }
        if isFurn {
          if let openIdx = openFurniture, word != nil {
            found[openIdx].runsOn = false
            openFurniture = nil
          }
          let idx = add(range, part, word)
          if part == "I" || part == "M" { openFurniture = idx }
        } else {
          if let openIdx = openBody, word != nil {
            let itemNote = enclosingNote(range)
            let prevNote = enclosingNote(found[openIdx].range)
            // An intervening <note> that does not enclose the open word must not
            // sever an intra-page <w part="I">…<w part="F"> join.
            if itemNote == nil || itemNote == prevNote {
              found[openIdx].runsOn = false
              openBody = nil
            }
          }
          let idx = add(range, part, word)
          seenBody = true
          if part == "I" || part == "M" { openBody = idx }
        }
      }
      return found
    }

    /// The text a page begins with that goes on with the previous page's
    /// broken word (its leading non-furniture `<w part="M|F">`s), and whether
    /// the word ends on this page.
    var leadingContinuation: (text: String, ends: Bool) {
      var continued = ""
      for word in words {
        if isFurniture(word.range) { continue }
        guard word.part == "M" || word.part == "F" else { return (continued, true) }
        continued += text(word.range)
        if word.part == "F" { return (continued, true) }
      }
      return (continued, continued.isEmpty)
    }

    /// How surfaces are compared: compatibility-folded, case-folded, long s
    /// as s, curly apostrophe as straight, white space single
    /// (gnorium-python `fold`).
    static func fold(_ word: String) -> String {
      word.precomposedStringWithCompatibilityMapping
        .folding(options: .caseInsensitive, locale: nil)
        .replacingOccurrences(of: "ſ", with: "s").replacingOccurrences(of: "\u{2019}", with: "'")
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// An element the projection leaves out: each of its texts stands at the
    /// point it would be.
    private func leaveOut(_ element: TEIMarkup.Element, at point: Int? = nil) {
      let point = point ?? size
      element.projectedStart = point
      for (index, node) in element.children.enumerated() {
        switch node {
        case .text: element.projected[index] = .init(start: point, counted: false)
        case .element(let child): leaveOut(child, at: point)
        }
      }
    }
  }

  /// A word of a page as a quote's anchor names it (`tei-line-word-v5`):
  /// its line (`TEIProjection.breaks`), its place among the words
  /// starting on that line, and its surface as written, which must still read
  /// there.
  public struct TEIWordPosition: Sendable, Equatable {
    public let line: Int
    public let word: Int
    public let surface: String
    /// An explicit <m> inside the word. The surface and word number
    /// still name its containing word, whose zones locate it on the scan.
    public let morphemeID: String?

    public init(line: Int, word: Int, surface: String, morphemeID: String? = nil) {
      self.line = line
      self.word = word
      self.surface = surface
      self.morphemeID = morphemeID
    }
  }

  /// Where a word stands on its page, as a quote's anchor counts it
  /// (`tei-line-word-v5`): its line and its place among the words starting
  /// on that line. What a reader's word is found by.
  public struct TEIWordPlace: Sendable, Hashable {
    public let line: Int
    public let word: Int

    public init(line: Int, word: Int) {
      self.line = line
      self.word = word
    }
  }

  /// A word of a page and what the transcription says of it: its place,
  /// its surface as written on the page, and its `<w>`'s (or a cited
  /// form's `<m>`) lemma, word class (`@class`, a gnorium-shared
  /// PartOfSpeech raw value; UD UPOS derives from it) and morphology
  /// (`@msd`, UD features); "" where the transcription says nothing (a
  /// token neither covers says nothing).
  public struct TEIWord: Sendable, Equatable {
    public let place: TEIWordPlace
    public let surface: String
    /// "w", "m" (a form cited as a form), a MathML token element ("mi",
    /// "mn", "mo", "ms", "mtext": a symbol a formula prints), or "" for a
    /// token none of them covers.
    public let element: String
    public let lemma: String
    public let morphology: String
    /// Its language, as the nearest `xml:lang` over it names it (ISO 639-3,
    /// as recognition writes it); "" where none does.
    public let language: String
    /// Its word class (`@class`: "noun", "preposition", "suffix"); "" where
    /// none is written.
    public let wordClass: String
    /// Its zones on the scan, as its `@facs` names them (their ids): the
    /// tools' word zones its ink is in, one per piece (a word the print
    /// spaces apart, or broken over lines, has several); empty where it
    /// names none.
    public let zones: [String]
    /// Its `xml:id` (its first part's, for a word split over lines or
    /// pages): what its sentiment assignment names it by. "" where it has none.
    public let id: String

    /// What a quote's picked form names it by (user, 2026-11-03): its
    /// `xml:id`; on a calibrated page, whose words explication has not given
    /// ids yet, its first zone (its `@facs`, "p3-wz12" as a document lays
    /// it), unique in the document as a zone's id is; "" where it has
    /// neither.
    public var key: String {
      guard id.isEmpty else { return id }
      return zones.first ?? ""
    }

    /// Whether it is not a whole word (user, 2026-09-29): a form cited as a
    /// form (`<m>`: an affix, a root, a stem), or its lemma or surface an
    /// affix ("με-", "-τρον").
    public var isFragment: Bool {
      element == "m" || [lemma, surface].contains { $0.hasPrefix("-") || $0.hasSuffix("-") }
    }
  }

  /// An `<s>` of a page (`TEIRenderer.sentenceElements(of:)`).
  public struct TEISentence: Sendable, Equatable {
    /// Its `xml:id`; "" where it has none.
    public let id: String
    /// "I", "M" or "F" for a part of a sentence split over blocks or
    /// pages; "" when whole.
    public let part: String
    /// Its text, its white space collapsed.
    public let text: String
    /// The words it holds, in reading order.
    public let words: [TEIWord]
  }

  extension TEIRenderer {
    /// Resolve the IDs in a filed quote in order. An <m> may be cited
    /// alone or inside a <w>. Only the former has its own word number.
    public static func quoteSpans(of ids: [String], on page: TEIPage) -> [(start: TEIWordPosition, end: TEIWordPosition)]? {
      guard !ids.isEmpty else { return nil }
      let projection = page.projection
      let units = page.units
      func position(_ unit: TEIProjection.Unit, part: String? = nil) -> TEIWordPosition {
        .init(line: unit.line, word: unit.number, surface: unit.surface, morphemeID: part)
      }
      func member(_ place: TEIWordPlace) -> TEIProjection.Unit? {
        units.first { $0.line == place.line && $0.number == place.word }
      }
      lazy var phrases = Self.phrases(of: page)
      var spans: [(start: TEIWordPosition, end: TEIWordPosition)] = []
      for id in ids {
        guard !id.isEmpty else { return nil }
        if let part = projection.morphemes[id] {
          guard !part.isEmpty, let word = units.first(where: { $0.range.contains(part.lowerBound) }),
            word.element == "w", part.upperBound <= word.range.upperBound
          else { return nil }
          let at = position(word, part: id)
          spans.append((at, at))
        } else if let unit = units.first(where: { ($0.id.isEmpty ? $0.zones.first : $0.id) == id }) {
          let at = position(unit)
          spans.append((at, at))
        } else if let phrase = phrases.first(where: { $0.id == id }),
          let first = phrase.words.first.flatMap(member), let last = phrase.words.last.flatMap(member)
        {
          spans.append((position(first), position(last)))
        } else {
          return nil
        }
      }
      return spans
    }

    /// A page's words as a quote's anchor counts them
    /// (`tei-line-word-v5`), in reading order: each its place, its surface
    /// as written on this page and what its `<w>` says of it. A word broken
    /// over the page break is its part on this page; the part a page begins
    /// with belongs to the previous page's word.
    public static func words(of page: TEIPage) -> [TEIWord] {
      page.units.map {
        TEIWord(
          place: .init(line: $0.line, word: $0.number), surface: $0.surface, element: $0.element,
          lemma: $0.lemma, morphology: $0.msd, language: $0.language, wordClass: $0.wordClass, zones: $0.zones,
          id: $0.id)
      }
    }

    /// The sentence each word of a page is read in (user, 2026-11-01): the
    /// smallest `<s>` of the page holding the word's start, by its place
    /// among the page's sentences in reading order, from 0, as a quote's
    /// sentence is found (`quote(in:)`). A word no `<s>` holds has none.
    ///
    /// A sentence split into parts on the page (`<s part="I|M|F">`: verse
    /// set over two blocks, a sentence leaving a `<hi>`; gnorium-python
    /// `calibration.sentences`) is one: a part "M" or "F" takes the number
    /// of the open part before it, as `quote(in:)` joins them. A part the
    /// page opens with continues the page before and is a sentence of its
    /// own here.
    public static func sentences(of page: TEIPage) -> [TEIWordPlace: Int] {
      let projection = page.projection
      let ordered = projection.sentences.sorted { $0.range.lowerBound < $1.range.lowerBound }
      // Each <s>'s sentence: its parts one.
      var numbers: [Int] = []
      var count = 0
      var open: Int?
      for sentence in ordered {
        if let open, sentence.part == "M" || sentence.part == "F" {
          numbers.append(open)
        } else {
          numbers.append(count)
          count += 1
        }
        open = sentence.part == "I" || sentence.part == "M" ? numbers.last : nil
      }
      var found: [TEIWordPlace: Int] = [:]
      for unit in page.units {
        let start = unit.range.lowerBound
        let holding = ordered.indices.filter { ordered[$0].range.contains(start) }
        guard let smallest = holding.min(by: { ordered[$0].range.count < ordered[$1].range.count }) else { continue }
        found[.init(line: unit.line, word: unit.number)] = numbers[smallest]
      }
      return found
    }

    /// Each `<s>` of each page of a document, page by page in reading order
    /// (user, 2026-11-03: a quote names its sentences by their `xml:id`):
    /// its id, its part ("I", "M" or "F"; "" when whole), its text with its
    /// white space collapsed, and the words it holds, each word in the
    /// smallest `<s>` holding its start, as `sentences(of:)` reads them. A
    /// word broken over the page break is its whole surface, its parts on
    /// the pages it runs over, as an anchor names it (`quote(in:)`).
    public static func sentenceElements(in pages: [TEIPage]) -> [[TEISentence]] {
      let projections = pages.map(\.projection)
      return projections.indices.map { index in
        let projection = projections[index]
        let ordered = projection.sentences.sorted { $0.range.lowerBound < $1.range.lowerBound }
        var held: [[TEIWord]] = Array(repeating: [], count: ordered.count)
        for unit in pages[index].units {
          let start = unit.range.lowerBound
          let holding = ordered.indices.filter { ordered[$0].range.contains(start) }
          guard let smallest = holding.min(by: { ordered[$0].range.count < ordered[$1].range.count }) else {
            continue
          }
          var surface = unit.surface
          if unit.runsOn {
            for following in projections.dropFirst(index + 1) {
              let continuation = following.leadingContinuation
              surface += continuation.text
              if continuation.ends { break }
            }
          }
          held[smallest].append(
            TEIWord(
              place: .init(line: unit.line, word: unit.number), surface: surface, element: unit.element,
              lemma: unit.lemma, morphology: unit.msd, language: unit.language, wordClass: unit.wordClass,
              zones: unit.zones, id: unit.id))
        }
        return ordered.indices.map { at in
          let text = projection.text(ordered[at].range).split(whereSeparator: \.isWhitespace).joined(separator: " ")
          return TEISentence(id: ordered[at].id, part: ordered[at].part, text: text, words: held[at])
        }
      }
    }

    /// Where a quote reads in a document's pages: its words, found by
    /// their line and place in the line on the anchor's page (`start` to
    /// `end`), and the sentence holding them—the smallest `<s>` of the page
    /// holding the words, a sentence split across pages (`<s part="I|M|F">`)
    /// joined over the pages it runs on, as the quotes service joins its
    /// `sentence_parts`—by page (its image service). Where no `<s>` holds
    /// the words, their lines stand for the sentence. Nil when the page is
    /// not among `pages`, or a word is not there or reads otherwise than its
    /// surface: nothing is highlighted rather than the wrong words.
    ///
    /// A quote that runs onto the next image (`endFrameID`, the page after
    /// `frameID`) ends on that page: its words from `start` to the first
    /// page's end and from the next page's start to `end`, highlighted on
    /// both.
    public static func quote(
      in pages: [TEIPage], frameID: String, start: TEIWordPosition, end: TEIWordPosition,
      endFrameID: String? = nil
    ) -> [String: [TEIHighlight]]? {
      quote(in: pages, frameID: frameID, spans: [(start, end)], endFrameID: endFrameID)
    }

    /// All selected forms on one page. Share the projection, its word
    /// numbers and any continued sentences. If one anchor has gone stale,
    /// the selection as a whole cannot stand for the filed evidence.
    public static func quote(
      in pages: [TEIPage], frameID: String, spans: [(start: TEIWordPosition, end: TEIWordPosition)],
      endFrameID: String? = nil
    ) -> [String: [TEIHighlight]]? {
      guard !spans.isEmpty else { return nil }
      let ids = pages.map { serviceID(ofFacsimile: $0.facsimileURL) }
      guard let at = ids.firstIndex(of: frameID) else { return nil }
      // A quote normally needs only its own leaf. A broken word or an
      // explicitly continued sentence can take us beyond its two neighbours.
      let projection = pages[at].projection
      let units = pages[at].units
      // Each word's whole surface: a word broken over the page break is its
      // parts on the pages it runs over.
      func located(_ position: TEIWordPosition, on index: Int) -> TEIProjection.Unit? {
        let onPage = index == at ? units : pages[index].units
        guard
          let unit = onPage.first(where: { $0.line == position.line && $0.number == position.word })
        else { return nil }
        var surface = unit.surface
        if unit.runsOn {
          for following in pages.indices.dropFirst(index + 1) {
            let continuation = pages[following].projection.leadingContinuation
            surface += continuation.text
            if continuation.ends { break }
          }
        }
        guard TEIProjection.fold(surface) == TEIProjection.fold(position.surface) else { return nil }
        return unit
      }
      var sorted: [Int: [TEIProjection.Sentence]] = [:]
      func ordered(_ index: Int) -> [TEIProjection.Sentence] {
        if let cached = sorted[index] { return cached }
        let sentences = pages[index].projection.sentences.sorted { $0.range.lowerBound < $1.range.lowerBound }
        sorted[index] = sentences
        return sentences
      }
      let here = ordered(at)
      func marks(from start: TEIWordPosition, to end: TEIWordPosition) -> [String: [TEIHighlight]]? {
        if start.morphemeID != nil || end.morphemeID != nil {
          guard start == end, endFrameID == nil || endFrameID == frameID else { return nil }
        }
        if let endFrameID, endFrameID != frameID {
          guard at + 1 < ids.count, ids[at + 1] == endFrameID, let first = located(start, on: at),
            let last = located(end, on: at + 1)
          else { return nil }
          let next = pages[at + 1].projection
          // Each page's part of the sentence and of the words: the first
          // page from the first word on, the next up to the last.
          func sentence(_ page: TEIProjection, holding offset: Int) -> Range<Int>? {
            page.sentences.filter { $0.range.contains(offset) }.min { $0.range.count < $1.range.count }?.range
          }
          var highlights: [String: [TEIHighlight]] = [:]
          let opening = sentence(projection, holding: first.range.lowerBound)
            ?? (first.range.lowerBound..<projection.size)
          let closing = sentence(next, holding: max(last.range.upperBound - 1, 0))
            ?? (0..<last.range.upperBound)
          highlights[frameID] = [
            .init(min(opening.lowerBound, first.range.lowerBound)..<projection.size, kind: .sentence),
            .init(first.range.lowerBound..<projection.size, kind: .title),
          ]
          highlights[endFrameID] = [
            .init(0..<max(closing.upperBound, last.range.upperBound), kind: .sentence),
            .init(0..<last.range.upperBound, kind: .title),
          ]
          return highlights
        }
        guard let first = located(start, on: at), let last = located(end, on: at),
          first.range.lowerBound < last.range.upperBound
        else { return nil }
        let title: Range<Int>
        if let id = start.morphemeID {
          guard let part = projection.morphemes[id], !part.isEmpty, first.element == "w",
            first.range.contains(part.lowerBound), part.upperBound <= first.range.upperBound
          else { return nil }
          title = part
        } else {
          title = first.range.lowerBound..<last.range.upperBound
        }
        var highlights: [String: [TEIHighlight]] = [:]
        if let own = here.indices.filter({ i in
          here[i].range.lowerBound <= title.lowerBound && title.upperBound <= here[i].range.upperBound
        }).min(by: { here[$0].range.count < here[$1].range.count }) {
          var low = own
          var high = own
          let continued = ["M", "F"]
          let continuing = ["I", "M"]
          var sequence = here.map { (page: at, sentence: $0) }
          var before = at
          while continued.contains(sequence[low].sentence.part) {
            if low == 0 {
              while low == 0 && before > 0 {
                before -= 1
                let earlier = ordered(before).map { (page: before, sentence: $0) }
                sequence.insert(contentsOf: earlier, at: 0)
                low += earlier.count
                high += earlier.count
              }
            }
            guard low > 0, continuing.contains(sequence[low - 1].sentence.part) else { break }
            low -= 1
          }
          var after = at
          while continuing.contains(sequence[high].sentence.part) {
            while high + 1 == sequence.count && after + 1 < pages.count {
              after += 1
              sequence += ordered(after).map { (page: after, sentence: $0) }
            }
            guard high + 1 < sequence.count, continued.contains(sequence[high + 1].sentence.part) else { break }
            high += 1
          }
          for entry in sequence[low...high] {
            highlights[ids[entry.page], default: []].append(.init(entry.sentence.range, kind: .sentence))
          }
        } else {
          // The words' lines: from the line end before the first to the line end after the last.
          let breaks = projection.breaks
          let from = first.line >= 2 && first.line - 2 < breaks.count ? breaks[first.line - 2] : 0
          let to = last.line - 1 < breaks.count ? breaks[last.line - 1] : projection.size
          highlights[frameID, default: []].append(.init(min(from, title.lowerBound)..<max(to, title.upperBound), kind: .sentence))
        }
        highlights[frameID, default: []].append(.init(title, kind: .title))
        return highlights
      }
      if spans.count == 1 { return marks(from: spans[0].start, to: spans[0].end) }
      var highlights: [String: [TEIHighlight]] = [:]
      for span in spans {
        guard let own = marks(from: span.start, to: span.end) else { return nil }
        for (id, ranges) in own {
          for mark in ranges where !(highlights[id]?.contains(mark) ?? false) {
            highlights[id, default: []].append(mark)
          }
        }
      }
      return highlights
    }

    /// The words a quote reads, in reading order (user, 2026-10-09):
    /// each page's words (`words(of:)`) that its sentence highlight
    /// (`quote`) covers, by the page they start on. Empty where the
    /// anchor no longer reads. The gloss title follows the word marks,
    /// even when the anchor predates explicit forms.
    public static func quoteWords(
      in pages: [TEIPage], frameID: String, start: TEIWordPosition, end: TEIWordPosition, endFrameID: String? = nil
    ) -> [(frameID: String, word: TEIWord, isTitle: Bool)] {
      guard let highlights = quote(in: pages, frameID: frameID, start: start, end: end, endFrameID: endFrameID)
      else { return [] }
      var found: [(frameID: String, word: TEIWord, isTitle: Bool)] = []
      for page in pages {
        let id = serviceID(ofFacsimile: page.facsimileURL)
        let sentences = (highlights[id] ?? []).filter { $0.kind == .sentence }.map(\.range)
        guard !sentences.isEmpty else { continue }
        let titles = (highlights[id] ?? []).filter { $0.kind == .title }.map(\.range)
        for unit in page.units
        where sentences.contains(where: { $0.overlaps(unit.range) }) {
          found.append(
            (
              id,
              TEIWord(
                place: .init(line: unit.line, word: unit.number), surface: unit.surface, element: unit.element,
                lemma: unit.lemma, morphology: unit.msd, language: unit.language, wordClass: unit.wordClass,
                zones: unit.zones, id: unit.id),
              titles.contains { $0.overlaps(unit.range) }
            ))
        }
      }
      return found
    }

    /// The held sentence around an anchor, excluding the anchored text.
    /// Uses the same validated surfaces, diplomatic projection and explicit
    /// cross-page sentence continuation as the reader. No unseen text is added.
    public static func surroundingSentence(
      in pages: [TEIPage], frameID: String, start: TEIWordPosition, end: TEIWordPosition
    ) -> String? {
      guard let highlights = quote(in: pages, frameID: frameID, start: start, end: end) else {
        return nil
      }
      var excludedByPage = highlights.mapValues { $0.filter { $0.kind == .title }.map(\.range) }
      if let at = pages.firstIndex(where: { serviceID(ofFacsimile: $0.facsimileURL) == frameID }),
        pages[at].units.first(where: {
          $0.line == end.line && $0.number == end.word
        })?.runsOn == true
      {
        for page in pages.dropFirst(at + 1) {
          let projection = page.projection
          let id = serviceID(ofFacsimile: page.facsimileURL)
          for word in projection.words {
            guard word.part == "M" || word.part == "F" else { break }
            excludedByPage[id, default: []].append(word.range)
            if word.part == "F" { break }
          }
          if projection.leadingContinuation.ends { break }
        }
      }
      var parts: [String] = []
      var seenIDs: Set<String> = []
      for page in pages {
        let id = serviceID(ofFacsimile: page.facsimileURL)
        guard seenIDs.insert(id).inserted, let marked = highlights[id] else { continue }
        let projection = page.projection
        let excluded = excludedByPage[id] ?? []
        for sentence in marked where sentence.kind == .sentence {
          var fragment = ""
          for offset in sentence.range {
            guard offset >= 0, offset < projection.scalars.count else { break }
            if excluded.contains(where: { $0.contains(offset) }) {
              fragment += " "
            } else {
              fragment.unicodeScalars.append(projection.scalars[offset])
            }
          }
          parts.append(fragment)
        }
      }
      let context = parts.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(
        separator: " ")
      return context.isEmpty ? nil : context
    }

    /// A document cut down to the pages around one: the page reading
    /// `serviceID` and up to `radius` pages either side, each page's markup
    /// exactly as the whole document has it (so offsets counted in a page
    /// hold in the excerpt). Nil when no page reads that image.
    public static func excerpt(of xml: String, around serviceID: String, radius: Int = 1) -> String? {
      guard let body = XMLFormatter.text(of: xml) else { return nil }
      let breaks = pageBreaks(in: body)
      guard
        let at = breaks.firstIndex(where: { self.serviceID(ofFacsimile: $0.facsimileURL) == serviceID })
      else { return nil }
      let clampedRadius = max(0, radius)
      let first = at > clampedRadius ? at - clampedRadius : 0
      let (sum, overflow) = at.addingReportingOverflow(clampedRadius)
      let last = overflow ? breaks.count - 1 : min(breaks.count - 1, sum)
      let end = last + 1 < breaks.count ? breaks[last + 1].tag.lowerBound : body.endIndex
      // The document's facsimile comes along: its pages' zones are there.
      let root = XMLFormatter.opening("TEI", in: xml) ?? #"<TEI xmlns="http://www.tei-c.org/ns/1.0">"#
      let opening = XMLFormatter.opening("text", in: xml) ?? "<text>"
      return root + TEIFacsimile.blocks(in: xml) + opening
        + XMLFormatter.balancedSlice(of: body, range: breaks[first].tag.lowerBound..<end) + "</text></TEI>"
    }
  }
#endif
