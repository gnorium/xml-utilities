#if SERVER
  import Foundation
  #if canImport(FoundationXML)
    import FoundationXML
  #endif

  /// Explicit TEI P5 + Presentation MathML-in-`<formula>` security policy for
  /// contributor-authored and merged XML documents.
  ///
  /// Rejects DTD/entity declarations, non-`<?xml ...?>` processing instructions,
  /// foreign XML namespaces (XHTML, SVG, XLink, XInclude, XSLT), active elements,
  /// event-handler attributes, dangerous URI schemes, executable CSS values, and
  /// excessive element nesting.
  public enum TEISecurityPolicy {
    public enum Context: Sendable, Equatable {
      /// Page fragment or headed `<TEI>` page (wrapped in `<page>` when a fragment).
      case page
      /// Standalone `<teiHeader>` subtree.
      case header
      /// Lexicographic `<sense>` element.
      case sense
      /// Lexicographic `<def xml:lang="...">` element.
      case translation
      /// Full TEI document (`<TEI>` root).
      case document
    }

    public static let teiNamespace = "http://www.tei-c.org/ns/1.0"
    public static let mathMLNamespace = "http://www.w3.org/1998/Math/MathML"
    public static let xmlNamespace = "http://www.w3.org/XML/1998/namespace"
    public static let maxNestingDepth = 256

    private static let allowedNamespaces: Set<String> = [
      "",
      teiNamespace,
      mathMLNamespace,
      xmlNamespace,
    ]

    private static let allowedPrefixedAttributes: Set<String> = [
      "xml:id",
      "xml:lang",
      "xml:space",
    ]

    private static let blockedAttributeNames: Set<String> = [
      "href",
      "src",
      "action",
      "formaction",
      "data",
      "srcdoc",
      "ping",
      "poster",
      "background",
      "dynsrc",
      "lowsrc",
      "codebase",
      "classid",
      "usemap",
      "longdesc",
      "method",
      "enctype",
    ]

    /// Strict URI/pointer attributes whose whitespace-separated tokens must be
    /// fragment (`#...`), `urn:uuid:...`, `http(s)://...`, or single-slash `/...`.
    private static let strictURIAttributeNames: Set<String> = [
      "facs",
      "target",
      "corresp",
      "ref",
      "url",
      "rendition",
      "sameas",
      "next",
      "prev",
      "who",
      "decls",
    ]

    /// Explicit TEI P5 element allowlist covering Gnorium's bibliographic header,
    /// facsimile, transcription, dramatic, verse, table, figure, editorial, and
    /// lexicographic vocabularies. Never admits HTML/SVG active elements.
    private static let allowedTEIElements: Set<String> = [
      // Root & header
      "TEI", "teiHeader", "fileDesc", "titleStmt", "title", "author", "editor",
      "sponsor", "funder", "principal",
      "respStmt", "resp", "persName", "orgName", "name", "editionStmt", "edition",
      "extent", "measure", "measureGrp", "dimensions", "height", "width", "depth", "dim",
      "publicationStmt", "publisher", "distributor", "authority",
      "pubPlace", "address", "addrLine", "date", "availability", "licence", "idno",
      "seriesStmt", "notesStmt", "sourceDesc", "bibl", "biblFull", "biblStruct",
      "biblScope", "citedRange", "monogr", "imprint", "analytic", "series",
      "listBibl", "relatedItem", "msDesc", "msIdentifier", "altIdentifier", "msName",
      "msPart", "msContents", "msItem", "msItemStruct", "colophon", "rubric",
      "incipit", "explicit", "textLang", "country", "region", "settlement",
      "district", "geogName", "geogFeat", "bloc", "repository", "institution",
      "physDesc", "objectDesc", "supportDesc", "support", "material", "objectType",
      "watermark", "foliation", "collation", "condition", "layoutDesc", "layout", "handDesc",
      "handNote", "scriptDesc", "scriptNote", "typeDesc", "typeNote",
      "decoDesc", "decoNote", "additions", "bindingDesc", "binding",
      "sealDesc", "seal", "accMat", "catchwords", "signatures", "secFol",
      "heraldry", "locus", "locusGrp", "musicNotation", "recordingStmt",
      "recording", "broadcast", "equipment", "scriptStmt",
      "history", "origin",
      "origDate", "origPlace", "provenance", "acquisition", "encodingDesc",
      "projectDesc", "samplingDecl", "editorialDecl", "correction", "normalization",
      "quotation", "hyphenation", "segmentation", "stdVals", "interpretation",
      "punctuation", "tagsDecl", "namespace", "tagUsage", "rendition",
      "listPrefixDef", "prefixDef", "classDecl", "taxonomy", "category", "catDesc",
      "appInfo", "application", "charDecl", "char", "glyph", "charName",
      "glyphName", "charProp", "localProp", "unicodeProp", "mapping", "profileDesc",
      "creation", "langUsage", "language", "textClass", "keywords", "classCode",
      "catRef", "calendarDesc", "calendar", "correspDesc", "correspAction",
      "correspContext", "particDesc", "settingDesc", "setting", "listPerson",
      "person", "personGrp", "listPlace", "place", "placeName", "listOrg", "org",
      "listEvent", "event", "listRelation", "relation", "listWit", "witness",
      "forename", "surname", "addName", "roleName", "genName", "nameLink", "birth",
      "death", "floruit", "occupation", "affiliation", "education", "faith",
      "nationality", "residence", "sex", "state", "trait", "abstract", "textDesc",
      "revisionDesc", "change", "listChange", "standOff", "interpGrp", "interp",
      "spanGrp", "span", "timeline", "when",
      // Facsimile (strictly in TEI namespace, never SVG)
      "facsimile", "surface", "surfaceGrp", "zone", "line", "path", "graphic",
      // Page wrapper & text structure
      "page", "text", "front", "body", "back", "div", "div1", "div2", "div3",
      "div4", "div5", "div6", "div7", "head", "p", "ab", "lg", "l", "sp", "speaker",
      "stage", "fw", "pb", "cb", "lb", "milestone", "space", "gap", "anchor",
      "handShift", "stamp", "imprimatur",
      // Editorial, transcription & inline
      "supplied", "unclear", "damage", "del", "add", "delSpan", "addSpan", "subst",
      "surplus", "restore", "metamark", "mod", "retrace", "choice", "orig", "reg",
      "sic", "corr", "abbr", "expan", "am", "ex", "app", "lem", "rdg", "witDetail",
      "hi", "emph", "foreign", "term", "distinct", "soCalled", "q", "quote", "said",
      "cit", "ref", "ptr", "note", "seg", "s", "phr", "w", "m", "pc", "c", "g",
      "rs", "num", "time", "list", "item", "label", "headItem", "headLabel",
      "table", "row", "cell", "figure", "figDesc", "desc", "formula", "index",
      "equiv",
      // Title pages, front/back matter, drama & spoken
      "titlePage", "docTitle", "titlePart", "docAuthor", "docImprint", "docEdition",
      "docDate", "byline", "epigraph", "opener", "closer", "salute", "signed",
      "dateline", "postscript", "argument", "trailer", "castList", "castGroup",
      "castItem", "role", "roleDesc", "actor", "set", "prologue", "epilogue",
      "performance", "floatingText", "group", "u", "vocal", "kinesic", "incident",
      "pause", "shift", "sound", "writing", "notatedMusic",
      // Lexicographic TEI (Dictionaries)
      "entry", "superEntry", "entryFree", "form", "orth", "pron", "hyph", "syll",
      "stress", "rhyme", "gramGrp", "gram", "pos", "gen", "number", "case", "mood",
      "tns", "per", "subc", "colloc", "iType", "sense", "def", "usg", "xr", "lbl",
      "etym", "lang", "mentioned", "gloss", "re", "oRef", "pRef", "hom",
    ]

    /// Explicit TEI P5 header element allowlist for `Context.header`.
    /// Strict subset of `allowedTEIElements` covering TEI header metadata,
    /// bibliographic/manuscript descriptions, encoding/profile/revision
    /// declarations, and legitimate inline/prose elements within header blocks,
    /// while excluding `<TEI>`, `<text>`, `<body>`, `<facsimile>`, `<formula>`,
    /// `<entry>`, `<sense>`, and any HTML/SVG active elements.
    private static let allowedHeaderTEIElements: Set<String> = [
      // Header root & metadata sections
      "teiHeader", "fileDesc", "titleStmt", "title", "author", "editor",
      "sponsor", "funder", "principal", "respStmt", "resp", "persName",
      "orgName", "name", "editionStmt", "edition", "extent", "measure", "measureGrp",
      "dimensions", "height", "width", "depth", "dim",
      "publicationStmt", "publisher", "distributor", "authority", "pubPlace",
      "address", "addrLine", "date", "availability", "licence", "idno",
      "seriesStmt", "notesStmt", "sourceDesc", "bibl", "biblFull", "biblStruct",
      "biblScope", "citedRange", "monogr", "imprint", "analytic", "series",
      "listBibl", "relatedItem", "msDesc", "msIdentifier", "altIdentifier",
      "msName", "msPart", "msContents", "msItem", "msItemStruct", "colophon",
      "rubric", "incipit", "explicit", "textLang", "country", "region",
      "settlement", "district", "geogName", "geogFeat", "bloc", "repository",
      "institution", "physDesc", "objectDesc", "supportDesc", "support", "material",
      "objectType", "watermark", "foliation", "collation", "condition", "layoutDesc",
      "layout", "handDesc", "handNote", "scriptDesc", "scriptNote", "typeDesc",
      "typeNote", "decoDesc", "decoNote", "additions", "bindingDesc", "binding",
      "sealDesc", "seal", "accMat", "catchwords", "signatures", "secFol", "heraldry",
      "locus", "locusGrp", "musicNotation", "recordingStmt", "recording",
      "broadcast", "equipment", "scriptStmt", "stamp", "history", "origin", "origDate", "origPlace",
      "provenance", "acquisition", "encodingDesc", "projectDesc",
      "samplingDecl", "editorialDecl", "correction", "normalization",
      "quotation", "hyphenation", "segmentation", "stdVals", "interpretation",
      "punctuation", "tagsDecl", "namespace", "tagUsage", "rendition",
      "listPrefixDef", "prefixDef", "classDecl", "taxonomy", "category",
      "catDesc", "appInfo", "application", "charDecl", "char", "glyph",
      "charName", "glyphName", "charProp", "localProp", "unicodeProp",
      "mapping", "profileDesc", "creation", "langUsage", "language",
      "textClass", "keywords", "classCode", "catRef", "calendarDesc",
      "calendar", "correspDesc", "correspAction", "correspContext",
      "particDesc", "settingDesc", "setting", "listPerson", "person",
      "personGrp", "listPlace", "place", "placeName", "listOrg", "org",
      "listEvent", "event", "listRelation", "relation", "listWit", "witness",
      "forename", "surname", "addName", "roleName", "genName", "nameLink",
      "birth", "death", "floruit", "occupation", "affiliation", "education",
      "faith", "nationality", "residence", "sex", "state", "trait", "abstract",
      "textDesc", "revisionDesc", "change", "listChange", "standOff",
      "interpGrp", "interp", "spanGrp", "span", "timeline", "when",
      // Prose, inline, list, citation & editorial markup inside header blocks
      "p", "ab", "div", "head", "list", "item", "label", "hi", "emph",
      "foreign", "term", "distinct", "soCalled", "q", "quote", "said", "cit",
      "ref", "ptr", "note", "seg", "s", "phr", "w", "m", "pc", "c", "g", "rs",
      "num", "time", "lb", "pb", "cb", "gap", "space", "anchor", "choice",
      "orig", "reg", "sic", "corr", "abbr", "expan", "am", "ex", "supplied",
      "unclear", "del", "add", "subst", "gloss", "mentioned", "lang", "desc",
      "figDesc", "table", "row", "cell", "lg", "l", "byline", "docTitle",
      "docAuthor", "docImprint", "docDate", "docEdition",
    ]

    /// Safe Presentation MathML elements permitted strictly inside `<formula>`
    /// when in `http://www.w3.org/1998/Math/MathML`, synchronized 1-to-1 with
    /// `TEIRenderer`. Rejects `maction` and any HTML/SVG-encoded
    /// `annotation-xml` (`annotation-xml` is separately gated to
    /// `encoding="application/tei+xml"` inside `<semantics>` holding TEI `<gap>`).
    private static let allowedMathMLElements: Set<String> = [
      "math", "mi", "mn", "mo", "mtext", "mspace", "ms", "mrow", "mfrac", "msqrt",
      "mroot", "mstyle", "merror", "mpadded", "mphantom", "mfenced", "menclose",
      "msub", "msup", "msubsup", "munder", "mover", "munderover", "mmultiscripts",
      "mprescripts", "none", "mtable", "mtr", "mtd", "semantics", "annotation",
    ]

    /// Explicit Presentation MathML attribute allowlist covering MathML Core,
    /// `<math>`, `<annotation>`, `<mfenced>` (`open`, `close`, `separators`),
    /// and `<menclose>` (`notation`), rejecting arbitrary unknown attributes on
    /// MathML elements.
    private static let allowedMathMLAttributes: Set<String> = [
      "id", "class", "style", "dir", "displaystyle", "scriptlevel", "intent", "arg",
      "display", "alttext",
      "mathvariant", "mathsize", "mathcolor", "mathbackground",
      "stretchy", "symmetric", "largeop", "movablelimits", "fence", "separator", "form",
      "lspace", "rspace", "minsize", "maxsize", "accent", "accentunder",
      "linethickness", "bevelled", "numalign", "denomalign",
      "width", "height", "depth", "voffset",
      "columnspan", "rowspan", "columnalign", "columnlines", "columnspacing",
      "rowalign", "rowlines", "rowspacing", "frame", "framespacing",
      "equalrows", "equalcolumns", "side", "minlabelspacing",
      "encoding",
      "open", "close", "separators", "notation",
    ]

    /// Validates `xml` against Gnorium's explicit TEI P5 + MathML-in-`<formula>`
    /// element, namespace, attribute, URI scheme, CSS-style, and DTD/PI policy.
    /// Returns `nil` when valid, or a concise, safe diagnostic reason string when refused.
    public static func validate(_ xml: String, context: Context = .page) -> String? {
      if let lexicalError = lexicalViolation(in: xml) {
        return lexicalError
      }

      let prepared = prepareForParse(xml, context: context)
      let parser = XMLParser(data: Data(prepared.xml.utf8))
      parser.shouldProcessNamespaces = true
      parser.shouldReportNamespacePrefixes = true
      parser.shouldResolveExternalEntities = false

      let delegate = PolicyParserDelegate(context: context, isWrappedPage: prepared.isWrappedPage)
      parser.delegate = delegate

      let parsedOK = parser.parse()
      if let violation = delegate.violation {
        return violation
      }
      if !parsedOK {
        return delegate.parseError ?? "The document is not well-formed XML."
      }
      if context != .page && !delegate.sawRoot {
        return "The document is empty."
      }
      return nil
    }

    // MARK: - Pre-Parse Lexical Checks

    /// Scans raw UTF-8 outside comments (`<!-- ... -->`) and CDATA (`<![CDATA[ ... ]]>`)
    /// to reject DTD/entity declarations (`<!DOCTYPE`, `<!ENTITY`, `<!ELEMENT`, `<!ATTLIST`,
    /// `<!NOTATION`, etc.), non-`<?xml ...?>` processing instructions (`<?xml-stylesheet?>`),
    /// mid-document `<?xml ...?>` declarations, and illegal C0 control characters.
    private static func lexicalViolation(in xml: String) -> String? {
      let bytes = Array(xml.utf8)
      var i = 0
      if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
        i = 3
      }
      var seenContent = false
      var seenXMLDecl = false

      while i < bytes.count {
        let b = bytes[i]
        if b < 0x20 && b != 0x09 && b != 0x0A && b != 0x0D {
          return "XML contains disallowed control characters."
        }
        if b != 0x3C {  // '<'
          if b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D {
            seenContent = true
          }
          i += 1
          continue
        }
        guard i + 1 < bytes.count else { break }
        let next = bytes[i + 1]

        if next == 0x21 {  // '!'
          // Comment: <!-- ... -->
          if i + 3 < bytes.count && bytes[i + 2] == 0x2D && bytes[i + 3] == 0x2D {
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
            if !closed { return "Unterminated XML comment." }
            seenContent = true
            continue
          }
          // CDATA: <![CDATA[ ... ]]>
          if i + 8 < bytes.count
            && bytes[i + 2] == 0x5B && bytes[i + 3] == 0x43 && bytes[i + 4] == 0x44
            && bytes[i + 5] == 0x41 && bytes[i + 6] == 0x54 && bytes[i + 7] == 0x41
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
            if !closed { return "Unterminated CDATA section." }
            seenContent = true
            continue
          }
          // Any other <! construct (<!DOCTYPE, <!ENTITY, <!ELEMENT, <!ATTLIST, <!NOTATION, etc.).
          return "XML document type and entity declarations are not allowed."
        }

        if next == 0x3F {  // '?'
          var j = i + 2
          var closed = false
          while j + 1 < bytes.count {
            if bytes[j] == 0x3F && bytes[j + 1] == 0x3E {
              closed = true
              break
            }
            j += 1
          }
          if !closed { return "Unterminated XML processing instruction." }

          // Permit strictly one leading lowercase `<?xml ...?>` declaration before any content.
          let isLeadingXMLDecl =
            !seenContent
            && !seenXMLDecl
            && i + 5 < j
            && bytes[i + 2] == 0x78 && bytes[i + 3] == 0x6D && bytes[i + 4] == 0x6C  // "xml"
            && (bytes[i + 5] == 0x20 || bytes[i + 5] == 0x09 || bytes[i + 5] == 0x0A || bytes[i + 5] == 0x0D)
          if !isLeadingXMLDecl {
            return "XML processing instructions are not allowed."
          }
          seenXMLDecl = true
          seenContent = true
          i = j + 2
          continue
        }

        seenContent = true
        i += 1
      }
      return nil
    }

    private static func prepareForParse(_ xml: String, context: Context) -> (xml: String, isWrappedPage: Bool) {
      guard context == .page else {
        return (xml, false)
      }
      if startsAsHeadedDocument(xml) {
        return (xml, false)
      }
      return ("<page>" + xml + "</page>", true)
    }

    /// Returns `true` when `xml` starts with an XML declaration `<?xml ...?>` or
    /// its first top-level start tag has local name `TEI` (after optional BOM,
    /// whitespace, and comments).
    private static func startsAsHeadedDocument(_ xml: String) -> Bool {
      let bytes = Array(xml.utf8)
      var i = 0
      if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
        i = 3
      }
      while i < bytes.count {
        while i < bytes.count && isXMLWhitespaceByte(bytes[i]) {
          i += 1
        }
        guard i + 1 < bytes.count, bytes[i] == 0x3C else { return false }
        // Leading <?xml ...?> declaration must never be wrapped inside <page>.
        if bytes[i + 1] == 0x3F {
          return true
        }
        // Skip leading comments before checking the root start tag.
        if bytes[i + 1] == 0x21 && i + 3 < bytes.count && bytes[i + 2] == 0x2D && bytes[i + 3] == 0x2D {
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
          if !closed { return false }
          continue
        }
        // Read first start tag's name and extract its local part after any ':'.
        let nameStart = i + 1
        var nameEnd = nameStart
        while nameEnd < bytes.count {
          let c = bytes[nameEnd]
          if isXMLWhitespaceByte(c) || c == 0x3E || c == 0x2F || c == 0x3C {
            break
          }
          nameEnd += 1
        }
        guard nameEnd > nameStart else { return false }
        var localStart = nameStart
        for k in nameStart..<nameEnd where bytes[k] == 0x3A {  // ':'
          localStart = k + 1
        }
        let localLen = nameEnd - localStart
        return localLen == 3
          && bytes[localStart] == 0x54       // 'T'
          && bytes[localStart + 1] == 0x45   // 'E'
          && bytes[localStart + 2] == 0x49   // 'I'
      }
      return false
    }

    private static func isXMLWhitespaceByte(_ byte: UInt8) -> Bool {
      byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }

    // MARK: - Attribute & Value Validators

    private static let cssCommentOpenBytes: [UInt8] = [0x2F, 0x2A]   // "/*"
    private static let cssCommentCloseBytes: [UInt8] = [0x2A, 0x2F]  // "*/"
    private static let forbiddenCSSPatterns: [[UInt8]] = [
      Array("url(".utf8),
      Array("expression(".utf8),
      Array("@import".utf8),
      Array("@charset".utf8),
      Array("javascript:".utf8),
      Array("vbscript:".utf8),
      Array("data:".utf8),
      Array("behavior:".utf8),
      Array("-moz-binding".utf8),
      Array("image-set(".utf8),
      Array("-webkit-image-set(".utf8),
    ]
    private static let urnUUIDPrefixBytes: [UInt8] = Array("urn:uuid:".utf8)
    private static let httpsPrefixBytes: [UInt8] = Array("https://".utf8)
    private static let httpPrefixBytes: [UInt8] = Array("http://".utf8)

    private static func asciiLowercasedByte(_ byte: UInt8) -> UInt8 {
      (byte >= 0x41 && byte <= 0x5A) ? (byte &+ 0x20) : byte
    }

    private static func isASCIIWhitespaceByte(_ byte: UInt8) -> Bool {
      byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
    }

    private static func containsBytes(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
      let needleCount = needle.count
      guard needleCount > 0 else { return true }
      guard haystack.count >= needleCount else { return false }
      let limit = haystack.count - needleCount
      let first = needle[0]
      var i = 0
      while i <= limit {
        if haystack[i] == first {
          var j = 1
          while j < needleCount && haystack[i + j] == needle[j] {
            j += 1
          }
          if j == needleCount {
            return true
          }
        }
        i += 1
      }
      return false
    }

    private static func hasASCIICaseInsensitivePrefix(
      _ bytes: [UInt8],
      _ lowercaseASCIIPrefix: [UInt8]
    ) -> Bool {
      guard bytes.count >= lowercaseASCIIPrefix.count else { return false }
      for i in 0..<lowercaseASCIIPrefix.count {
        if asciiLowercasedByte(bytes[i]) != lowercaseASCIIPrefix[i] {
          return false
        }
      }
      return true
    }

    private static func isCSSRenditionScheme(_ scheme: String?) -> Bool {
      guard let scheme else { return true }
      let bytes = Array(scheme.utf8)
      var start = 0
      var end = bytes.count
      while start < end && isASCIIWhitespaceByte(bytes[start]) {
        start += 1
      }
      while end > start && isASCIIWhitespaceByte(bytes[end - 1]) {
        end -= 1
      }
      let len = end - start
      if len == 0 { return true }
      return len == 3
        && asciiLowercasedByte(bytes[start]) == 0x63      // 'c'
        && asciiLowercasedByte(bytes[start + 1]) == 0x73  // 's'
        && asciiLowercasedByte(bytes[start + 2]) == 0x73  // 's'
    }

    private static func validateCSSValue(
      _ value: String,
      allowNewlines: Bool,
      contextLabel: String
    ) -> String? {
      for scalar in value.unicodeScalars {
        let v = scalar.value
        if v == 0x7F || (v >= 0x80 && v <= 0x9F) || v == 0xFFFE || v == 0xFFFF {
          return "Disallowed control character in \(contextLabel)."
        }
        if v < 0x20 {
          if allowNewlines && (v == 0x09 || v == 0x0A || v == 0x0D) {
            continue
          }
          return "Disallowed control character in \(contextLabel)."
        }
      }
      let rawBytes = Array(value.utf8)
      if rawBytes.contains(0x5C) {
        return "CSS escape sequences are not allowed in \(contextLabel)."
      }
      if containsBytes(rawBytes, cssCommentOpenBytes) || containsBytes(rawBytes, cssCommentCloseBytes) {
        return "CSS comments are not allowed in \(contextLabel)."
      }
      var compactBytes: [UInt8] = []
      compactBytes.reserveCapacity(rawBytes.count)
      for byte in rawBytes {
        if isASCIIWhitespaceByte(byte) {
          continue
        }
        compactBytes.append(asciiLowercasedByte(byte))
      }
      for pattern in forbiddenCSSPatterns where containsBytes(compactBytes, pattern) {
        return "Disallowed CSS construct in \(contextLabel)."
      }
      return nil
    }

    private static func validateURIAttribute(
      _ value: String,
      name: String,
      allowPlainIdentifierTokens: Bool
    ) -> String? {
      for scalar in value.unicodeScalars {
        let v = scalar.value
        if v < 0x20 || v == 0x7F || (v >= 0x80 && v <= 0x9F) || v == 0xFFFE || v == 0xFFFF || v == 0xFEFF {
          return "Disallowed control character in \(safeToken(name)) attribute."
        }
        if scalar.properties.isWhitespace && v != 0x20 {
          return "Disallowed whitespace character in \(safeToken(name)) attribute."
        }
      }
      let rawBytes = Array(value.utf8)
      for slice in rawBytes.split(separator: 0x20, omittingEmptySubsequences: true) {
        let tokenBytes = Array(slice)
        if tokenBytes.contains(0x5C) {
          return "Disallowed URI in \(safeToken(name)) attribute."
        }
        if isAllowedURITokenBytes(tokenBytes, allowPlainIdentifier: allowPlainIdentifierTokens) {
          continue
        }
        return "Disallowed URI in \(safeToken(name)) attribute."
      }
      return nil
    }

    private static func isAllowedURITokenBytes(_ bytes: [UInt8], allowPlainIdentifier: Bool) -> Bool {
      guard !bytes.isEmpty else { return false }
      if bytes.contains(0x5C) {
        return false
      }
      if bytes[0] == 0x23 {  // '#'
        return bytes.count > 1
      }
      if bytes[0] == 0x2F {  // '/'
        return !(bytes.count >= 2 && (bytes[1] == 0x2F || bytes[1] == 0x5C))
      }
      if hasASCIICaseInsensitivePrefix(bytes, urnUUIDPrefixBytes) {
        return bytes.count > urnUUIDPrefixBytes.count
      }
      if hasASCIICaseInsensitivePrefix(bytes, httpsPrefixBytes) {
        return hasNonEmptyHTTPAuthority(bytes, prefixLength: httpsPrefixBytes.count)
      }
      if hasASCIICaseInsensitivePrefix(bytes, httpPrefixBytes) {
        return hasNonEmptyHTTPAuthority(bytes, prefixLength: httpPrefixBytes.count)
      }
      if allowPlainIdentifier {
        return isPlainIdentifierTokenBytes(bytes)
      }
      return false
    }

    private static func hasNonEmptyHTTPAuthority(_ bytes: [UInt8], prefixLength: Int) -> Bool {
      guard bytes.count > prefixLength else { return false }
      let first = bytes[prefixLength]
      return first != 0x2F && first != 0x3F && first != 0x23  // '/', '?', '#'
    }

    private static func isPlainIdentifierTokenBytes(_ bytes: [UInt8]) -> Bool {
      guard !bytes.isEmpty else { return false }
      for b in bytes {
        let isAlphaNum = (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
        let isPunct = b == 0x5F || b == 0x2D || b == 0x2E || b == 0x2C  // _ - . ,
        if !isAlphaNum && !isPunct {
          return false
        }
      }
      return true
    }

    private static func safeToken(_ raw: String) -> String {
      var out = ""
      out.reserveCapacity(min(raw.utf8.count, 64))
      for scalar in raw.unicodeScalars {
        if out.unicodeScalars.count >= 64 { break }
        if scalar.value >= 0x20 && scalar.value != 0x7F {
          out.unicodeScalars.append(scalar)
        }
      }
      return out.isEmpty ? "(empty)" : out
    }

    // MARK: - XMLParser Delegate

    private final class PolicyParserDelegate: NSObject, XMLParserDelegate {
      private struct OpenFrame {
        let isSyntheticWrapper: Bool
        let isFormula: Bool
        let isMath: Bool
        let isSemantics: Bool
        let isAnnotationXML: Bool
        let isCSSRendition: Bool
      }

      let context: Context
      let isWrappedPage: Bool
      var violation: String?
      var parseError: String?
      var sawRoot = false

      private var depth = 0
      private var formulaDepth = 0
      private var mathDepth = 0
      private var semanticsDepth = 0
      private var annotationXMLDepth = 0
      private var cssRenditionDepth = 0
      private var cssRenditionBuffer = ""
      private var stack: [OpenFrame] = []

      init(context: Context, isWrappedPage: Bool) {
        self.context = context
        self.isWrappedPage = isWrappedPage
      }

      private func fail(_ parser: XMLParser, _ reason: String) {
        if violation == nil {
          violation = reason
        }
        parser.abortParsing()
      }

      func parser(
        _ parser: XMLParser,
        didStartMappingPrefix prefix: String,
        toURI namespaceURI: String
      ) {
        guard violation == nil else { return }
        if !TEISecurityPolicy.allowedNamespaces.contains(namespaceURI) {
          fail(parser, "Disallowed XML namespace: \(TEISecurityPolicy.safeToken(namespaceURI)).")
        }
      }

      func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
      ) {
        guard violation == nil else { return }
        let ns = namespaceURI ?? ""

        if isWrappedPage && stack.isEmpty && elementName == "page" && ns.isEmpty && attributeDict.isEmpty {
          stack.append(
            OpenFrame(
              isSyntheticWrapper: true,
              isFormula: false,
              isMath: false,
              isSemantics: false,
              isAnnotationXML: false,
              isCSSRendition: false
            ))
          return
        }

        depth += 1
        if depth > TEISecurityPolicy.maxNestingDepth {
          fail(parser, "XML nesting depth exceeds the maximum allowed (\(TEISecurityPolicy.maxNestingDepth)).")
          return
        }

        let isTEINS = ns.isEmpty || ns == TEISecurityPolicy.teiNamespace
        if !sawRoot {
          sawRoot = true
          switch context {
          case .document:
            guard isTEINS && elementName == "TEI" else {
              fail(parser, "TEI document must have a <TEI> root element.")
              return
            }
          case .header:
            guard isTEINS && elementName == "teiHeader" else {
              fail(parser, "TEI header must have a <teiHeader> root element.")
              return
            }
          case .sense:
            guard isTEINS && elementName == "sense" else {
              fail(parser, "Sense markup must have a <sense> root element.")
              return
            }
          case .translation:
            guard isTEINS && elementName == "def" else {
              fail(parser, "Translation markup must have a <def> root element.")
              return
            }
          case .page:
            break
          }
        }

        var isFormula = false
        var isMath = false
        var isSemantics = false
        var isAnnotationXML = false
        var isCSSRendition = false

        if isTEINS {
          if annotationXMLDepth > 0 {
            guard ns == TEISecurityPolicy.teiNamespace && elementName == "gap" else {
              fail(parser, "Disallowed element <\(TEISecurityPolicy.safeToken(elementName))> inside MathML annotation-xml.")
              return
            }
          } else if mathDepth > 0 {
            fail(parser, "Disallowed TEI element <\(TEISecurityPolicy.safeToken(elementName))> inside MathML.")
            return
          } else if context == .header {
            if depth > 1 && elementName == "teiHeader" {
              fail(parser, "Nested <teiHeader> element is not allowed.")
              return
            }
            guard TEISecurityPolicy.allowedHeaderTEIElements.contains(elementName) else {
              fail(parser, "Disallowed TEI header element: <\(TEISecurityPolicy.safeToken(elementName))>.")
              return
            }
          } else {
            guard TEISecurityPolicy.allowedTEIElements.contains(elementName) else {
              fail(parser, "Disallowed TEI element: <\(TEISecurityPolicy.safeToken(elementName))>.")
              return
            }
          }
          isFormula = (elementName == "formula")
          isCSSRendition = (elementName == "rendition")
            && TEISecurityPolicy.isCSSRenditionScheme(attributeDict["scheme"])
        } else if ns == TEISecurityPolicy.mathMLNamespace {
          guard formulaDepth > 0 else {
            fail(parser, "MathML element <\(TEISecurityPolicy.safeToken(elementName))> is only allowed inside <formula>.")
            return
          }
          if elementName == "annotation-xml" {
            guard semanticsDepth > 0, attributeDict["encoding"] == "application/tei+xml" else {
              fail(parser, "Disallowed MathML element: <annotation-xml>.")
              return
            }
            isAnnotationXML = true
          } else {
            guard TEISecurityPolicy.allowedMathMLElements.contains(elementName) else {
              fail(parser, "Disallowed MathML element: <\(TEISecurityPolicy.safeToken(elementName))>.")
              return
            }
            if elementName != "math" && mathDepth == 0 {
              fail(parser, "MathML element <\(TEISecurityPolicy.safeToken(elementName))> must appear inside <math>.")
              return
            }
            isMath = (elementName == "math")
            isSemantics = (elementName == "semantics")
          }
        } else {
          fail(parser, "Disallowed XML namespace: \(TEISecurityPolicy.safeToken(ns)).")
          return
        }

        if let attrViolation = validateAttributes(attributeDict) {
          fail(parser, attrViolation)
          return
        }
        if ns == TEISecurityPolicy.mathMLNamespace,
          let mathAttrViolation = validateMathMLAttributes(attributeDict, elementName: elementName)
        {
          fail(parser, mathAttrViolation)
          return
        }

        if isFormula { formulaDepth += 1 }
        if isMath { mathDepth += 1 }
        if isSemantics { semanticsDepth += 1 }
        if isAnnotationXML { annotationXMLDepth += 1 }
        if isCSSRendition {
          if cssRenditionDepth == 0 { cssRenditionBuffer = "" }
          cssRenditionDepth += 1
        }
        stack.append(
          OpenFrame(
            isSyntheticWrapper: false,
            isFormula: isFormula,
            isMath: isMath,
            isSemantics: isSemantics,
            isAnnotationXML: isAnnotationXML,
            isCSSRendition: isCSSRendition
          ))
      }

      func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard violation == nil else { return }
        if cssRenditionDepth > 0 {
          cssRenditionBuffer.append(string)
        }
      }

      func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard violation == nil else { return }
        if cssRenditionDepth > 0 {
          cssRenditionBuffer.append(String(decoding: CDATABlock, as: UTF8.self))
        }
      }

      func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
      ) {
        guard violation == nil, let frame = stack.popLast() else { return }
        if !frame.isSyntheticWrapper { depth -= 1 }
        if frame.isFormula { formulaDepth -= 1 }
        if frame.isMath { mathDepth -= 1 }
        if frame.isSemantics { semanticsDepth -= 1 }
        if frame.isAnnotationXML { annotationXMLDepth -= 1 }
        if frame.isCSSRendition {
          cssRenditionDepth -= 1
          if cssRenditionDepth == 0 {
            let css = cssRenditionBuffer
            cssRenditionBuffer = ""
            if let cssViolation = TEISecurityPolicy.validateCSSValue(
              css,
              allowNewlines: true,
              contextLabel: "TEI rendition CSS"
            ) {
              fail(parser, cssViolation)
            }
          }
        }
      }

      func parser(
        _ parser: XMLParser,
        foundProcessingInstructionWithTarget target: String,
        data: String?
      ) {
        fail(parser, "XML processing instructions are not allowed.")
      }

      func parser(
        _ parser: XMLParser,
        foundNotationDeclarationWithName name: String,
        publicID: String?,
        systemID: String?
      ) {
        fail(parser, "XML document type and entity declarations are not allowed.")
      }

      func parser(
        _ parser: XMLParser,
        foundUnparsedEntityDeclarationWithName name: String,
        publicID: String?,
        systemID: String?,
        notationName: String?
      ) {
        fail(parser, "XML document type and entity declarations are not allowed.")
      }

      func parser(
        _ parser: XMLParser,
        foundAttributeDeclarationWithName attributeName: String,
        forElement elementName: String,
        type: String?,
        defaultValue: String?
      ) {
        fail(parser, "XML document type and entity declarations are not allowed.")
      }

      func parser(
        _ parser: XMLParser,
        foundElementDeclarationWithName elementName: String,
        model: String
      ) {
        fail(parser, "XML document type and entity declarations are not allowed.")
      }

      func parser(
        _ parser: XMLParser,
        foundInternalEntityDeclarationWithName name: String,
        value: String?
      ) {
        fail(parser, "XML document type and entity declarations are not allowed.")
      }

      func parser(
        _ parser: XMLParser,
        foundExternalEntityDeclarationWithName name: String,
        publicID: String?,
        systemID: String?
      ) {
        fail(parser, "XML document type and entity declarations are not allowed.")
      }

      func parser(_ parser: XMLParser, parseErrorOccurred parseError: any Error) {
        if violation == nil && self.parseError == nil {
          self.parseError = "The document is not well-formed XML."
        }
      }

      func parser(_ parser: XMLParser, validationErrorOccurred validationError: any Error) {
        if violation == nil && self.parseError == nil {
          self.parseError = "The document is not valid XML."
        }
      }

      private func validateMathMLAttributes(_ attributes: [String: String], elementName: String) -> String? {
        for (name, value) in attributes {
          if name == "xmlns" || name.hasPrefix("xmlns:") || name.contains(":") {
            continue
          }
          guard TEISecurityPolicy.allowedMathMLAttributes.contains(name) else {
            return "Disallowed MathML attribute: \(TEISecurityPolicy.safeToken(name))."
          }
          switch name {
          case "open", "close", "separators":
            guard elementName == "mfenced" else {
              return "Disallowed MathML attribute '\(TEISecurityPolicy.safeToken(name))' on <\(TEISecurityPolicy.safeToken(elementName))>."
            }
          case "notation":
            guard elementName == "menclose" else {
              return "Disallowed MathML attribute 'notation' on <\(TEISecurityPolicy.safeToken(elementName))>."
            }
            let tokens = value.split(whereSeparator: \.isWhitespace)
            for token in tokens {
              let validToken = token.utf8.allSatisfy { b in
                (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) || b == 0x2D
              }
              guard validToken else {
                return "Invalid MathML menclose notation token: \(TEISecurityPolicy.safeToken(String(token)))."
              }
            }
          case "encoding":
            guard elementName == "annotation" || elementName == "annotation-xml" else {
              return "Disallowed MathML attribute 'encoding' on <\(TEISecurityPolicy.safeToken(elementName))>."
            }
          default:
            break
          }
        }
        return nil
      }

      private func validateAttributes(_ attributes: [String: String]) -> String? {
        for (name, value) in attributes {
          for scalar in value.unicodeScalars {
            let v = scalar.value
            if v == 0x7F || (v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D) {
              return "Disallowed control character in \(TEISecurityPolicy.safeToken(name)) attribute."
            }
          }

          if name == "xmlns" || name.hasPrefix("xmlns:") {
            if !TEISecurityPolicy.allowedNamespaces.contains(value) {
              return "Disallowed XML namespace: \(TEISecurityPolicy.safeToken(value))."
            }
            continue
          }

          if name.contains(":") {
            guard TEISecurityPolicy.allowedPrefixedAttributes.contains(name) else {
              return "Disallowed prefixed attribute: \(TEISecurityPolicy.safeToken(name))."
            }
            continue
          }

          let lower = name.lowercased()
          if lower.hasPrefix("on") {
            return "Event handler attribute is not allowed: \(TEISecurityPolicy.safeToken(name))."
          }
          if TEISecurityPolicy.blockedAttributeNames.contains(lower) {
            return "Disallowed attribute: \(TEISecurityPolicy.safeToken(name))."
          }
          if lower == "style" {
            if let reason = TEISecurityPolicy.validateCSSValue(
              value,
              allowNewlines: false,
              contextLabel: "style attribute"
            ) {
              return reason
            }
          } else if TEISecurityPolicy.strictURIAttributeNames.contains(lower) {
            if let reason = TEISecurityPolicy.validateURIAttribute(
              value,
              name: name,
              allowPlainIdentifierTokens: false
            ) {
              return reason
            }
          } else if lower == "ana" {
            if let reason = TEISecurityPolicy.validateURIAttribute(
              value,
              name: name,
              allowPlainIdentifierTokens: true
            ) {
              return reason
            }
          }
        }
        return nil
      }
    }
  }
#endif
