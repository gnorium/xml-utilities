#if SERVER
  import Foundation
  #if canImport(FoundationXML)
    import FoundationXML
  #endif

  /// A transcript and its translation as TEI parallel texts: the translation
  /// is a TEI document of its own whose body is the source body's skeleton—every
  /// element, attribute and page break, in order—with only its text
  /// replaced, and every element pointing back at the one it clones with
  /// `@corresp`. The source is never touched.
  ///
  /// A page is read as segments: its text-bearing blocks (a heading, a
  /// paragraph, a verse line, a cell), each as plain text in which every
  /// element inside the block—a line break, a highlight, an abbreviation, a
  /// formula kept as it is, a nested block—stands as a numbered
  /// placeholder, `⟦1⟧`, `⟦2⟧`… A translation of a segment must keep its
  /// placeholders, all of them, in order; its text between them goes back
  /// into the clone where the source's text was. Text is never re-set as
  /// markup: what a translation says is escaped, so it can add no element.
  ///
  /// What is carried depends on the kind of document (`Profile`): a
  /// transcript carries every text-bearing block; a dictionary entry carries
  /// its definitions and the notes and etymology written in English, and
  /// keeps everything else as it is—its forms, its title, its quotes
  /// and their sources, its labels, its dates and references.
  ///
  /// `@corresp` names the source element by its `xml:id`, or—one without—as
  /// `#{page}.e{n}`, the n-th element of its page counting the page break,
  /// the page named by its image (`#e{n}` before the first page). A pointer
  /// scoped to its page stays put when another page's text changes.
  public struct TEIParallel: Sendable {
    /// One text-bearing block of a page.
    public struct Segment: Sendable, Equatable {
      /// Its key on its page: "s1", "s2"… in document order.
      public let key: String
      /// The block's element, or "text" for a page's text outside any block
      /// (a paragraph opened on the page before).
      public let element: String
      /// Its text, with every element inside it as a numbered placeholder.
      public let text: String
      /// How many placeholders it has.
      public let placeholders: Int
      /// The block's pointer, as its clone in a translation carries it in
      /// `@corresp` and the clone's rendered runs name it
      /// (`TEILine.Run.segment`): what a translator's note on it is kept
      /// and found by. "" for a page's text outside any block.
      public internal(set) var pointer = ""
      /// The block element's own `@corresp` attribute as written in the input
      /// markup (non-empty on translated pages pointing back at source blocks).
      public internal(set) var corresp = ""
      /// Its block's opening tag's token; nil for the page itself.
      var opening: Int?
      /// Whether `xml:space="preserve"` is active on this segment's block.
      var preserveSpace = false
    }

    /// What a kind of document carries into a translation.
    public enum Profile: Sendable {
      /// A testament's markup: every text-bearing block, all but a
      /// formula, a figure, forme work other than a running head.
      case markup
      /// A dictionary entry (TEI dictionaries): its definitions, and the
      /// notes and etymology written in English. Its forms, title and
      /// pronunciations, its quotes and their sources, its equivalents,
      /// its labels, dates, identifiers and references are kept as they are.
      case dictionary

      /// Whether an element is kept whole, as one placeholder in its
      /// block's text.
      func opaque(_ name: String, tag: String) -> Bool {
        switch self {
        case .markup:
          switch name {
          case "formula", "figure", "gap", "desc", "figDesc": return true
          case "fw":
            let type = XMLFormatter.attribute("type", in: tag).lowercased()
            return !["header", "head", "running-head", "runninghead"].contains(type)
          default: return false
          }
        case .dictionary:
          return [
            "form", "orth", "pron", "hyph", "syll", "stress", "hw", "cit", "quote", "bibl", "biblStruct", "date",
            "ref", "ptr", "idno", "usg", "gramGrp", "pos", "subc", "gen", "number", "case", "per", "tns", "mood",
            "iType", "lang", "mentioned", "gloss", "xr", "lbl", "title", "formula", "figure", "gap", "desc",
            "figDesc",
          ].contains(name)
        }
      }

      /// Whether a block's text is carried: every block of a transcript; a
      /// definition, a note or an etymology of a dictionary entry.
      func carries(_ element: String) -> Bool {
        switch self {
        case .markup: return true
        case .dictionary: return ["def", "note", "etym"].contains(element)
        }
      }
    }

    /// One page: its facsimile and label, as `TEIRenderer` pages the
    /// document, and its segments. A document with no page breaks—a
    /// dictionary entry—is one page, without one.
    public struct Page: Sendable {
      public let facsimileURL: String
      public let segments: [Segment]
      /// The token range of the page: its page break, and the tokens up to
      /// the next.
      let pageBreak: Int?
      /// Exclusive end token index of the page-break marker (`pageBreak + 1` for
      /// self-closing `<pb/>`, `pageBreak + 2` for paired `<pb></pb>`).
      let pageBreakEnd: Int?
      let tokens: Range<Int>
      /// Each segment's flow: its items, in order.
      let flows: [String: [Item]]
    }

    /// A token of the body: a tag, kept whole, a CDATA section, or a run of text.
    struct Token: Sendable {
      enum Kind: Sendable, Equatable {
        case open(String)
        case close(String)
        case empty(String)
        /// A CDATA section (`<![CDATA[...]]>`): literal character data,
        /// never XML-entity-decoded.
        case cdata(String)
        /// A comment, processing instruction, or declaration: kept whole.
        case other
        case text
      }

      let raw: String
      let kind: Kind
      /// Qualified tag name as written (e.g. `t:div`, `div`), empty for non-tags.
      let rawName: String
      /// The n-th element of the body in document order, for an opening or
      /// empty tag; 0 otherwise.
      let ordinal: Int
      /// UTF-8 byte offsets of this token within the original source XML string.
      let byteRange: Range<Int>
      var isTEI = false
    }

    /// An open ancestor element tracked across page boundaries.
    struct OpenElement: Sendable, Equatable {
      let tokenIndex: Int
      let rawName: String
    }

    /// Origin of dictionary-profile translation eligibility.
    enum DictionaryOrigin: Sendable, Equatable {
      case def
      case noteOrEtym
    }

    /// Inherited open-element context propagated across page breaks.
    struct OpenContext: Sendable, Equatable {
      let rawName: String
      let localName: String
      let isOpaque: Bool
      let spacePreserve: Bool
      let effectiveLang: String?
      let dictionaryEligible: Bool?
      let dictionaryOrigin: DictionaryOrigin?
    }

    /// One item of a segment's flow: a text token, or what stands as a
    /// placeholder—a tag, or a span of tokens kept as they are.
    enum Item: Sendable {
      case text(Int, preserveSpace: Bool)
      case placeholder(Range<Int>, preserveSpaceAfter: Bool)
    }

    let tokens: [Token]
    /// Each element's pointer, by token.
    let pointers: [Int: String]
    /// Reverse map from `@corresp` pointer back to the opening token index.
    let tokenIndexByPointer: [[UInt8]: Int]
    /// Inherited `xmlns:prefix="uri"` bindings active on the parsed root (`<body>` or `<text>`).
    let inheritedNamespaces: [(prefix: String, uri: String)]
    /// Effective inherited default namespace (`xmlns="..."`) active at the selected
    /// source-container boundary, or `nil` when no default namespace was declared.
    let inheritedDefaultNamespace: String?
    /// Prefix of the selected source container (`<body>` or `<text>`) when qualified.
    let inheritedContainerPrefix: String?
    /// Effective inherited `xml:space="preserve"` state at the selected source-container boundary.
    let inheritedPreserveSpace: Bool
    /// Whether `wrapDocument` emits a surrounding `<body>...</body>` wrapper
    /// (`false` when outer `<text>` spans `<front>`, `<body>`, and/or `<back>`).
    let wrapsBody: Bool
    /// Open ancestor elements immediately before each page.
    let openStackBefore: [[OpenElement]]
    /// Open ancestor elements immediately after each page.
    let openStackAfter: [[OpenElement]]
    public let pages: [Page]
    /// What the root container holds before its first page: tags opened before the
    /// first page break.
    let prelude: Range<Int>

    /// Elements that sit inside a block's flow of text.
    static let inline: Set<String> = [
      "lb", "hi", "abbr", "expan", "choice", "sic", "corr", "orig", "reg", "unclear", "supplied", "add", "del",
      "seg", "name", "persName", "placeName", "orgName", "rs", "num", "measure", "date", "time", "foreign", "emph",
      "term", "g", "c", "ref", "ptr", "w", "pc", "am", "ex", "handShift", "space", "subst", "damage", "title", "q",
      "quote", "said", "mentioned", "soCalled", "gap", "cb", "milestone", "graphic", "anchor", "metamark",
    ]

    private static func pageDocument(_ markup: String, label: String, facsimileURL: String) -> String {
      for range in TEIMarkup.tagRanges(in: markup) {
        let tag = markup[range]
        guard let info = TEIMarkup.tagInfo(of: tag) else { continue }
        var ns = TEIMarkup.NamespaceStack()
        if !info.isClosing && info.name == "TEI" && ns.consume(info, token: tag) { return markup }
        break
      }
      return "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><text><body>"
        + "<pb n=\"\(XMLFormatter.escapingAttribute(label))\" facs=\"\(XMLFormatter.escapingAttribute(facsimileURL))\"/>"
        + "\(markup)</body></text></TEI>"
    }

    /// One page's segments as translation reads the page alone: its markup
    /// under its own page break. None: nothing on it to translate.
    public static func segments(ofPage markup: String, label: String, facsimileURL: String) -> [Segment] {
      let single = pageDocument(markup, label: label, facsimileURL: facsimileURL)
      return TEIParallel(source: single).pages.first?.segments ?? []
    }

    /// The source document, read into pages and segments as its kind
    /// carries them.
    public init(source teiXml: String, profile: Profile = .markup) {
      let bodyFound = TEIMarkup.elementContentWithContext(
        named: "body", in: teiXml, caseInsensitive: true, teiOnly: true)
      let textFound = TEIMarkup.elementContentWithContext(
        named: "text", in: teiXml, caseInsensitive: true, teiOnly: true)
      let outerSpans = TEIRenderer.outerTextPageSpans(in: teiXml)
      let bodyContainsAllSpans: Bool
      if let bodyFound, !bodyFound.isSelfClosing {
        let bStart = teiXml.utf8.distance(from: teiXml.utf8.startIndex, to: bodyFound.range.lowerBound)
        let bEnd = teiXml.utf8.distance(from: teiXml.utf8.startIndex, to: bodyFound.range.upperBound)
        bodyContainsAllSpans = outerSpans.allSatisfy {
          $0.division == "body" && $0.markerRange.lowerBound >= bStart && $0.markerRange.upperBound <= bEnd
        }
      } else {
        bodyContainsAllSpans = false
      }
      let usesOuterText: Bool
      if let textFound, !textFound.isSelfClosing {
        usesOuterText = !bodyContainsAllSpans || bodyFound == nil
      } else {
        usesOuterText = false
      }

      let rootSlice: Substring
      let initialNamespaces: TEIMarkup.NamespaceStack
      let baseOffset: Int
      if usesOuterText, let textFound {
        rootSlice = teiXml[textFound.range]
        initialNamespaces = textFound.namespaces
        baseOffset = teiXml.utf8.distance(from: teiXml.utf8.startIndex, to: textFound.range.lowerBound)
      } else if let bodyFound {
        rootSlice = bodyFound.isSelfClosing ? "" : teiXml[bodyFound.range]
        initialNamespaces = bodyFound.namespaces
        baseOffset = teiXml.utf8.distance(from: teiXml.utf8.startIndex, to: bodyFound.range.lowerBound)
      } else {
        rootSlice = teiXml[...]
        initialNamespaces = TEIMarkup.NamespaceStack()
        baseOffset = 0
      }

      let tokens = Self.tokenize(String(rootSlice), baseOffset: baseOffset, namespaces: initialNamespaces)
      self.tokens = tokens
      self.inheritedNamespaces = initialNamespaces.activePrefixBindings()
      self.inheritedDefaultNamespace = initialNamespaces.activeBindings[""]
      self.inheritedContainerPrefix = initialNamespaces.frames.last?.prefix
      self.inheritedPreserveSpace = initialNamespaces.isPreservingSpace
      self.wrapsBody = !usesOuterText

      var initialContext: [OpenContext] = []
      initialContext.reserveCapacity(initialNamespaces.frames.count)
      var seedLang: String?
      var seedSpace = false
      var seedDictEligible: Bool?
      var seedDictOrigin: DictionaryOrigin?
      var seedOpaque = false
      for frame in initialNamespaces.frames {
        let explicitLang = frame.language != nil
        if let lang = frame.language {
          seedLang = lang.isEmpty ? nil : lang
        }
        if let space = frame.space {
          if space == "preserve" { seedSpace = true }
          else if space == "default" { seedSpace = false }
        }
        let baseOpaque = seedOpaque || (frame.isTEI && profile.opaque(frame.localName, tag: "<\(frame.rawName)>"))
        let frameOpaque: Bool
        if profile == .dictionary {
          let nextDict = Self.nextDictionaryState(
            name: frame.isTEI ? frame.localName : "", isOpaque: baseOpaque, explicitLang: explicitLang,
            effectiveLang: seedLang, parentEligible: seedDictEligible, parentOrigin: seedDictOrigin)
          let isIneligibleInline =
            seedDictEligible == true
            && nextDict.eligible == false
            && (!frame.isTEI || Self.inline.contains(frame.localName))
          seedDictEligible = nextDict.eligible
          seedDictOrigin = nextDict.origin
          frameOpaque = baseOpaque || isIneligibleInline
        } else {
          frameOpaque = baseOpaque
        }
        seedOpaque = frameOpaque
        initialContext.append(
          OpenContext(
            rawName: frame.rawName, localName: frame.localName, isOpaque: frameOpaque,
            spacePreserve: seedSpace, effectiveLang: seedLang,
            dictionaryEligible: seedDictEligible, dictionaryOrigin: seedDictOrigin))
      }

      // Resolve page-break token ranges canonically via `TEIRenderer.outerTextPageSpans(in:)`
      // whenever the document has an outer `<text>` container, guaranteeing
      // `parallel.pages.count == TEIRenderer.pages(in: teiXml).count` across `<front>`,
      // `<body>`, and `<back>`. Bare fragments without `<text>` fall back to a local scan.
      var breakRanges: [Range<Int>] = []
      if textFound != nil {
        if !outerSpans.isEmpty {
          var tokenByStart: [Int: Int] = [:]
          tokenByStart.reserveCapacity(tokens.count)
          for idx in tokens.indices {
            tokenByStart[tokens[idx].byteRange.lowerBound] = idx
          }
          for span in outerSpans {
            guard let pbStart = tokenByStart[span.markerRange.lowerBound] else { continue }
            var pbEnd = pbStart + 1
            while pbEnd < tokens.count && tokens[pbEnd].byteRange.upperBound <= span.markerRange.upperBound {
              pbEnd += 1
            }
            breakRanges.append(pbStart..<pbEnd)
          }
        }
      } else {
        for index in tokens.indices {
          let token = tokens[index]
          guard token.isTEI, token.kind == .open("pb") || token.kind == .empty("pb"),
            !XMLFormatter.attribute("facs", in: token.raw).isEmpty
          else { continue }
          let end = Self.emptyMilestoneEnd(in: tokens, from: index, upperBound: tokens.count)
          breakRanges.append(index..<end)
        }
      }

      // Compute exact inherited context stacks (`isOpaque`, `spacePreserve`, `effectiveLang`,
      // `dictionaryEligible`) immediately before each page break.
      var contextByBreakStart: [Int: [OpenContext]] = [:]
      contextByBreakStart.reserveCapacity(breakRanges.count)
      let breakStarts = Set(breakRanges.map(\.lowerBound))
      var contextStack = initialContext
      for index in tokens.indices {
        if breakStarts.contains(index) {
          contextByBreakStart[index] = contextStack
        }
        let token = tokens[index]
        switch token.kind {
        case .text, .cdata, .other:
          continue
        case .close:
          if let match = contextStack.lastIndex(where: { $0.rawName == token.rawName }) {
            contextStack.removeSubrange(match...)
          }
        case .open(let name):
          if !(token.isTEI && TEIMarkup.emptyElements.contains(name)) {
            contextStack.append(Self.pushedContext(token, name: name, profile: profile, onto: contextStack))
          }
        case .empty:
          break
        }
      }

      var pages: [Page] = []
      for (position, pbRange) in breakRanges.enumerated() {
        let nextStart = position + 1 < breakRanges.count ? breakRanges[position + 1].lowerBound : tokens.count
        let range = pbRange.upperBound..<nextStart
        let pageInitialContext = contextByBreakStart[pbRange.lowerBound] ?? initialContext
        let (segments, flows) = Self.segments(
          of: tokens, in: range, profile: profile, initialContext: pageInitialContext)
        pages.append(
          Page(
            facsimileURL: XMLFormatter.attribute("facs", in: tokens[pbRange.lowerBound].raw),
            segments: segments,
            pageBreak: pbRange.lowerBound,
            pageBreakEnd: pbRange.upperBound,
            tokens: range,
            flows: flows))
      }
      if breakRanges.isEmpty {
        let (segments, flows) = Self.segments(
          of: tokens, in: tokens.indices, profile: profile, initialContext: initialContext)
        pages.append(
          Page(
            facsimileURL: "", segments: segments, pageBreak: nil, pageBreakEnd: nil,
            tokens: tokens.indices, flows: flows))
      }
      prelude = 0..<(breakRanges.first?.lowerBound ?? 0)

      // Compute exact open-element stacks before and after each page so partial
      // translations can close and reopen enclosing structural ancestors cleanly.
      var stackBefore: [[OpenElement]] = []
      var stackAfter: [[OpenElement]] = []
      stackBefore.reserveCapacity(pages.count)
      stackAfter.reserveCapacity(pages.count)
      var openStack: [OpenElement] = []
      func applyTokenToOpenStack(_ index: Int) {
        let token = tokens[index]
        switch token.kind {
        case .open(let name):
          if token.isTEI && TEIMarkup.emptyElements.contains(name) { return }
          openStack.append(OpenElement(tokenIndex: index, rawName: token.rawName))
        case .close:
          if let match = openStack.lastIndex(where: { $0.rawName == token.rawName }) {
            openStack.removeSubrange(match...)
          }
        case .empty, .text, .cdata, .other:
          break
        }
      }
      for index in prelude {
        applyTokenToOpenStack(index)
      }
      for page in pages {
        stackBefore.append(openStack)
        if let pb = page.pageBreak {
          let pbEnd = page.pageBreakEnd ?? (pb + 1)
          for index in pb..<pbEnd {
            applyTokenToOpenStack(index)
          }
        }
        for index in page.tokens {
          applyTokenToOpenStack(index)
        }
        stackAfter.append(openStack)
      }
      self.openStackBefore = stackBefore
      self.openStackAfter = stackAfter

      // Reserve all explicit xml:ids across the body before allocating any
      // synthetic `#eN` or `#{page}.eN` pointer so generated pointers never collide.
      var usedPointers: Set<[UInt8]> = []
      for index in tokens.indices {
        switch tokens[index].kind {
        case .open, .empty:
          let id = XMLFormatter.attribute("xml:id", in: tokens[index].raw)
          if !id.isEmpty {
            usedPointers.insert(Array("#\(id)".utf8))
          }
        default:
          break
        }
      }
      func assignPointer(for index: Int, prefix: String?, count: inout Int) -> String {
        let id = XMLFormatter.attribute("xml:id", in: tokens[index].raw)
        if !id.isEmpty {
          count += 1
          return "#\(id)"
        }
        while true {
          count += 1
          let candidate = prefix.map { "#\($0).e\(count)" } ?? "#e\(count)"
          if usedPointers.insert(Array(candidate.utf8)).inserted {
            return candidate
          }
        }
      }

      var pointers: [Int: String] = [:]
      var count = 0
      for index in prelude where tokens[index].ordinal > 0 {
        pointers[index] = assignPointer(for: index, prefix: nil, count: &count)
      }
      var seenPageNames: [String: Int] = [:]
      var usedPageNames: Set<String> = []
      for (position, page) in pages.enumerated() {
        // A document without pages points as it counts, from its first
        // element. Disambiguate pages whose trailing IIIF segment collides
        // (e.g. `.../itemA/canvas`, `.../itemB/canvas`, `.../itemC/canvas-2`)
        // so `@corresp` pointers remain unique across the document.
        let name: String?
        if page.pageBreak == nil {
          name = nil
        } else {
          let base = Self.pageName(page.facsimileURL, position: position)
          var seen = seenPageNames[base, default: 0] + 1
          var candidate = seen == 1 ? base : "\(base)-\(seen)"
          while usedPageNames.contains(candidate) {
            seen += 1
            candidate = "\(base)-\(seen)"
          }
          seenPageNames[base] = seen
          usedPageNames.insert(candidate)
          name = candidate
        }
        count = 0
        let pbIndices: [Int]
        if let pb = page.pageBreak {
          pbIndices = Array(pb..<(page.pageBreakEnd ?? (pb + 1)))
        } else {
          pbIndices = []
        }
        let indices = pbIndices + Array(page.tokens)
        for index in indices where tokens[index].ordinal > 0 {
          pointers[index] = assignPointer(for: index, prefix: name, count: &count)
        }
      }
      self.pointers = pointers
      var reversePointers: [[UInt8]: Int] = [:]
      reversePointers.reserveCapacity(pointers.count)
      for index in tokens.indices {
        guard let pointer = pointers[index] else { continue }
        let key = Array(pointer.utf8)
        if reversePointers[key] == nil { reversePointers[key] = index }
      }
      self.tokenIndexByPointer = reversePointers
      // Each segment's pointer, its block's.
      self.pages = pages.map { page in
        Page(
          facsimileURL: page.facsimileURL,
          segments: page.segments.map { segment in
            var pointed = segment
            pointed.pointer = segment.opening.flatMap { pointers[$0] } ?? ""
            return pointed
          }, pageBreak: page.pageBreak, pageBreakEnd: page.pageBreakEnd,
          tokens: page.tokens, flows: page.flows)
      }
    }

    /// An element's pointer: its `xml:id`, or the name given.
    static func pointer(_ token: Token, or name: String) -> String {
      let id = XMLFormatter.attribute("xml:id", in: token.raw)
      return "#\(id.isEmpty ? name : id)"
    }

    /// A page's name in a pointer: its image service's last part, as letters,
    /// digits and hyphens; "p{n}" for a page without one.
    static func pageName(_ facsimileURL: String, position: Int) -> String {
      let service = TEIRenderer.serviceID(ofFacsimile: facsimileURL)
      let last = service.split(separator: "/").last.map(String.init) ?? ""
      let name = String(last.filter { $0.isLetter || $0.isNumber || $0 == "-" })
      return name.isEmpty ? "p\(position + 1)" : name
    }

    // MARK: - Reading

    private static func hasUTF8Prefix(_ bytes: [UInt8], _ prefix: [UInt8]) -> Bool {
      bytes.count >= prefix.count && bytes[..<prefix.count].elementsEqual(prefix)
    }

    private static func hasUTF8Suffix(_ bytes: [UInt8], _ suffix: [UInt8]) -> Bool {
      bytes.count >= suffix.count && bytes[(bytes.count - suffix.count)...].elementsEqual(suffix)
    }

    private static func isXMLWhitespaceByte(_ byte: UInt8) -> Bool {
      byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    private static func isXMLComment(_ raw: String) -> Bool {
      let bytes = Array(raw.utf8)
      guard bytes.count >= 7 else { return false }
      return hasUTF8Prefix(bytes, [0x3C, 0x21, 0x2D, 0x2D])
        && hasUTF8Suffix(bytes, [0x2D, 0x2D, 0x3E])
    }

    /// Returns the exclusive end token index of a paired empty milestone starting
    /// at `index`, consuming intervening XML whitespace and comments through the
    /// matching qualified closing tag, or `index + 1` when unpaired.
    private static func emptyMilestoneEnd(
      in tokens: [Token], from index: Int, upperBound: Int
    ) -> Int {
      let token = tokens[index]
      guard case .open = token.kind else { return index + 1 }
      var next = index + 1
      while next < upperBound {
        let candidate = tokens[next]
        if (candidate.kind == .text && candidate.raw.utf8.allSatisfy(Self.isXMLWhitespaceByte))
          || (candidate.kind == .other && Self.isXMLComment(candidate.raw))
        {
          next += 1
        } else {
          break
        }
      }
      if next < upperBound, case .close = tokens[next].kind, tokens[next].rawName == token.rawName {
        return next + 1
      }
      return index + 1
    }

    static func isEnglishOrUnspecified(_ lang: String?) -> Bool {
      guard let lang else { return true }
      let trimmed = lang.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return true }
      let primary = trimmed.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() } ?? ""
      return primary == "en" || primary == "eng"
    }

    static func nextDictionaryState(
      name: String, isOpaque: Bool, explicitLang: Bool, effectiveLang: String?,
      parentEligible: Bool?, parentOrigin: DictionaryOrigin?
    ) -> (eligible: Bool?, origin: DictionaryOrigin?) {
      if isOpaque {
        return (false, parentOrigin)
      }
      if name == "def" {
        return (true, .def)
      }
      if name == "note" || name == "etym" {
        return (isEnglishOrUnspecified(effectiveLang), .noteOrEtym)
      }
      guard let parentEligible, let parentOrigin else {
        return (nil, nil)
      }
      if !parentEligible {
        return (false, parentOrigin)
      }
      if parentOrigin == .def {
        return (true, .def)
      }
      if explicitLang {
        return (isEnglishOrUnspecified(effectiveLang), .noteOrEtym)
      }
      return (true, .noteOrEtym)
    }

    private static func pushedContext(
      _ token: Token, name: String, profile: Profile, onto contextStack: [OpenContext]
    ) -> OpenContext {
      let attrs = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token.raw[...])
        ? TEIMarkup.attributes(in: token.raw) : nil
      let parent = contextStack.last
      let parentSpace = parent?.spacePreserve ?? false
      let parentLang = parent?.effectiveLang
      let nextSpace: Bool
      if let space = attrs?["xml:space"] {
        if space == "preserve" { nextSpace = true }
        else if space == "default" { nextSpace = false }
        else { nextSpace = parentSpace }
      } else {
        nextSpace = parentSpace
      }
      let explicitLang: Bool
      let nextLang: String?
      if let attrs, let langVal = attrs["xml:lang"] {
        explicitLang = true
        nextLang = langVal.isEmpty ? nil : langVal
      } else {
        explicitLang = false
        nextLang = parentLang
      }
      let baseOpaque = (parent?.isOpaque ?? false) || (token.isTEI && profile.opaque(name, tag: token.raw))
      let dictEligible: Bool?
      let dictOrigin: DictionaryOrigin?
      let isOpaque: Bool
      if profile == .dictionary {
        let nextDict = nextDictionaryState(
          name: token.isTEI ? name : "", isOpaque: baseOpaque, explicitLang: explicitLang, effectiveLang: nextLang,
          parentEligible: parent?.dictionaryEligible, parentOrigin: parent?.dictionaryOrigin)
        dictEligible = nextDict.eligible
        dictOrigin = nextDict.origin
        let isIneligibleInline =
          parent?.dictionaryEligible == true
          && dictEligible == false
          && (!token.isTEI || inline.contains(name))
        isOpaque = baseOpaque || isIneligibleInline
      } else {
        dictEligible = nil
        dictOrigin = nil
        isOpaque = baseOpaque
      }
      return OpenContext(
        rawName: token.rawName, localName: name, isOpaque: isOpaque, spacePreserve: nextSpace,
        effectiveLang: nextLang, dictionaryEligible: dictEligible, dictionaryOrigin: dictOrigin)
    }

    static func tokenize(
      _ body: String, baseOffset: Int = 0, namespaces: TEIMarkup.NamespaceStack = .init()
    ) -> [Token] {
      var ns = namespaces
      var mathMLDepth = ns.frames.reduce(0) { $0 + ($1.namespaceURI == TEIMarkup.mathMLNamespace ? 1 : 0) }
      let cdataOpen: [UInt8] = [0x3C, 0x21, 0x5B, 0x43, 0x44, 0x41, 0x54, 0x41, 0x5B]  // <![CDATA[
      let cdataClose: [UInt8] = [0x5D, 0x5D, 0x3E]                                      // ]]>
      var out: [Token] = []
      var ordinal = 0
      var bytePos = baseOffset
      for range in TEIMarkup.tokenRanges(in: body) {
        let raw = String(body[range])
        let bytes = Array(raw.utf8)
        let byteRange = bytePos..<(bytePos + bytes.count)
        bytePos += bytes.count
        guard bytes.count >= 2, bytes[0] == 0x3C else {
          out.append(Token(raw: raw, kind: .text, rawName: "", ordinal: 0, byteRange: byteRange))
          continue
        }
        if hasUTF8Prefix(bytes, cdataOpen) {
          let end = hasUTF8Suffix(bytes, cdataClose) ? bytes.count - cdataClose.count : bytes.count
          let content = String(decoding: bytes[cdataOpen.count..<end], as: UTF8.self)
          out.append(Token(raw: raw, kind: .cdata(content), rawName: "", ordinal: 0, byteRange: byteRange))
          continue
        }
        if bytes[1] == 0x21 || bytes[1] == 0x3F {  // <! or <?
          out.append(Token(raw: raw, kind: .other, rawName: "", ordinal: 0, byteRange: byteRange))
          continue
        }
        guard let info = TEIMarkup.tagInfo(of: raw[...]) else {
          out.append(Token(raw: raw, kind: .text, rawName: "", ordinal: 0, byteRange: byteRange))
          continue
        }
        let wasInMathML = mathMLDepth > 0
        let tei = ns.consume(info, token: raw[...])
        if mathMLDepth == 0 {
          if !info.isClosing && !info.isSelfClosing && ns.frames.last?.namespaceURI == TEIMarkup.mathMLNamespace {
            mathMLDepth = 1
          }
        } else if info.isClosing || !info.isSelfClosing {
          mathMLDepth = ns.frames.reduce(0) { $0 + ($1.namespaceURI == TEIMarkup.mathMLNamespace ? 1 : 0) }
        }
        let carriesCorresp = !info.isClosing && tei && !wasInMathML
        if carriesCorresp { ordinal += 1 }
        let kind: Token.Kind = info.isClosing ? .close(info.name)
          : info.isSelfClosing ? .empty(info.name) : .open(info.name)
        out.append(Token(
          raw: raw, kind: kind, rawName: info.rawName, ordinal: carriesCorresp ? ordinal : 0,
          byteRange: byteRange, isTEI: tei))
      }
      return out
    }

    /// Literal text content of a `.text` or `.cdata` token per XML 1.0 §2.11:
    /// literal CRLF and CR normalize to LF before entity decoding (including
    /// CDATA payloads), while numeric references such as `&#13;` preserve CR.
    private static func decodedTextValue(of token: Token) -> String {
      switch token.kind {
      case .cdata(let content): return XMLFormatter.normalizingLineEndings(content)
      case .text: return XMLFormatter.decodingTextContent(token.raw)
      default: return ""
      }
    }

    /// Escapes literal `⟦` (`U+27E6`) characters in source text as `⟦⟦` so
    /// structural placeholders `⟦1⟧`, `⟦2⟧`, … are unambiguously distinct from
    /// literal editorial notation.
    static func escapePlaceholders(_ text: String) -> String {
      guard text.unicodeScalars.contains("\u{27E6}") else { return text }
      var out = ""
      out.reserveCapacity(text.utf8.count + 4)
      for scalar in text.unicodeScalars {
        out.unicodeScalars.append(scalar)
        if scalar == "\u{27E6}" {
          out.unicodeScalars.append("\u{27E6}")
        }
      }
      return out
    }

    /// Reverses `escapePlaceholders(_:)` left-to-right on a translated text
    /// slot, collapsing each `⟦⟦` pair back to a single literal `⟦`.
    static func unescapePlaceholders(_ text: String) -> String {
      guard text.unicodeScalars.contains("\u{27E6}") else { return text }
      let scalars = text.unicodeScalars
      var out = ""
      out.reserveCapacity(text.utf8.count)
      var i = scalars.startIndex
      let end = scalars.endIndex
      while i < end {
        let scalar = scalars[i]
        out.unicodeScalars.append(scalar)
        scalars.formIndex(after: &i)
        if scalar == "\u{27E6}", i < end, scalars[i] == "\u{27E6}" {
          scalars.formIndex(after: &i)
        }
      }
      return out
    }

    /// A page's segments and their flows: one flow a block, the page itself
    /// the first, each holding its text and, as placeholders, every element
    /// inside it; a block with text in it is a segment.
    /// Seeded with the full inherited ancestor context stack
    /// so opaque elements, `xml:space`, `xml:lang`, and dictionary eligibility
    /// propagate and unwind accurately across page breaks.
    static func segments(
      of tokens: [Token], in range: Range<Int>, profile: Profile, initialContext: [OpenContext] = []
    ) -> ([Segment], [String: [Item]]) {
      /// A block and its flow: its text and the elements inside it.
      final class BlockFlow {
        let element: String
        /// Its opening tag's token; nil for the page itself.
        let opening: Int?
        let preserveSpace: Bool
        var items: [Item] = []
        init(
          element: String, opening: Int? = nil, preserveSpace: Bool = false
        ) {
          self.element = element
          self.opening = opening
          self.preserveSpace = preserveSpace
        }
      }
      var blocks: [BlockFlow] = []
      var stack: [(block: BlockFlow, rawName: String)] = []
      var contextStack = initialContext
      var currentPreserveSpace: Bool { contextStack.last?.spacePreserve ?? false }

      let root = BlockFlow(
        element: "text",
        preserveSpace: initialContext.last?.spacePreserve ?? false)
      blocks.append(root)
      var current: BlockFlow { stack.last?.block ?? root }

      func advanceOpaque(from start: Int) -> Int {
        var cursor = start
        while cursor < range.upperBound && (contextStack.last?.isOpaque ?? false) {
          let tok = tokens[cursor]
          switch tok.kind {
          case .open(let innerName):
            if !(tok.isTEI && TEIMarkup.emptyElements.contains(innerName)) {
              contextStack.append(pushedContext(tok, name: innerName, profile: profile, onto: contextStack))
            }
          case .close:
            if let match = contextStack.lastIndex(where: { $0.rawName == tok.rawName }) {
              contextStack.removeSubrange(match...)
            }
          default:
            break
          }
          cursor += 1
        }
        return cursor
      }

      var index = range.lowerBound
      while index < range.upperBound {
        if contextStack.last?.isOpaque == true {
          let end = advanceOpaque(from: index)
          current.items.append(.placeholder(index..<end, preserveSpaceAfter: currentPreserveSpace))
          index = end
          continue
        }
        let token = tokens[index]
        switch token.kind {
        case .text, .cdata:
          if profile == .dictionary && contextStack.last?.dictionaryEligible != true {
            current.items.append(.placeholder(index..<(index + 1), preserveSpaceAfter: currentPreserveSpace))
          } else {
            current.items.append(.text(index, preserveSpace: currentPreserveSpace))
          }
          index += 1
        case .other, .empty, .close:
          // A closing tag closes the block it names, when it is open on this
          // page; otherwise—an element opened on the page before, or an
          // inline one—it stands in the flow.
          // The block's closing tag stands in its parent's flow.
          if case .close = token.kind {
            if let open = stack.lastIndex(where: { $0.rawName == token.rawName }) {
              stack.removeSubrange(open...)
            }
            if let ctxOpen = contextStack.lastIndex(where: { $0.rawName == token.rawName }) {
              contextStack.removeSubrange(ctxOpen...)
            }
          }
          current.items.append(.placeholder(index..<(index + 1), preserveSpaceAfter: currentPreserveSpace))
          index += 1
        case .open(let name):
          let nextContext = pushedContext(token, name: name, profile: profile, onto: contextStack)
          if token.isTEI && TEIMarkup.emptyElements.contains(name) {
            let end = emptyMilestoneEnd(in: tokens, from: index, upperBound: range.upperBound)
            current.items.append(.placeholder(index..<end, preserveSpaceAfter: currentPreserveSpace))
            index = end
          } else if nextContext.isOpaque {
            // Kept whole: to its matching close (including nested opaque elements), or the page's end.
            contextStack.append(nextContext)
            let end = advanceOpaque(from: index + 1)
            current.items.append(.placeholder(index..<end, preserveSpaceAfter: currentPreserveSpace))
            index = end
          } else if !token.isTEI || inline.contains(name) {
            contextStack.append(nextContext)
            current.items.append(.placeholder(index..<(index + 1), preserveSpaceAfter: currentPreserveSpace))
            index += 1
          } else {
            // A block: its opening tag stands in its parent's flow, and it
            // has a flow of its own.
            contextStack.append(nextContext)
            current.items.append(.placeholder(index..<(index + 1), preserveSpaceAfter: currentPreserveSpace))
            let block = BlockFlow(
              element: name, opening: index,
              preserveSpace: nextContext.spacePreserve)
            blocks.append(block)
            stack.append((block, token.rawName))
            index += 1
          }
        }
      }

      var segments: [Segment] = []
      var flows: [String: [Item]] = [:]
      for block in blocks {
        let hasText = block.items.contains { item in
          if case .text(let index, _) = item {
            return !decodedTextValue(of: tokens[index]).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          }
          return false
        }
        guard hasText else { continue }
        let key = "s\(segments.count + 1)"
        var text = ""
        var placeholders = 0
        // Adjacent text and CDATA occupy one gap. Collapse its whitespace
        // once, including spaces that straddle a CDATA boundary.
        var gap = ""
        var preserve = false
        func flushGap(last: Bool) {
          guard !gap.isEmpty else { return }
          let normalized = preserve ? gap : collapsed(gap, trimStart: placeholders == 0, trimEnd: last)
          text += escapePlaceholders(normalized)
          gap = ""
        }
        for item in block.items {
          switch item {
          case .text(let index, let preserveSpace):
            preserve = preserveSpace
            gap += decodedTextValue(of: tokens[index])
          case .placeholder:
            flushGap(last: false)
            placeholders += 1
            text += "⟦\(placeholders)⟧"
          }
        }
        flushGap(last: true)
        var segment = Segment(
          key: key, element: block.element,
          text: text, placeholders: placeholders,
          opening: block.opening)
        segment.corresp = block.opening.map { XMLFormatter.attribute("corresp", in: tokens[$0].raw) } ?? ""
        segment.preserveSpace = block.preserveSpace
        segments.append(segment)
        flows[key] = block.items
      }
      return (segments, flows)
    }

    /// Text as a reader sees it: every run of white space one space.
    static func collapsed(_ text: String, trimStart: Bool = false, trimEnd: Bool = false) -> String {
      var out = ""
      var pendingSpace = false
      for scalar in text.unicodeScalars {
        if scalar.properties.isWhitespace {
          pendingSpace = true
        } else {
          if pendingSpace && (!trimStart || !out.isEmpty) { out.append(" ") }
          pendingSpace = false
          out.unicodeScalars.append(scalar)
        }
      }
      if pendingSpace && !trimEnd && (!trimStart || !out.isEmpty) { out.append(" ") }
      return out
    }

    // MARK: - Checking a translation

    struct PlaceholderToken {
      let range: Range<String.UnicodeScalarView.Index>
      /// Parsed placeholder index, or nil if the ASCII digits overflow `Int`.
      let number: Int?
      /// Whether the opening delimiter aligns to a `Character` boundary.
      let openValid: Bool
      /// Whether the end after the closing delimiter aligns to a `Character` boundary.
      let closeValid: Bool
      /// Whether both ends of the placeholder align to Swift `Character`
      /// (extended grapheme cluster) boundaries in the text.
      var validBoundary: Bool { openValid && closeValid }
    }

    /// Scans `⟦[0-9]+⟧` placeholders once in Unicode scalar coordinates so
    /// validation and replacement always observe identical token boundaries.
    /// Escaped `⟦⟦` pairs are skipped left-to-right as literal `⟦` text.
    static func tokenizePlaceholders(in text: String) -> [PlaceholderToken] {
      let scalars = text.unicodeScalars
      var tokens: [PlaceholderToken] = []
      var i = scalars.startIndex
      let end = scalars.endIndex
      while i < end {
        guard scalars[i] == "\u{27E6}" else {
          scalars.formIndex(after: &i)
          continue
        }
        let open = i
        var cursor = scalars.index(after: i)
        if cursor < end, scalars[cursor] == "\u{27E6}" {
          // Escaped literal `⟦` (`⟦⟦`) — skip both scalars without treating as a placeholder.
          i = scalars.index(after: cursor)
          continue
        }
        let digitsStart = cursor
        while cursor < end, scalars[cursor].value >= 0x30 && scalars[cursor].value <= 0x39 {
          scalars.formIndex(after: &cursor)
        }
        if cursor > digitsStart, cursor < end, scalars[cursor] == "\u{27E7}" {
          let closeEnd = scalars.index(after: cursor)
          let number = Int(String(scalars[digitsStart..<cursor]))
          let openValid = String.Index(open, within: text) != nil
          let closeValid = String.Index(closeEnd, within: text) != nil
          tokens.append(
            PlaceholderToken(range: open..<closeEnd, number: number, openValid: openValid, closeValid: closeValid))
          i = closeEnd
        } else {
          scalars.formIndex(after: &i)
        }
      }
      return tokens
    }

    private static func isBoundaryAllowed(
      _ token: PlaceholderToken, against sourceTokens: [PlaceholderToken]
    ) -> Bool {
      if token.validBoundary { return true }
      guard let number = token.number, number >= 1, number <= sourceTokens.count else {
        return false
      }
      let source = sourceTokens[number - 1]
      guard source.number == number else { return false }
      return (token.openValid || !source.openValid) && (token.closeValid || !source.closeValid)
    }

    private static func textSlots(in text: String, placeholders tokens: [PlaceholderToken]) -> [String] {
      let scalars = text.unicodeScalars
      var slots: [String] = []
      slots.reserveCapacity(tokens.count + 1)
      var cursor = scalars.startIndex
      for token in tokens {
        slots.append(String(scalars[cursor..<token.range.lowerBound]))
        cursor = token.range.upperBound
      }
      slots.append(String(scalars[cursor...]))
      return slots
    }

    private static func hasMeaningfulText(in text: String, placeholders tokens: [PlaceholderToken]) -> Bool {
      textSlots(in: text, placeholders: tokens).contains { slot in
        !unescapePlaceholders(slot).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }
    }

    private static func placeholders(in text: String, matching source: Segment) -> [Int] {
      let sourceTokens = tokenizePlaceholders(in: source.text)
      return tokenizePlaceholders(in: text).map { token in
        guard isBoundaryAllowed(token, against: sourceTokens), let number = token.number else { return -1 }
        return number
      }
    }

    /// The placeholders a text carries, in the order it carries them.
    /// Any placeholder that overflows `Int` or sits on an invalid grapheme
    /// boundary maps to `-1` so validation rejects it.
    public static func placeholders(in text: String) -> [Int] {
      tokenizePlaceholders(in: text).map { token in
        guard token.validBoundary, let number = token.number else { return -1 }
        return number
      }
    }

    private static func validate(
      texts: [String: String], for segments: [Segment]
    ) -> (violations: [String], tokensByKey: [String: [PlaceholderToken]]) {
      var out: [String] = []
      var tokensByKey: [String: [PlaceholderToken]] = [:]
      let keys = Set(segments.map(\.key))
      for segment in segments {
        guard let text = texts[segment.key] else {
          out.append("segment \(segment.key) (\(segment.element)) is missing")
          continue
        }
        let sourceTokens = tokenizePlaceholders(in: segment.text)
        let sourceHasText = hasMeaningfulText(in: segment.text, placeholders: sourceTokens)
        if sourceHasText, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          out.append("segment \(segment.key) (\(segment.element)) translation is empty")
          continue
        }
        let tokens = tokenizePlaceholders(in: text)
        tokensByKey[segment.key] = tokens
        if tokens.contains(where: { !isBoundaryAllowed($0, against: sourceTokens) }) {
          out.append("segment \(segment.key) (\(segment.element)) has a placeholder on an invalid character boundary")
          continue
        }
        let found = tokens.map { $0.number ?? -1 }
        let expected = Array(1...max(segment.placeholders, 1)).prefix(segment.placeholders)
        if found != Array(expected) {
          out.append(
            "segment \(segment.key) (\(segment.element)) has placeholders \(found.map { "⟦\($0)⟧" }.joined()) "
              + "where the source has \(expected.map { "⟦\($0)⟧" }.joined())")
        }
        if sourceHasText && !hasMeaningfulText(in: text, placeholders: tokens) {
          out.append("segment \(segment.key) (\(segment.element)) translation is empty")
        }
      }
      for key in texts.keys.sorted() where !keys.contains(key) {
        out.append("segment \(key) is not on the page")
      }
      return (out, tokensByKey)
    }

    /// What a page's translation breaks: a segment it leaves out, a key the
    /// page has no segment for, a segment whose placeholders are not the
    /// source's, all of them, in order. Empty when it keeps the structure.
    public static func violations(of texts: [String: String], for segments: [Segment]) -> [String] {
      validate(texts: texts, for: segments).violations
    }

    /// Strictly validates an ordered list of segment translations against
    /// `segments`: rejects empty lists when the source page carries
    /// segments, duplicate keys, missing/extra keys, empty translations for
    /// non-empty source segments, and placeholder mismatches.
    public static func strictPageSegments(
      entries: [(key: String, text: String)],
      for segments: [Segment]
    ) throws -> [String: String] {
      if !segments.isEmpty && entries.isEmpty {
        throw Broken(violations: ["translation page has no segments where \(segments.count) expected"])
      }
      var texts: [String: String] = [:]
      texts.reserveCapacity(entries.count)
      var duplicates: [String] = []
      for (key, text) in entries {
        if texts[key] != nil {
          if !duplicates.contains(key) { duplicates.append(key) }
        }
        texts[key] = text
      }
      var problems = duplicates.sorted().map { "segment \($0) is answered more than once" }
      problems += validate(texts: texts, for: segments).violations
      guard problems.isEmpty else { throw Broken(violations: problems) }
      return texts
    }

    /// Reads a translated page's segments together with each block element's
    /// `@corresp` attribute in document order.
    public static func translatedPageSegments(
      ofPage markup: String,
      label: String,
      facsimileURL: String
    ) -> [(segment: Segment, corresp: String)] {
      let wrapped = pageDocument(markup, label: label, facsimileURL: facsimileURL)
      let parallel = TEIParallel(source: wrapped)
      return parallel.pages.flatMap { page in
        page.segments.map { segment in
          (segment: segment, corresp: segment.corresp)
        }
      }
    }

    /// Verifies that proposed translated segments preserve exact count, key,
    /// element name, order, `@corresp` pointer, and placeholder sequence
    /// against `standing` (and optionally `source`).
    public static func segmentParityViolations(
      proposed: [(segment: Segment, corresp: String)],
      standing: [(segment: Segment, corresp: String)],
      source: [Segment]? = nil
    ) -> [String] {
      var out: [String] = []
      if proposed.count != standing.count {
        out.append("segment count changed from \(standing.count) to \(proposed.count)")
      }
      for idx in 0..<min(proposed.count, standing.count) {
        let p = proposed[idx]
        let s = standing[idx]
        if p.segment.key != s.segment.key {
          out.append("segment \(idx + 1) key changed from \(s.segment.key) to \(p.segment.key)")
        }
        if p.segment.element != s.segment.element {
          out.append("segment \(s.segment.key) element changed from <\(s.segment.element)> to <\(p.segment.element)>")
        }
        if !XMLFormatter.bytesEqual(p.corresp, s.corresp) {
          out.append("segment \(s.segment.key) @corresp changed from '\(s.corresp)' to '\(p.corresp)'")
        }
        let pPlaceholders = placeholders(in: p.segment.text, matching: s.segment)
        let sPlaceholders = placeholders(in: s.segment.text, matching: s.segment)
        if pPlaceholders != sPlaceholders {
          out.append(
            "segment \(s.segment.key) placeholders \(pPlaceholders.map { "⟦\($0)⟧" }.joined()) "
              + "do not match standing \(sPlaceholders.map { "⟦\($0)⟧" }.joined())")
        }
      }
      if let source {
        if proposed.count != source.count {
          out.append("translated segment count \(proposed.count) does not match source segment count \(source.count)")
        }
        for idx in 0..<min(proposed.count, source.count) {
          let p = proposed[idx]
          let src = source[idx]
          if p.segment.element != src.element {
            out.append("segment \(src.key) element <\(p.segment.element)> does not match source <\(src.element)>")
          }
          if !src.pointer.isEmpty, !XMLFormatter.bytesEqual(p.corresp, src.pointer) {
            out.append("segment \(src.key) @corresp '\(p.corresp)' does not match source '\(src.pointer)'")
          }
          let pPlaceholders = placeholders(in: p.segment.text, matching: src)
          let expected = Array(1...max(src.placeholders, 1)).prefix(src.placeholders)
          if pPlaceholders != Array(expected) {
            out.append(
              "segment \(src.key) placeholders \(pPlaceholders.map { "⟦\($0)⟧" }.joined()) "
                + "do not match source \(expected.map { "⟦\($0)⟧" }.joined())")
          }
        }
      }
      return out
    }

    /// Validates well-formedness and segment/pointer/placeholder parity of an
    /// edited translated page against its standing translated segments and
    /// optional source page segments.
    public static func validateTranslatedPageParity(
      proposedMarkup: String,
      label: String,
      facsimileURL: String,
      standingSegments: [Segment],
      sourceSegments: [Segment]? = nil
    ) -> [String] {
      let wrapped = pageDocument(proposedMarkup, label: label, facsimileURL: facsimileURL)
      let xmlFaults = validateWellFormedXML(wrapped)
      guard xmlFaults.isEmpty else { return xmlFaults }
      let proposed = translatedPageSegments(ofPage: proposedMarkup, label: label, facsimileURL: facsimileURL)
      let standing = standingSegments.map { (segment: $0, corresp: $0.corresp) }
      return segmentParityViolations(proposed: proposed, standing: standing, source: sourceSegments)
    }

    /// Validates well-formedness and segment/pointer/placeholder parity of an
    /// edited translated page against its standing translated markup and
    /// optional source page segments.
    public static func validateTranslatedPageParity(
      proposedMarkup: String,
      label: String,
      facsimileURL: String,
      standingMarkup: String,
      sourceSegments: [Segment]? = nil
    ) -> [String] {
      let wrapped = pageDocument(proposedMarkup, label: label, facsimileURL: facsimileURL)
      let xmlFaults = validateWellFormedXML(wrapped)
      guard xmlFaults.isEmpty else { return xmlFaults }
      let proposed = translatedPageSegments(ofPage: proposedMarkup, label: label, facsimileURL: facsimileURL)
      let standing = translatedPageSegments(ofPage: standingMarkup, label: label, facsimileURL: facsimileURL)
      return segmentParityViolations(proposed: proposed, standing: standing, source: sourceSegments)
    }

    // MARK: - Writing the translation

    /// A tag as cloned into the translation: the source's, with `@corresp`
    /// naming the element it clones (replacing any prior `@corresp`, quote-aware),
    /// inserted BEFORE any preserved pre-closing whitespace so skeleton checks
    /// round-trip byte-for-byte.
    func cloned(_ index: Int) -> String {
      let token = tokens[index]
      guard let corresp = pointers[index] else { return token.raw }
      let strippedTag = TEIMarkup.strippingAttribute("corresp", from: token.raw)
      let bytes = Array(strippedTag.utf8)
      var insertAt = bytes.count
      if bytes.count >= 2, bytes[bytes.count - 2] == 0x2F, bytes[bytes.count - 1] == 0x3E {
        insertAt = bytes.count - 2
      } else if bytes.count >= 1, bytes[bytes.count - 1] == 0x3E {
        insertAt = bytes.count - 1
      }
      while insertAt > 0 && Self.isXMLWhitespaceByte(bytes[insertAt - 1]) {
        insertAt -= 1
      }
      let prefix = String(decoding: bytes[..<insertAt], as: UTF8.self)
      let suffix = String(decoding: bytes[insertAt...], as: UTF8.self)
      return "\(prefix) corresp=\"\(XMLFormatter.escapingAttribute(corresp))\"\(suffix)"
    }

    /// Text as XML carries it: escaped with `XMLFormatter.escapingText` so it
    /// can add no element and preserves `\r` as `&#13;`.
    static func escaped(_ text: String) -> String {
      XMLFormatter.escapingText(text)
    }

    /// One page of the translation—its page break and everything to the
    /// next—cloned from the source's, its segments' text replaced by
    /// `texts`. The texts must keep the structure (`violations(of:for:)`).
    /// Throws `Broken` if `pageIndex` is out of bounds or any placeholder
    /// validation or boundary check fails.
    public func translatedPage(_ pageIndex: Int, texts: [String: String]) throws -> String {
      guard pages.indices.contains(pageIndex) else {
        throw Broken(violations: ["page index \(pageIndex) is out of bounds"])
      }
      let page = pages[pageIndex]
      let (problems, tokensByKey) = Self.validate(texts: texts, for: page.segments)
      guard problems.isEmpty else { throw Broken(violations: problems) }

      // What each text token becomes, and text put after a tag where the
      // source had none.
      var replaced: [Int: String] = [:]
      var before: [Int: String] = [:]
      var after: [Int: String] = [:]
      for segment in page.segments {
        guard let flow = page.flows[segment.key], let text = texts[segment.key] else { continue }
        // Reuse the exact Unicode-scalar placeholder tokens validated above so
        // validation and replacement can never disagree on boundaries.
        let matches = tokensByKey[segment.key] ?? []
        let slots = Self.textSlots(in: text, placeholders: matches)
        // The flow in the same gaps: the text tokens between placeholders.
        var gaps: [[Int]] = [[]]
        var gapHasTextPreserve: [Bool?] = [nil]
        var gapDefaultPreserve: [Bool] = [segment.preserveSpace]
        var firstTags: [Int] = []
        var lastTags: [Int] = []
        for item in flow {
          switch item {
          case .text(let index, let preserveSpace):
            gaps[gaps.count - 1].append(index)
            if gapHasTextPreserve[gapHasTextPreserve.count - 1] == nil {
              gapHasTextPreserve[gapHasTextPreserve.count - 1] = preserveSpace
            } else if preserveSpace {
              gapHasTextPreserve[gapHasTextPreserve.count - 1] = true
            }
          case .placeholder(let range, let preserveSpaceAfter):
            gaps.append([])
            gapHasTextPreserve.append(nil)
            gapDefaultPreserve.append(preserveSpaceAfter)
            firstTags.append(range.lowerBound)
            lastTags.append(range.upperBound - 1)
          }
        }
        for (slot, gap) in gaps.enumerated() {
          let isPreserveSpace = gapHasTextPreserve[slot] ?? gapDefaultPreserve[slot]
          let rawSlot = slot < slots.count ? slots[slot] : ""
          let translation = Self.unescapePlaceholders(rawSlot)
          let isOuter = slot == 0 || slot == gaps.count - 1
          if let first = gap.first {
            let sourceText = gap.map { Self.decodedTextValue(of: tokens[$0]) }.joined()
            let sourceIsWhitespace = sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let translationIsWhitespace = translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !isPreserveSpace && sourceIsWhitespace {
              if isOuter && translationIsWhitespace {
                // Outer formatting whitespace was trimmed from the segment text;
                // keep the source layout unless the translation inserted real text.
                continue
              }
              if !isOuter && !translation.isEmpty && translation == Self.collapsed(sourceText) {
                // Interior whitespace unchanged semantically: keep original formatting bytes.
                continue
              }
            }
            replaced[first] = try XMLFormatter.escapeXMLTextStrict(translation)
            for other in gap.dropFirst() { replaced[other] = "" }
          } else {
            let shouldInsert =
              isPreserveSpace
              ? !translation.isEmpty
              : (isOuter
                ? !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                : !translation.isEmpty)
            if shouldInsert {
              let escapedSlot = try XMLFormatter.escapeXMLTextStrict(translation)
              // Where the source had no text: after the placeholder before the
              // slot, or before the first.
              if slot > 0 {
                after[lastTags[slot - 1], default: ""] += escapedSlot
              } else if let first = firstTags.first {
                before[first, default: ""] += escapedSlot
              }
            }
          }
        }
      }

      var out = ""
      if let pb = page.pageBreak {
        let pbEnd = page.pageBreakEnd ?? (pb + 1)
        out += cloned(pb)
        for extra in (pb + 1)..<pbEnd {
          out += tokens[extra].raw
        }
      }
      for index in page.tokens {
        if let text = before[index] { out += text }
        switch tokens[index].kind {
        case .text, .cdata: out += replaced[index] ?? tokens[index].raw
        default: out += cloned(index)
        }
        if let text = after[index] { out += text }
      }
      return out
    }

    /// One page of this document as it stands—its page break and
    /// everything to the next—for a translation to keep a page it does not
    /// translate again. Returns `""` if `pageIndex` is out of bounds.
    public func rawPage(_ pageIndex: Int) -> String {
      guard pages.indices.contains(pageIndex) else { return "" }
      let page = pages[pageIndex]
      let pbIndices: [Int]
      if let pb = page.pageBreak {
        pbIndices = Array(pb..<(page.pageBreakEnd ?? (pb + 1)))
      } else {
        pbIndices = []
      }
      return (pbIndices + Array(page.tokens)).map { tokens[$0].raw }.joined()
    }

    /// Checked throwing variant of `rawPage(_:)` that throws `Broken` when
    /// `pageIndex` is out of bounds.
    public func rawPage(at pageIndex: Int) throws -> String {
      guard pages.indices.contains(pageIndex) else {
        throw Broken(violations: ["page index \(pageIndex) is out of bounds"])
      }
      return rawPage(pageIndex)
    }

    /// A translation that does not keep the source's structure.
    public struct Broken: Error, CustomStringConvertible, Sendable, Equatable {
      public let violations: [String]
      public var description: String { violations.joined(separator: "; ") }
    }

    /// Who made a translation and from what, for its TEI header.
    public struct Responsibility: Sendable {
      /// The language it is in, as a BCP 47 tag, and its name.
      public let language: String
      public let languageName: String
      /// Who translated it: "gnorium madrigal …", and the model.
      public let translator: String
      public let model: String
      /// The exact source it translates, named.
      public let source: String

      public init(language: String, languageName: String, translator: String, model: String, source: String) {
        self.language = language
        self.languageName = languageName
        self.translator = translator
        self.model = model
        self.source = source
      }
    }

    private func resolvedTEIWrapperPrefix() -> (prefix: String, needsDeclaration: Bool) {
      if let preferred = inheritedContainerPrefix,
        inheritedNamespaces.contains(where: { $0.prefix == preferred && $0.uri == TEIMarkup.teiNamespace })
      {
        return (preferred, false)
      }
      if let existing = inheritedNamespaces.first(where: { $0.uri == TEIMarkup.teiNamespace }) {
        return (existing.prefix, false)
      }
      let used = Set(inheritedNamespaces.map(\.prefix))
      if !used.contains("tei") {
        return ("tei", true)
      }
      var suffix = 1
      while used.contains("tei\(suffix)") {
        suffix += 1
      }
      return ("tei\(suffix)", true)
    }

    private func wrapDocument(body: String, title: String, responsibility: Responsibility) -> String {
      let names = Self.escaped
      let langAttr = XMLFormatter.escapingAttribute(responsibility.language)
      let foreignDefaultNS: String? =
        (inheritedDefaultNamespace != nil && inheritedDefaultNamespace != TEIMarkup.teiNamespace)
        ? inheritedDefaultNamespace : nil
      let wrapperPrefix: (prefix: String, needsDeclaration: Bool)? =
        foreignDefaultNS != nil ? resolvedTEIWrapperPrefix() : nil
      var rootTag = #"<TEI xmlns="http://www.tei-c.org/ns/1.0""#
      for (prefix, uri) in inheritedNamespaces {
        rootTag += #" xmlns:\#(prefix)="\#(XMLFormatter.escapingAttribute(uri))""#
      }
      if let wrapperPrefix, wrapperPrefix.needsDeclaration {
        rootTag += #" xmlns:\#(wrapperPrefix.prefix)="\#(TEIMarkup.teiNamespace)""#
      }
      rootTag += ">"
      let defaultNSAttr = foreignDefaultNS.map { #" xmlns="\#(XMLFormatter.escapingAttribute($0))""# } ?? ""
      let spaceAttr = inheritedPreserveSpace ? #" xml:space="preserve""# : ""
      let textSection: String
      if wrapsBody {
        let bodyTag = wrapperPrefix.map { "\($0.prefix):body" } ?? "body"
        let bodyElement = "<\(bodyTag)\(defaultNSAttr)\(spaceAttr)>\(body)</\(bodyTag)>"
        textSection = #"<text xml:lang="\#(langAttr)" type="translation">\#(bodyElement)</text>"#
      } else {
        let textTag = wrapperPrefix.map { "\($0.prefix):text" } ?? "text"
        textSection =
          #"<\#(textTag) xml:lang="\#(langAttr)" type="translation"\#(defaultNSAttr)\#(spaceAttr)>\#(body)</\#(textTag)>"#
      }
      return """
        \(rootTag)<teiHeader><fileDesc>\
        <titleStmt><title>\(names(title))</title>\
        <respStmt><resp>Translated by</resp><name>\(names(responsibility.translator))</name>\
        <name type="model">\(names(responsibility.model))</name></respStmt></titleStmt>\
        <publicationStmt><p>Gnorium</p></publicationStmt>\
        <sourceDesc><bibl>\(names(responsibility.source))</bibl></sourceDesc></fileDesc>\
        <encodingDesc><p>Every element's @corresp points to the source element it clones: its xml:id, \
        or #{page}.e{n}, the n-th element of its page counting the page break, the page named by its \
        image (#e{n} before the first page).</p></encodingDesc>\
        <profileDesc><langUsage><language ident="\(langAttr)">\
        \(names(responsibility.languageName))</language></langUsage></profileDesc></teiHeader>\
        \(textSection)</TEI>
        """
    }

    private func clonedPrelude() -> String {
      self.prelude.map { index in
        switch tokens[index].kind {
        case .text, .cdata: return tokens[index].raw
        default: return cloned(index)
        }
      }.joined()
    }

    /// The translation as a TEI document of its own: a header saying what it
    /// is in, who made it and from what, and a body that clones the source's—what
    /// stands before the first page, then every page, in order, each
    /// page's text the one given. Preserves all inherited `xmlns:*` bindings.
    public func document(pages translated: [String], title: String, responsibility: Responsibility) -> String {
      wrapDocument(body: clonedPrelude() + translated.joined(), title: title, responsibility: responsibility)
    }

    /// Assembles a full or partial translation TEI document for the specified
    /// `(pageIndex, content)` pairs sorted by ascending source page index,
    /// keeping all enclosing structural ancestor tags (e.g. `<front>`, `<body>`,
    /// `<back>`, `<div>`, `<lg>`, `<sp>`) balanced across omitted untranslated pages
    /// and emitting all inherited `xmlns:*` bindings from the source document onto `<TEI>`.
    public func assembleDocument(
      includedPages: [(index: Int, content: String)],
      title: String,
      responsibility: Responsibility
    ) -> String {
      var seen: Set<Int> = []
      let uniqueValid = includedPages.filter { pages.indices.contains($0.index) && seen.insert($0.index).inserted }
      return assembleSortedDocument(
        sortedPages: uniqueValid.sorted { $0.index < $1.index },
        title: title,
        responsibility: responsibility)
    }

    /// Checked throwing variant of `assembleDocument(includedPages:title:responsibility:)`
    /// that rejects out-of-bounds or duplicate page indices with `Broken` before
    /// sorting by ascending source page index.
    public func assembleDocument(
      validatingIncludedPages includedPages: [(index: Int, content: String)],
      title: String,
      responsibility: Responsibility
    ) throws -> String {
      var violations: [String] = []
      var seen: Set<Int> = []
      for entry in includedPages {
        if !pages.indices.contains(entry.index) {
          violations.append("page index \(entry.index) is out of bounds")
        } else if !seen.insert(entry.index).inserted {
          violations.append("page index \(entry.index) is included more than once")
        }
      }
      guard violations.isEmpty else {
        throw Broken(violations: violations)
      }
      return assembleSortedDocument(
        sortedPages: includedPages.sorted { $0.index < $1.index },
        title: title,
        responsibility: responsibility)
    }

    private func assembleSortedDocument(
      sortedPages validPages: [(index: Int, content: String)],
      title: String,
      responsibility: Responsibility
    ) -> String {
      guard !validPages.isEmpty else {
        return wrapDocument(body: "", title: title, responsibility: responsibility)
      }

      struct EmittedElement {
        let tokenIndex: Int?
        let rawName: String
      }

      var body = ""
      var emittedStack: [EmittedElement] = []

      // When the first source page is included, emit the full prelude so
      // full-document translations remain byte-identical to `document(pages:)`.
      if validPages[0].index == 0 && !prelude.isEmpty {
        body += clonedPrelude()
        emittedStack = openStackBefore[0].map { EmittedElement(tokenIndex: $0.tokenIndex, rawName: $0.rawName) }
      }

      for (pageIndex, content) in validPages {
        let targetStack = openStackBefore[pageIndex]
        var lcp = 0
        while lcp < emittedStack.count && lcp < targetStack.count,
          emittedStack[lcp].tokenIndex == targetStack[lcp].tokenIndex,
          emittedStack[lcp].rawName == targetStack[lcp].rawName
        {
          lcp += 1
        }
        if lcp < emittedStack.count {
          for entry in emittedStack[lcp...].reversed() {
            body += "</\(entry.rawName)>"
          }
          emittedStack.removeSubrange(lcp...)
        }
        if lcp < targetStack.count {
          for entry in targetStack[lcp...] {
            body += cloned(entry.tokenIndex)
            emittedStack.append(EmittedElement(tokenIndex: entry.tokenIndex, rawName: entry.rawName))
          }
        }

        body += content

        // Update `emittedStack` from the actual tags emitted by `content`,
        // recovering source token indices from `@corresp` so consecutive pages
        // sharing an enclosing ancestor stay inside the same element without
        // prematurely closing/reopening it.
        var bindings = Dictionary(uniqueKeysWithValues: inheritedNamespaces.map { ($0.prefix, $0.uri) })
        if let defaultNS = inheritedDefaultNamespace {
          bindings[""] = defaultNS
        }
        var ns = TEIMarkup.NamespaceStack(initialBindings: bindings)
        for entry in targetStack {
          let tag = tokens[entry.tokenIndex].raw[...]
          if let info = TEIMarkup.tagInfo(of: tag) { _ = ns.consume(info, token: tag) }
        }
        for range in TEIMarkup.tagRanges(in: content) {
          let token = content[range]
          guard let info = TEIMarkup.tagInfo(of: token), !info.isSelfClosing else { continue }
          let tei = ns.consume(info, token: token)
          if tei && TEIMarkup.emptyElements.contains(info.name) { continue }
          if info.isClosing {
            if emittedStack.last?.rawName == info.rawName {
              emittedStack.removeLast()
            }
          } else {
            let corresp = XMLFormatter.attribute("corresp", in: String(token))
            let matchedIndex = corresp.isEmpty ? nil : tokenIndexByPointer[Array(corresp.utf8)]
            emittedStack.append(EmittedElement(tokenIndex: matchedIndex, rawName: info.rawName))
          }
        }
        let expectedAfter = openStackAfter[pageIndex]
        if emittedStack.count == expectedAfter.count,
          zip(emittedStack, expectedAfter).allSatisfy({ emitted, expected in
            emitted.rawName == expected.rawName
              && (emitted.tokenIndex == nil || emitted.tokenIndex == expected.tokenIndex)
          })
        {
          emittedStack = expectedAfter.map { EmittedElement(tokenIndex: $0.tokenIndex, rawName: $0.rawName) }
        }
      }

      for entry in emittedStack.reversed() {
        body += "</\(entry.rawName)>"
      }
      return wrapDocument(body: body, title: title, responsibility: responsibility)
    }

    /// Validates XML well-formedness AND strict XML namespace binding resolution
    /// (`XMLParser` with `shouldProcessNamespaces = true` + `shouldReportNamespacePrefixes = true`,
    /// rejecting any unbound prefix on any element or attribute). Returns `[]` when valid.
    public static func validateWellFormedXML(_ xml: String) -> [String] {
      guard !xml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return ["translation XML is empty"]
      }

      final class Validator: NSObject, XMLParserDelegate {
        var faults: [String] = []
        var sawRoot = false
        private var prefixDepth: [String: Int] = ["xml": 1]

        func parser(
          _ parser: XMLParser,
          didStartMappingPrefix prefix: String,
          toURI namespaceURI: String
        ) {
          if !prefix.isEmpty {
            prefixDepth[prefix, default: 0] += 1
          }
        }

        func parser(_ parser: XMLParser, didEndMappingPrefix prefix: String) {
          if !prefix.isEmpty, let count = prefixDepth[prefix] {
            if count <= 1 {
              prefixDepth.removeValue(forKey: prefix)
            } else {
              prefixDepth[prefix] = count - 1
            }
          }
        }

        func parser(
          _ parser: XMLParser,
          didStartElement elementName: String,
          namespaceURI: String?,
          qualifiedName qName: String?,
          attributes attributeDict: [String: String] = [:]
        ) {
          sawRoot = true
          if let qName, let colon = qName.firstIndex(of: ":") {
            let prefix = String(qName[..<colon])
            let bound = (prefixDepth[prefix] ?? 0) > 0 && !(namespaceURI ?? "").isEmpty
            if !bound {
              faults.append("unbound XML namespace prefix '\(prefix)' on element <\(qName)>")
            }
          }
          for key in attributeDict.keys {
            if key == "xmlns" || key.hasPrefix("xmlns:") { continue }
            if let colon = key.firstIndex(of: ":") {
              let prefix = String(key[..<colon])
              if (prefixDepth[prefix] ?? 0) <= 0 {
                faults.append("unbound XML namespace prefix '\(prefix)' on attribute '\(key)'")
              }
            }
          }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: any Error) {
          faults.append(
            "XML parse error at line \(parser.lineNumber), column \(parser.columnNumber): \(parseError.localizedDescription)")
        }

        func parser(_ parser: XMLParser, validationErrorOccurred validationError: any Error) {
          faults.append(
            "XML validation error at line \(parser.lineNumber), column \(parser.columnNumber): \(validationError.localizedDescription)")
        }
      }

      let parser = XMLParser(data: Data(xml.utf8))
      parser.shouldProcessNamespaces = true
      parser.shouldReportNamespacePrefixes = true
      parser.shouldResolveExternalEntities = false
      let delegate = Validator()
      parser.delegate = delegate
      let ok = parser.parse()
      if !ok && delegate.faults.isEmpty {
        delegate.faults.append(parser.parserError?.localizedDescription ?? "translation XML is not well-formed")
      }
      if delegate.faults.isEmpty && !delegate.sawRoot {
        delegate.faults.append("translation XML has no root element")
      }
      return delegate.faults
    }

    // MARK: - The structural check

    /// The body's elements as tags, in order, without their text; each
    /// correspondence-bearing TEI element's `@corresp` left out while foreign
    /// and MathML subtrees are compared verbatim.
    public static func skeleton(of teiXml: String) -> [String] {
      let body = TEIParallel(source: teiXml).tokens
      return body.compactMap { token in
        switch token.kind {
        case .text, .cdata: return nil
        default:
          return token.ordinal > 0 ? TEIMarkup.strippingAttribute("corresp", from: token.raw) : token.raw
        }
      }
    }

    /// Whether `translation` is a parallel text of `source`: well-formed
    /// namespace-valid XML, the same skeleton, and every element of its body
    /// pointing at a distinct element of the source's, each of them once.
    public static func check(translation: String, of source: String) -> [String] {
      var out = validateWellFormedXML(translation)
      let from = skeleton(of: source)
      let to = skeleton(of: translation)
      if !from.elementsEqual(to, by: XMLFormatter.bytesEqual) {
        let at = (0..<min(from.count, to.count)).first { !XMLFormatter.bytesEqual(from[$0], to[$0]) } ?? min(from.count, to.count)
        out.append(
          "the skeletons part at tag \(at + 1): \(at < from.count ? from[at] : "the end") against "
            + (at < to.count ? to[at] : "the end"))
      }
      let parallel = TEIParallel(source: source)
      let expected = parallel.tokens.indices.compactMap { parallel.pointers[$0] }
      let pointers = TEIParallel(source: translation).tokens.filter { $0.ordinal > 0 }
        .map { XMLFormatter.attribute("corresp", in: $0.raw) }
      if pointers.contains(where: \.isEmpty) { out.append("an element points at nothing") }
      if Set(pointers.map { Array($0.utf8) }).count != pointers.count {
        out.append("two elements point at one source element")
      }
      if !pointers.elementsEqual(expected, by: XMLFormatter.bytesEqual) { out.append("the elements do not point at the source's, one to one, in order") }
      return out
    }
  }
#endif
