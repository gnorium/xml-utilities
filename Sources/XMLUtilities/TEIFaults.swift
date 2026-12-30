#if SERVER
  import Foundation

  /// What is wrong with a page, by the rules a diplomatic transcript is held to.
  ///
  /// Every fault here was found in a recognized document, and every one of them is
  /// mechanical to state: a reader should not have to know the rules to see that
  /// a page breaks them. Each carries the instruction that would put it right,
  /// so the page can offer to have it corrected rather than only complain.
  public struct TEIFault: Sendable {
    public enum Kind: String, Sendable {
      /// A side named something the image does not call it.
      case labelMismatch
      /// An opening that names two sides and marks neither.
      case sidesUnmarked
      /// A surface whose whole reading is one word standing in for absence.
      ///
      /// The prompt once asked for `<p>blank</p>`, so documents carry it; but
      /// the fault is general—a transcription that says a page is empty is
      /// not a transcription of that page, whatever word it uses.
      case literalBlank
      /// Prose about a surface—its binding, its tooling—in place of a
      /// transcription of what is written on it.
      case description
      /// An element opened and not closed, or closed and not opened.
      case unbalanced
      /// A box a stored page must keep as a zone of the document's facsimile
      /// (gnorium-python recognition `facsimile.py`): a `bbox` left in the
      /// page, or a `facs="#…"` naming no zone the document holds.
      case zone

      public var summary: String {
        switch self {
        case .labelMismatch: return "Side named differently from the image"
        case .sidesUnmarked: return "Opening does not mark its sides"
        case .literalBlank: return "\"blank\" transcribed as text"
        case .description: return "Described rather than transcribed"
        case .unbalanced: return "Markup does not balance"
        case .zone: return "Box without its zone"
        }
      }

      /// What to ask for. The model is given this verbatim, so it speaks of the
      /// image and its label, never of a canvas (user, 2026-10-20: the
      /// model-facing word is image).
      public var instruction: String {
        switch self {
        case .labelMismatch:
          return
            "A side here is named differently from its image label. Name each side exactly "
            + "as the image label names it, in its own words and spelling."
        case .sidesUnmarked:
          return
            "This opening names two sides but marks neither. Give each side its own <pb n=\"…\"/> "
            + "before its content, spelled as the image label names it."
        case .literalBlank:
          return
            "The word \"blank\" is standing here as if it were transcribed text. A surface with "
            + "nothing on it carries <gap reason=\"blank\"/> instead."
        case .description:
          return
            "This is a paragraph about the surface rather than the markup of what it shows. Transcribe "
            + "what is written on it; keep decoration as <figure> with its bbox and a <figDesc> "
            + "naming what it is in one plain sentence—do not shorten a description that is "
            + "already factual, and do not replace <figDesc> with <desc>; a surface bearing no "
            + "text carries <gap reason=\"blank\"/>."
        case .unbalanced:
          return "An element here is opened and not closed, or closed and not opened. Repair it."
        case .zone:
          return
            "A figure or a decorated initial here has no box the page keeps. Give it its box as "
            + "bbox=\"x y w h\", four whole numbers in the 0–1000 space over the image."
        }
      }
    }

    public let kind: Kind
    /// What in the page shows it, when quoting helps.
    public let detail: String?

    public init(kind: Kind, detail: String? = nil) {
      self.kind = kind
      self.detail = detail
    }
  }

  extension TEIRenderer {
    /// How much transcribed text a page carries, in characters.
    ///
    /// A change replaces a whole page, so it can take readings away as easily
    /// as it can mend them—a model that loses its place returns a shorter
    /// page and says nothing about it. Comparing this before and against after
    /// is how a reader is told, before they accept, that a correction of a
    /// label also dropped four lines of verse.
    public static func textWeight(of markup: String) -> Int {
      textWeight(of: lines(in: markup))
    }

    private static func textWeight(of lines: [TEILine]) -> Int {
      lines
        .filter { line in
          switch line.kind {
          case .text, .heading, .speaker, .stage, .table, .note: return true
          // A figure's description is not reading that can be lost: it
          // describes the surface rather than transcribing it.
          case .mark, .forme, .gap, .figure, .documentBoundary, .space, .rule: return false
          }
        }
        .reduce(0) { $0 + $1.text.count }
    }
  }

  extension TEIRenderer {
    /// Read one page against the rules and report what it breaks.
    public static func faults(in page: TEIPage) -> [TEIFault] {
      page.faults { checkFaults(in: page) }
    }

    private static func checkFaults(in page: TEIPage) -> [TEIFault] {
      var faults: [TEIFault] = []
      let markup = page.markup
      let tags = TEIMarkup.tagRanges(in: markup)
      let teiTags = TEIMarkup.teiTags(in: markup[...], tags: tags, ancestors: page.ancestors)
      let sides = sideLabels(in: markup, tags: teiTags)

      // The image's label is the authority on what its sides are called—whatever
      // the manifest that produced it happens to call them. No rule
      // here knows "recto" from "verso", or expects a Western signature: a side
      // is wrong when it is named something this image is not called.
      let named = namedSides(of: page.label)
      if let stray = sides.first(where: { side in
        !named.contains { matches($0, side) }
      }) {
        faults.append(.init(kind: .labelMismatch, detail: stray))
      }
      if named.count > 1, named.contains(where: { name in !sides.contains { matches(name, $0) } }) {
        faults.append(.init(kind: .sidesUnmarked, detail: page.label))
      }
      // A reading that is one short word and nothing else is a statement about
      // the page rather than a transcription of it. Require precisely one
      // qualifying projected body reading token and no additional reading lines.
      // Faults concern what was transcribed, before the viewer's
      // supplied lines, highlights or rendition.
      let transcript = lines(in: markup, ancestors: page.ancestors)
      let reading = textWeight(of: transcript)
      var readingLines: [TEILine] = []
      var hasOtherReadingLine = false
      for line in transcript {
        switch line.kind {
        case .text:
          readingLines.append(line)
        case .heading, .speaker, .stage, .table, .note:
          hasOtherReadingLine = true
        case .mark, .forme, .gap, .figure, .documentBoundary, .space, .rule:
          break
        }
      }
      if reading > 0, reading <= 12, readingLines.count == 1, !hasOtherReadingLine {
        let qualifyingTokens = TEIProjection.of(markup: markup, ancestors: page.ancestors).units.filter { unit in
          guard unit.stream == .body, unit.element != "pc", !unit.surface.isEmpty else { return false }
          return unit.surface.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
              .decimalNumber, .letterNumber, .otherNumber:
              return true
            default:
              return false
            }
          }
        }
        if qualifyingTokens.count == 1, qualifyingTokens[0].surface.count <= 12 {
          faults.append(.init(kind: .literalBlank, detail: readingLines[0].text))
        }
      }
      if let prose = descriptiveProse(in: markup, tags: teiTags) {
        faults.append(.init(kind: .description, detail: prose))
      }
      let continued: [String]
      if let index = page.pageIndex, let entries = page.documentContext?.entries,
        entries.indices.contains(index + 1)
      {
        continued = entries[index + 1].ancestors.map(\.rawName)
      } else {
        continued = []
      }
      if let tag = unbalancedElement(
        in: markup, tags: tags, inherited: page.ancestors.map(\.rawName), continued: continued)
      {
        faults.append(.init(kind: .unbalanced, detail: tag))
      }
      // A stored page keeps a box as a zone: never a bbox, never a reference
      // to a zone the document lacks. Any zone of its facsimile is one a
      // pointer may name—a figure's box, the text block, a word's polygon
      // on the scan (gnorium-python `facsimile.facsimile_violations`: the
      // same rule, the same pages in both suites).
      let hasBboxAttr = markup.contains("bbox") && teiTags.contains { range in
        let token = markup[range]
        guard let info = TEIMarkup.tagInfo(of: token), !info.isClosing else { return false }
        return TEIMarkup.attributes(in: String(token)).keys.contains("bbox")
      }
      if hasBboxAttr {
        faults.append(.init(kind: .zone, detail: "bbox"))
      } else if let missing = TEIFacsimile.references(in: markup, tags: teiTags).first(where: { !page.zoneIDs.contains($0) }) {
        faults.append(.init(kind: .zone, detail: "#" + missing))
      }
      return faults
    }

    static func sideLabels(in markup: String, tags: [Range<String.Index>]? = nil) -> [String] {
      var labels: [String] = []
      for range in tags ?? TEIMarkup.teiTags(in: markup[...], tags: TEIMarkup.tagRanges(in: markup)) {
        let token = markup[range]
        guard let info = TEIMarkup.tagInfo(of: token), info.name == "pb", !info.isClosing else { continue }
        let label = XMLFormatter.attribute("n", in: String(token))
        if !label.isEmpty { labels.append(label) }
      }
      return labels
    }

    /// The sides an image's own label names.
    ///
    /// A label for more than one surface joins them with a dash or a slash—"A1
    /// verso – A2 recto", "12/13", "表/裏". A label that joins nothing names
    /// one surface, and that surface is the image itself.
    public static func namedSides(of label: String) -> [String] {
      let separators: [String] = [" – ", " — ", " - ", "–", "—", " / ", "/", "|"]
      for separator in separators where label.contains(separator) {
        let parts = label.components(separatedBy: separator)
          .map { $0.trimmingCharacters(in: .whitespaces) }
          .filter { !$0.isEmpty }
        if parts.count > 1 { return parts }
      }
      let trimmed = label.trimmingCharacters(in: .whitespaces)
      return trimmed.isEmpty ? [] : [trimmed]
    }

    /// Two names for one surface, allowing for spacing and case only. Anything
    /// further—knowing that "B1v" and "B1 verso" are the same leaf—is a
    /// convention, and a rule that assumed one would be wrong about every
    /// source that does not follow it.
    static func matches(_ a: String, _ b: String) -> Bool {
      func normalized(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace && $0 != "." }
      }
      return normalized(a) == normalized(b)
    }

    /// A long unbroken sentence about the page, where lines of a transcription
    /// would be. A transcript keeps its line breaks; prose about a binding has
    /// none to keep.
    static func descriptiveProse(in markup: String, tags: [Range<String.Index>]? = nil) -> String? {
      var openContentStart: String.Index?
      var depth = 0
      var hasLB = false
      for range in tags ?? TEIMarkup.teiTags(in: markup[...], tags: TEIMarkup.tagRanges(in: markup)) {
        guard let info = TEIMarkup.tagInfo(of: markup[range]) else { continue }
        if openContentStart == nil {
          if info.name == "p" && !info.isClosing && !info.isSelfClosing {
            openContentStart = range.upperBound
            depth = 1
            hasLB = false
          }
          continue
        }
        if info.name == "lb" && !info.isClosing {
          hasLB = true
        }
        if info.name == "p" {
          if info.isClosing {
            depth -= 1
            if depth == 0, let start = openContentStart {
              openContentStart = nil
              if !hasLB {
                let paragraph = String(markup[start..<range.lowerBound])
                let text = TEIMarkup.document(paragraph).textContent
                  .trimmingCharacters(in: .whitespacesAndNewlines)
                if text.count > 160 {
                  return String(text.prefix(120)) + "…"
                }
              }
            }
          } else if !info.isSelfClosing {
            depth += 1
          }
        }
      }
      return nil
    }

    /// Stack-based nesting summary for an XML fragment (such as a page slice):
    /// leading closing tags from elements opened before the slice, trailing
    /// unclosed opening tags, and any crossed or stray internal closing tags.
    struct TagBalance: Equatable, Sendable {
      let unmatchedCloses: [String]
      let unclosedOpens: [String]
      let crossedTags: [String]
    }

    /// Whether an edit left a page's markup broken: a tag cut off before its
    /// `>`, a boundary opening/closing mismatch, or newly introduced crossed
    /// nesting (`<a><b></a></b>`). A page is a slice of a document, and a slice
    /// can carry half of a `<div>` legitimately; only what the edit changed
    /// about that counts.
    public static func breaksMarkup(_ edited: String, from original: String) -> Bool {
      if hasCutTag(edited) && !hasCutTag(original) { return true }
      let edit = tagBalance(of: edited)
      let orig = tagBalance(of: original)
      if edit.unmatchedCloses != orig.unmatchedCloses || edit.unclosedOpens != orig.unclosedOpens {
        return true
      }
      return !edit.crossedTags.isEmpty && edit.crossedTags != orig.crossedTags
    }

    /// A `<` that another `<` or the end of the page comes before its `>`,
    /// skipping XML comments, CDATA sections, and quoted attribute values.
    static func hasCutTag(_ markup: String) -> Bool {
      let bytes = Array(markup.utf8)
      var i = 0
      var inTag = false
      var quote: UInt8 = 0
      while i < bytes.count {
        if !inTag {
          if bytes[i] == 0x3C {  // '<'
            if i + 3 < bytes.count && bytes[i + 1] == 0x21 && bytes[i + 2] == 0x2D && bytes[i + 3] == 0x2D {
              var j = i + 4
              var closed = false
              while j + 2 < bytes.count {
                if bytes[j] == 0x2D && bytes[j + 1] == 0x2D && bytes[j + 2] == 0x3E {
                  i = j + 3
                  closed = true
                  break
                }
                j += 1
              }
              if !closed { return true }
              continue
            }
            if i + 8 < bytes.count && bytes[i + 1] == 0x21 && bytes[i + 2] == 0x5B && bytes[i + 3] == 0x43
              && bytes[i + 4] == 0x44 && bytes[i + 5] == 0x41 && bytes[i + 6] == 0x54 && bytes[i + 7] == 0x41
              && bytes[i + 8] == 0x5B
            {
              var j = i + 9
              var closed = false
              while j + 2 < bytes.count {
                if bytes[j] == 0x5D && bytes[j + 1] == 0x5D && bytes[j + 2] == 0x3E {
                  i = j + 3
                  closed = true
                  break
                }
                j += 1
              }
              if !closed { return true }
              continue
            }
            if i + 1 < bytes.count && bytes[i + 1] == 0x3F {  // '<?...?>' processing instruction
              var j = i + 2
              var closed = false
              while j + 1 < bytes.count {
                if bytes[j] == 0x3F && bytes[j + 1] == 0x3E {
                  i = j + 2
                  closed = true
                  break
                }
                j += 1
              }
              if !closed { return true }
              continue
            }
            if i + 8 < bytes.count && bytes[i + 1] == 0x21 {
              // Skip `<!DOCTYPE ... [...]>` including internal subset brackets, quotes, and comments.
              let upper = bytes[(i + 2)..<(i + 9)].map { ($0 >= 0x61 && $0 <= 0x7A) ? ($0 - 0x20) : $0 }
              if upper == [0x44, 0x4F, 0x43, 0x54, 0x59, 0x50, 0x45] {
                var j = i + 9
                var bracketDepth = 0
                var dtQuote: UInt8 = 0
                var closed = false
                while j < bytes.count {
                  let ch = bytes[j]
                  if dtQuote != 0 {
                    if ch == dtQuote { dtQuote = 0 }
                    j += 1
                    continue
                  }
                  if ch == 0x22 || ch == 0x27 {
                    dtQuote = ch
                  } else if bracketDepth > 0 && ch == 0x3C && j + 3 < bytes.count
                    && bytes[j + 1] == 0x21 && bytes[j + 2] == 0x2D && bytes[j + 3] == 0x2D
                  {
                    j += 4
                    var cClosed = false
                    while j + 2 < bytes.count {
                      if bytes[j] == 0x2D && bytes[j + 1] == 0x2D && bytes[j + 2] == 0x3E {
                        j += 3
                        cClosed = true
                        break
                      }
                      j += 1
                    }
                    if !cClosed { return true }
                    continue
                  } else if ch == 0x5B {
                    bracketDepth += 1
                  } else if ch == 0x5D && bracketDepth > 0 {
                    bracketDepth -= 1
                  } else if ch == 0x3E && bracketDepth == 0 {
                    i = j + 1
                    closed = true
                    break
                  }
                  j += 1
                }
                if !closed { return true }
                continue
              }
            }
            inTag = true
          }
          i += 1
          continue
        }
        let b = bytes[i]
        if quote != 0 {
          if b == quote { quote = 0 }
          i += 1
          continue
        }
        if b == 0x22 || b == 0x27 {
          quote = b
        } else if b == 0x3C {  // unquoted '<' inside an open tag
          return true
        } else if b == 0x3E {  // '>'
          inTag = false
        }
        i += 1
      }
      return inTag
    }

    /// Stack-based tag balance: tracks ordered leading unmatched closes,
    /// trailing unclosed opens, and crossed or stray internal closing tags.
    /// Every non-self-closing opening tag (including `<lb>` or `<gap>`) must
    /// have a matching closing tag; self-closing tags and paired empty
    /// elements such as `<gap></gap>` remain balanced.
    static func tagBalance(of markup: String, tags: [Range<String.Index>]? = nil) -> TagBalance {
      var openStack: [String] = []
      var unmatchedCloses: [String] = []
      var crossedTags: [String] = []
      for range in tags ?? TEIMarkup.tagRanges(in: markup) {
        guard let info = TEIMarkup.tagInfo(of: markup[range]), !info.isSelfClosing else { continue }
        let name = info.rawName
        if !info.isClosing {
          openStack.append(name)
          continue
        }
        if openStack.isEmpty {
          unmatchedCloses.append(name)
        } else if openStack.last == name {
          openStack.removeLast()
        } else if let matchIndex = openStack.lastIndex(of: name) {
          crossedTags.append(contentsOf: openStack[(matchIndex + 1)...])
          openStack.removeSubrange(matchIndex...)
        } else {
          crossedTags.append(name)
        }
      }
      return TagBalance(unmatchedCloses: unmatchedCloses, unclosedOpens: openStack, crossedTags: crossedTags)
    }

    static func unbalancedElement(
      in markup: String, tags: [Range<String.Index>]? = nil,
      inherited: [String] = [], continued: [String] = []
    ) -> String? {
      let state = tagBalance(of: markup, tags: tags)
      if let crossed = state.crossedTags.first { return crossed }
      // Only the inner ancestors may close at the start or continue beyond the page.
      let closes = inherited.reversed().starts(with: state.unmatchedCloses) ? [] : state.unmatchedCloses
      let opens = continued.suffix(state.unclosedOpens.count).elementsEqual(state.unclosedOpens)
        ? [] : state.unclosedOpens
      return (closes + opens).min()
    }
  }
#endif
