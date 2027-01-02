#if SERVER
  import Foundation

  /// Occurrence-aware identity of a page within a TEI document: its normalized
  /// IIIF service ID plus its 0-based page ordinal (`TEIPage.pageIndex`),
  /// keeping distinct cropped regions that share one IIIF service separate.
  public struct TEIPageKey: Sendable, Hashable {
    public let serviceID: String
    public let pageIndex: Int

    public init(serviceID: String, pageIndex: Int) {
      self.serviceID = serviceID
      self.pageIndex = pageIndex
    }
  }

  /// A stretch of a page's reading to set apart, counted as the quotes service
  /// counts a page (`TEIProjection`): a quote's sentence, and its word.
  public struct TEIHighlight: Sendable, Equatable, Hashable {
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
  public struct TEIProjection: Sendable {
    /// Reusable page-local index mapping word keys (`xml:id`, else first `@facs`
    /// zone ID), `(line, word)` positions, morpheme-containing units, sorted
    /// sentence intervals, and non-body note/furniture spans once per page.
    public struct PageWordIndex: Sendable {
      /// Words of the page in reading order (matching `TEIRenderer.words(of:)`).
      public let words: [TEIWord]
      /// First word slot (index into `words`) for each non-empty `word.key`
      /// (`xml:id`, else first `@facs` zone ID).
      /// Swift dictionary keys compare canonically. Use index(forID:) for XML identity.
      public let slotByID: [String: Int]
      private let distinctSpellings: [[UInt8]: Int]
      /// Word slot for each `(line, word)` place on the page.
      public let slotByPlace: [TEIWordPlace: Int]
      /// Sorted sentence spans (`lowerBound` ascending, `upperBound` descending on ties).
      public let sentenceRanges: [Range<Int>]

      let units: [TEIProjection.Unit]
      let orderedSentences: [TEIProjection.Sentence]
      let sentencePrefixMaxUpper: [Int]
      let unitRangeIndex: [(range: Range<Int>, unitIndex: Int)]
      let unitPrefixMaxUpper: [Int]
      let nonBodySpans: [Range<Int>]
      let nonBodyStreams: [TEIProjection.StreamKey]
      let nonBodyPrefixMaxUpper: [Int]
      let noteAncestorsByID: [Int: Set<Int>]

      /// Returns the cached page-local word, position, and sentence index for `page`.
      public init(page: TEIPage) {
        self = page.wordIndex
      }

      /// Returns the cached page-local word, position, and sentence index for `page`.
      public static func of(_ page: TEIPage) -> PageWordIndex {
        page.wordIndex
      }

      init(projection: TEIProjection, units: [TEIProjection.Unit]) {
        self.units = units
        var words: [TEIWord] = []
        words.reserveCapacity(units.count)
        var slotByID: [String: Int] = [:]
        slotByID.reserveCapacity(units.count)
        var distinctSpellings: [[UInt8]: Int] = [:]
        var slotByPlace: [TEIWordPlace: Int] = [:]
        slotByPlace.reserveCapacity(units.count)
        var unitRanges: [(range: Range<Int>, unitIndex: Int)] = []
        unitRanges.reserveCapacity(units.count)

        for (i, unit) in units.enumerated() {
          let place = TEIWordPlace(line: unit.line, word: unit.number)
          let word = TEIWord(
            place: place, surface: unit.surface, element: unit.element,
            lemma: unit.lemma, morphology: unit.msd, language: unit.language,
            wordClass: unit.wordClass, zones: unit.zones, id: unit.id)
          words.append(word)
          if slotByPlace[place] == nil {
            slotByPlace[place] = i
          }
          let key = word.key
          if !key.isEmpty {
            if let first = slotByID[key] {
              if !XMLFormatter.bytesEqual(words[first].key, key) {
                let bytes = Array(key.utf8)
                if distinctSpellings[bytes] == nil { distinctSpellings[bytes] = i }
              }
            } else {
              slotByID[key] = i
            }
          }
          for part in unit.ranges where !part.isEmpty {
            unitRanges.append((part, i))
          }
        }
        self.words = words
        self.slotByID = slotByID
        self.distinctSpellings = distinctSpellings
        self.slotByPlace = slotByPlace

        unitRanges.sort {
          if $0.range.lowerBound != $1.range.lowerBound {
            return $0.range.lowerBound < $1.range.lowerBound
          }
          return $0.unitIndex < $1.unitIndex
        }
        var uPrefixMax: [Int] = []
        uPrefixMax.reserveCapacity(unitRanges.count)
        var runningUnitMax = Int.min
        for entry in unitRanges {
          if entry.range.upperBound > runningUnitMax { runningUnitMax = entry.range.upperBound }
          uPrefixMax.append(runningUnitMax)
        }
        self.unitRangeIndex = unitRanges
        self.unitPrefixMaxUpper = uPrefixMax

        let sortedSentences = projection.sentences.sorted {
          if $0.range.lowerBound != $1.range.lowerBound {
            return $0.range.lowerBound < $1.range.lowerBound
          }
          return $0.range.upperBound > $1.range.upperBound
        }
        self.orderedSentences = sortedSentences
        self.sentenceRanges = sortedSentences.map(\.range)

        var sPrefixMax: [Int] = []
        sPrefixMax.reserveCapacity(sortedSentences.count)
        var runningSentenceMax = Int.min
        for sentence in sortedSentences {
          if sentence.range.upperBound > runningSentenceMax {
            runningSentenceMax = sentence.range.upperBound
          }
          sPrefixMax.append(runningSentenceMax)
        }
        self.sentencePrefixMaxUpper = sPrefixMax

        var combinedNonBody: [(range: Range<Int>, stream: TEIProjection.StreamKey)] = []
        combinedNonBody.reserveCapacity(projection.noteSpans.count + projection.furniture.count)
        for note in projection.noteSpans where !note.range.isEmpty {
          combinedNonBody.append((note.range, .note(note.id)))
        }
        for furn in projection.furniture where !furn.isEmpty {
          combinedNonBody.append((furn, .furniture))
        }
        combinedNonBody.sort {
          if $0.range.lowerBound != $1.range.lowerBound { return $0.range.lowerBound < $1.range.lowerBound }
          return $0.range.upperBound < $1.range.upperBound
        }
        var nbSpans: [Range<Int>] = []
        var nbStreams: [TEIProjection.StreamKey] = []
        var nbPrefixMax: [Int] = []
        nbSpans.reserveCapacity(combinedNonBody.count)
        nbStreams.reserveCapacity(combinedNonBody.count)
        nbPrefixMax.reserveCapacity(combinedNonBody.count)
        var runningNonBodyMax = Int.min
        for entry in combinedNonBody {
          if entry.range.upperBound > runningNonBodyMax { runningNonBodyMax = entry.range.upperBound }
          nbSpans.append(entry.range)
          nbStreams.append(entry.stream)
          nbPrefixMax.append(runningNonBodyMax)
        }
        self.nonBodySpans = nbSpans
        self.nonBodyStreams = nbStreams
        self.nonBodyPrefixMaxUpper = nbPrefixMax

        let sortedNotes = projection.noteSpans.sorted { a, b in
          if a.range.lowerBound != b.range.lowerBound { return a.range.lowerBound < b.range.lowerBound }
          if a.range.upperBound != b.range.upperBound { return a.range.upperBound > b.range.upperBound }
          return a.depth < b.depth
        }
        var openNoteAncestors: [TEIProjection.NoteSpan] = []
        var ancestorsByID: [Int: Set<Int>] = [:]
        for note in sortedNotes {
          while let top = openNoteAncestors.last,
            top.range.upperBound <= note.range.lowerBound || top.depth >= note.depth
          {
            openNoteAncestors.removeLast()
          }
          if !openNoteAncestors.isEmpty {
            ancestorsByID[note.id] = Set(openNoteAncestors.map(\.id))
          }
          openNoteAncestors.append(note)
        }
        self.noteAncestorsByID = ancestorsByID
      }

      /// O(1) lookup of word slot by `xml:id` (or first `@facs` zone fallback `TEIWord.key`).
      public func index(forID id: String) -> Int? {
        guard let first = slotByID[id] else { return nil }
        if XMLFormatter.bytesEqual(words[first].key, id) { return first }
        return distinctSpellings[Array(id.utf8)]
      }

      /// O(1) lookup of `TEIWord` by `xml:id` (or first `@facs` zone fallback `TEIWord.key`).
      public func word(forID id: String) -> TEIWord? { index(forID: id).map { words[$0] } }

      /// O(1) lookup of word slot by `(line, word)` place.
      public func index(at place: TEIWordPlace) -> Int? { slotByPlace[place] }

      /// O(1) lookup of `TEIWord` by `(line, word)` place.
      public func word(at place: TEIWordPlace) -> TEIWord? { slotByPlace[place].map { words[$0] } }

      /// O(1) lookup of word slot by `(line, word)`.
      public func index(line: Int, word: Int) -> Int? {
        slotByPlace[TEIWordPlace(line: line, word: word)]
      }

      /// O(log S) lookup of the smallest sentence index in `sentenceRanges` containing `offset`.
      public func smallestSentenceIndex(containing offset: Int) -> Int? {
        guard offset < Int.max else { return nil }
        return smallestSentenceIndex(enclosing: offset..<(offset + 1))
      }

      /// O(log S) lookup of the smallest sentence index in `sentenceRanges`
      /// enclosing `subrange` (breaking equal-length ties by earliest index).
      public func smallestSentenceIndex(enclosing subrange: Range<Int>) -> Int? {
        guard !orderedSentences.isEmpty else { return nil }
        var lo = 0
        var hi = orderedSentences.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if orderedSentences[mid].range.lowerBound <= subrange.lowerBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        guard lo > 0 else { return nil }
        var best: Int? = nil
        var bestCount = Int.max
        var i = lo - 1
        while i >= 0 {
          if sentencePrefixMaxUpper[i] < subrange.upperBound { break }
          let r = orderedSentences[i].range
          if r.upperBound >= subrange.upperBound {
            let count = r.count
            // Walking backward: `<=` guarantees earliest index wins equal-length ties.
            if best == nil || count <= bestCount {
              best = i
              bestCount = count
            }
          }
          i -= 1
        }
        return best
      }

      /// O(log S) lookup of the smallest sentence index enclosing every range in `ranges`.
      public func smallestSentenceIndex(enclosingAll ranges: [Range<Int>]) -> Int? {
        guard let first = ranges.first else { return nil }
        var minLower = first.lowerBound
        var maxUpper = first.upperBound
        for r in ranges.dropFirst() {
          if r.lowerBound < minLower { minLower = r.lowerBound }
          if r.upperBound > maxUpper { maxUpper = r.upperBound }
        }
        return smallestSentenceIndex(enclosing: minLower..<maxUpper)
      }

      /// O(log W) lookup of the first unit containing `subrange` (e.g. a morpheme inside `<w>`).
      func unit(containing subrange: Range<Int>) -> TEIProjection.Unit? {
        guard !unitRangeIndex.isEmpty else { return nil }
        var lo = 0
        var hi = unitRangeIndex.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if unitRangeIndex[mid].range.lowerBound <= subrange.lowerBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        guard lo > 0 else { return nil }
        var bestUnitIndex: Int? = nil
        var i = lo - 1
        while i >= 0 {
          if unitPrefixMaxUpper[i] < subrange.upperBound { break }
          let entry = unitRangeIndex[i]
          if entry.range.upperBound >= subrange.upperBound {
            if let current = bestUnitIndex {
              if entry.unitIndex < current { bestUnitIndex = entry.unitIndex }
            } else {
              bestUnitIndex = entry.unitIndex
            }
          }
          i -= 1
        }
        return bestUnitIndex.map { units[$0] }
      }

      /// O(log N + k) lookup of non-body spans overlapping `envelope` that do
      /// not belong to (or enclose) `stream` and do not enclose any protected
      /// endpoint range.
      func excludedSpans(
        for stream: TEIProjection.StreamKey,
        in envelope: Range<Int>,
        protecting endpoints: [Range<Int>] = []
      ) -> [Range<Int>] {
        guard !nonBodySpans.isEmpty, !envelope.isEmpty else { return [] }
        // Find all spans with `lowerBound < envelope.upperBound`.
        var lo = 0
        var hi = nonBodySpans.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if nonBodySpans[mid].lowerBound < envelope.upperBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        guard lo > 0 else { return [] }
        var result: [Range<Int>] = []
        var i = lo - 1
        while i >= 0 {
          if nonBodyPrefixMaxUpper[i] <= envelope.lowerBound { break }
          let span = nonBodySpans[i]
          let spanStream = nonBodyStreams[i]
          if span.upperBound > envelope.lowerBound && spanStream != stream {
            let isAncestorNote: Bool
            if case .note(let id) = stream, case .note(let otherID) = spanStream {
              isAncestorNote = noteAncestorsByID[id]?.contains(otherID) == true
            } else {
              isAncestorNote = false
            }
            if !isAncestorNote
              && !endpoints.contains(where: { span.lowerBound <= $0.lowerBound && $0.upperBound <= span.upperBound })
            {
              result.append(span)
            }
          }
          i -= 1
        }
        return result
      }

      /// O(log N + k) lookup of non-body spans overlapping `envelope` that do
      /// not enclose either `[firstStart..<firstEnd]` or `[lastStart..<lastEnd]`.
      func interveningNonBodySpans(
        in envelope: Range<Int>, firstStart: Int, firstEnd: Int, lastStart: Int, lastEnd: Int
      ) -> [Range<Int>] {
        excludedSpans(for: .body, in: envelope, protecting: [firstStart..<firstEnd, lastStart..<lastEnd])
      }
    }
    /// Where a text node starts, and whether the projection counts it: one it
    /// leaves out stands at the point where it would be.
    struct Position {
      let start: Int
      let counted: Bool
    }

    /// An `<s>`: its span, its `part` ("I", "M" or "F" for a sentence split
    /// across pages; "" when whole), its `xml:id` ("" where it has none), and
    /// the logical text stream it belongs to.
    struct Sentence: Equatable {
      let range: Range<Int>
      let part: String
      var id = ""
      let stream: StreamKey
    }

    /// A logical text stream within a page: main body text, page furniture
    /// (`speaker`, `fw`, `label`, provenance/binding `<note>`), or a distinct
    /// non-furniture `<note>` identified by its traversal ordinal.
    enum StreamKey: Hashable, Sendable {
      case body
      case furniture
      case note(Int)
    }

    struct NoteSpan: Equatable, Sendable {
      let id: Int
      let range: Range<Int>
      let depth: Int
    }

    /// The leading body continuation fragments on a page (one or more
    /// `<w part="M|F">` before any non-furniture, non-note body word), computed
    /// once per page and reused for unit numbering, surface assembly,
    /// highlighting, and surrounding-sentence exclusion.
    struct LeadingContinuation: Equatable, Sendable {
      let ranges: [Range<Int>]
      let text: String
      let ends: Bool
    }

    struct Analysis: Equatable, Sendable {
      let units: [Unit]
      let leadingContinuation: LeadingContinuation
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
      /// Whether it stands inside page furniture.
      var isFurniture = false
      /// The innermost enclosing non-furniture `<note>` ordinal, or nil outside notes.
      var noteID: Int? = nil

      var stream: StreamKey {
        if isFurniture { return .furniture }
        if let noteID { return .note(noteID) }
        return .body
      }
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
      /// The logical text stream this unit belongs to (`.body`, `.furniture`, or `.note`).
      var stream: StreamKey = .body
      var range: Range<Int> { ranges[0].lowerBound..<ranges[ranges.count - 1].upperBound }

      func contains(_ subrange: Range<Int>) -> Bool {
        ranges.contains { $0.lowerBound <= subrange.lowerBound && subrange.upperBound <= $0.upperBound }
      }

      func overlaps(_ other: Range<Int>) -> Bool {
        ranges.contains { $0.overlaps(other) }
      }
    }

    private static let excluded: Set<String> = [
      "teiHeader", "facsimile", "standOff", "tagsDecl", "rendition", "supplied", "reg", "expan", "corr", "ex",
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
    static let invisible: Set<Unicode.Scalar> = ["\u{2061}", "\u{2062}", "\u{2063}", "\u{2064}"]

    /// Whether a MathML `<semantics>` is a mark of a formula that could not
    /// be read: its `annotation-xml` holds TEI's `<gap>` (gnorium-python
    /// `is_math_gap`, recognition `formulas.py`).
    static func isMathGap(_ element: TEIMarkup.Element) -> Bool {
      element.isMathML && element.name == "semantics"
        && element.elements.contains {
          $0.isMathML && $0.name == "annotation-xml" && $0.elements.contains { $0.isTEI && $0.name == "gap" }
        }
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
    private(set) var morphemes: [[UInt8]: Range<Int>] = [:]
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
    /// Spans of `<note>` elements, keyed by traversal ordinal and nesting depth
    /// so intervening notes maintain independent broken-word state.
    private(set) var noteSpans: [NoteSpan] = []
    /// Where each line after the first starts, in document order
    /// (`tei-line-word-v7`, gnorium-python `ANCHOR_VERSION`): after each
    /// `<lb/>` (`break="no"` too) and at the start of each verse line, block
    /// and first child of an `<sp>`, once text has been read since the last
    /// start, so an `<lb/>` at a block's start is the same line.
    private(set) var breaks: [Int] = []
    /// Structural edges that separate loose tokens without adding a projected scalar.
    private var tokenBoundaries: Set<Int> = []
    /// Whether text has been read since the last line start.
    private var read = false
    /// The `xml:lang` of each element being visited that specifies one.
    private var languages: [String] = []
    /// Current nesting depth inside page furniture.
    private var furnitureDepth = 0
    /// Stack of open non-furniture `<note>` traversal ordinals.
    private var noteStack: [Int] = []
    private var nextNoteID = 0
    /// Non-furniture `<note>` traversal ordinals that entered this page as
    /// synthetic inherited ancestors (outer-to-inner), outside page furniture.
    private(set) var syntheticNoteIDs: [Int] = []
    /// Non-furniture `<note>` traversal ordinals left unclosed at the end of
    /// this page (outer-to-inner), outside page furniture.
    private(set) var unclosedNoteIDs: [Int] = []

    private var currentStream: StreamKey {
      if furnitureDepth > 0 { return .furniture }
      if let noteID = noteStack.last { return .note(noteID) }
      return .body
    }
    /// The text, scalar by scalar.
    private(set) var scalars: [Unicode.Scalar] = []
    /// Whether what was last added ends a line; nil before anything is.
    private var endsLine: Bool?
    /// Whether the formula being read has printed a symbol yet: the next one
    /// is set after a space.
    private var symbolPrinted = false
    /// Set when traversal encounters nesting past `TEIMarkup.maxNestingDepth`.
    private var exceededNestingLimit = false
    /// Scalar offset where an uninterrupted body continuation begins at page
    /// start (no leading whitespace, block open, or breaking milestone in body).
    private(set) var bodyOpenStartOffset: Int?
    /// Scalar offset where an uninterrupted body token ends at page end
    /// (no trailing whitespace, closed block, or breaking milestone in body).
    private(set) var bodyOpenEndOffset: Int?
    /// Whether any `.body` text or structural boundary has been seen yet.
    private var bodyHasStarted = false

    /// A page's markup, as XML reads it: its line ends are line feeds.
    static func normalized(_ markup: String) -> String {
      markup.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Projects the markup under `root`, noting each text node's place on
    /// its element (`TEIMarkup.Element.projected`).
    init(_ root: TEIMarkup.Element) {
      guard !root.exceededNestingLimit else {
        exceededNestingLimit = true
        return
      }
      visit(root, depth: 0)
      if exceededNestingLimit {
        size = 0
        sentences = []
        words = []
        morphemes = [:]
        formulas = []
        symbols = []
        marks = []
        furniture = []
        noteSpans = []
        breaks = []
        scalars = []
        syntheticNoteIDs = []
        unclosedNoteIDs = []
        bodyOpenStartOffset = nil
        bodyOpenEndOffset = nil
        bodyHasStarted = false
      }
    }

    /// A page's projection, from its markup and optional inherited ancestors.
    static func of(
      markup: String, ancestors: [TEIMarkup.Ancestor] = [],
      unclosedChoices: [TEIMarkup.ChoiceResolution] = []
    ) -> TEIProjection {
      TEIProjection(
        TEIMarkup.document(
          normalized(markup), ancestors: ancestors, unclosedChoices: unclosedChoices))
    }

    private mutating func append(_ text: String, clearsBodyOpenEnd: Bool = true) {
      guard let first = text.unicodeScalars.first, let last = text.unicodeScalars.last else { return }
      if currentStream == .body {
        if !bodyHasStarted {
          if !first.properties.isWhitespace {
            bodyOpenStartOffset = size
          }
          bodyHasStarted = true
        }
      }
      size += text.unicodeScalars.count
      scalars.append(contentsOf: text.unicodeScalars)
      endsLine = last == "\n"
      if text.unicodeScalars.contains(where: { !$0.properties.isWhitespace }) { read = true }
      if currentStream == .body && clearsBodyOpenEnd {
        bodyOpenEndOffset = last.properties.isWhitespace ? nil : size
      }
    }

    private mutating func endLine(clearBodyOpenEnd: Bool = true) {
      if endsLine == false { append("\n", clearsBodyOpenEnd: clearBodyOpenEnd) }
      if clearBodyOpenEnd && currentStream == .body {
        bodyOpenEndOffset = nil
      }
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

    private mutating func visit(
      _ element: TEIMarkup.Element, firstOfSpeech: Bool = false, inMath: Bool = false,
      canStayOpen: Bool = true, depth: Int = 0
    ) {
      guard !exceededNestingLimit else { return }
      guard !element.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else {
        exceededNestingLimit = true
        return
      }
      if element.isSynthetic {
        if element.isTEI && Self.excluded.contains(element.name) {
          leaveOut(element, depth: depth)
          return
        }
        let langAttr = element.attributes["xml:lang"]
        if let langAttr { languages.append(langAttr) }
        defer { if langAttr != nil { languages.removeLast() } }
        let isFurn = element.isTEI && (Self.furnitureElements.contains(element.name)
          || (element.name == "note" && Self.furnitureNoteTypes.contains(element.attribute("type"))))
        if isFurn { furnitureDepth += 1 }
        defer { if isFurn { furnitureDepth -= 1 } }
        let staysOpen = canStayOpen && !element.closedInFragment
        var pushedNoteID: Int?
        if element.isTEI && element.name == "note" && !isFurn {
          nextNoteID += 1
          pushedNoteID = nextNoteID
          noteStack.append(nextNoteID)
          if furnitureDepth == 0 {
            syntheticNoteIDs.append(nextNoteID)
            if staysOpen { unclosedNoteIDs.append(nextNoteID) }
          }
        }
        defer { if pushedNoteID != nil { noteStack.removeLast() } }
        let start = size
        element.projectedStart = start
        if element.isTEI && element.name == "choice" {
          let choice = element.resolvedChoice()
          if choice.hasSelectedBranch {
            if let chosen = choice.selected {
              for node in element.children {
                if case .element(let child) = node, child !== chosen {
                  leaveOut(child, depth: depth + 1)
                }
              }
              visit(chosen, firstOfSpeech: false, inMath: false, canStayOpen: staysOpen, depth: depth + 1)
            } else {
              leaveOut(element, depth: depth)
              return
            }
          } else {
            for (index, node) in element.children.enumerated() {
              switch node {
              case .text(let text):
                element.projected[index] = .init(start: size, counted: true)
                append(text)
              case .element(let child):
                visit(child, firstOfSpeech: false, inMath: false, canStayOpen: staysOpen, depth: depth + 1)
              }
            }
          }
        } else {
          for (index, node) in element.children.enumerated() {
            switch node {
            case .text(let text):
              element.projected[index] = .init(start: size, counted: true)
              append(text)
            case .element(let child):
              visit(child, firstOfSpeech: false, inMath: false, canStayOpen: staysOpen, depth: depth + 1)
            }
          }
        }
        if size > start {
          if isFurn {
            furniture.append(start..<size)
            tokenBoundaries.insert(size)
          }
          if let noteID = pushedNoteID {
            noteSpans.append(NoteSpan(id: noteID, range: start..<size, depth: noteStack.count))
          }
        }
        if element.closedInFragment && element.isTEI
          && (Self.lineStarts.contains(element.name) || Self.setApart.contains(element.name))
        {
          endLine(clearBodyOpenEnd: true)
        }
        return
      }
      let isMathRoot = element.isMathML && element.name == "math"
      if !inMath && !element.isTEI && !isMathRoot {
        let langAttr = element.attributes["xml:lang"]
        if let langAttr { languages.append(langAttr) }
        defer { if langAttr != nil { languages.removeLast() } }
        let staysOpen = canStayOpen && !element.closedInFragment
        element.projectedStart = size
        for (index, node) in element.children.enumerated() {
          switch node {
          case .text(let text):
            element.projected[index] = .init(start: size, counted: true)
            append(text)
          case .element(let child):
            visit(child, firstOfSpeech: false, inMath: false, canStayOpen: staysOpen, depth: depth + 1)
          }
        }
        return
      }
      if (element.isTEI && Self.excluded.contains(element.name))
        || (inMath && element.isMathML && (Self.mathSources.contains(element.name) || element.name == "mphantom"))
        || (element.isTEI && element.name == "formula"
          && !element.elements.contains { $0.isMathML && $0.name == "math" })
      {
        leaveOut(element, depth: depth)
        return
      }
      if element.isTEI && Self.setApart.contains(element.name) {
        if currentStream == .body {
          bodyHasStarted = true
          bodyOpenEndOffset = nil
        }
        endLine(clearBodyOpenEnd: true)
      }
      if (element.isTEI && (Self.lineStarts.contains(element.name) || Self.setApart.contains(element.name)))
        || firstOfSpeech
      {
        if currentStream == .body {
          bodyHasStarted = true
          bodyOpenEndOffset = nil
        }
        tokenBoundaries.insert(size)
        startLine()
      }
      let langAttr = element.attributes["xml:lang"]
      if let langAttr { languages.append(langAttr) }
      defer { if langAttr != nil { languages.removeLast() } }
      let isFurn = element.isTEI && (Self.furnitureElements.contains(element.name)
        || (element.name == "note" && Self.furnitureNoteTypes.contains(element.attribute("type"))))
      if isFurn { furnitureDepth += 1 }
      defer { if isFurn { furnitureDepth -= 1 } }
      let staysOpen = canStayOpen && !element.closedInFragment
      var pushedNoteID: Int?
      if element.isTEI && element.name == "note" && !isFurn {
        nextNoteID += 1
        pushedNoteID = nextNoteID
        noteStack.append(nextNoteID)
        if furnitureDepth == 0 && staysOpen && !element.children.isEmpty {
          unclosedNoteIDs.append(nextNoteID)
        }
      }
      defer { if pushedNoteID != nil { noteStack.removeLast() } }
      var start = size
      element.projectedStart = start
      if element.isTEI && element.name == "formula" { symbolPrinted = false }
      switch element.name {
      case "gap" where element.isTEI:
        if currentStream == .body { bodyHasStarted = true }
        append("\u{FFFC}", clearsBodyOpenEnd: false)
        if currentStream == .body { bodyOpenEndOffset = nil }
        element.projectedSynthetic = start..<size
      case "space" where element.isTEI:
        if currentStream == .body {
          bodyHasStarted = true
          bodyOpenEndOffset = nil
        }
        switch TEIRenderer.spaceMeasure(of: element) {
        case .lines, .length(_, vertical: true):
          tokenBoundaries.insert(size)
        case .characters, .length(_, vertical: false):
          append(" ")
          element.projectedSynthetic = start..<size
        }
      case "cb" where element.isTEI:
        if element.attribute("break") != "no" {
          if currentStream == .body {
            bodyHasStarted = true
            bodyOpenEndOffset = nil
          }
          tokenBoundaries.insert(size)
        }
      case "semantics" where inMath && Self.isMathGap(element):
        separate()
        start = size
        element.projectedStart = start
        if currentStream == .body { bodyHasStarted = true }
        append("\u{FFFC}", clearsBodyOpenEnd: false)
        if currentStream == .body { bodyOpenEndOffset = nil }
        element.projectedSynthetic = start..<size
        leaveOut(element, at: start, depth: depth)
      case "lb" where element.isTEI, "pb" where element.isTEI:
        if element.name == "lb" { startLine() }
        if element.attribute("break") != "no" {
          if currentStream == .body {
            bodyHasStarted = true
            bodyOpenEndOffset = nil
          }
          append("\n")
        }
      case "choice" where element.isTEI:
        let choice = element.resolvedChoice()
        if choice.hasSelectedBranch {
          if let chosen = choice.selected {
            for node in element.children {
              if case .element(let child) = node, child !== chosen {
                leaveOut(child, depth: depth + 1)
              }
            }
            visit(chosen, canStayOpen: staysOpen, depth: depth + 1)
          } else {
            leaveOut(element, depth: depth)
          }
        } else {
          for (index, node) in element.children.enumerated() {
            switch node {
            case .text(let text):
              element.projected[index] = .init(start: size, counted: true)
              append(text)
            case .element(let child):
              visit(child, canStayOpen: staysOpen, depth: depth + 1)
            }
          }
        }
      default:
        // Inside a formula's MathML, only its tokens' text is read.
        let math = inMath || isMathRoot
        let readsText = !math || (element.isMathML && Self.mathTokens.contains(element.name))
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
            visit(
              child, firstOfSpeech: first && element.isTEI && element.name == "sp", inMath: math,
              canStayOpen: staysOpen, depth: depth + 1)
            first = false
          }
        }
      }
      if element.isTEI && element.name == "s", size > start {
        sentences.append(
          .init(
            range: start..<size, part: element.attribute("part"), id: element.attribute("xml:id"),
            stream: currentStream))
      }
      if size > start, isFurn {
        furniture.append(start..<size)
        tokenBoundaries.insert(start)
        tokenBoundaries.insert(size)
      }
      if let noteID = pushedNoteID, size > start {
        noteSpans.append(NoteSpan(id: noteID, range: start..<size, depth: noteStack.count))
      }
      if element.isTEI && element.name == "formula", size > start {
        formulas.append(start..<size)
      }
      if inMath, element.isMathML, Self.mathTokens.contains(element.name), size > start {
        let printed = mathWords(
          element.name, in: start..<size, isFurniture: furnitureDepth > 0, noteID: noteStack.last)
        element.projectedSymbols = printed.map(\.range)
        symbols += printed
      }
      if element.isTEI && (element.name == "w" || element.name == "m"), size > start {
        let word = Word(
          range: start..<size, part: element.attribute("part"), element: element.name,
          lemma: element.attribute("lemma"), msd: element.attribute("msd"), language: languages.last ?? "",
          wordClass: element.attribute("class"),
          zones: element.zonePointers, id: element.attribute("xml:id"),
          isFurniture: furnitureDepth > 0, noteID: noteStack.last)
        if element.name == "w" {
          // Descendants close immediately before their word. Take just
          // those parts, without walking every preceding word on the page.
          while let part = words.last, part.element == "m", word.range.contains(part.range.lowerBound) {
            words.removeLast()
            if !part.id.isEmpty {
              // An ambiguous ID must never resolve to an arbitrary occurrence.
              let key = Array(part.id.utf8)
              morphemes[key] = morphemes[key] == nil ? part.range : 0..<0
            }
          }
          while let mark = marks.last, word.range.contains(mark.range.lowerBound) {
            marks.removeLast()
          }
        }
        words.append(word)
      }
      if element.isTEI && element.name == "pc", !inMath, size > start,
        !scalars[start..<size].contains(where: { $0.properties.isWhitespace })
      {
        marks.append(
          Word(
            range: start..<size, part: "", element: "pc", lemma: element.attribute("lemma"),
            msd: element.attribute("msd"), language: languages.last ?? "", wordClass: element.attribute("class"),
            zones: element.zonePointers, id: element.attribute("xml:id"),
            isFurniture: furnitureDepth > 0, noteID: noteStack.last))
      }
      // A line-starting element (and a speech's first child) ends its line,
      // so its last word never runs into the next line's first.
      if (element.isTEI && (Self.lineStarts.contains(element.name) || Self.setApart.contains(element.name)))
        || firstOfSpeech
      {
        endLine(clearBodyOpenEnd: element.closedInFragment)
      }
      // What follows a figure starts a new line.
      if element.isTEI && Self.setApart.contains(element.name) { startLine() }
    }

    /// The words a MathML token element prints, over its text (gnorium-python
    /// `math_words`): an `mtext`'s runs between white space; any other
    /// token's text, white space trimmed, as one word, unless it prints
    /// nothing (`invisible`).
    private func mathWords(
      _ name: String, in range: Range<Int>, isFurniture: Bool, noteID: Int?
    ) -> [Word] {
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
      if name == "mtext" {
        return runs.compactMap { run in
          guard !scalars[run].allSatisfy({ Self.invisible.contains($0) }) else { return nil }
          return Word(range: run, part: "", element: name, isFurniture: isFurniture, noteID: noteID)
        }
      }
      let printed = firstRun.lowerBound..<lastRun.upperBound
      if scalars[printed].allSatisfy({ Self.invisible.contains($0) }) { return [] }
      return [Word(range: printed, part: "", element: name, isFurniture: isFurniture, noteID: noteID)]
    }

    /// The line a point of the text is on: 1 + the line starts at or before it.
    func line(at offset: Int) -> Int {
      var low = 0
      var high = breaks.count
      while low < high {
        let mid = low + (high - low) / 2
        if breaks[mid] <= offset {
          low = mid + 1
        } else {
          high = mid
        }
      }
      return 1 + low
    }

    func text(_ range: Range<Int>) -> String {
      var text = ""
      text.unicodeScalars.append(contentsOf: scalars[range])
      return text
    }

    private static func isLetterScalar(_ scalar: Unicode.Scalar) -> Bool {
      switch scalar.properties.generalCategory {
      case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
      default: return false
      }
    }

    private static func isMarkScalar(_ scalar: Unicode.Scalar) -> Bool {
      switch scalar.properties.generalCategory {
      case .nonspacingMark, .spacingMark, .enclosingMark: return true
      default: return false
      }
    }

    private static func isNumberScalar(_ scalar: Unicode.Scalar) -> Bool {
      switch scalar.properties.generalCategory {
      case .decimalNumber, .letterNumber, .otherNumber: return true
      default: return false
      }
    }

    private static func isPunctuationOrSymbolScalar(_ scalar: Unicode.Scalar) -> Bool {
      guard scalar != "\u{FFFC}" else { return false }
      switch scalar.properties.generalCategory {
      case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
        .initialPunctuation, .finalPunctuation, .otherPunctuation,
        .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
        return true
      default: return false
      }
    }

    /// Every printed Unicode unit in `range`: letter runs (with internal
    /// apostrophes), number runs (with internal decimal/group marks), and each
    /// punctuation mark, symbol (excluding U+FFFC gap placeholders) or
    /// standalone combining mark with any trailing combining marks
    /// (gnorium-python `tokens`).
    func tokens(in range: Range<Int>) -> [Range<Int>] {
      enum Mode { case letter, number, mark }
      guard !range.isEmpty else { return [] }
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
      for index in range {
        if tokenBoundaries.contains(index) { flush(index) }
        let scalar = scalars[index]
        if Self.isMarkScalar(scalar) {
          if start == nil {
            start = index
            mode = .mark
          }
        } else if Self.isLetterScalar(scalar) {
          if mode != .letter {
            flush(index)
            start = index
            mode = .letter
          }
        } else if Self.isNumberScalar(scalar) {
          if mode != .number {
            flush(index)
            start = index
            mode = .number
          }
        } else if (scalar == "'" || scalar == "\u{2019}" || scalar == "\u{200C}" || scalar == "\u{200D}")
          && mode == .letter && index + 1 < range.upperBound && !tokenBoundaries.contains(index + 1)
          && (Self.isLetterScalar(scalars[index + 1]) || Self.isMarkScalar(scalars[index + 1]))
        {
          continue
        } else if (scalar == "." || scalar == "," || scalar == "\u{066B}" || scalar == "\u{066C}")
          && mode == .number && index + 1 < range.upperBound && !tokenBoundaries.contains(index + 1)
          && Self.isNumberScalar(scalars[index + 1])
        {
          continue
        } else if Self.isPunctuationOrSymbolScalar(scalar) {
          flush(index)
          start = index
          mode = .mark
        } else {
          flush(index)
        }
      }
      flush(range.upperBound)
      return found
    }

    var tokens: [Range<Int>] {
      tokens(in: 0..<scalars.count)
    }

    private func isPunctuationOnlyLooseToken(_ range: Range<Int>) -> Bool {
      !scalars[range].contains { Self.isLetterScalar($0) || Self.isNumberScalar($0) }
    }

    /// Computes both the page's units and its leading body continuation once
    /// from one consistent stream-aware tokenization pass.
    func analyze(joinsPrevious: Bool = false, joinsNext: Bool = false) -> Analysis {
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
      func nonDominatedEnvelope(_ input: [Range<Int>]) -> [Range<Int>] {
        let sorted = input.filter { !$0.isEmpty }.sorted { (a: Range<Int>, b: Range<Int>) -> Bool in
          if a.lowerBound != b.lowerBound { return a.lowerBound < b.lowerBound }
          return a.upperBound > b.upperBound
        }
        var envelope: [Range<Int>] = []
        envelope.reserveCapacity(sorted.count)
        var maxUpper = Int.min
        for r in sorted {
          if r.upperBound > maxUpper {
            envelope.append(r)
            maxUpper = r.upperBound
          }
        }
        return envelope
      }
      func containedInEnvelope(_ range: Range<Int>, _ envelope: [Range<Int>]) -> Bool {
        guard !envelope.isEmpty else { return false }
        var low = 0
        var high = envelope.count
        while low < high {
          let mid = low + (high - low) / 2
          if envelope[mid].lowerBound <= range.lowerBound {
            low = mid + 1
          } else {
            high = mid
          }
        }
        let idx = low - 1
        return idx >= 0 && envelope[idx].upperBound >= range.upperBound
      }
      let rawWordRanges: [Range<Int>] = words.map(\.range)
      let wordEnvelope = nonDominatedEnvelope(rawWordRanges)
      let mergedFormulas = mergeRanges(formulas)
      var activeMarks: [Word] = []
      activeMarks.reserveCapacity(marks.count)
      for mark in marks {
        if !containedInEnvelope(mark.range, wordEnvelope) && !overlapsAny(mark.range, in: mergedFormulas) {
          activeMarks.append(mark)
        }
      }
      let activeMarkRanges: [Range<Int>] = activeMarks.map(\.range)
      let mergedCovered = mergeRanges(rawWordRanges + activeMarkRanges + formulas)

      // Subtract covered intervals before tokenizing uncovered text so
      // partially annotated words such as `pre<w>fix</w>` retain `pre`.
      var loose: [Range<Int>] = []
      var pos = 0
      for covered in mergedCovered {
        if pos < covered.lowerBound {
          loose.append(contentsOf: tokens(in: pos..<covered.lowerBound))
        }
        pos = max(pos, covered.upperBound)
      }
      if pos < scalars.count {
        loose.append(contentsOf: tokens(in: pos..<scalars.count))
      }

      // Resolve logical text streams for loose tokens in O((L + N) log N).
      let furnitureEnvelope = nonDominatedEnvelope(furniture)
      let sortedNotes = noteSpans.sorted { a, b in
        if a.range.lowerBound != b.range.lowerBound { return a.range.lowerBound < b.range.lowerBound }
        if a.range.upperBound != b.range.upperBound { return a.range.upperBound > b.range.upperBound }
        return a.depth < b.depth
      }
      var activeNotes: [NoteSpan] = []
      var noteCursor = 0
      var looseItems: [(range: Range<Int>, part: String?, word: Word?, stream: StreamKey, isPunctuationOnly: Bool)] = []
      looseItems.reserveCapacity(loose.count)
      for range in loose {
        while noteCursor < sortedNotes.count && sortedNotes[noteCursor].range.lowerBound <= range.lowerBound {
          if sortedNotes[noteCursor].range.upperBound > range.lowerBound {
            activeNotes.append(sortedNotes[noteCursor])
          }
          noteCursor += 1
        }
        if !activeNotes.isEmpty {
          activeNotes.removeAll { $0.range.upperBound <= range.lowerBound }
        }
        let stream: StreamKey
        if containedInEnvelope(range, furnitureEnvelope) {
          stream = .furniture
        } else if let innerNote = activeNotes.last(where: { $0.range.upperBound >= range.upperBound }) {
          stream = .note(innerNote.id)
        } else {
          stream = .body
        }
        looseItems.append((range, nil, nil, stream, isPunctuationOnlyLooseToken(range)))
      }

      struct Item {
        let range: Range<Int>
        let part: String?
        let word: Word?
        let stream: StreamKey
        let isPunctuationOnly: Bool
      }
      var items: [Item] = []
      items.reserveCapacity(words.count + activeMarks.count + symbols.count + looseItems.count)
      for w in words {
        items.append(Item(range: w.range, part: w.part, word: w, stream: w.stream, isPunctuationOnly: false))
      }
      for m in activeMarks {
        items.append(Item(range: m.range, part: nil, word: m, stream: m.stream, isPunctuationOnly: true))
      }
      for s in symbols {
        items.append(Item(range: s.range, part: nil, word: s, stream: s.stream, isPunctuationOnly: false))
      }
      for l in looseItems {
        items.append(Item(range: l.range, part: l.part, word: l.word, stream: l.stream, isPunctuationOnly: l.isPunctuationOnly))
      }
      items.sort { $0.range.lowerBound < $1.range.lowerBound }

      // Compute leading body continuation ownership ONCE per page boundary.
      var continuationRanges: [Range<Int>] = []
      var continuationText = ""
      var continuationEnds = true
      var continuationItems: Set<Int> = []
      var startedContinuation = false
      for (itemIndex, item) in items.enumerated() {
        guard item.stream == .body else { continue }
        if let part = item.part, part == "M" || part == "F" {
          continuationRanges.append(item.range)
          continuationText += text(item.range)
          continuationItems.insert(itemIndex)
          startedContinuation = true
          if part == "F" {
            continuationEnds = true
            break
          }
          continuationEnds = false
          continue
        }
        if !startedContinuation && joinsPrevious, let openStart = bodyOpenStartOffset,
          !item.isPunctuationOnly, item.range.lowerBound == openStart
        {
          continuationRanges.append(item.range)
          continuationText += text(item.range)
          continuationItems.insert(itemIndex)
          startedContinuation = true
          if item.part == "I" || item.part == "M" {
            continuationEnds = false
            continue
          }
          if joinsNext, let openEnd = bodyOpenEndOffset, item.range.upperBound == openEnd {
            continuationEnds = false
          } else {
            continuationEnds = true
          }
          break
        }
        if item.isPunctuationOnly { continue }
        continuationEnds = true
        break
      }
      let leading = LeadingContinuation(
        ranges: continuationRanges, text: continuationText,
        ends: startedContinuation ? continuationEnds : true)

      // Assemble numbered units, keying pending broken-word state by logical
      // stream so intervening notes and furniture never steal or sever body state.
      var found: [Unit] = []
      var perLine: [Int: Int] = [:]
      @inline(__always)
      func add(_ range: Range<Int>, _ part: String?, _ word: Word?, stream: StreamKey) -> Int {
        let line = line(at: range.lowerBound)
        perLine[line, default: 0] += 1
        found.append(
          .init(
            line: line, number: perLine[line]!, ranges: [range], surface: text(range),
            runsOn: part == "I" || part == "M", element: word?.element ?? "", lemma: word?.lemma ?? "",
            msd: word?.msd ?? "", language: word?.language ?? "", wordClass: word?.wordClass ?? "",
            zones: word?.zones ?? [], id: word?.id ?? "", stream: stream))
        return found.count - 1
      }
      var openByStream: [StreamKey: Int] = [:]
      for (itemIndex, item) in items.enumerated() {
        if continuationItems.contains(itemIndex) { continue }
        let stream = item.stream
        if let part = item.part, part == "M" || part == "F" {
          if let openIdx = openByStream[stream] {
            var prev = found[openIdx]
            let stillOpen = part == "M"
            prev.ranges.append(item.range)
            prev.surface += text(item.range)
            prev.runsOn = stillOpen
            prev.zones += item.word?.zones.filter { !prev.zones.contains($0) } ?? []
            found[openIdx] = prev
            if !stillOpen {
              openByStream[stream] = nil
            }
            continue
          }
        }
        if let openIdx = openByStream[stream], !item.isPunctuationOnly {
          found[openIdx].runsOn = false
          openByStream[stream] = nil
        }
        let idx = add(item.range, item.part, item.word, stream: stream)
        if item.part == "I" || item.part == "M" {
          openByStream[stream] = idx
        }
      }
      // Cross-page `leadingContinuation` belongs to `.body` alone; never let a
      // dangling non-body `part="I|M"` consume the next page's body fragment.
      for (stream, openIdx) in openByStream where stream != .body {
        found[openIdx].runsOn = false
      }
      if joinsNext, let openEnd = bodyOpenEndOffset,
        let lastBodyIdx = found.lastIndex(where: { $0.stream == .body })
      {
        let lastUnit = found[lastBodyIdx]
        if let lastRange = lastUnit.ranges.last, lastRange.upperBound == openEnd,
          lastUnit.element != "pc",
          !lastUnit.element.isEmpty || !isPunctuationOnlyLooseToken(lastRange)
        {
          found[lastBodyIdx].runsOn = true
        }
      }
      return Analysis(units: found, leadingContinuation: leading)
    }

    /// The page's words as anchors count them (`tei-line-word-v7`), in order.
    var units: [Unit] { analyze().units }

    /// The text and ranges a page begins with that continue the previous
    /// page's broken word.
    var leadingContinuation: LeadingContinuation { analyze().leadingContinuation }

    /// How surfaces are compared: compatibility-folded, case-folded, long s
    /// as s, curly apostrophe as straight, white space single
    /// (gnorium-python `fold`).
    static func fold(_ word: String) -> String {
      word.precomposedStringWithCompatibilityMapping
        .folding(options: .caseInsensitive, locale: nil)
        .replacingOccurrences(of: "ſ", with: "s").replacingOccurrences(of: "\u{2019}", with: "'")
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The stretch of the projection each element's counted text covers;
    /// none for an element the projection leaves out. Iterative post-order
    /// traversal bounded by `TEIMarkup.maxNestingDepth`. Shared by
    /// `TEIPhrases` and `TEIEncoding`.
    static func measureElementSpans(_ root: TEIMarkup.Element, into spans: inout [ObjectIdentifier: Range<Int>]) {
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
        if let low, let high, low < high {
          spans[ObjectIdentifier(element)] = low..<high
        }
      }
    }

    /// An element the projection leaves out: each of its texts stands at the
    /// point it would be. Iterative and bounded by `TEIMarkup.maxNestingDepth`.
    private mutating func leaveOut(_ element: TEIMarkup.Element, at point: Int? = nil, depth: Int = 0) {
      let point = point ?? size
      var stack: [(element: TEIMarkup.Element, depth: Int)] = [(element, depth)]
      while let (current, currentDepth) = stack.popLast() {
        guard !current.exceededNestingLimit, currentDepth <= TEIMarkup.maxNestingDepth else {
          exceededNestingLimit = true
          return
        }
        current.projectedStart = point
        for (index, node) in current.children.enumerated() {
          switch node {
          case .text:
            current.projected[index] = .init(start: point, counted: false)
          case .element(let child):
            stack.append((child, currentDepth + 1))
          }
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

    public static func == (lhs: TEIWordPosition, rhs: TEIWordPosition) -> Bool {
      guard lhs.line == rhs.line, lhs.word == rhs.word, lhs.surface == rhs.surface else {
        return false
      }
      switch (lhs.morphemeID, rhs.morphemeID) {
      case (nil, nil): return true
      case (let a?, let b?): return XMLFormatter.bytesEqual(a, b)
      default: return false
      }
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

  /// A logical sentence's identity within its document-wide text stream
  /// (`TEIRenderer.sentenceStreamOrdinals(in:)`): sentences in the same
  /// `stream` whose `ordinal` values satisfy `before.ordinal + 1 == after.ordinal`
  /// are adjacent in that stream, skipping intervening sentences from other
  /// streams (such as marginal `<note>` elements or page furniture).
  public struct TEISentenceOrdinal: Sendable, Hashable {
    /// Logical text stream identifier across a document's pages: `.body`
    /// spans pages, while page furniture and independent `<note>` elements
    /// stay isolated in their own streams.
    public enum Stream: Sendable, Hashable {
      case body
      case furniture(page: Int)
      case note(page: Int, id: Int)
    }

    public let stream: Stream
    /// Zero-based sequential sentence index within `stream` across the
    /// document's pages. Parts of one split sentence (`<s part="I|M|F">`)
    /// share the same `ordinal`.
    public let ordinal: Int

    public init(stream: Stream, ordinal: Int) {
      self.stream = stream
      self.ordinal = ordinal
    }
  }

  extension TEIRenderer {
    private struct ResolvedWord {
      let unit: TEIProjection.Unit
      let surface: String
      /// Participating component ranges per page offset from the starting page
      /// (0 = starting page, 1 = next page, ...).
      let pageRanges: [(pageOffset: Int, ranges: [Range<Int>])]
    }

    private static func coalesceAdjacent(_ ranges: [Range<Int>]) -> [Range<Int>] {
      let sorted = ranges.filter { !$0.isEmpty }.sorted {
        $0.lowerBound == $1.lowerBound ? $0.upperBound < $1.upperBound : $0.lowerBound < $1.lowerBound
      }
      var merged: [Range<Int>] = []
      for range in sorted {
        if let last = merged.last, range.lowerBound <= last.upperBound {
          merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
        } else {
          merged.append(range)
        }
      }
      return merged
    }

    private static func resolveWord(
      _ unit: TEIProjection.Unit,
      following: (Int) -> TEIProjection.LeadingContinuation?
    ) -> ResolvedWord {
      var surface = unit.surface
      var pageRanges: [(pageOffset: Int, ranges: [Range<Int>])] = [(0, coalesceAdjacent(unit.ranges))]
      if unit.runsOn {
        var offset = 1
        while let continuation = following(offset) {
          if !continuation.ranges.isEmpty {
            surface += continuation.text
            pageRanges.append((offset, coalesceAdjacent(continuation.ranges)))
          }
          if continuation.ends { break }
          offset += 1
        }
      }
      return ResolvedWord(unit: unit, surface: surface, pageRanges: pageRanges)
    }

    private static func resolveQuoteSpans(
      of ids: [String], on page: TEIPage,
      following: (Int) -> TEIProjection.LeadingContinuation?
    ) -> [(start: TEIWordPosition, end: TEIWordPosition)]? {
      guard !ids.isEmpty else { return nil }
      let projection = page.projection
      let wordIndex = page.wordIndex
      func position(_ unit: TEIProjection.Unit, part: String? = nil) -> TEIWordPosition {
        let resolved = resolveWord(unit, following: following)
        return .init(line: unit.line, word: unit.number, surface: resolved.surface, morphemeID: part)
      }
      func member(_ place: TEIWordPlace) -> TEIProjection.Unit? {
        wordIndex.slotByPlace[place].map { wordIndex.units[$0] }
      }
      var phrasesByID: [[UInt8]: TEIPhrase]? = nil
      func phrase(for id: String) -> TEIPhrase? {
        if phrasesByID == nil {
          var map: [[UInt8]: TEIPhrase] = [:]
          for item in Self.phrases(of: page) where !item.id.isEmpty {
            let key = Array(item.id.utf8)
            if map[key] == nil { map[key] = item }
          }
          phrasesByID = map
        }
        return phrasesByID?[Array(id.utf8)]
      }
      var spans: [(start: TEIWordPosition, end: TEIWordPosition)] = []
      spans.reserveCapacity(ids.count)
      for id in ids {
        guard !id.isEmpty else { return nil }
        if let part = projection.morphemes[Array(id.utf8)] {
          guard !part.isEmpty, let word = wordIndex.unit(containing: part),
            word.element == "w"
          else { return nil }
          let at = position(word, part: id)
          spans.append((at, at))
        } else if let slot = wordIndex.index(forID: id) {
          let at = position(wordIndex.units[slot])
          spans.append((at, at))
        } else if let phrase = phrase(for: id),
          let first = phrase.words.first.flatMap(member), let last = phrase.words.last.flatMap(member)
        {
          spans.append((position(first), position(last)))
        } else {
          return nil
        }
      }
      return spans
    }

    /// Resolve the IDs in a filed quote in order. An <m> may be cited
    /// alone or inside a <w>. Only the former has its own word number.
    /// When `page` was read from a multi-page document (`TEIRenderer.pages(in:)`),
    /// cross-page broken words resolve their complete joined surface.
    public static func quoteSpans(of ids: [String], on page: TEIPage) -> [(start: TEIWordPosition, end: TEIWordPosition)]? {
      resolveQuoteSpans(of: ids, on: page) { offset in
        page.followingAnalysis(atOffset: offset)?.leadingContinuation
      }
    }

    /// Stable occurrence-scoped key used in `[String: [TEIHighlight]]` maps
    /// when multiple pages share one IIIF image service ID.
    public static func occurrenceHighlightKey(serviceID: String, pageIndex: Int) -> String {
      "page:\(pageIndex):\(serviceID)"
    }

    /// Resolves the highlights targeting `page` from a `[String: [TEIHighlight]]`
    /// map, checking occurrence-scoped keys (`occurrenceHighlightKey`), exact
    /// facsimile URL keys, and (when `serviceCount <= 1`) bare IIIF service IDs.
    public static func highlights(
      for page: TEIPage, in map: [String: [TEIHighlight]], serviceCount: Int = 1
    ) -> [TEIHighlight] {
      highlights(
        forService: serviceID(ofFacsimile: page.facsimileURL),
        pageIndex: page.pageIndex ?? 0,
        facsimileURL: page.facsimileURL,
        in: map,
        serviceCount: serviceCount)
    }

    /// Resolves highlights for a specific `(serviceID, pageIndex)` occurrence
    /// from a `[String: [TEIHighlight]]` map.
    public static func highlights(
      forService serviceID: String, pageIndex: Int, facsimileURL: String = "",
      in map: [String: [TEIHighlight]], serviceCount: Int = 1
    ) -> [TEIHighlight] {
      guard !map.isEmpty else { return [] }
      if let scoped = map[occurrenceHighlightKey(serviceID: serviceID, pageIndex: pageIndex)], !scoped.isEmpty {
        return scoped
      }
      if !facsimileURL.isEmpty, facsimileURL != serviceID,
        let exact = map[facsimileURL], !exact.isEmpty
      {
        return exact
      }
      if serviceCount <= 1, let bare = map[serviceID], !bare.isEmpty {
        return bare
      }
      return []
    }

    static func pageKeys(of pages: [TEIPage]) -> [TEIPageKey] {
      var seen: Set<Int> = []
      var distinct = true
      for page in pages {
        guard let idx = page.pageIndex, seen.insert(idx).inserted else {
          distinct = false
          break
        }
      }
      if distinct {
        return pages.map {
          TEIPageKey(serviceID: serviceID(ofFacsimile: $0.facsimileURL), pageIndex: $0.pageIndex ?? 0)
        }
      }
      return pages.enumerated().map {
        TEIPageKey(serviceID: serviceID(ofFacsimile: $0.element.facsimileURL), pageIndex: $0.offset)
      }
    }

    private static func resolvePagePosition(
      in pages: [TEIPage], keys: [TEIPageKey], frameID: String, pageIndex: Int?
    ) -> Int? {
      if let pageIndex {
        let normalized = serviceID(ofFacsimile: frameID)
        if let exactOrdinal = keys.firstIndex(where: { $0.pageIndex == pageIndex }) {
          let page = pages[exactOrdinal]
          if keys[exactOrdinal].serviceID == frameID || page.facsimileURL == frameID
            || (!normalized.isEmpty && keys[exactOrdinal].serviceID == normalized)
          {
            return exactOrdinal
          }
          return nil
        }
        if pages.indices.contains(pageIndex) {
          let page = pages[pageIndex]
          if keys[pageIndex].serviceID == frameID || page.facsimileURL == frameID
            || (!normalized.isEmpty && keys[pageIndex].serviceID == normalized)
          {
            return pageIndex
          }
        }
        return nil
      }
      // Exact facsimile URL match before normalized service ID so cropped
      // IIIF regions sharing one service target their own page directly.
      if let exactURL = pages.firstIndex(where: { $0.facsimileURL == frameID }) {
        return exactURL
      }
      if let exactService = keys.firstIndex(where: { $0.serviceID == frameID }) {
        return exactService
      }
      let normalized = serviceID(ofFacsimile: frameID)
      if !normalized.isEmpty, let normService = keys.firstIndex(where: { $0.serviceID == normalized }) {
        return normService
      }
      return nil
    }

    private static func stringKeyedHighlights(
      _ keyed: [TEIPageKey: [TEIHighlight]], in pages: [TEIPage]
    ) -> [String: [TEIHighlight]] {
      var serviceCounts: [String: Int] = [:]
      serviceCounts.reserveCapacity(pages.count)
      for page in pages {
        serviceCounts[serviceID(ofFacsimile: page.facsimileURL), default: 0] += 1
      }
      var out: [String: [TEIHighlight]] = [:]
      out.reserveCapacity(keyed.count)
      for (key, marks) in keyed {
        let dictKey = (serviceCounts[key.serviceID] ?? 0) > 1
          ? occurrenceHighlightKey(serviceID: key.serviceID, pageIndex: key.pageIndex)
          : key.serviceID
        out[dictKey, default: []].append(contentsOf: marks)
      }
      return out
    }

    /// Resolve the IDs in a filed quote on `frameID` (optionally pinned to
    /// `pageIndex`) within `pages`, joining any cross-page broken-word
    /// continuation across following pages.
    public static func quoteSpans(
      of ids: [String], in pages: [TEIPage], frameID: String, pageIndex: Int? = nil
    ) -> [(start: TEIWordPosition, end: TEIWordPosition)]? {
      let keys = pageKeys(of: pages)
      guard let at = resolvePagePosition(in: pages, keys: keys, frameID: frameID, pageIndex: pageIndex) else {
        return nil
      }
      return resolveQuoteSpans(of: ids, on: pages[at]) { offset in
        let target = at + offset
        return pages.indices.contains(target) ? pages[target].leadingContinuation : nil
      }
    }

    /// Resolve the IDs in a filed quote on a specific `TEIPageKey` within `pages`.
    public static func quoteSpans(
      of ids: [String], in pages: [TEIPage], page: TEIPageKey
    ) -> [(start: TEIWordPosition, end: TEIWordPosition)]? {
      quoteSpans(of: ids, in: pages, frameID: page.serviceID, pageIndex: page.pageIndex)
    }

    /// A page's words as a quote's anchor counts them
    /// (`tei-line-word-v5`), in reading order: each its place, its surface
    /// as written on this page and what its `<w>` says of it. A word broken
    /// over the page break is its part on this page; the part a page begins
    /// with belongs to the previous page's word.
    public static func words(of page: TEIPage) -> [TEIWord] {
      page.wordIndex.words
    }

    /// Assigns each unit in `units` (ordered by first component lowerBound) to
    /// the index of the smallest sentence in `ordered` (ordered by lowerBound)
    /// containing its start, in an O(W + S) ordered interval sweep.
    private static func sentenceIndices(
      for units: [TEIProjection.Unit], in ordered: [TEIProjection.Sentence]
    ) -> [Int?] {
      var result = Array<Int?>(repeating: nil, count: units.count)
      guard !ordered.isEmpty else { return result }
      var active: [Int] = []
      var nextSentence = 0
      for (unitIndex, unit) in units.enumerated() {
        let start = unit.ranges[0].lowerBound
        while nextSentence < ordered.count && ordered[nextSentence].range.lowerBound <= start {
          if ordered[nextSentence].range.upperBound > start {
            active.append(nextSentence)
          }
          nextSentence += 1
        }
        if !active.isEmpty {
          active.removeAll { ordered[$0].range.upperBound <= start }
        }
        if let smallest = active.min(by: { ordered[$0].range.count < ordered[$1].range.count }) {
          result[unitIndex] = smallest
        }
      }
      return result
    }

    /// The sentence each word of a page is read in (user, 2026-11-01): the
    /// smallest `<s>` of the page holding the word's start, by its place
    /// among the page's sentences in reading order, from 0, as a quote's
    /// sentence is found (`quote(in:)`). A word no `<s>` holds has none.
    ///
    /// A sentence split into parts on the page (`<s part="I|M|F">`: verse
    /// set over two blocks, a sentence leaving a `<hi>`; gnorium-python
    /// `calibration.sentences`) is one: a part "M" or "F" takes the number
    /// of the open part before it within the same logical stream (`.body`,
    /// `.furniture`, or enclosing `<note>`), so an intervening `<note>` gets
    /// its own independent sentence number without severing an open body
    /// sentence. A part the page opens with continues the page before and is
    /// a sentence of its own here.
    public static func sentences(of page: TEIPage) -> [TEIWordPlace: Int] {
      let wordIndex = page.wordIndex
      let ordered = wordIndex.orderedSentences
      // Each <s>'s sentence: its parts one within its logical stream.
      var numbers: [Int] = []
      numbers.reserveCapacity(ordered.count)
      var count = 0
      var openByStream: [TEIProjection.StreamKey: Int] = [:]
      for sentence in ordered {
        let number: Int
        if let open = openByStream[sentence.stream], sentence.part == "M" || sentence.part == "F" {
          number = open
        } else {
          number = count
          count += 1
        }
        numbers.append(number)
        openByStream[sentence.stream] = sentence.part == "I" || sentence.part == "M" ? number : nil
      }
      let units = wordIndex.units
      let assigned = sentenceIndices(for: units, in: ordered)
      var found: [TEIWordPlace: Int] = [:]
      found.reserveCapacity(units.count)
      for (index, unit) in units.enumerated() {
        guard let smallest = assigned[index] else { continue }
        found[.init(line: unit.line, word: unit.number)] = numbers[smallest]
      }
      return found
    }

    /// Document-wide stream-local sentence ordinals across `pages`: parallel
    /// to `pages`, mapping each word place inside an `<s>` to its logical
    /// stream and zero-based ordinal within that stream. Split sentences
    /// (`<s part="I|M|F">`) share one ordinal within their stream across
    /// intervening notes, furniture, and page breaks.
    public static func sentenceStreamOrdinals(in pages: [TEIPage]) -> [[TEIWordPlace: TEISentenceOrdinal]] {
      var nextOrdinalByStream: [TEISentenceOrdinal.Stream: Int] = [:]
      var openOrdinalByStream: [TEISentenceOrdinal.Stream: Int] = [:]
      var previousUnclosedNotes: [TEISentenceOrdinal.Stream] = []
      var result: [[TEIWordPlace: TEISentenceOrdinal]] = []
      result.reserveCapacity(pages.count)

      for (pageIndex, page) in pages.enumerated() {
        let projection = page.projection
        let wordIndex = page.wordIndex
        let ordered = wordIndex.orderedSentences

        var noteStreamByID: [Int: TEISentenceOrdinal.Stream] = [:]
        for (depth, noteID) in projection.syntheticNoteIDs.enumerated() {
          if depth < previousUnclosedNotes.count {
            noteStreamByID[noteID] = previousUnclosedNotes[depth]
          } else {
            noteStreamByID[noteID] = .note(page: pageIndex, id: noteID)
          }
        }
        func documentStream(for local: TEIProjection.StreamKey) -> TEISentenceOrdinal.Stream {
          switch local {
          case .body:
            return .body
          case .furniture:
            return .furniture(page: pageIndex)
          case .note(let id):
            return noteStreamByID[id] ?? .note(page: pageIndex, id: id)
          }
        }
        previousUnclosedNotes = projection.unclosedNoteIDs.map {
          noteStreamByID[$0] ?? .note(page: pageIndex, id: $0)
        }

        var sentenceOrdinals: [TEISentenceOrdinal] = []
        sentenceOrdinals.reserveCapacity(ordered.count)
        for sentence in ordered {
          let stream = documentStream(for: sentence.stream)
          let ordinal: Int
          if let open = openOrdinalByStream[stream], sentence.part == "M" || sentence.part == "F" {
            ordinal = open
          } else {
            ordinal = nextOrdinalByStream[stream, default: 0]
            nextOrdinalByStream[stream] = ordinal + 1
          }
          sentenceOrdinals.append(TEISentenceOrdinal(stream: stream, ordinal: ordinal))
          openOrdinalByStream[stream] = sentence.part == "I" || sentence.part == "M" ? ordinal : nil
        }

        let units = wordIndex.units
        let assigned = sentenceIndices(for: units, in: ordered)
        var pageMap: [TEIWordPlace: TEISentenceOrdinal] = [:]
        pageMap.reserveCapacity(units.count)
        for (unitIndex, unit) in units.enumerated() {
          guard let smallest = assigned[unitIndex] else { continue }
          pageMap[.init(line: unit.line, word: unit.number)] = sentenceOrdinals[smallest]
        }
        result.append(pageMap)
      }
      return result
    }

    /// Whether `spans` form one consecutive run of distinct sentences within
    /// the same logical text stream across `pages` (skipping intervening
    /// sentences from other streams such as marginal `<note>` elements or page
    /// furniture). Zero or one span is trivially a run.
    public static func areConsecutiveSentences(
      _ spans: [(startFrameID: String, start: TEIWordPlace, endFrameID: String?, end: TEIWordPlace)],
      in pages: [TEIPage]
    ) -> Bool {
      guard spans.count > 1 else { return true }
      let keys = pageKeys(of: pages)
      let ordinals = sentenceStreamOrdinals(in: pages)
      for (before, after) in zip(spans, spans.dropFirst()) {
        guard
          let last = resolvePagePosition(
            in: pages, keys: keys, frameID: before.endFrameID ?? before.startFrameID, pageIndex: nil),
          let next = resolvePagePosition(in: pages, keys: keys, frameID: after.startFrameID, pageIndex: nil),
          next >= last,
          let closing = ordinals[last][before.end],
          let opening = ordinals[next][after.start]
        else { return false }
        guard closing.stream == opening.stream, opening.ordinal == closing.ordinal + 1 else {
          return false
        }
      }
      return true
    }

    /// Occurrence-aware overload of `areConsecutiveSentences` keyed by `TEIPageKey`.
    public static func areConsecutiveSentences(
      _ spans: [(startPage: TEIPageKey, start: TEIWordPlace, endPage: TEIPageKey?, end: TEIWordPlace)],
      in pages: [TEIPage]
    ) -> Bool {
      guard spans.count > 1 else { return true }
      let keys = pageKeys(of: pages)
      let ordinals = sentenceStreamOrdinals(in: pages)
      for (before, after) in zip(spans, spans.dropFirst()) {
        let endKey = before.endPage ?? before.startPage
        guard
          let last = resolvePagePosition(
            in: pages, keys: keys, frameID: endKey.serviceID, pageIndex: endKey.pageIndex),
          let next = resolvePagePosition(
            in: pages, keys: keys, frameID: after.startPage.serviceID, pageIndex: after.startPage.pageIndex),
          next >= last,
          let closing = ordinals[last][before.end],
          let opening = ordinals[next][after.start]
        else { return false }
        guard closing.stream == opening.stream, opening.ordinal == closing.ordinal + 1 else {
          return false
        }
      }
      return true
    }

    /// Each `<s>` of each page of a document, page by page in reading order
    /// (user, 2026-11-03: a quote names its sentences by their `xml:id`):
    /// its id, its part ("I", "M" or "F"; "" when whole), its text with its
    /// white space collapsed, and the words it holds, each word in the
    /// smallest `<s>` holding its start, as `sentences(of:)` reads them. A
    /// word broken over the page break is its whole surface, its parts on
    /// the pages it runs over, as an anchor names it (`quote(in:)`).
    public static func sentenceElements(in pages: [TEIPage]) -> [[TEISentence]] {
      return pages.indices.map { index in
        let projection = pages[index].projection
        let wordIndex = pages[index].wordIndex
        let ordered = wordIndex.orderedSentences
        var held: [[TEIWord]] = Array(repeating: [], count: ordered.count)
        let units = wordIndex.units
        let assigned = sentenceIndices(for: units, in: ordered)
        for (unitIndex, unit) in units.enumerated() {
          guard let smallest = assigned[unitIndex] else { continue }
          let resolved = resolveWord(unit) { offset in
            let target = index + offset
            return pages.indices.contains(target) ? pages[target].leadingContinuation : nil
          }
          held[smallest].append(
            TEIWord(
              place: .init(line: unit.line, word: unit.number), surface: resolved.surface, element: unit.element,
              lemma: unit.lemma, morphology: unit.msd, language: unit.language, wordClass: unit.wordClass,
              zones: unit.zones, id: unit.id))
        }
        return ordered.indices.map { at in
          let text = projection.text(ordered[at].range).split(whereSeparator: \.isWhitespace).joined(separator: " ")
          return TEISentence(id: ordered[at].id, part: ordered[at].part, text: text, words: held[at])
        }
      }
    }

    /// Subtracts sorted intervening ranges (notes / furniture that do not
    /// enclose either selection endpoint) from `envelope`, skipping any
    /// trailing newline synthesized immediately after an excluded block.
    private static func subtractIntervening(
      _ excluded: [Range<Int>], from envelope: Range<Int>, in scalars: [Unicode.Scalar]
    ) -> [Range<Int>] {
      let merged = coalesceAdjacent(excluded)
      guard !merged.isEmpty else { return [envelope] }
      var result: [Range<Int>] = []
      var cursor = envelope.lowerBound
      for cut in merged {
        guard cut.upperBound > cursor else { continue }
        guard cut.lowerBound < envelope.upperBound else { break }
        if cursor < cut.lowerBound {
          result.append(cursor..<cut.lowerBound)
        }
        cursor = min(cut.upperBound, envelope.upperBound)
        if cursor < envelope.upperBound && cursor < scalars.count && scalars[cursor] == "\n" {
          cursor += 1
        }
      }
      if cursor < envelope.upperBound {
        result.append(cursor..<envelope.upperBound)
      }
      return result
    }

    private static func clip(_ ranges: [Range<Int>], to clipRange: Range<Int>) -> [Range<Int>] {
      guard !clipRange.isEmpty else { return [] }
      return ranges.compactMap { range in
        let lower = max(range.lowerBound, clipRange.lowerBound)
        let upper = min(range.upperBound, clipRange.upperBound)
        return lower < upper ? (lower..<upper) : nil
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
    /// Occurrence-aware highlights for a single quote span, keyed by `TEIPageKey`.
    public static func quoteHighlights(
      in pages: [TEIPage], page: TEIPageKey, start: TEIWordPosition, end: TEIWordPosition,
      endPage: TEIPageKey? = nil
    ) -> [TEIPageKey: [TEIHighlight]]? {
      quoteHighlights(
        in: pages, frameID: page.serviceID, spans: [(start, end)],
        endFrameID: endPage?.serviceID, pageIndex: page.pageIndex, endPageIndex: endPage?.pageIndex)
    }

    /// Occurrence-aware highlights for one or more quote spans on `page`, keyed by `TEIPageKey`.
    public static func quoteHighlights(
      in pages: [TEIPage], page: TEIPageKey, spans: [(start: TEIWordPosition, end: TEIWordPosition)],
      endPage: TEIPageKey? = nil
    ) -> [TEIPageKey: [TEIHighlight]]? {
      quoteHighlights(
        in: pages, frameID: page.serviceID, spans: spans,
        endFrameID: endPage?.serviceID, pageIndex: page.pageIndex, endPageIndex: endPage?.pageIndex)
    }

    /// A quote that runs onto the next image (`endFrameID`, the page after
    /// `frameID`) ends on that page: its words from `start` to the first
    /// page's end and from the next page's start to `end`, highlighted on
    /// both.
    public static func quote(
      in pages: [TEIPage], frameID: String, start: TEIWordPosition, end: TEIWordPosition,
      endFrameID: String? = nil, pageIndex: Int? = nil, endPageIndex: Int? = nil
    ) -> [String: [TEIHighlight]]? {
      quote(
        in: pages, frameID: frameID, spans: [(start, end)],
        endFrameID: endFrameID, pageIndex: pageIndex, endPageIndex: endPageIndex)
    }

    /// All selected forms on one page. Share the projection, its word
    /// numbers and any continued sentences. If one anchor has gone stale,
    /// the selection as a whole cannot stand for the filed evidence.
    public static func quote(
      in pages: [TEIPage], frameID: String, spans: [(start: TEIWordPosition, end: TEIWordPosition)],
      endFrameID: String? = nil, pageIndex: Int? = nil, endPageIndex: Int? = nil
    ) -> [String: [TEIHighlight]]? {
      guard
        let keyed = quoteHighlights(
          in: pages, frameID: frameID, spans: spans,
          endFrameID: endFrameID, pageIndex: pageIndex, endPageIndex: endPageIndex)
      else { return nil }
      return stringKeyedHighlights(keyed, in: pages)
    }

    private static func quoteHighlights(
      in pages: [TEIPage], frameID: String, spans: [(start: TEIWordPosition, end: TEIWordPosition)],
      endFrameID: String?, pageIndex: Int?, endPageIndex: Int?
    ) -> [TEIPageKey: [TEIHighlight]]? {
      guard !spans.isEmpty else { return nil }
      let keys = pageKeys(of: pages)
      guard let at = resolvePagePosition(in: pages, keys: keys, frameID: frameID, pageIndex: pageIndex) else {
        return nil
      }
      let startKey = keys[at]
      let resolvedEndPos: Int?
      if let endPageIndex {
        guard
          let endPos = resolvePagePosition(
            in: pages, keys: keys, frameID: endFrameID ?? frameID, pageIndex: endPageIndex)
        else { return nil }
        resolvedEndPos = endPos
      } else if let endFrameID {
        if endFrameID == frameID || endFrameID == pages[at].facsimileURL {
          resolvedEndPos = at
        } else {
          let normalizedEnd = serviceID(ofFacsimile: endFrameID)
          if at + 1 < pages.count,
            pages[at + 1].facsimileURL == endFrameID || keys[at + 1].serviceID == endFrameID
              || (!normalizedEnd.isEmpty && keys[at + 1].serviceID == normalizedEnd)
          {
            resolvedEndPos = at + 1
          } else {
            return nil
          }
        }
      } else {
        resolvedEndPos = nil
      }
      let isCrossPage = resolvedEndPos != nil && resolvedEndPos != at
      // A quote normally needs only its own leaf. A broken word or an
      // explicitly continued sentence can take us beyond its two neighbours.
      let projection = pages[at].projection
      let pageWordIndex = pages[at].wordIndex
      // Each word's whole surface and participating page component ranges:
      // a word broken over the page break is its parts on the pages it runs over.
      func located(_ position: TEIWordPosition, on index: Int) -> ResolvedWord? {
        let wordIndex = index == at ? pageWordIndex : pages[index].wordIndex
        guard let slot = wordIndex.slotByPlace[TEIWordPlace(line: position.line, word: position.word)]
        else { return nil }
        let unit = wordIndex.units[slot]
        let resolved = resolveWord(unit) { offset in
          let target = index + offset
          return pages.indices.contains(target) ? pages[target].leadingContinuation : nil
        }
        guard TEIProjection.fold(resolved.surface) == TEIProjection.fold(position.surface) else { return nil }
        return resolved
      }
      func ordered(_ index: Int) -> [TEIProjection.Sentence] {
        (index == at ? pageWordIndex : pages[index].wordIndex).orderedSentences
      }
      func sentenceChain(startingAt own: Int, on startPage: Int) -> [(page: Int, sentence: TEIProjection.Sentence)] {
        let startSentences = ordered(startPage)
        let ownSentence = startSentences[own]
        @inline(__always) func isContinued(_ part: String) -> Bool { part == "M" || part == "F" }
        @inline(__always) func isContinuing(_ part: String) -> Bool { part == "I" || part == "M" }

        // Walk backward within the same logical stream, skipping sentences from
        // other streams (e.g. marginal notes or furniture).
        var earlier: [(page: Int, sentence: TEIProjection.Sentence)] = []
        var curPage = startPage
        var curIndex = own
        var curStream = ownSentence.stream
        var curPart = ownSentence.part
        while isContinued(curPart) {
          var found: (page: Int, index: Int, stream: TEIProjection.StreamKey, sentence: TEIProjection.Sentence)?
          let currentOrdered = ordered(curPage)
          if curIndex > 0 {
            for idx in stride(from: curIndex - 1, through: 0, by: -1) where currentOrdered[idx].stream == curStream {
              found = (curPage, idx, curStream, currentOrdered[idx])
              break
            }
          }
          if found == nil {
            var p = curPage
            var streamOnP = curStream
            pageBack: while p > 0 {
              let prevStream: TEIProjection.StreamKey
              switch streamOnP {
              case .body:
                prevStream = .body
              case .furniture:
                break pageBack
              case .note(let noteID):
                guard let depth = pages[p].projection.syntheticNoteIDs.firstIndex(of: noteID),
                  depth < pages[p - 1].projection.unclosedNoteIDs.count
                else { break pageBack }
                prevStream = .note(pages[p - 1].projection.unclosedNoteIDs[depth])
              }
              p -= 1
              streamOnP = prevStream
              let prevOrdered = ordered(p)
              if let idx = prevOrdered.indices.reversed().first(where: { prevOrdered[$0].stream == streamOnP }) {
                found = (p, idx, streamOnP, prevOrdered[idx])
                break pageBack
              }
            }
          }
          guard let prev = found, isContinuing(prev.sentence.part) else { break }
          earlier.append((prev.page, prev.sentence))
          curPage = prev.page
          curIndex = prev.index
          curStream = prev.stream
          curPart = prev.sentence.part
        }

        // Walk forward within the same logical stream.
        var later: [(page: Int, sentence: TEIProjection.Sentence)] = []
        curPage = startPage
        curIndex = own
        curStream = ownSentence.stream
        curPart = ownSentence.part
        while isContinuing(curPart) {
          var found: (page: Int, index: Int, stream: TEIProjection.StreamKey, sentence: TEIProjection.Sentence)?
          let currentOrdered = ordered(curPage)
          if curIndex + 1 < currentOrdered.count {
            for idx in (curIndex + 1)..<currentOrdered.count where currentOrdered[idx].stream == curStream {
              found = (curPage, idx, curStream, currentOrdered[idx])
              break
            }
          }
          if found == nil {
            var p = curPage
            var streamOnP = curStream
            pageForward: while p + 1 < pages.count {
              let nextStream: TEIProjection.StreamKey
              switch streamOnP {
              case .body:
                nextStream = .body
              case .furniture:
                break pageForward
              case .note(let noteID):
                guard let depth = pages[p].projection.unclosedNoteIDs.firstIndex(of: noteID),
                  depth < pages[p + 1].projection.syntheticNoteIDs.count
                else { break pageForward }
                nextStream = .note(pages[p + 1].projection.syntheticNoteIDs[depth])
              }
              p += 1
              streamOnP = nextStream
              let nextOrdered = ordered(p)
              if let idx = nextOrdered.indices.first(where: { nextOrdered[$0].stream == streamOnP }) {
                found = (p, idx, streamOnP, nextOrdered[idx])
                break pageForward
              }
            }
          }
          guard let next = found, isContinued(next.sentence.part) else { break }
          later.append((next.page, next.sentence))
          curPage = next.page
          curIndex = next.index
          curStream = next.stream
          curPart = next.sentence.part
        }

        return earlier.reversed() + [(startPage, ownSentence)] + later
      }
      let here = ordered(at)
      func marks(from start: TEIWordPosition, to end: TEIWordPosition) -> [TEIPageKey: [TEIHighlight]]? {
        if start.morphemeID != nil || end.morphemeID != nil {
          guard start == end, !isCrossPage else { return nil }
        }
        if isCrossPage {
          guard resolvedEndPos == at + 1, at + 1 < keys.count, let first = located(start, on: at),
            let last = located(end, on: at + 1)
          else { return nil }
          let endKey = keys[at + 1]
          let next = pages[at + 1].projection
          let nextWordIndex = pages[at + 1].wordIndex
          // Apply stream-specific span subtraction to every participating page,
          // following only the explicit sentence-part chain when one links both
          // endpoints.
          var highlights: [TEIPageKey: [TEIHighlight]] = [:]
          let firstAnchor = first.unit.ranges[0]
          let firstStart = firstAnchor.lowerBound
          let firstEnd = first.unit.ranges[first.unit.ranges.count - 1].upperBound
          let lastAnchor = last.unit.ranges[last.unit.ranges.count - 1]
          let lastStart = last.unit.ranges[0].lowerBound
          let lastEnd = lastAnchor.upperBound
          let openingIdx = pageWordIndex.smallestSentenceIndex(containing: firstStart)
          let closingIdx = nextWordIndex.smallestSentenceIndex(containing: max(lastEnd - 1, 0))
          var explicitChain: [(page: Int, sentence: TEIProjection.Sentence)]?
          if let openIdx = openingIdx, let closeIdx = closingIdx {
            let candidate = sentenceChain(startingAt: openIdx, on: at)
            if candidate.contains(where: {
              $0.page == at + 1 && $0.sentence == nextWordIndex.orderedSentences[closeIdx]
            }) {
              explicitChain = candidate
            }
          }
          if let explicitChain {
            var openingSentenceRanges: [Range<Int>] = []
            var closingSentenceRanges: [Range<Int>] = []
            for entry in explicitChain {
              let entryProj = entry.page == at ? projection : pages[entry.page].projection
              let entryWordIndex = entry.page == at ? pageWordIndex : pages[entry.page].wordIndex
              let protected: [Range<Int>]
              if entry.page == at {
                protected = [firstStart..<firstEnd]
              } else if entry.page == at + 1 {
                protected = [lastStart..<lastEnd]
              } else {
                protected = []
              }
              let excluded = entryWordIndex.excludedSpans(
                for: entry.sentence.stream, in: entry.sentence.range, protecting: protected)
              let sentenceParts = subtractIntervening(excluded, from: entry.sentence.range, in: entryProj.scalars)
              for part in sentenceParts where !part.isEmpty {
                highlights[keys[entry.page], default: []].append(.init(part, kind: .sentence))
              }
              if entry.page == at {
                openingSentenceRanges.append(contentsOf: sentenceParts)
              } else if entry.page == at + 1 {
                closingSentenceRanges.append(contentsOf: sentenceParts)
              }
            }
            for range in clip(coalesceAdjacent(openingSentenceRanges), to: firstStart..<projection.size) {
              highlights[startKey, default: []].append(.init(range, kind: .title))
            }
            for range in clip(coalesceAdjacent(closingSentenceRanges), to: 0..<lastEnd) {
              highlights[endKey, default: []].append(.init(range, kind: .title))
            }
          } else {
            let firstFrom =
              first.unit.line >= 2 && first.unit.line - 2 < projection.breaks.count
              ? projection.breaks[first.unit.line - 2] : 0
            let opening = openingIdx.map { here[$0].range } ?? (min(firstFrom, firstStart)..<projection.size)
            let lastLine = next.line(at: max(lastEnd - 1, lastStart))
            let lastTo =
              lastLine - 1 < next.breaks.count ? next.breaks[lastLine - 1] : next.size
            let closing = closingIdx.map { nextWordIndex.orderedSentences[$0].range } ?? (0..<max(lastTo, lastEnd))
            let openingStream = openingIdx.map { here[$0].stream } ?? first.unit.stream
            let closingStream = closingIdx.map { nextWordIndex.orderedSentences[$0].stream } ?? last.unit.stream
            let firstSentenceEnv = min(opening.lowerBound, firstStart)..<projection.size
            let firstTitleEnv = firstStart..<projection.size
            let lastSentenceEnv = 0..<max(closing.upperBound, lastEnd)
            let lastTitleEnv = 0..<lastEnd
            let firstSentenceParts = subtractIntervening(
              pageWordIndex.excludedSpans(
                for: openingStream, in: firstSentenceEnv, protecting: [firstStart..<firstEnd]),
              from: firstSentenceEnv, in: projection.scalars)
            let firstTitleParts = subtractIntervening(
              pageWordIndex.excludedSpans(
                for: first.unit.stream, in: firstTitleEnv, protecting: [firstStart..<firstEnd]),
              from: firstTitleEnv, in: projection.scalars)
            let lastSentenceParts = subtractIntervening(
              nextWordIndex.excludedSpans(
                for: closingStream, in: lastSentenceEnv, protecting: [lastStart..<lastEnd]),
              from: lastSentenceEnv, in: next.scalars)
            let lastTitleParts = subtractIntervening(
              nextWordIndex.excludedSpans(
                for: last.unit.stream, in: lastTitleEnv, protecting: [lastStart..<lastEnd]),
              from: lastTitleEnv, in: next.scalars)
            highlights[startKey] =
              firstSentenceParts.map { .init($0, kind: .sentence) }
              + firstTitleParts.map { .init($0, kind: .title) }
            highlights[endKey] =
              lastSentenceParts.map { .init($0, kind: .sentence) }
              + lastTitleParts.map { .init($0, kind: .title) }
          }
          for continuation in last.pageRanges where continuation.pageOffset > 0 {
            let pageIdx = at + 1 + continuation.pageOffset
            guard pages.indices.contains(pageIdx) else { break }
            let targetKey = keys[pageIdx]
            let contProj = pages[pageIdx].projection
            let contWordIndex = pages[pageIdx].wordIndex
            for range in continuation.ranges {
              let parts = subtractIntervening(
                contWordIndex.excludedSpans(for: last.unit.stream, in: range, protecting: [range]),
                from: range, in: contProj.scalars)
              for part in parts where !part.isEmpty {
                highlights[targetKey, default: []].append(.init(part, kind: .title))
              }
            }
          }
          return highlights
        }
        guard let first = located(start, on: at), let last = located(end, on: at),
          first.unit.ranges[0].lowerBound < last.unit.ranges[last.unit.ranges.count - 1].upperBound
        else { return nil }
        let titleRanges: [Range<Int>]
        let continuationPages: [(pageOffset: Int, ranges: [Range<Int>])]
        if let id = start.morphemeID {
          guard let part = projection.morphemes[Array(id.utf8)], !part.isEmpty, first.unit.element == "w",
            first.unit.contains(part)
          else { return nil }
          titleRanges = [part]
          continuationPages = []
        } else if first.unit == last.unit {
          titleRanges = coalesceAdjacent(first.unit.ranges)
          continuationPages = first.pageRanges.filter { $0.pageOffset > 0 }
        } else {
          let firstStart = first.unit.ranges[0].lowerBound
          let firstEnd = first.unit.ranges[first.unit.ranges.count - 1].upperBound
          let lastStart = last.unit.ranges[0].lowerBound
          let lastEnd = last.unit.ranges[last.unit.ranges.count - 1].upperBound
          let envelope = firstStart..<max(firstEnd, lastEnd)
          let intervening = pageWordIndex.excludedSpans(
            for: first.unit.stream, in: envelope, protecting: [firstStart..<firstEnd, lastStart..<lastEnd])
          titleRanges = subtractIntervening(intervening, from: envelope, in: projection.scalars)
          continuationPages = last.pageRanges.filter { $0.pageOffset > 0 }
        }
        guard let firstTitle = titleRanges.first, let lastTitle = titleRanges.last else { return nil }
        var highlights: [TEIPageKey: [TEIHighlight]] = [:]
        var usedExplicitSentence = false
        let holdingAll = pageWordIndex.smallestSentenceIndex(enclosingAll: titleRanges)
        var chain: [(page: Int, sentence: TEIProjection.Sentence)]?
        if let own = holdingAll, here[own].stream == first.unit.stream {
          chain = sentenceChain(startingAt: own, on: at)
        } else if first.unit == last.unit {
          if let own = pageWordIndex.smallestSentenceIndex(enclosing: firstTitle),
            here[own].stream == first.unit.stream
          {
            chain = sentenceChain(startingAt: own, on: at)
          }
        } else {
          let firstAnchor = first.unit.ranges[0]
          let lastAnchor = last.unit.ranges[last.unit.ranges.count - 1]
          if let startOwn = pageWordIndex.smallestSentenceIndex(enclosing: firstAnchor),
            let endOwn = pageWordIndex.smallestSentenceIndex(enclosing: lastAnchor),
            here[startOwn].stream == first.unit.stream,
            here[endOwn].stream == last.unit.stream
          {
            let candidate = sentenceChain(startingAt: startOwn, on: at)
            if candidate.contains(where: { $0.page == at && $0.sentence == here[endOwn] }) {
              chain = candidate
            }
          }
        }
        if let chain {
          usedExplicitSentence = true
          for entry in chain {
            let entryProj = entry.page == at ? projection : pages[entry.page].projection
            let entryWordIndex = entry.page == at ? pageWordIndex : pages[entry.page].wordIndex
            let excluded = entryWordIndex.excludedSpans(for: entry.sentence.stream, in: entry.sentence.range)
            for part in subtractIntervening(excluded, from: entry.sentence.range, in: entryProj.scalars)
            where !part.isEmpty {
              highlights[keys[entry.page], default: []].append(.init(part, kind: .sentence))
            }
          }
        } else {
          // The words' lines: from the line end before the first to the line end after the last.
          let breaks = projection.breaks
          let from = first.unit.line >= 2 && first.unit.line - 2 < breaks.count ? breaks[first.unit.line - 2] : 0
          let lastLine = projection.line(at: max(lastTitle.upperBound - 1, firstTitle.lowerBound))
          let to = lastLine - 1 < breaks.count ? breaks[lastLine - 1] : projection.size
          let fallbackRange = min(from, firstTitle.lowerBound)..<max(to, lastTitle.upperBound)
          let excluded = pageWordIndex.excludedSpans(
            for: first.unit.stream, in: fallbackRange, protecting: titleRanges)
          for part in subtractIntervening(excluded, from: fallbackRange, in: projection.scalars)
          where !part.isEmpty {
            highlights[startKey, default: []].append(.init(part, kind: .sentence))
          }
        }
        for title in titleRanges {
          highlights[startKey, default: []].append(.init(title, kind: .title))
        }
        for continuation in continuationPages {
          let pageIdx = at + continuation.pageOffset
          guard pages.indices.contains(pageIdx), !continuation.ranges.isEmpty else { continue }
          let targetKey = keys[pageIdx]
          if !usedExplicitSentence,
            !(highlights[targetKey]?.contains(where: { $0.kind == .sentence }) ?? false),
            let contFirst = continuation.ranges.first, let contLast = continuation.ranges.last
          {
            let contProj = pages[pageIdx].projection
            let contWordIndex = pages[pageIdx].wordIndex
            let contBreaks = contProj.breaks
            let startLine = contProj.line(at: contFirst.lowerBound)
            let endLine = contProj.line(at: max(contLast.upperBound - 1, contFirst.lowerBound))
            let from = startLine >= 2 && startLine - 2 < contBreaks.count ? contBreaks[startLine - 2] : 0
            let to = endLine - 1 < contBreaks.count ? contBreaks[endLine - 1] : contProj.size
            let contRange = min(from, contFirst.lowerBound)..<max(to, contLast.upperBound)
            let excluded = contWordIndex.excludedSpans(
              for: .body, in: contRange, protecting: continuation.ranges)
            for part in subtractIntervening(excluded, from: contRange, in: contProj.scalars)
            where !part.isEmpty {
              highlights[targetKey, default: []].append(.init(part, kind: .sentence))
            }
          }
          for range in continuation.ranges {
            highlights[targetKey, default: []].append(.init(range, kind: .title))
          }
        }
        return highlights
      }
      if spans.count == 1 { return marks(from: spans[0].start, to: spans[0].end) }
      var highlights: [TEIPageKey: [TEIHighlight]] = [:]
      var seenByKey: [TEIPageKey: Set<TEIHighlight>] = [:]
      for span in spans {
        guard let own = marks(from: span.start, to: span.end) else { return nil }
        for (key, ranges) in own {
          for mark in ranges where seenByKey[key, default: []].insert(mark).inserted {
            highlights[key, default: []].append(mark)
          }
        }
      }
      return highlights
    }

    private static func unitOverlapsMerged(_ unit: TEIProjection.Unit, in merged: [Range<Int>]) -> Bool {
      guard !merged.isEmpty else { return false }
      for r in unit.ranges where !r.isEmpty {
        var lo = 0
        var hi = merged.count
        while lo < hi {
          let mid = lo + (hi - lo) / 2
          if merged[mid].upperBound <= r.lowerBound {
            lo = mid + 1
          } else {
            hi = mid
          }
        }
        if lo < merged.count && merged[lo].lowerBound < r.upperBound {
          return true
        }
      }
      return false
    }

    /// The words a quote reads, in reading order (user, 2026-10-09):
    /// each page's words (`words(of:)`) that its sentence highlight
    /// (`quote`) covers, by the page they start on. A word broken over a page
    /// break resolves its complete joined surface across following pages
    /// while preserving `place`, `id`, and `zones` from its opening unit.
    /// Empty where the anchor no longer reads. The gloss title follows the
    /// word marks, even when the anchor predates explicit forms.
    public static func quoteWords(
      in pages: [TEIPage], frameID: String, start: TEIWordPosition, end: TEIWordPosition,
      endFrameID: String? = nil, pageIndex: Int? = nil, endPageIndex: Int? = nil
    ) -> [(frameID: String, word: TEIWord, isTitle: Bool)] {
      guard
        let highlights = quoteHighlights(
          in: pages, frameID: frameID, spans: [(start, end)],
          endFrameID: endFrameID, pageIndex: pageIndex, endPageIndex: endPageIndex)
      else { return [] }
      let keys = pageKeys(of: pages)
      var found: [(frameID: String, word: TEIWord, isTitle: Bool)] = []
      for (pos, page) in pages.enumerated() {
        let key = keys[pos]
        guard let pageMarks = highlights[key], !pageMarks.isEmpty else { continue }
        let sentences = coalesceAdjacent(pageMarks.filter { $0.kind == .sentence }.map(\.range))
        guard !sentences.isEmpty else { continue }
        let titles = coalesceAdjacent(pageMarks.filter { $0.kind == .title }.map(\.range))
        for unit in page.units where unitOverlapsMerged(unit, in: sentences) {
          let resolved = resolveWord(unit) { offset in
            let target = pos + offset
            return pages.indices.contains(target) ? pages[target].leadingContinuation : nil
          }
          found.append(
            (
              key.serviceID,
              TEIWord(
                place: .init(line: unit.line, word: unit.number), surface: resolved.surface, element: unit.element,
                lemma: unit.lemma, morphology: unit.msd, language: unit.language, wordClass: unit.wordClass,
                zones: unit.zones, id: unit.id),
              unitOverlapsMerged(unit, in: titles)
            ))
        }
      }
      return found
    }

    /// Occurrence-aware `quoteWords` keyed by `TEIPageKey`.
    public static func quoteWords(
      in pages: [TEIPage], page: TEIPageKey, start: TEIWordPosition, end: TEIWordPosition,
      endPage: TEIPageKey? = nil
    ) -> [(page: TEIPageKey, word: TEIWord, isTitle: Bool)] {
      guard
        let highlights = quoteHighlights(
          in: pages, frameID: page.serviceID, spans: [(start, end)],
          endFrameID: endPage?.serviceID, pageIndex: page.pageIndex, endPageIndex: endPage?.pageIndex)
      else { return [] }
      let keys = pageKeys(of: pages)
      var found: [(page: TEIPageKey, word: TEIWord, isTitle: Bool)] = []
      for (pos, item) in pages.enumerated() {
        let key = keys[pos]
        guard let pageMarks = highlights[key], !pageMarks.isEmpty else { continue }
        let sentences = coalesceAdjacent(pageMarks.filter { $0.kind == .sentence }.map(\.range))
        guard !sentences.isEmpty else { continue }
        let titles = coalesceAdjacent(pageMarks.filter { $0.kind == .title }.map(\.range))
        for unit in item.units where unitOverlapsMerged(unit, in: sentences) {
          let resolved = resolveWord(unit) { offset in
            let target = pos + offset
            return pages.indices.contains(target) ? pages[target].leadingContinuation : nil
          }
          found.append(
            (
              key,
              TEIWord(
                place: .init(line: unit.line, word: unit.number), surface: resolved.surface, element: unit.element,
                lemma: unit.lemma, morphology: unit.msd, language: unit.language, wordClass: unit.wordClass,
                zones: unit.zones, id: unit.id),
              unitOverlapsMerged(unit, in: titles)
            ))
        }
      }
      return found
    }

    /// The held sentence around an anchor, excluding the anchored text.
    /// Uses the same validated surfaces, diplomatic projection, continuation
    /// ownership and explicit cross-page sentence continuation as the reader.
    /// No unseen text is added.
    public static func surroundingSentence(
      in pages: [TEIPage], frameID: String, start: TEIWordPosition, end: TEIWordPosition,
      pageIndex: Int? = nil
    ) -> String? {
      guard
        let highlights = quoteHighlights(
          in: pages, frameID: frameID, spans: [(start, end)],
          endFrameID: nil, pageIndex: pageIndex, endPageIndex: nil)
      else { return nil }
      // `quoteHighlights` already emits `.title` highlights for all component
      // ranges on every participating page, including leading cross-page
      // continuations computed from the single canonical `leadingContinuation`.
      let excludedByPage = highlights.mapValues {
        coalesceAdjacent($0.filter { $0.kind == .title }.map(\.range))
      }
      let keys = pageKeys(of: pages)
      var parts: [String] = []
      var seenKeys: Set<TEIPageKey> = []
      for (pos, page) in pages.enumerated() {
        let key = keys[pos]
        guard seenKeys.insert(key).inserted, let marked = highlights[key] else { continue }
        let projection = page.projection
        let scalars = projection.scalars
        let excluded = excludedByPage[key] ?? []
        for sentence in marked where sentence.kind == .sentence {
          let lower = max(0, sentence.range.lowerBound)
          let upper = min(scalars.count, sentence.range.upperBound)
          guard lower < upper else { continue }
          var fragment = String.UnicodeScalarView()
          fragment.reserveCapacity(upper - lower)
          var cursor = lower
          // Binary search for the first excluded span whose upperBound > lower.
          var lo = 0
          var hi = excluded.count
          while lo < hi {
            let mid = lo + (hi - lo) / 2
            if excluded[mid].upperBound <= lower { lo = mid + 1 } else { hi = mid }
          }
          var cutIdx = lo
          while cutIdx < excluded.count && excluded[cutIdx].lowerBound < upper {
            let cut = excluded[cutIdx]
            cutIdx += 1
            if cursor < cut.lowerBound {
              fragment.append(contentsOf: scalars[cursor..<cut.lowerBound])
            }
            if cut.upperBound > cursor {
              fragment.append(" ")
              cursor = min(cut.upperBound, upper)
            }
          }
          if cursor < upper {
            fragment.append(contentsOf: scalars[cursor..<upper])
          }
          parts.append(String(fragment))
        }
      }
      let context = parts.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(
        separator: " ")
      return context.isEmpty ? nil : context
    }

    /// Occurrence-aware `surroundingSentence` keyed by `TEIPageKey`.
    public static func surroundingSentence(
      in pages: [TEIPage], page: TEIPageKey, start: TEIWordPosition, end: TEIWordPosition
    ) -> String? {
      surroundingSentence(in: pages, frameID: page.serviceID, start: start, end: end, pageIndex: page.pageIndex)
    }

    /// A document cut down to the pages around one: the page reading
    /// `serviceID` (optionally pinned to `pageIndex`) and up to `radius` pages
    /// either side, each page's markup exactly as the whole document has it
    /// (so offsets counted in a page hold in the excerpt) and carrying ONLY
    /// the `<surface>` element(s) referenced by the included pages. Nil when
    /// no page reads that image.
    public static func excerpt(
      of xml: String, around serviceID: String, pageIndex: Int? = nil, radius: Int = 1
    ) -> String? {
      let index = buildPageRangeIndex(in: xml)
      guard index.hasText, !serviceID.isEmpty else { return nil }
      let at: Int
      if let pageIndex {
        let normalized = Self.serviceID(ofFacsimile: serviceID)
        guard index.ranges.indices.contains(pageIndex),
          index.ranges[pageIndex].serviceID == serviceID || index.ranges[pageIndex].facsimileURL == serviceID
            || (!normalized.isEmpty && index.ranges[pageIndex].serviceID == normalized)
        else { return nil }
        at = pageIndex
      } else if let exactURL = index.ranges.firstIndex(where: { $0.facsimileURL == serviceID }) {
        at = exactURL
      } else if let byService = index.serviceToIndex[serviceID] {
        at = byService
      } else {
        let normalized = Self.serviceID(ofFacsimile: serviceID)
        guard !normalized.isEmpty, let byNormalized = index.serviceToIndex[normalized] else { return nil }
        at = byNormalized
      }
      let clampedRadius = max(0, radius)
      let first = at > clampedRadius ? at - clampedRadius : 0
      let (sum, overflow) = at.addingReportingOverflow(clampedRadius)
      let last = overflow ? index.ranges.count - 1 : min(index.ranges.count - 1, sum)
      let included = Array(index.ranges[first...last])
      let sliceStart = index.ranges[first].tag.lowerBound
      let sliceEnd = last + 1 < index.ranges.count ? index.ranges[last + 1].tag.lowerBound : index.ranges[last].rawRange.upperBound
      let facsimile = selectiveFacsimile(for: included, in: xml, index: index)
      let prefix = index.ranges[first].openPrefixBeforeTag
      let suffix = index.ranges[last].closeSuffix
      let bodySlice = xml[sliceStart..<sliceEnd]
      var out = ""
      out.reserveCapacity(
        index.rootOpen.utf8.count + facsimile.utf8.count + index.textOpen.utf8.count
          + prefix.utf8.count + bodySlice.utf8.count + suffix.utf8.count
          + index.textClose.utf8.count + index.rootClose.utf8.count)
      out += index.rootOpen
      out += facsimile
      out += index.textOpen
      out += prefix
      out += bodySlice
      out += suffix
      out += index.textClose
      out += index.rootClose
      return out
    }
  }
#endif
