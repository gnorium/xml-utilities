#if SERVER
  import Foundation

  /// Deterministic, immutable snapshot tokens for rendered TEI pages.
  /// Used to pin word glosses, element glosses, and lazy `?part=zones` fetches
  /// to the exact page generation shown in the DOM without external crypto
  /// dependencies.
  public enum TEIPageSnapshot {
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    /// Deterministic, immutable page snapshot token (`"v2:<32-hex-sha256>"`)
    /// covering:
    /// 1. Canonical image service ID
    /// 2. Effective page markup UTF-8 bytes (and stored page markup UTF-8 bytes)
    /// 3. Effective document language and page-level inherited `xml:lang`
    /// 4. Inherited `xml:space` state at page start and end
    /// 5. Sorted canonical in-scope namespace bindings `(prefix, uri)`
    /// 6. Ordered ancestor rendering context stack (names + inherited attributes)
    /// 7. Exact finite IEEE-754 zone/text-block coordinates (normalized zero,
    ///    hex `bitPattern`) and page ink
    /// 8. Sorted effective renditions and ordered header context
    ///    (`profileDesc`, `langUsage`, `taxonomy`, `tagsDecl`).
    public static func token(of page: TEIPage, header: String? = nil) -> String {
      var hasher = SHA256()

      // 1. Canonical image service ID
      feed(TEIRenderer.serviceID(ofFacsimile: page.facsimileURL), into: &hasher)

      // 2. Exact effective page markup and stored markup UTF-8 bytes
      feed(page.effectiveMarkup, into: &hasher)
      feed(page.markup, into: &hasher)

      // 3. Document language and inherited page-level xml:lang
      feed(page.documentLanguage, into: &hasher)
      feedOptional(page.inheritedLang, into: &hasher)

      // 4. Inherited xml:space state and word-join continuation flags at page boundaries
      feedOptional(page.inheritedSpace, into: &hasher)
      feed(page.leadingSpacePreserved ? "1" : "0", into: &hasher)
      feed(page.trailingSpacePreserved ? "1" : "0", into: &hasher)
      feed(page.joinsPrevious ? "1" : "0", into: &hasher)
      feed(page.joinsNext ? "1" : "0", into: &hasher)

      // 5. Sorted canonical in-scope namespace bindings (prefix, uri)
      let sortedBindings = page.namespaceBindings.sorted { lhs, rhs in
        if !XMLFormatter.bytesEqual(lhs.prefix, rhs.prefix) {
          return lhs.prefix.utf8.lexicographicallyPrecedes(rhs.prefix.utf8)
        }
        return lhs.uri.utf8.lexicographicallyPrecedes(rhs.uri.utf8)
      }
      var bindingsField = ""
      for binding in sortedBindings {
        bindingsField += "\(binding.prefix.utf8.count):\(binding.prefix)=\(binding.uri.utf8.count):\(binding.uri)\n"
      }
      feed(bindingsField, into: &hasher)

      // 6. Ordered ancestor rendering context stack and cross-page choice resolutions
      var ancestorsField = "\(page.ancestorContext.count)\n"
      for entry in page.ancestorContext {
        ancestorsField += "\(entry.utf8.count):\(entry)\n"
      }
      feed(ancestorsField, into: &hasher)
      var choicesField = "\(page.unclosedChoices.count)\n"
      for choice in page.unclosedChoices {
        let idxText = choice.selectedChildIndex.map(String.init) ?? "nil"
        choicesField += "\(idxText)|\(choice.alternative.utf8.count):\(choice.alternative)\n"
      }
      feed(choicesField, into: &hasher)

      // Page-level ink
      feedOptional(page.ink, into: &hasher)

      // 7. Sorted page-scoped zones entries with exact hex bitPattern coordinates
      let effectiveZoneKeys: [String]
      if let ownZoneIDs = page.ownZoneIDs {
        effectiveZoneKeys = page.zones.keys.filter { ownZoneIDs.contains($0) }.sorted {
          $0.utf8.lexicographicallyPrecedes($1.utf8)
        }
      } else {
        effectiveZoneKeys = page.zones.keys.sorted {
          $0.utf8.lexicographicallyPrecedes($1.utf8)
        }
      }
      var zonesField = ""
      for id in effectiveZoneKeys {
        guard let zone = page.zones[id] else { continue }
        zonesField += "\(id.utf8.count):\(id)|"
        zonesField += "\(formatCoordinate(zone.ulx)),\(formatCoordinate(zone.uly)),"
        zonesField += "\(formatCoordinate(zone.lrx)),\(formatCoordinate(zone.lry))|"
        zonesField += "\(formatCoordinate(zone.surfaceULX)),\(formatCoordinate(zone.surfaceULY)),"
        zonesField += "\(formatCoordinate(zone.surfaceLRX)),\(formatCoordinate(zone.surfaceLRY))|"
        zonesField += "\(zone.type.utf8.count):\(zone.type)|"
        zonesField += "\(zone.rendition.utf8.count):\(zone.rendition)|"
        zonesField += "\(zone.surfaceRendition.utf8.count):\(zone.surfaceRendition)"
        if !zone.points.isEmpty {
          zonesField += "|\(zone.points.map(formatCoordinate).joined(separator: ","))"
        }
        zonesField += "\n"
      }
      feed(zonesField, into: &hasher)

      // Text block geometry, layout, pixel dimensions, body, and surface bounds
      let textBlockField: String
      if let block = page.textBlock {
        let pointsText = block.points.map(formatCoordinate).joined(separator: ",")
        let fractionsText = block.fractions.map(formatCoordinate).joined(separator: ",")
        let boundsText = [block.surfaceULX, block.surfaceULY, block.surfaceLRX, block.surfaceLRY]
          .map(formatCoordinate)
          .joined(separator: ",")
        let metricsText = [block.frameWidth, block.frameHeight, block.body]
          .map(formatCoordinate)
          .joined(separator: ",")
        // Identical layout bytes can resolve to different zones under different
        // surface bindings. Derived blocks also take their side from the label.
        let prefixes = block.namespaceBindings.keys.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        var context = "\(block.id.utf8.count):\(block.id)|\(block.recto ? "r" : "v")|"
        for prefix in prefixes {
          let uri = block.namespaceBindings[prefix] ?? ""
          context += "\(prefix.utf8.count):\(prefix)=\(uri.utf8.count):\(uri)\n"
        }
        textBlockField =
          "1|\(context.utf8.count):\(context)|\(block.derived ? "1" : "0")|\(pointsText)|\(fractionsText)|\(metricsText)|"
          + "\(block.layout.utf8.count):\(block.layout)|\(boundsText)|"
          + "\(block.surfaceRendition.utf8.count):\(block.surfaceRendition)"
      } else {
        textBlockField = "0"
      }
      feed(textBlockField, into: &hasher)

      // 8. Sorted effective renditions
      var renditionsField = ""
      if !page.exactRenditions.isEmpty {
        let sortedEntries = page.exactRenditions.values.sorted {
          $0.id.utf8.lexicographicallyPrecedes($1.id.utf8)
        }
        for entry in sortedEntries {
          renditionsField += "\(entry.id.utf8.count):\(entry.id)=\(entry.tokens.utf8.count):\(entry.tokens)\n"
        }
      } else {
        for id in page.renditions.keys.sorted(by: { $0.utf8.lexicographicallyPrecedes($1.utf8) }) {
          let declaration = page.renditions[id] ?? ""
          renditionsField += "\(id.utf8.count):\(id)=\(declaration.utf8.count):\(declaration)\n"
        }
      }
      feed(renditionsField, into: &hasher)

      // 9. Optional header semantic context (profileDesc, langUsage, taxonomy, tagsDecl)
      feed(headerSlice(of: header), into: &hasher)

      let digest = hasher.finalize()
      return "v2:" + hexString(digest.prefix(16))
    }

    private static func feed(_ field: String, into hasher: inout SHA256) {
      hasher.update("\(field.utf8.count):")
      hasher.update(field)
      hasher.update("\n")
    }

    private static func feedOptional(_ field: String?, into hasher: inout SHA256) {
      if let field {
        feed("1:\(field)", into: &hasher)
      } else {
        feed("0", into: &hasher)
      }
    }

    private static func formatCoordinate(_ value: Double) -> String {
      if value.isNaN { return "nan" }
      if value.isInfinite { return value > 0 ? "+inf" : "-inf" }
      let normalized = value == 0 ? 0.0 : value
      return String(normalized.bitPattern, radix: 16)
    }

    private static let headerContextElements: Set<String> = [
      "profileDesc", "langUsage", "taxonomy", "tagsDecl",
    ]

    private static func headerSlice(of header: String?) -> String {
      guard let header, !header.isEmpty else { return "" }
      let scope: String
      let exactScopeBindings: [TEIMarkup.NamespaceBinding]
      if let headerSpan = TEIMarkup.elementSpans(named: "teiHeader", in: header, teiOnly: true).first {
        scope = String(header[headerSpan.full])
        exactScopeBindings = headerSpan.exactOuterBindings
      } else {
        scope = header
        exactScopeBindings = []
      }
      // Collect profileDesc, langUsage, taxonomy, and tagsDecl in document order
      // while preserving inherited namespace bindings from outside <teiHeader>.
      var ns = TEIMarkup.NamespaceStack(exactBindings: exactScopeBindings)
      var items: [(name: String, xml: String)] = []
      var openName: String?
      var openStart: String.Index?
      var openDepth = 0

      for range in TEIMarkup.tagRanges(in: scope) {
        let token = scope[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if openName == nil {
          if info.isClosing {
            ns.pop(rawName: info.rawName, localName: info.name)
            continue
          }
          if ns.frames.count >= TEIMarkup.maxNestingDepth { break }
          let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
          let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
          let parsedAttrs = hasXML ? TEIMarkup.attributes(in: token) : nil
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
          if isTEI && headerContextElements.contains(info.name) {
            if info.isSelfClosing {
              items.append((info.name, String(scope[range])))
              continue
            }
            openName = info.name
            openStart = range.lowerBound
            openDepth = 1
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
            continue
          }
          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        } else if info.isClosing {
          let isTEI = ns.isTEI(prefix: info.prefix)
          let matchesOpen = isTEI && info.name == openName
          ns.pop(rawName: info.rawName, localName: info.name)
          if matchesOpen {
            openDepth -= 1
            if openDepth == 0, let name = openName, let start = openStart {
              items.append((name, String(scope[start..<range.upperBound])))
              openName = nil
              openStart = nil
            }
          }
        } else {
          if ns.frames.count >= TEIMarkup.maxNestingDepth { break }
          let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
          let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
          let parsedAttrs = hasXML ? TEIMarkup.attributes(in: token) : nil
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
          if isTEI && info.name == openName && !info.isSelfClosing {
            openDepth += 1
          }
          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        }
      }
      guard !items.isEmpty else { return "" }
      var out = "hdr:\(items.count)\n"
      for item in items {
        out += "\(item.name.utf8.count):\(item.name)=\(item.xml.utf8.count):\(item.xml)\n"
      }
      return out
    }

    private static func hexString<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
      var out: [UInt8] = []
      for byte in bytes {
        out.append(hexDigits[Int(byte >> 4)])
        out.append(hexDigits[Int(byte & 0x0F)])
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Full 64-character lowercase SHA-256 hex digest of UTF-8 string (RFC 6234).
    static func sha256Hex(_ input: String) -> String {
      var hasher = SHA256()
      hasher.update(input)
      return hexString(hasher.finalize())
    }

    /// Self-contained RFC 6234 / FIPS 180-4 SHA-256 implementation with zero
    /// external dependencies.
    private struct SHA256 {
      private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
      ]

      private var h0: UInt32 = 0x6a09e667
      private var h1: UInt32 = 0xbb67ae85
      private var h2: UInt32 = 0x3c6ef372
      private var h3: UInt32 = 0xa54ff53a
      private var h4: UInt32 = 0x510e527f
      private var h5: UInt32 = 0x9b05688c
      private var h6: UInt32 = 0x1f83d9ab
      private var h7: UInt32 = 0x5be0cd19

      private var buffer: [UInt8] = Array(repeating: 0, count: 64)
      private var bufferCount: Int = 0
      private var totalBytes: UInt64 = 0

      mutating func update(_ string: String) {
        update(string.utf8)
      }

      mutating func update<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
        for byte in bytes {
          buffer[bufferCount] = byte
          bufferCount += 1
          totalBytes &+= 1
          if bufferCount == 64 {
            compressBlock()
            bufferCount = 0
          }
        }
      }

      mutating func finalize() -> [UInt8] {
        let bitLength = totalBytes &* 8
        buffer[bufferCount] = 0x80
        bufferCount += 1
        if bufferCount > 56 {
          while bufferCount < 64 {
            buffer[bufferCount] = 0
            bufferCount += 1
          }
          compressBlock()
          bufferCount = 0
        }
        while bufferCount < 56 {
          buffer[bufferCount] = 0
          bufferCount += 1
        }
        for shift in stride(from: 56, through: 0, by: -8) {
          buffer[bufferCount] = UInt8(truncatingIfNeeded: bitLength >> shift)
          bufferCount += 1
        }
        compressBlock()
        bufferCount = 0

        var out = Array<UInt8>(repeating: 0, count: 32)
        let words = [h0, h1, h2, h3, h4, h5, h6, h7]
        for (index, word) in words.enumerated() {
          let base = index * 4
          out[base] = UInt8(truncatingIfNeeded: word >> 24)
          out[base + 1] = UInt8(truncatingIfNeeded: word >> 16)
          out[base + 2] = UInt8(truncatingIfNeeded: word >> 8)
          out[base + 3] = UInt8(truncatingIfNeeded: word)
        }
        return out
      }

      @inline(__always)
      private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
      }

      private mutating func compressBlock() {
        var w = Array<UInt32>(repeating: 0, count: 64)
        for i in 0..<16 {
          let base = i * 4
          w[i] =
            (UInt32(buffer[base]) << 24)
            | (UInt32(buffer[base + 1]) << 16)
            | (UInt32(buffer[base + 2]) << 8)
            | UInt32(buffer[base + 3])
        }
        for i in 16..<64 {
          let w15 = w[i - 15]
          let w2 = w[i - 2]
          let s0 = Self.rotr(w15, 7) ^ Self.rotr(w15, 18) ^ (w15 >> 3)
          let s1 = Self.rotr(w2, 17) ^ Self.rotr(w2, 19) ^ (w2 >> 10)
          w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }

        var a = h0
        var b = h1
        var c = h2
        var d = h3
        var e = h4
        var f = h5
        var g = h6
        var h = h7

        for i in 0..<64 {
          let s1 = Self.rotr(e, 6) ^ Self.rotr(e, 11) ^ Self.rotr(e, 25)
          let ch = (e & f) ^ ((~e) & g)
          let temp1 = h &+ s1 &+ ch &+ Self.k[i] &+ w[i]
          let s0 = Self.rotr(a, 2) ^ Self.rotr(a, 13) ^ Self.rotr(a, 22)
          let maj = (a & b) ^ (a & c) ^ (b & c)
          let temp2 = s0 &+ maj

          h = g
          g = f
          f = e
          e = d &+ temp1
          d = c
          c = b
          b = a
          a = temp1 &+ temp2
        }

        h0 &+= a
        h1 &+= b
        h2 &+= c
        h3 &+= d
        h4 &+= e
        h5 &+= f
        h6 &+= g
        h7 &+= h
      }
    }
  }
#endif
