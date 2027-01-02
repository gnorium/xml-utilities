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

    static let teiNamespace = "http://www.tei-c.org/ns/1.0"
    static let mathMLNamespace = "http://www.w3.org/1998/Math/MathML"
    static let maxNestingDepth = 512
    static let emptyElements: Set<String> = ["pb", "cb", "lb", "milestone", "graphic"]

    /// Byte-exact XML namespace binding (`prefix == ""` for the default namespace).
    struct NamespaceBinding: Sendable, Equatable {
      let prefix: String
      let uri: String

      static func == (lhs: NamespaceBinding, rhs: NamespaceBinding) -> Bool {
        XMLFormatter.bytesEqual(lhs.prefix, rhs.prefix) && XMLFormatter.bytesEqual(lhs.uri, rhs.uri)
      }
    }

    /// Pre-resolved branch selection and alternative reading for a TEI `<choice>`
    /// that crosses a page boundary.
    struct ChoiceResolution: Sendable, Equatable {
      /// 0-based index among direct TEI child elements of `<choice>` selected as
      /// the surface reading, or `nil` when `<choice>` has no TEI child elements.
      let selectedChildIndex: Int?
      /// The resolved alternative reading (`reg`/`corr`/`expan` or competing `<unclear>`s).
      let alternative: String
    }

    /// Structural span of a single top-level matched XML element, including
    /// its opening tag, inner content (nil if self-closing), closing tag (nil
    /// if self-closing), and the in-scope namespace bindings surrounding it.
    struct ElementSpan: Sendable, Equatable {
      let full: Range<String.Index>
      let openTag: Range<String.Index>
      let content: Range<String.Index>?
      let closeTag: Range<String.Index>?
      let outerBindings: [String: String]
      let exactOuterBindings: [NamespaceBinding]

      init(
        full: Range<String.Index>, openTag: Range<String.Index>, content: Range<String.Index>?,
        closeTag: Range<String.Index>?, outerBindings: [String: String],
        exactOuterBindings: [NamespaceBinding]? = nil
      ) {
        self.full = full
        self.openTag = openTag
        self.content = content
        self.closeTag = closeTag
        self.outerBindings = outerBindings
        self.exactOuterBindings =
          exactOuterBindings
          ?? outerBindings.map { NamespaceBinding(prefix: $0.key, uri: $0.value) }.sorted {
            if !XMLFormatter.bytesEqual($0.prefix, $1.prefix) {
              return $0.prefix.utf8.lexicographicallyPrecedes($1.prefix.utf8)
            }
            return $0.uri.utf8.lexicographicallyPrecedes($1.uri.utf8)
          }
      }
    }

    /// An open ancestor element inherited from outside a page slice, carrying
    /// XML context (`xml:lang`, `xml:space`, namespace bindings, `<note type>` /
    /// `<fw type>` / `<table type>`, `<note place>`, cross-page `<choice>`
    /// resolution, and rendering-relevant attributes) without altering the
    /// slice's editable markup offsets.
    struct Ancestor: Sendable, Equatable {
      let name: String
      let rawName: String
      let namespaceURI: String?
      let isTEI: Bool
      let bindings: [String: String]
      let exactBindings: [NamespaceBinding]
      let language: String?
      let space: String?
      let type: String?
      let place: String?
      let attributes: [String: String]
      let choiceResolution: ChoiceResolution?
      let choiceChildOffset: Int

      init(
        name: String, rawName: String? = nil, namespaceURI: String? = nil, isTEI: Bool = true,
        bindings: [String: String] = [:], exactBindings: [NamespaceBinding]? = nil,
        language: String? = nil, space: String? = nil, type: String? = nil,
        place: String? = nil, attributes: [String: String] = [:],
        choiceResolution: ChoiceResolution? = nil, choiceChildOffset: Int = 0
      ) {
        self.name = name
        self.rawName = rawName ?? name
        self.namespaceURI = namespaceURI
        self.isTEI = isTEI
        self.bindings = bindings
        self.exactBindings =
          exactBindings
          ?? bindings.map { NamespaceBinding(prefix: $0.key, uri: $0.value) }
        self.language = language
        self.space = space
        self.type = type
        self.place = place
        self.attributes = attributes
        self.choiceResolution = choiceResolution
        self.choiceChildOffset = choiceChildOffset
      }
    }

    /// Tracks XML namespace bindings and inherited XML context (`xml:lang`,
    /// `xml:space`, and rendering-relevant attributes) across a linear tag scan.
    struct NamespaceStack: Sendable {
      /// Rendering-relevant TEI attributes preserved on inherited open ancestor
      /// frames in deterministic order.
      static let preservedAttributeNames: [String] = [
        "rend", "rendition", "style", "corresp", "part", "facs", "ref", "subtype",
        "role", "rows", "cols",
      ]

      static func preservedAttributes(from attrs: [String: String]?, isTEI: Bool) -> [String: String] {
        guard isTEI, let attrs, !attrs.isEmpty else { return [:] }
        var out: [String: String] = [:]
        for key in preservedAttributeNames {
          if let value = attrs[key] {
            out[key] = value
          }
        }
        return out
      }

      struct Frame: Sendable {
        struct PreviousBinding: Sendable {
          let keyBytes: [UInt8]
          let previous: NamespaceBinding?
        }

        let rawName: String
        let localName: String
        let prefix: String?
        let bindings: [String: String]
        let exactBindings: [NamespaceBinding]
        let namespaceURI: String?
        let isTEI: Bool
        let language: String?
        let space: String?
        let type: String?
        let place: String?
        let attributes: [String: String]
        let choiceResolution: ChoiceResolution?
        let choiceChildOffset: Int
        fileprivate var previousBindings: [PreviousBinding]

        init(
          rawName: String, localName: String, prefix: String?, bindings: [String: String],
          exactBindings: [NamespaceBinding]? = nil,
          namespaceURI: String?, isTEI: Bool, language: String?, space: String?, type: String?, place: String? = nil,
          attributes: [String: String] = [:], choiceResolution: ChoiceResolution? = nil,
          choiceChildOffset: Int = 0
        ) {
          self.rawName = rawName
          self.localName = localName
          self.prefix = prefix
          self.bindings = bindings
          self.exactBindings =
            exactBindings
            ?? bindings.map { NamespaceBinding(prefix: $0.key, uri: $0.value) }
          self.namespaceURI = namespaceURI
          self.isTEI = isTEI
          self.language = language
          self.space = space
          self.type = type
          self.place = place
          self.attributes = attributes
          self.choiceResolution = choiceResolution
          self.choiceChildOffset = choiceChildOffset
          self.previousBindings = []
        }
      }

      private var activeByBytes: [[UInt8]: NamespaceBinding]
      private(set) var frames: [Frame] = []

      init(
        initialBindings: [String: String] = [:],
        exactBindings: [NamespaceBinding] = [],
        ancestors: [Ancestor] = []
      ) {
        var initial: [[UInt8]: NamespaceBinding] = [:]
        if !exactBindings.isEmpty {
          initial.reserveCapacity(exactBindings.count)
          for binding in exactBindings {
            initial[Array(binding.prefix.utf8)] = binding
          }
        } else if !initialBindings.isEmpty {
          initial.reserveCapacity(initialBindings.count)
          for (prefix, uri) in initialBindings {
            initial[Array(prefix.utf8)] = NamespaceBinding(prefix: prefix, uri: uri)
          }
        }
        self.activeByBytes = initial
        for ancestor in ancestors {
          let prefix = ancestor.rawName.firstIndex(of: ":").map { String(ancestor.rawName[..<$0]) }
          pushFrame(Frame(
            rawName: ancestor.rawName, localName: ancestor.name, prefix: prefix,
            bindings: ancestor.bindings, exactBindings: ancestor.exactBindings,
            namespaceURI: ancestor.namespaceURI, isTEI: ancestor.isTEI,
            language: ancestor.language, space: ancestor.space, type: ancestor.type, place: ancestor.place,
            attributes: ancestor.attributes, choiceResolution: ancestor.choiceResolution,
            choiceChildOffset: ancestor.choiceChildOffset))
        }
      }

      /// Resolve each tag in its own scope, unwinding the scope only after a close.
      mutating func consume(_ info: TagInfo, token: Substring) -> Bool {
        if info.isClosing {
          let tei = isTEI(prefix: info.prefix)
          pop(rawName: info.rawName, localName: info.name)
          return tei
        }
        let hasXML = Self.hasXMLAttribute(in: token)
        let exactOwn = hasXML ? Self.exactNamespaceBindings(in: token) : []
        let attrs = hasXML ? TEIMarkup.attributes(in: token) : nil
        let tei = isTEI(prefix: info.prefix, ownBindingList: exactOwn)
        if !info.isSelfClosing && !(tei && TEIMarkup.emptyElements.contains(info.name)) {
          push(rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token, parsedAttributes: attrs)
        }
        return tei
      }

      func resolve(prefix: String?, ownBindingList: [NamespaceBinding]) -> String? {
        let key = prefix ?? ""
        if !ownBindingList.isEmpty {
          for binding in ownBindingList.reversed() where XMLFormatter.bytesEqual(binding.prefix, key) {
            return binding.uri
          }
        }
        return activeByBytes[Array(key.utf8)]?.uri
      }

      func resolve(prefix: String?, ownBindings: [String: String] = [:]) -> String? {
        let key = prefix ?? ""
        if !ownBindings.isEmpty {
          for (k, v) in ownBindings where XMLFormatter.bytesEqual(k, key) {
            return v
          }
        }
        return activeByBytes[Array(key.utf8)]?.uri
      }

      func isTEI(prefix: String?, ownBindingList: [NamespaceBinding]) -> Bool {
        if let bound = resolve(prefix: prefix, ownBindingList: ownBindingList) {
          return XMLFormatter.bytesEqual(bound, TEIMarkup.teiNamespace)
        }
        guard let prefix else { return true }
        return XMLFormatter.bytesEqual(prefix, "tei")
      }

      func isTEI(prefix: String?, ownBindings: [String: String] = [:]) -> Bool {
        if let bound = resolve(prefix: prefix, ownBindings: ownBindings) {
          return XMLFormatter.bytesEqual(bound, TEIMarkup.teiNamespace)
        }
        guard let prefix else { return true }
        return XMLFormatter.bytesEqual(prefix, "tei")
      }

      var exactActiveBindings: [NamespaceBinding] {
        activeByBytes.values.sorted { lhs, rhs in
          if !XMLFormatter.bytesEqual(lhs.prefix, rhs.prefix) {
            return lhs.prefix.utf8.lexicographicallyPrecedes(rhs.prefix.utf8)
          }
          return lhs.uri.utf8.lexicographicallyPrecedes(rhs.uri.utf8)
        }
      }

      var activeBindings: [String: String] {
        var out: [String: String] = [:]
        out.reserveCapacity(activeByBytes.count)
        for binding in exactActiveBindings {
          out[binding.prefix] = binding.uri
        }
        return out
      }

      /// Active non-empty namespace prefix bindings inherited from enclosing
      /// elements, sorted deterministically by prefix UTF-8 bytes and excluding
      /// the built-in `"xml"` prefix.
      func activePrefixBindings() -> [(prefix: String, uri: String)] {
        exactActiveBindings.compactMap { binding -> (prefix: String, uri: String)? in
          guard !binding.prefix.isEmpty, !XMLFormatter.bytesEqual(binding.prefix, "xml"), !binding.uri.isEmpty else {
            return nil
          }
          return (prefix: binding.prefix, uri: binding.uri)
        }
      }

      static func exactNamespaceBindings(in tag: Substring) -> [NamespaceBinding] {
        var bindings: [NamespaceBinding] = []
        for (key, value) in TEIMarkup.attributeList(in: tag) {
          if XMLFormatter.bytesEqual(key, "xmlns") {
            bindings.append(NamespaceBinding(prefix: "", uri: value))
          } else if key.utf8.starts(with: "xmlns:".utf8) {
            let p = String(decoding: key.utf8.dropFirst(6), as: UTF8.self)
            if !p.isEmpty { bindings.append(NamespaceBinding(prefix: p, uri: value)) }
          }
        }
        return bindings
      }

      static func namespaceBindings(in attrs: [String: String]) -> [String: String] {
        var bindings: [String: String] = [:]
        for (key, value) in attrs {
          if XMLFormatter.bytesEqual(key, "xmlns") {
            bindings[""] = value
          } else if key.utf8.starts(with: "xmlns:".utf8) {
            let p = String(decoding: key.utf8.dropFirst(6), as: UTF8.self)
            if !p.isEmpty { bindings[p] = value }
          }
        }
        return bindings
      }

      /// Fast UTF-8 precheck so tags without `xmlns` or `xml:` skip full
      /// attribute parsing during document-wide scans.
      static func hasXMLAttribute(in token: Substring) -> Bool {
        let utf8 = token.utf8
        var i = utf8.startIndex
        let end = utf8.endIndex
        while i < end {
          if utf8[i] == 0x78 {  // 'x'
            let n1 = utf8.index(after: i)
            if n1 < end && utf8[n1] == 0x6D {  // 'm'
              let n2 = utf8.index(after: n1)
              if n2 < end && utf8[n2] == 0x6C {  // 'l'
                return true
              }
            }
          }
          utf8.formIndex(after: &i)
        }
        return false
      }

      mutating func pushFrame(_ frame: Frame) {
        var stored = frame
        if !stored.exactBindings.isEmpty {
          var undo: [Frame.PreviousBinding] = []
          undo.reserveCapacity(stored.exactBindings.count)
          for binding in stored.exactBindings {
            let keyBytes = Array(binding.prefix.utf8)
            undo.append(Frame.PreviousBinding(keyBytes: keyBytes, previous: activeByBytes[keyBytes]))
            activeByBytes[keyBytes] = binding
          }
          stored.previousBindings = undo
        } else {
          stored.previousBindings = []
        }
        frames.append(stored)
      }

      mutating func truncate(to count: Int) {
        let target = max(0, count)
        guard target < frames.count else { return }
        for index in stride(from: frames.count - 1, through: target, by: -1) {
          let undo = frames[index].previousBindings
          for entry in undo.reversed() {
            activeByBytes[entry.keyBytes] = entry.previous
          }
        }
        frames.removeSubrange(target...)
      }

      mutating func push(
        rawName: String, localName: String, prefix: String?, token: Substring,
        parsedAttributes: [String: String]? = nil
      ) {
        let attrs: [String: String]?
        if let parsedAttributes {
          attrs = parsedAttributes
        } else if token.utf8.contains(0x3D) {
          attrs = TEIMarkup.attributes(in: token)
        } else {
          attrs = nil
        }
        let exactBindings: [NamespaceBinding]
        if !token.isEmpty && Self.hasXMLAttribute(in: token) {
          exactBindings = Self.exactNamespaceBindings(in: token)
        } else if let attrs {
          exactBindings = Self.namespaceBindings(in: attrs).map { NamespaceBinding(prefix: $0.key, uri: $0.value) }
        } else {
          exactBindings = []
        }
        var dictBindings: [String: String] = [:]
        for b in exactBindings { dictBindings[b.prefix] = b.uri }
        let uri = resolve(prefix: prefix, ownBindingList: exactBindings)
        let tei = isTEI(prefix: prefix, ownBindingList: exactBindings)
        pushFrame(
          Frame(
            rawName: rawName, localName: localName, prefix: prefix, bindings: dictBindings,
            exactBindings: exactBindings,
            namespaceURI: uri, isTEI: tei,
            language: attrs?["xml:lang"], space: attrs?["xml:space"],
            type: tei && (localName == "note" || localName == "fw" || localName == "table") ? attrs?["type"] : nil,
            place: tei && localName == "note" ? attrs?["place"] : nil,
            attributes: Self.preservedAttributes(from: attrs, isTEI: tei)))
      }

      mutating func pop(rawName: String, localName: String) {
        if let idx = frames.lastIndex(where: { XMLFormatter.bytesEqual($0.rawName, rawName) }) {
          truncate(to: idx)
        }
      }

      var ancestors: [Ancestor] {
        frames.map {
          Ancestor(
            name: $0.localName, rawName: $0.rawName, namespaceURI: $0.namespaceURI, isTEI: $0.isTEI,
            bindings: $0.bindings, exactBindings: $0.exactBindings,
            language: $0.language, space: $0.space, type: $0.type, place: $0.place,
            attributes: $0.attributes, choiceResolution: $0.choiceResolution,
            choiceChildOffset: $0.choiceChildOffset)
        }
      }

      var isPreservingSpace: Bool {
        for frame in frames.reversed() {
          if let space = frame.space {
            if space == "preserve" { return true }
            if space == "default" { return false }
          }
        }
        return false
      }
    }

    static func isChoiceBranch(_ element: Element) -> Bool {
      element.isTEI && !emptyElements.contains(element.name)
    }

    /// Resolves a TEI `<choice>`'s selected surface branch index (among its direct
    /// TEI branch child elements) and its alternative reading text.
    static func resolveChoice(_ element: Element) -> ChoiceResolution {
      let teiChildren = element.elements.filter(isChoiceBranch)
      guard !teiChildren.isEmpty else {
        return ChoiceResolution(selectedChildIndex: nil, alternative: "")
      }
      let priority = ["orig", "sic", "abbr"]
      let selectedIndex =
        priority.lazy.compactMap { name in teiChildren.firstIndex { $0.name == name } }.first ?? 0
      let surface = teiChildren[selectedIndex]
      let counterpart = ["orig": "reg", "sic": "corr", "abbr": "expan"]
      let beside = counterpart[surface.name].flatMap { altName in
        teiChildren.first { $0.name == altName }
      }
      let alternative: String
      if let beside {
        alternative = beside.textContent
      } else if surface.name == "unclear" {
        let others = teiChildren.enumerated().compactMap { idx, child -> String? in
          guard idx != selectedIndex, child.name == "unclear" else { return nil }
          let text = child.textContent
          return text.isEmpty ? nil : text
        }
        alternative = others.joined(separator: " / ")
      } else {
        alternative = ""
      }
      return ChoiceResolution(selectedChildIndex: selectedIndex, alternative: alternative)
    }

    final class Element {
      let name: String
      let rawName: String
      let namespaceURI: String?
      let isTEI: Bool
      let attributes: [String: String]
      /// True for synthetic ancestor wrappers seeded from outside a page slice.
      let isSynthetic: Bool
      /// True when a closing tag inside the fragment explicitly closed this element.
      var closedInFragment = false
      /// True when parsing aborted because element nesting exceeded `maxNestingDepth`.
      var exceededNestingLimit = false
      /// Pre-resolved branch selection for a `<choice>` crossing a page boundary.
      var choiceResolution: ChoiceResolution?
      /// Number of direct TEI child elements of this `<choice>` opened on prior pages.
      var choiceChildOffset = 0
      var children: [Node] = []
      /// Where each text child starts in the page's projection
      /// (`TEIProjection`), by its index among the children, and whether the
      /// projection counts it; filled only when a reading is highlighted.
      var projected: [Int: TEIProjection.Position] = [:]
      /// Where the element starts in the projection, likewise.
      var projectedStart: Int?
      /// Counted characters synthesized by the projection, such as a gap.
      var projectedSynthetic: Range<Int>?
      /// A MathML token can print multiple words, each with its own scalar range.
      var projectedSymbols: [Range<Int>] = []

      var isMathML: Bool {
        namespaceURI == TEIMarkup.mathMLNamespace || isTEI
      }

      init(
        name: String, rawName: String? = nil, namespaceURI: String? = nil, isTEI: Bool = true,
        attributes: [String: String] = [:], isSynthetic: Bool = false
      ) {
        self.name = name
        self.rawName = rawName ?? name
        self.namespaceURI = namespaceURI
        self.isTEI = isTEI
        self.attributes = attributes
        self.isSynthetic = isSynthetic
      }

      func attribute(_ name: String) -> String { attributes[name] ?? "" }

      var textContent: String {
        guard !exceededNestingLimit else { return "" }
        var out = ""
        var stack: [(node: Node, depth: Int)] = []
        stack.reserveCapacity(children.count)
        for child in children.reversed() {
          stack.append((child, 1))
        }
        while let (node, depth) = stack.popLast() {
          switch node {
          case .text(let text):
            out += text
          case .element(let child):
            guard !child.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else { continue }
            for grand in child.children.reversed() {
              stack.append((grand, depth + 1))
            }
          }
        }
        return out
      }

      var zonePointers: [String] {
        attribute("facs").split(whereSeparator: \.isWhitespace).compactMap {
          $0.hasPrefix("#") && $0.count > 1 ? String($0.dropFirst()) : nil
        }
      }

      func resolvedChoice() -> (selected: Element?, alternative: String, hasSelectedBranch: Bool) {
        let teiChildren = elements.filter(TEIMarkup.isChoiceBranch)
        if let res = choiceResolution {
          guard let target = res.selectedChildIndex else {
            return (nil, res.alternative, false)
          }
          let localIndex = target - choiceChildOffset
          let selected = teiChildren.indices.contains(localIndex) ? teiChildren[localIndex] : nil
          return (selected, res.alternative, true)
        }
        let res = TEIMarkup.resolveChoice(self)
        guard let target = res.selectedChildIndex else {
          return (nil, res.alternative, false)
        }
        let selected = teiChildren.indices.contains(target) ? teiChildren[target] : nil
        return (selected, res.alternative, true)
      }

      var choiceReading: Element? {
        resolvedChoice().selected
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

    private static func hasUTF8Prefix(_ utf8: Substring.UTF8View, _ prefix: [UInt8]) -> Bool {
      var cur = utf8.startIndex
      let end = utf8.endIndex
      for expected in prefix {
        guard cur < end, utf8[cur] == expected else { return false }
        utf8.formIndex(after: &cur)
      }
      return true
    }

    private static func hasUTF8Suffix(_ utf8: Substring.UTF8View, _ suffix: [UInt8]) -> Bool {
      var cur = utf8.endIndex
      let start = utf8.startIndex
      for expected in suffix.reversed() {
        guard cur > start else { return false }
        utf8.formIndex(before: &cur)
        guard utf8[cur] == expected else { return false }
      }
      return true
    }

    private static func hasAtLeastUTF8Bytes(_ utf8: Substring.UTF8View, _ minimum: Int) -> Bool {
      var cur = utf8.startIndex
      let end = utf8.endIndex
      for _ in 0..<minimum {
        guard cur < end else { return false }
        utf8.formIndex(after: &cur)
      }
      return true
    }

    private static func isOpeningElementTag(_ utf8: Substring.UTF8View) -> Bool {
      guard let first = utf8.first, first == 0x3C else { return false }
      let next = utf8.index(after: utf8.startIndex)
      guard next < utf8.endIndex else { return false }
      let second = utf8[next]
      return second != 0x2F && second != 0x21 && second != 0x3F
    }

    /// Ranges of the unquoted attribute values of every attribute named `name`
    /// inside a single opening or self-closing XML tag (`<elem ...>`), scanned
    /// quote-aware so cross-quote characters and substrings inside unrelated
    /// attributes never interfere.
    static func attributeValueRanges(named name: String, in tag: String) -> [Range<String.Index>] {
      let utf8 = tag[...].utf8
      guard isOpeningElementTag(utf8) else {
        return []
      }
      var i = utf8.index(after: utf8.startIndex)
      let end = utf8.endIndex
      // Skip element name
      while i < end && !isXMLSpace(utf8[i]) && utf8[i] != 0x2F && utf8[i] != 0x3E {
        utf8.formIndex(after: &i)
      }
      var ranges: [Range<String.Index>] = []
      let targetBytes = Array(name.utf8)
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
        if utf8[keyStart..<keyEnd].elementsEqual(targetBytes) {
          ranges.append(valueStart..<valueEnd)
        }
      }
      return ranges
    }

    static func isXMLSpace(_ byte: UInt8) -> Bool {
      byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    private static func isAttributeKeyStop(_ byte: UInt8) -> Bool {
      isXMLSpace(byte) || byte == 0x3D || byte == 0x3C || byte == 0x3E || byte == 0x2F
    }

    static func attributeList(in tag: Substring) -> [(name: String, value: String)] {
      let utf8 = tag.utf8
      var i = utf8.startIndex
      let end = utf8.endIndex
      var values: [(name: String, value: String)] = []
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
        let key = String(decoding: utf8[keyStart..<keyEnd], as: UTF8.self)
        let val = XMLFormatter.decodingAttributeValue(
          String(decoding: utf8[valueStart..<valueEnd], as: UTF8.self))
        values.append((key, val))
      }
      return values
    }

    static func attributes(in tag: Substring) -> [String: String] {
      let list = attributeList(in: tag)
      var values: [String: String] = [:]
      values.reserveCapacity(list.count)
      for (key, value) in list {
        values[key] = value
      }
      return values
    }

    /// Quote-aware scan for the closing `>` of an XML tag starting at `start`
    /// (pointing at `<`), skipping `>` inside single- or double-quoted attribute values.
    static func tagCloseIndex<S: StringProtocol>(in text: S, from start: String.Index) -> String.Index? {
      let utf8 = text.utf8
      let end = text.endIndex
      guard start < end else { return nil }
      var cursor = utf8.index(after: start)
      while cursor < end {
        let byte = utf8[cursor]
        if byte == 0x3E { return cursor }  // '>'
        if byte == 0x22 || byte == 0x27 {
          let quote = byte
          utf8.formIndex(after: &cursor)
          while cursor < end && utf8[cursor] != quote { utf8.formIndex(after: &cursor) }
          guard cursor < end else { return nil }
        }
        utf8.formIndex(after: &cursor)
      }
      return nil
    }

    /// Strips any attribute named `name` from a single opening or self-closing XML tag,
    /// scanning quote-aware on UTF-8 bytes so matching text inside another attribute's
    /// value is untouched and surrounding/closing whitespace is preserved.
    static func strippingAttribute(_ name: String, from tag: String) -> String {
      let utf8 = tag[...].utf8
      guard isOpeningElementTag(utf8) else {
        return tag
      }
      let targetBytes = Array(name.utf8)
      let end = utf8.endIndex
      var cursor = utf8.index(after: utf8.startIndex)
      while cursor < end && !isXMLSpace(utf8[cursor]) && utf8[cursor] != 0x2F && utf8[cursor] != 0x3E {
        utf8.formIndex(after: &cursor)
      }
      var result: [UInt8] = []
      result.reserveCapacity(utf8.count)
      result.append(contentsOf: utf8[utf8.startIndex..<cursor])
      while cursor < end {
        let wsStart = cursor
        while cursor < end && isXMLSpace(utf8[cursor]) { utf8.formIndex(after: &cursor) }
        if cursor >= end || utf8[cursor] == 0x2F || utf8[cursor] == 0x3E {
          result.append(contentsOf: utf8[wsStart..<end])
          break
        }
        let attrStart = cursor
        while cursor < end && !isXMLSpace(utf8[cursor]) && utf8[cursor] != 0x3D
          && utf8[cursor] != 0x2F && utf8[cursor] != 0x3E
        {
          utf8.formIndex(after: &cursor)
        }
        let attrEnd = cursor
        let afterName = cursor
        while cursor < end && isXMLSpace(utf8[cursor]) { utf8.formIndex(after: &cursor) }
        if cursor < end && utf8[cursor] == 0x3D {  // '='
          utf8.formIndex(after: &cursor)
          while cursor < end && isXMLSpace(utf8[cursor]) { utf8.formIndex(after: &cursor) }
          if cursor < end && (utf8[cursor] == 0x22 || utf8[cursor] == 0x27) {
            let quote = utf8[cursor]
            utf8.formIndex(after: &cursor)
            while cursor < end && utf8[cursor] != quote { utf8.formIndex(after: &cursor) }
            if cursor < end { utf8.formIndex(after: &cursor) }
          } else {
            while cursor < end && !isXMLSpace(utf8[cursor]) && utf8[cursor] != 0x2F && utf8[cursor] != 0x3E {
              utf8.formIndex(after: &cursor)
            }
          }
        } else {
          cursor = afterName
        }
        if !utf8[attrStart..<attrEnd].elementsEqual(targetBytes) {
          result.append(contentsOf: utf8[wsStart..<cursor])
        }
      }
      return String(decoding: result, as: UTF8.self)
    }

    enum DoctypeScan {
      case notDoctype
      case closed(String.Index)
      case unclosed
    }

    /// Advances past a `<!DOCTYPE ...>` declaration (including optional `[ ... ]` internal subset),
    /// distinguishing non-DOCTYPE starts from an unclosed DOCTYPE so malformed repeated
    /// `<!DOCTYPE [` never triggers O(n^2) rescanning.
    static func scanDoctype(in utf8: Substring.UTF8View, from start: String.Index) -> DoctypeScan {
      let end = utf8.endIndex
      let prefix: [UInt8] = [0x3C, 0x21, 0x44, 0x4F, 0x43, 0x54, 0x59, 0x50, 0x45]  // <!DOCTYPE
      var p = start
      for expected in prefix {
        guard p < end else { return .notDoctype }
        let b = utf8[p]
        let upper = (b >= 0x61 && b <= 0x7A) ? (b - 0x20) : b
        guard upper == expected else { return .notDoctype }
        utf8.formIndex(after: &p)
      }
      guard p < end, isXMLSpace(utf8[p]) || utf8[p] == 0x5B || utf8[p] == 0x3E else { return .notDoctype }
      var bracketDepth = 0
      while p < end {
        let b = utf8[p]
        if b == 0x22 || b == 0x27 {
          let quote = b
          utf8.formIndex(after: &p)
          while p < end && utf8[p] != quote { utf8.formIndex(after: &p) }
          guard p < end else { return .unclosed }
          utf8.formIndex(after: &p)
          continue
        }
        if bracketDepth > 0 && b == 0x3C {
          var c = p
          let commentOpen: [UInt8] = [0x3C, 0x21, 0x2D, 0x2D]
          var isComment = true
          for expected in commentOpen {
            if c >= end || utf8[c] != expected { isComment = false; break }
            utf8.formIndex(after: &c)
          }
          if isComment {
            while c < end {
              if utf8[c] == 0x2D {
                let n1 = utf8.index(after: c)
                if n1 < end && utf8[n1] == 0x2D {
                  let n2 = utf8.index(after: n1)
                  if n2 < end && utf8[n2] == 0x3E {
                    c = utf8.index(after: n2)
                    break
                  }
                }
              }
              utf8.formIndex(after: &c)
            }
            p = c
            continue
          }
        }
        if b == 0x5B { bracketDepth += 1 }
        else if b == 0x5D && bracketDepth > 0 { bracketDepth -= 1 }
        else if b == 0x3E && bracketDepth == 0 { return .closed(utf8.index(after: p)) }
        utf8.formIndex(after: &p)
      }
      return .unclosed
    }

    /// Scans a `<!DOCTYPE ...>` declaration starting at `start` in `text`.
    static func scanDoctype(in text: String, from start: String.Index) -> DoctypeScan {
      scanDoctype(in: text[...].utf8, from: start)
    }

    /// Returns the index immediately after a `<!DOCTYPE ...>` declaration
    /// starting at `start`, or `nil` if `start` is not a closed DOCTYPE.
    static func doctypeCloseIndex(in text: String, from start: String.Index) -> String.Index? {
      if case .closed(let after) = scanDoctype(in: text[...].utf8, from: start) {
        return after
      }
      return nil
    }

    /// Parses an XML tag token (skipping comments, CDATA, PIs, and declarations)
    /// into its local name, optional namespace prefix, raw qualified name,
    /// closing flag, and self-closing flag using UTF-8 byte checks.
    typealias TagInfo = (name: String, prefix: String?, rawName: String, isClosing: Bool, isSelfClosing: Bool)

    static func tagInfo(of token: Substring) -> TagInfo? {
      let utf8 = token.utf8
      guard hasAtLeastUTF8Bytes(utf8, 3),
        hasUTF8Prefix(utf8, [0x3C]),
        hasUTF8Suffix(utf8, [0x3E]),
        !hasUTF8Prefix(utf8, [0x3C, 0x21]),  // <! (covers comments, CDATA, DOCTYPE)
        !hasUTF8Prefix(utf8, [0x3C, 0x3F])   // <?
      else { return nil }
      let isClosing = hasUTF8Prefix(utf8, [0x3C, 0x2F])
      let start = utf8.index(utf8.startIndex, offsetBy: isClosing ? 2 : 1)
      let end = utf8.endIndex
      var nameEnd = start
      while nameEnd < end && !isXMLSpace(utf8[nameEnd]) && utf8[nameEnd] != 0x2F && utf8[nameEnd] != 0x3E {
        utf8.formIndex(after: &nameEnd)
      }
      guard start < nameEnd else { return nil }
      let rawNameBytes = utf8[start..<nameEnd]
      let prefix: String?
      let local: String
      if let colon = rawNameBytes.firstIndex(of: 0x3A) {
        let p = rawNameBytes[..<colon]
        let afterColon = utf8.index(after: colon)
        let l = rawNameBytes[afterColon...]
        guard !p.isEmpty, !l.isEmpty, !l.contains(0x3A) else { return nil }
        prefix = String(decoding: p, as: UTF8.self)
        local = String(decoding: l, as: UTF8.self)
      } else {
        prefix = nil
        local = String(decoding: rawNameBytes, as: UTF8.self)
      }
      let isSelfClosing = !isClosing && hasUTF8Suffix(utf8, [0x2F, 0x3E])
      return (local, prefix, String(decoding: rawNameBytes, as: UTF8.self), isClosing, isSelfClosing)
    }

    private static func isXMLCommentToken(_ slice: Substring) -> Bool {
      let utf8 = slice.utf8
      return hasAtLeastUTF8Bytes(utf8, 7)
        && hasUTF8Prefix(utf8, [0x3C, 0x21, 0x2D, 0x2D])
        && hasUTF8Suffix(utf8, [0x2D, 0x2D, 0x3E])
    }

    /// Consumes an atomic empty milestone opening tag at `tagRanges[index]`
    /// together with any interleaved XML whitespace and XML comments through
    /// its matching byte-exact qualified closing tag.
    static func completeEmptyMilestone(
      tagRanges: [Range<String.Index>],
      at index: Int,
      openInfo: TagInfo,
      in xml: Substring
    ) -> (marker: Range<String.Index>, nextIndex: Int) {
      let openRange = tagRanges[index]
      guard !openInfo.isSelfClosing else { return (openRange, index + 1) }
      var prevEnd = openRange.upperBound
      var cursor = index + 1
      while cursor < tagRanges.count {
        let nextRange = tagRanges[cursor]
        guard xml[prevEnd..<nextRange.lowerBound].utf8.allSatisfy(isXMLSpace) else { break }
        let nextToken = xml[nextRange]
        if isXMLCommentToken(nextToken) {
          prevEnd = nextRange.upperBound
          cursor += 1
          continue
        }
        if let closeInfo = tagInfo(of: nextToken),
          closeInfo.isClosing, XMLFormatter.bytesEqual(closeInfo.rawName, openInfo.rawName)
        {
          return (openRange.lowerBound..<nextRange.upperBound, cursor + 1)
        }
        break
      }
      return (openRange, index + 1)
    }

    /// Scans directly from `openEnd` (immediately after an opening milestone tag's
    /// `>`) across XML whitespace and XML comments to find the matching byte-exact
    /// qualified closing tag `</rawName>`. Returns `openEnd` if none matches.
    static func emptyMilestoneEnd(
      after openEnd: String.Index,
      rawName: String,
      in xml: Substring
    ) -> String.Index {
      let utf8 = xml.utf8
      let end = utf8.endIndex
      let commentOpen: [UInt8] = [0x3C, 0x21, 0x2D, 0x2D]
      let commentClose: [UInt8] = [0x2D, 0x2D, 0x3E]
      var cursor = openEnd
      while cursor < end {
        while cursor < end && isXMLSpace(utf8[cursor]) {
          utf8.formIndex(after: &cursor)
        }
        guard cursor < end, utf8[cursor] == 0x3C else { return openEnd }
        if hasUTF8Prefix(xml[cursor..<end].utf8, commentOpen) {
          var scan = utf8.index(cursor, offsetBy: 4)
          var closed = false
          while scan < end {
            if utf8[scan] == 0x2D && hasUTF8Prefix(xml[scan..<end].utf8, commentClose) {
              cursor = utf8.index(scan, offsetBy: 3)
              closed = true
              break
            }
            utf8.formIndex(after: &scan)
          }
          if !closed { return openEnd }
          continue
        }
        guard let closeGT = tagCloseIndex(in: xml, from: cursor) else { return openEnd }
        let afterClose = utf8.index(after: closeGT)
        if let closeInfo = tagInfo(of: xml[cursor..<afterClose]),
          closeInfo.isClosing, XMLFormatter.bytesEqual(closeInfo.rawName, rawName)
        {
          return afterClose
        }
        return openEnd
      }
      return openEnd
    }

    /// Returns the inner content range of the first element whose local name matches
    /// `targetName`, ignoring comments, CDATA, PIs, and declarations.
    /// When `teiOnly` is true, requires the element to resolve to the TEI namespace.
    /// Returns an empty range for a self-closing element, or `nil` if no matching
    /// element exists.
    static func elementContentRange(
      named targetName: String, in markup: String, caseInsensitive: Bool = false, teiOnly: Bool = false
    ) -> (range: Range<String.Index>, isSelfClosing: Bool)? {
      guard let found = elementContentWithContext(
        named: targetName, in: markup, caseInsensitive: caseInsensitive, teiOnly: teiOnly)
      else { return nil }
      return (found.range, found.isSelfClosing)
    }

    /// Same as `elementContentRange`, also returning the in-scope namespace
    /// stack immediately inside the matched element's opening tag.
    static func elementContentWithContext(
      named targetName: String, in markup: String, caseInsensitive: Bool = false, teiOnly: Bool = false
    ) -> (range: Range<String.Index>, isSelfClosing: Bool, namespaces: NamespaceStack)? {
      let targetLower = caseInsensitive ? targetName.lowercased() : targetName
      func matches(_ name: String) -> Bool {
        caseInsensitive ? name.lowercased() == targetLower : XMLFormatter.bytesEqual(name, targetName)
      }
      var ns = NamespaceStack()
      var openEnd: String.Index?
      var openNamespaces: NamespaceStack?
      var depth = 0
      for range in tagRanges(in: markup) {
        let token = markup[range]
        guard let info = tagInfo(of: token) else { continue }
        if openEnd == nil {
          if info.isClosing {
            ns.pop(rawName: info.rawName, localName: info.name)
            continue
          }
          if ns.frames.count >= Self.maxNestingDepth { return nil }
          let hasXML = NamespaceStack.hasXMLAttribute(in: token)
          let exactOwn = hasXML ? NamespaceStack.exactNamespaceBindings(in: token) : []
          let parsedAttrs = hasXML ? attributes(in: token) : nil
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
          let nameMatches = matches(info.name) && (!teiOnly || isTEI)
          if nameMatches {
            if info.isSelfClosing {
              return (range.upperBound..<range.upperBound, true, ns)
            }
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
            openEnd = range.upperBound
            openNamespaces = ns
            depth = 1
            continue
          }
          if !info.isSelfClosing && !(isTEI && emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        } else {
          if info.isClosing {
            let isMatchingClose = matches(info.name) && (!teiOnly || ns.isTEI(prefix: info.prefix))
            ns.pop(rawName: info.rawName, localName: info.name)
            if isMatchingClose {
              depth -= 1
              if depth == 0, let start = openEnd, let ctx = openNamespaces {
                return (start..<range.lowerBound, false, ctx)
              }
            }
          } else {
            if ns.frames.count >= Self.maxNestingDepth { return nil }
            let hasXML = NamespaceStack.hasXMLAttribute(in: token)
            let exactOwn = hasXML ? NamespaceStack.exactNamespaceBindings(in: token) : []
            let parsedAttrs = hasXML ? attributes(in: token) : nil
            let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
            if !info.isSelfClosing && matches(info.name) && (!teiOnly || isTEI) {
              depth += 1
            }
            if !info.isSelfClosing && !(isTEI && emptyElements.contains(info.name)) {
              ns.push(
                rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
                parsedAttributes: parsedAttrs)
            }
          }
        }
      }
      if let start = openEnd, let ctx = openNamespaces {
        return (start..<markup.endIndex, false, ctx)
      }
      return nil
    }

    /// Returns the structural spans (`openTag`, `content`, `closeTag`, `full`,
    /// and outer namespace bindings) of every top-level matching element in
    /// `markup`, ignoring comments, CDATA, PIs, and declarations.
    static func elementSpans(
      named targetName: String, in markup: String, caseInsensitive: Bool = false, teiOnly: Bool = true,
      initialBindings: [String: String] = [:], exactInitialBindings: [NamespaceBinding] = []
    ) -> [ElementSpan] {
      let targetLower = caseInsensitive ? targetName.lowercased() : targetName
      func matches(_ name: String) -> Bool {
        caseInsensitive ? name.lowercased() == targetLower : XMLFormatter.bytesEqual(name, targetName)
      }
      var ns = NamespaceStack(initialBindings: initialBindings, exactBindings: exactInitialBindings)
      var result: [ElementSpan] = []
      var openTag: Range<String.Index>?
      var openOuterBindings: [String: String] = [:]
      var openExactOuterBindings: [NamespaceBinding] = []
      var depth = 0
      for range in tagRanges(in: markup) {
        let token = markup[range]
        guard let info = tagInfo(of: token) else { continue }
        if openTag == nil {
          if info.isClosing {
            ns.pop(rawName: info.rawName, localName: info.name)
            continue
          }
          if ns.frames.count >= Self.maxNestingDepth { return [] }
          let hasXML = NamespaceStack.hasXMLAttribute(in: token)
          let exactOwn = hasXML ? NamespaceStack.exactNamespaceBindings(in: token) : []
          let parsedAttrs = hasXML ? attributes(in: token) : nil
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
          if matches(info.name) && (!teiOnly || isTEI) {
            let outer = ns.activeBindings
            let exactOuter = ns.exactActiveBindings
            if info.isSelfClosing {
              result.append(
                ElementSpan(
                  full: range, openTag: range, content: nil, closeTag: nil,
                  outerBindings: outer, exactOuterBindings: exactOuter))
            } else {
              openTag = range
              openOuterBindings = outer
              openExactOuterBindings = exactOuter
              depth = 1
              ns.push(
                rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
                parsedAttributes: parsedAttrs)
            }
            continue
          }
          if !info.isSelfClosing && !(isTEI && emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        } else if info.isClosing {
          let isMatchingClose = matches(info.name) && (!teiOnly || ns.isTEI(prefix: info.prefix))
          ns.pop(rawName: info.rawName, localName: info.name)
          if isMatchingClose {
            depth -= 1
            if depth == 0, let opened = openTag {
              result.append(
                ElementSpan(
                  full: opened.lowerBound..<range.upperBound,
                  openTag: opened,
                  content: opened.upperBound..<range.lowerBound,
                  closeTag: range,
                  outerBindings: openOuterBindings,
                  exactOuterBindings: openExactOuterBindings))
              openTag = nil
              openOuterBindings = [:]
              openExactOuterBindings = []
            }
          }
        } else {
          if ns.frames.count >= Self.maxNestingDepth { return [] }
          let hasXML = NamespaceStack.hasXMLAttribute(in: token)
          let exactOwn = hasXML ? NamespaceStack.exactNamespaceBindings(in: token) : []
          let parsedAttrs = hasXML ? attributes(in: token) : nil
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
          if !info.isSelfClosing && matches(info.name) && (!teiOnly || isTEI) {
            depth += 1
          }
          if !info.isSelfClosing && !(isTEI && emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        }
      }
      return result
    }

    /// Returns the full outer ranges (`<name ...>...</name>` or `<name .../>`) of
    /// every top-level matching element in `markup`, ignoring comments/CDATA/PIs.
    static func elementFullRanges(
      named targetName: String, in markup: String, caseInsensitive: Bool = false, teiOnly: Bool = false
    ) -> [Range<String.Index>] {
      elementSpans(named: targetName, in: markup, caseInsensitive: caseInsensitive, teiOnly: teiOnly).map(\.full)
    }

    /// Restrict semantic checks to TEI tags, including in a page cut mid-scope.
    static func teiTags(
      in markup: Substring, tags: [Range<String.Index>], ancestors: [Ancestor] = []
    ) -> [Range<String.Index>] {
      var ns = NamespaceStack(ancestors: ancestors)
      return tags.filter { range in
        let token = markup[range]
        guard let info = tagInfo(of: token) else { return false }
        return ns.consume(info, token: token)
      }
    }

    /// Ranges of every comment, CDATA section, and XML tag in `markup`,
    /// scanned in one linear UTF-8 pass without regex backtracking.
    static func tagRanges(in markup: String) -> [Range<String.Index>] {
      tokenRanges(in: markup[...], includeText: false)
    }

    static func tagRanges(in markup: Substring) -> [Range<String.Index>] {
      tokenRanges(in: markup, includeText: false)
    }

    /// Ranges of every comment, CDATA section, XML tag, and optionally text
    /// run in `markup`, scanned in one linear UTF-8 pass without regex
    /// backtracking.
    static func tokenRanges(in markup: String, includeText: Bool = true) -> [Range<String.Index>] {
      tokenRanges(in: markup[...], includeText: includeText)
    }

    static func tokenRanges(in markup: Substring, includeText: Bool = true) -> [Range<String.Index>] {
      let utf8 = markup.utf8
      var i = utf8.startIndex
      let end = utf8.endIndex
      var ranges: [Range<String.Index>] = []

      func hasPrefix(_ bytes: [UInt8], at pos: Substring.UTF8View.Index) -> Bool {
        var cur = pos
        for byte in bytes {
          guard cur < end, utf8[cur] == byte else { return false }
          utf8.formIndex(after: &cur)
        }
        return true
      }

      func find(_ needle: [UInt8], from pos: Substring.UTF8View.Index) -> Substring.UTF8View.Index? {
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
      let piOpen: [UInt8] = [0x3C, 0x3F]
      let piClose: [UInt8] = [0x3F, 0x3E]

      // Precompute last positions of `>`, `"`, `'` once in O(n) so malformed
      // unclosed `<` or unclosed quotes never trigger O(n^2) rescanning.
      var lastClose: Substring.UTF8View.Index?
      var lastDoubleQuote: Substring.UTF8View.Index?
      var lastSingleQuote: Substring.UTF8View.Index?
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
        if hasPrefix(piOpen, at: i) {
          let afterOpen = utf8.index(i, offsetBy: 2)
          if let closeAt = find(piClose, from: afterOpen) {
            let afterClose = utf8.index(closeAt, offsetBy: 2)
            ranges.append(start..<afterClose)
            i = afterClose
            continue
          }
          if includeText { ranges.append(start..<end) }
          i = end
          break
        }
        switch scanDoctype(in: markup[...].utf8, from: i) {
        case .closed(let afterDoctype):
          ranges.append(start..<afterDoctype)
          i = afterDoctype
          continue
        case .unclosed:
          if includeText { ranges.append(start..<end) }
          i = end
          break
        case .notDoctype:
          break
        }
        if i == end { break }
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
    /// When `ancestors` is provided, synthetic wrapper elements carrying the
    /// inherited XML context (`xml:lang`, `xml:space`, `<note type>`) are
    /// seeded onto the open stack so closing tags inside `markup` naturally
    /// terminate inherited scopes.
    static func document(
      _ markup: String, ancestors: [Ancestor] = [], initialBindings: [String: String] = [:],
      exactInitialBindings: [NamespaceBinding] = [], unclosedChoices: [ChoiceResolution] = []
    ) -> Element {
      let root = Element(name: "root")
      var stack = [root]
      var ns = NamespaceStack(
        initialBindings: initialBindings, exactBindings: exactInitialBindings, ancestors: ancestors)
      for ancestor in ancestors {
        if stack.count - 1 >= Self.maxNestingDepth {
          root.exceededNestingLimit = true
          root.children = []
          return root
        }
        var attrs = ancestor.attributes
        if let language = ancestor.language { attrs["xml:lang"] = language }
        if let space = ancestor.space { attrs["xml:space"] = space }
        if let type = ancestor.type { attrs["type"] = type }
        if let place = ancestor.place { attrs["place"] = place }
        let wrapper = Element(
          name: ancestor.name, rawName: ancestor.rawName, namespaceURI: ancestor.namespaceURI,
          isTEI: ancestor.isTEI, attributes: attrs, isSynthetic: true)
        wrapper.choiceResolution = ancestor.choiceResolution
        wrapper.choiceChildOffset = ancestor.choiceChildOffset
        stack.last?.children.append(.element(wrapper))
        stack.append(wrapper)
      }
      let emptyElements = Self.emptyElements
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
      let piOpen: [UInt8] = [0x3C, 0x3F]
      let piClose: [UInt8] = [0x3F, 0x3E]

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
          stack.last?.children.append(
            .text(XMLFormatter.decodingEntities(String(decoding: utf8[textStart..<i], as: UTF8.self))))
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
            stack.last?.children.append(.text(String(decoding: utf8[contentStart..<closeAt], as: UTF8.self)))
            i = utf8.index(closeAt, offsetBy: 3)
            continue
          }
          // A cut page can end inside CDATA. Its payload is still literal text.
          stack.last?.children.append(.text(String(decoding: utf8[contentStart..<end], as: UTF8.self)))
          break
        }
        if hasPrefix(piOpen, at: i) {
          let afterOpen = utf8.index(i, offsetBy: 2)
          if let closeAt = find(piClose, from: afterOpen) {
            i = utf8.index(closeAt, offsetBy: 2)
            continue
          }
          i = end
          break
        }
        switch scanDoctype(in: markup[...].utf8, from: i) {
        case .closed(let afterDoctype):
          i = afterDoctype
          continue
        case .unclosed:
          i = end
          break
        case .notDoctype:
          break
        }
        if i == end { break }
        guard let finalClose = lastClose, i < finalClose else {
          stack.last?.children.append(.text(XMLFormatter.decodingEntities(String(decoding: utf8[i..<end], as: UTF8.self))))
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
            stack.last?.children.append(
              .text(XMLFormatter.decodingEntities(String(decoding: utf8[tagStart..<cursor], as: UTF8.self))))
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
        let second = utf8[nextIdx]
        if second == 0x21 || second == 0x3F { continue }
        let closing = second == 0x2F
        let nameStart = closing ? utf8.index(after: nextIdx) : nextIdx
        var nameEnd = nameStart
        while nameEnd < tagEnd && !isXMLSpace(utf8[nameEnd]) && utf8[nameEnd] != 0x2F {
          utf8.formIndex(after: &nameEnd)
        }
        guard nameStart < nameEnd else {
          stack.last?.children.append(.text(String(decoding: utf8[tagStart..<i], as: UTF8.self)))
          continue
        }
        let qualifiedName = markup[nameStart..<nameEnd]
        let rawName = String(qualifiedName)
        let prefix: String?
        let name: String
        if let colon = qualifiedName.firstIndex(of: ":") {
          let p = qualifiedName[..<colon]
          let l = qualifiedName[qualifiedName.index(after: colon)...]
          guard !p.isEmpty, !l.isEmpty, !l.contains(":") else { continue }
          prefix = String(p)
          name = String(l)
        } else {
          prefix = nil
          name = rawName
        }
        guard !name.isEmpty else { continue }
        if closing {
          if let index = stack.lastIndex(where: { XMLFormatter.bytesEqual($0.rawName, rawName) }), index > 0 {
            for k in index..<stack.count {
              stack[k].closedInFragment = true
            }
            stack.removeSubrange(index...)
            ns.truncate(to: index - 1)
          }
          continue
        }
        if stack.count - 1 >= Self.maxNestingDepth {
          root.exceededNestingLimit = true
          root.children = []
          return root
        }
        let selfClosing = utf8[utf8.index(before: tagEnd)] == 0x2F
        let attrEnd = selfClosing ? utf8.index(before: tagEnd) : tagEnd
        let attrSlice = nameEnd < attrEnd ? markup[nameEnd..<attrEnd] : markup[nameEnd..<nameEnd]
        let attrs = nameEnd < attrEnd ? attributes(in: attrSlice) : [:]
        let exactOwnBindings =
          (nameEnd < attrEnd && NamespaceStack.hasXMLAttribute(in: attrSlice))
          ? NamespaceStack.exactNamespaceBindings(in: attrSlice) : []
        var ownBindings: [String: String] = [:]
        for b in exactOwnBindings { ownBindings[b.prefix] = b.uri }
        let uri = ns.resolve(prefix: prefix, ownBindingList: exactOwnBindings)
        let isTEI = ns.isTEI(prefix: prefix, ownBindingList: exactOwnBindings)
        let element = Element(
          name: name, rawName: rawName, namespaceURI: uri, isTEI: isTEI, attributes: attrs)
        stack.last?.children.append(.element(element))
        if !selfClosing && !(isTEI && emptyElements.contains(name)) {
          stack.append(element)
          ns.pushFrame(
            NamespaceStack.Frame(
              rawName: rawName, localName: name, prefix: prefix, bindings: ownBindings,
              exactBindings: exactOwnBindings,
              namespaceURI: uri, isTEI: isTEI, language: attrs["xml:lang"], space: attrs["xml:space"],
              type: isTEI && (name == "note" || name == "fw" || name == "table") ? attrs["type"] : nil,
              place: isTEI && name == "note" ? attrs["place"] : nil,
              attributes: NamespaceStack.preservedAttributes(from: attrs, isTEI: isTEI)))
        }
      }
      if !unclosedChoices.isEmpty {
        var choiceIdx = 0
        for element in stack.dropFirst() where !element.isSynthetic && element.isTEI && element.name == "choice" {
          guard choiceIdx < unclosedChoices.count else { break }
          element.choiceResolution = unclosedChoices[choiceIdx]
          element.choiceChildOffset = 0
          choiceIdx += 1
        }
      }
      return root
    }
  }
#endif
