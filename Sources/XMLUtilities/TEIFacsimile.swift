#if SERVER
  import Foundation

  /// Where a figure or a decorated initial sits on its page: a TEI `<zone>`
  /// of a `<surface>` in the document's `<facsimile>`, named from the
  /// element by `facs="#…"` (gnorium-python recognition `facsimile.py`;
  /// FIGURES.md §1.1). The recognition's surfaces declare the 0–1000 space
  /// the model boxes in as their own extent, so a zone is resolution-free.
  public struct TEIZone: Sendable, Equatable {
    public let id: String
    /// Its corners, in its surface's coordinates.
    public let ulx: Double
    public let uly: Double
    public let lrx: Double
    public let lry: Double
    /// Its surface's extent, corner to corner.
    public let surfaceULX: Double
    public let surfaceULY: Double
    public let surfaceLRX: Double
    public let surfaceLRY: Double
    /// Its `@type` (`figure`, `initial`, `fill`…; "" where none) and
    /// `@rendition`, and its `<surface>`'s `@rendition` (`#ground-…`).
    public let type: String
    public let rendition: String
    public let surfaceRendition: String

    public init(
      id: String, ulx: Double, uly: Double, lrx: Double, lry: Double, surfaceULX: Double = 0,
      surfaceULY: Double = 0, surfaceLRX: Double = 1000, surfaceLRY: Double = 1000, type: String = "",
      rendition: String = "", surfaceRendition: String = ""
    ) {
      self.id = id
      self.ulx = ulx
      self.uly = uly
      self.lrx = lrx
      self.lry = lry
      self.surfaceULX = surfaceULX
      self.surfaceULY = surfaceULY
      self.surfaceLRX = surfaceLRX
      self.surfaceLRY = surfaceLRY
      self.type = type
      self.rendition = rendition
      self.surfaceRendition = surfaceRendition
    }

    /// The region in normalized `[0, 1]` surface coordinates, computed via
    /// `(x - surfaceULX) / (surfaceLRX - surfaceULX)` and
    /// `(y - surfaceULY) / (surfaceLRY - surfaceULY)`. Nil when the surface
    /// extent is non-finite or degenerate (`lrx <= ulx` or `lry <= uly`), or
    /// when the box coordinates are non-finite, degenerate, or out of bounds.
    public var normalizedBox: (left: Double, top: Double, right: Double, bottom: Double)? {
      Self.validBox(
        ulx: ulx, uly: uly, lrx: lrx, lry: lry,
        surfaceULX: surfaceULX, surfaceULY: surfaceULY, surfaceLRX: surfaceLRX, surfaceLRY: surfaceLRY)
    }

    /// The region as a clockwise 4-corner normalized `[0, 1]` polygon
    /// `[left, top, right, top, right, bottom, left, bottom]`, or `nil` when
    /// `normalizedBox` is invalid.
    public var normalizedPolygon: [Double]? {
      guard let box = normalizedBox else { return nil }
      return [box.left, box.top, box.right, box.top, box.right, box.bottom, box.left, box.bottom]
    }

    static func validBox(
      ulx: Double, uly: Double, lrx: Double, lry: Double,
      surfaceULX: Double, surfaceULY: Double, surfaceLRX: Double, surfaceLRY: Double
    ) -> (left: Double, top: Double, right: Double, bottom: Double)? {
      guard let width = TEIFacsimile.validSurfaceSpan(surfaceULX, surfaceLRX),
        let height = TEIFacsimile.validSurfaceSpan(surfaceULY, surfaceLRY),
        TEIFacsimile.isBoundedCoordinate(ulx), TEIFacsimile.isBoundedCoordinate(uly),
        TEIFacsimile.isBoundedCoordinate(lrx), TEIFacsimile.isBoundedCoordinate(lry),
        lrx > ulx, lry > uly,
        ulx >= surfaceULX, uly >= surfaceULY, lrx <= surfaceLRX, lry <= surfaceLRY
      else { return nil }
      let left = (ulx - surfaceULX) / width
      let top = (uly - surfaceULY) / height
      let right = (lrx - surfaceULX) / width
      let bottom = (lry - surfaceULY) / height
      guard left.isFinite, top.isFinite, right.isFinite, bottom.isFinite,
        left >= 0, top >= 0, right <= 1, bottom <= 1,
        right > left, bottom > top
      else { return nil }
      return (left, top, right, bottom)
    }

    /// The region as percentages of its surface: its left and top edge, its
    /// width and height, as a IIIF Image API `pct:` region takes them.
    /// Returns `(0, 0, 0, 0)` when coordinates or derived percentages are
    /// non-finite, unbounded, or fall outside the surface.
    public var percent: (x: Double, y: Double, width: Double, height: Double) {
      Self.validPercent(
        ulx: ulx, uly: uly, lrx: lrx, lry: lry,
        surfaceULX: surfaceULX, surfaceULY: surfaceULY, surfaceLRX: surfaceLRX, surfaceLRY: surfaceLRY)
        ?? (0, 0, 0, 0)
    }

    static func validPercent(
      ulx: Double, uly: Double, lrx: Double, lry: Double,
      surfaceULX: Double, surfaceULY: Double, surfaceLRX: Double, surfaceLRY: Double
    ) -> (x: Double, y: Double, width: Double, height: Double)? {
      guard validBox(
        ulx: ulx, uly: uly, lrx: lrx, lry: lry,
        surfaceULX: surfaceULX, surfaceULY: surfaceULY, surfaceLRX: surfaceLRX, surfaceLRY: surfaceLRY) != nil,
        let width = TEIFacsimile.validSurfaceSpan(surfaceULX, surfaceLRX),
        let height = TEIFacsimile.validSurfaceSpan(surfaceULY, surfaceLRY)
      else { return nil }
      let x = (ulx - surfaceULX) / width * 100
      let y = (uly - surfaceULY) / height * 100
      let w = (lrx - ulx) / width * 100
      let h = (lry - uly) / height * 100
      guard x.isFinite, y.isFinite, w.isFinite, h.isFinite,
        x >= 0, y >= 0, w > 0, h > 0, w <= 100, h <= 100,
        x + w <= 100 + 1e-9, y + h <= 100 + 1e-9
      else { return nil }
      return (x, y, w, h)
    }

    /// Its corners as a zone writes them: "ulx uly lrx lry".
    public var corners: String {
      [ulx, uly, lrx, lry].map(Self.number).joined(separator: " ")
    }

    static func number(_ value: Double) -> String {
      guard value.isFinite else { return "0" }
      if let exact = Int(exactly: value) { return String(exact) }
      return String(value)
    }
  }

  /// A page's main text block on its scan, as the recognition measured it
  /// (gnorium-python `layout_measure.zone_corners`, placed by
  /// `facsimile.place_text_block`; user, 2026-10-13, 2026-10-14): its four
  /// corners, clockwise from the top-left and carrying the page's skew, a
  /// polygon zone (`type="textblock"`, TEI `@points`) of the page's
  /// surface, whose graphic gives the scan's size in pixels (the 0–1000
  /// space keeps no proportions), and whose style gives the type the block
  /// is set in, the scan's pixels per em (`font-size:…px`). Its printed
  /// text only, never its marginalia. Measured by tools, never written by
  /// the model.
  public struct TEITextBlock: Sendable, Equatable {
    public let id: String
    /// The corners, x and y in turn, in its surface's coordinates.
    public let points: [Double]
    /// Its surface's extent, corner to corner.
    public let surfaceULX: Double
    public let surfaceULY: Double
    public let surfaceLRX: Double
    public let surfaceLRY: Double
    /// The scan's size in pixels, its surface's graphic's (0: not given).
    public let frameWidth: Double
    public let frameHeight: Double
    /// Its surface's image and label: which page it is of.
    public let frameURL: String
    public let label: String
    /// The type it is set in: the scan's pixels per em (0: not measured).
    public let body: Double
    /// Whether it is derived, not measured (`subtype="derived"`,
    /// gnorium-python `facsimile.DERIVED`): a page that sets no main text
    /// (an owner's label alone) has the work's type area placed on its scan as
    /// the edition sets it, centered at its pixels per em
    /// (`layout_measure.derived_corners`). The overlay lays it on the
    /// rendered type area itself, whole.
    public let derived: Bool
    /// The scan's measured layout on the same surface, as the tools wrote
    /// it (gnorium-python `facsimile.layout_zones`, user, 2026-10-14): its
    /// blocks, their lines and the lines' words, flat zones in reading
    /// order after the text block's (`type="block"` with its subtype `main`
    /// or `marginalia`, `type="line"`, `type="word"`; a line is the block's
    /// before it, a word the line's), each its four corners, a line's
    /// holding its baseline's `<path type="baseline">`, a word's zone
    /// with its id, which its `<w>`'s `@facs` names (user, 2026-10-15:
    /// `TEIWord.zones`). Kept with the text block wherever its surface is
    /// written; "" where none was measured. Never written by the model.
    public let layout: String
    /// Its `<surface>`'s `@rendition` (`#ground-…`; "" where none).
    public let surfaceRendition: String
    private let leaf: Leaf?

    public init(
      id: String, points: [Double], surfaceULX: Double = 0, surfaceULY: Double = 0, surfaceLRX: Double = 1000,
      surfaceLRY: Double = 1000, frameWidth: Double = 0, frameHeight: Double = 0, frameURL: String = "",
      label: String = "", body: Double = 0, derived: Bool = false, layout: String = "", surfaceRendition: String = ""
    ) {
      self.id = id
      self.points = points
      self.surfaceULX = surfaceULX
      self.surfaceULY = surfaceULY
      self.surfaceLRX = surfaceLRX
      self.surfaceLRY = surfaceLRY
      self.frameWidth = frameWidth
      self.frameHeight = frameHeight
      self.frameURL = frameURL
      self.label = label
      self.body = body
      self.derived = derived
      self.layout = layout
      self.leaf = Leaf(in: layout)
      self.surfaceRendition = surfaceRendition
    }

    /// The corners as fractions of the page, x and y in turn: where they
    /// are on the scan whatever its resolution. Empty when the surface span
    /// or any point is non-finite or out of bounds.
    public var fractions: [Double] {
      TEIFacsimile.normalizedCoordinates(
        points, surfaceULX: surfaceULX, surfaceULY: surfaceULY, surfaceLRX: surfaceLRX, surfaceLRY: surfaceLRY)
        ?? []
    }

    /// Its measure and height in the scan's pixels: its top edge's length
    /// and its left edge's. Nil where the scan's size is not given or invalid.
    public var size: (measure: Double, height: Double)? {
      guard TEIFacsimile.isValidDimension(frameWidth), TEIFacsimile.isValidDimension(frameHeight),
        points.count == 8
      else { return nil }
      let corners = fractions
      guard corners.count == 8 else { return nil }
      func length(_ a: Int, _ b: Int) -> Double {
        let dx = (corners[2 * b] - corners[2 * a]) * frameWidth
        let dy = (corners[2 * b + 1] - corners[2 * a + 1]) * frameHeight
        return (dx * dx + dy * dy).squareRoot()
      }
      let measure = length(0, 1)
      let height = length(0, 3)
      guard measure.isFinite, height.isFinite, measure > 0, height > 0 else { return nil }
      return (measure, height)
    }

    /// The page as its own work type area, in its own type's em (`body`): its
    /// main text block's measure and height, and its leaf's margins
    /// (`margins`: its head and foot, of its sides the narrower its inner,
    /// user, 2026-10-28); where it keeps no leaf, its side margin on every
    /// side (half the scan's width less the measure). Nil where its size or
    /// its type is not given.
    public var typeArea: TEIWorkTypeArea? {
      guard TEIFacsimile.isValidDimension(body), let size else { return nil }
      let measure = size.measure / body
      let height = size.height / body
      let width = frameWidth / body
      guard measure.isFinite, height.isFinite, width.isFinite else { return nil }
      if let margins {
        let head = margins.head / body
        let foot = margins.foot / body
        let inner = min(margins.left, margins.right) / body
        let outer = max(margins.left, margins.right) / body
        guard head.isFinite, foot.isFinite, inner.isFinite, outer.isFinite else { return nil }
        return TEIWorkTypeArea(
          body: body, measure: measure, height: height, head: head,
          foot: foot, inner: inner, outer: outer, width: width)
      }
      let side = max(0, (paperWidth - size.measure) / 2 / body)
      guard side.isFinite else { return nil }
      return TEIWorkTypeArea(
        body: body, measure: measure, height: height, head: side, foot: side, inner: side,
        outer: side, width: width)
    }

    /// The white between its leaf's edges and its main text block on the
    /// scan, in its pixels (gnorium-python `type_scale.leaf_margins`): its
    /// head, foot, left and right margins, each at least 0. Nil where it
    /// keeps no leaf or the scan's size is not given.
    public var margins: (head: Double, foot: Double, left: Double, right: Double)? {
      guard TEIFacsimile.isValidDimension(frameWidth), TEIFacsimile.isValidDimension(frameHeight),
        points.count == 8, let leaf = leafBox
      else { return nil }
      let corners = fractions
      guard corners.count == 8 else { return nil }
      let xs = stride(from: 0, to: 8, by: 2).map { corners[$0] * frameWidth }
      let ys = stride(from: 1, to: 8, by: 2).map { corners[$0] * frameHeight }
      guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(),
        left.isFinite, right.isFinite, top.isFinite, bottom.isFinite
      else { return nil }
      return (max(0, top - leaf.top), max(0, leaf.bottom - bottom), max(0, left - leaf.left), max(0, leaf.right - right))
    }

    /// Whether the page is a recto: on a measured (non-derived) leaf, its
    /// leaf's narrower physical side (`margins.left <= margins.right`) decides
    /// so Parse matches the leaf's actual margins on the frame; on a derived
    /// or unmeasured leaf (such as a blank verso `p. 2` whose text block is
    /// placed synthetically rather than measured), explicit recto/verso or
    /// paginated `p. N` labels decide before defaulting to `true`.
    public var recto: Bool {
      if !derived, let margins {
        return margins.left <= margins.right
      }
      if let explicit = Self.explicitSide(in: label) { return explicit }
      if let paginated = Self.paginatedSide(in: label) { return paginated }
      return true
    }

    /// Explicit recto/verso marker in a surface label (`recto`, `verso`, `1r`,
    /// `1v`, `A1r`, `A1v`); nil if absent or both sides appear (a spread).
    private static func explicitSide(in label: String) -> Bool? {
      let lower = label.lowercased()
      let hasRecto = lower.range(of: #"\brecto\b|\d+r\b"#, options: .regularExpression) != nil
      let hasVerso = lower.range(of: #"\bverso\b|\d+v\b"#, options: .regularExpression) != nil
      if hasRecto != hasVerso { return hasRecto }
      return nil
    }

    /// Paginated recto/verso hint in a surface label: a single `p. N` / `page N`
    /// (odd recto, even verso, never a range like `p. 2–3`) or `"title page"`.
    private static func paginatedSide(in label: String) -> Bool? {
      let lower = label.lowercased()
      if lower.range(of: #"\bp(?:p\.?|age)?\.?\s*\d+\s*[-–—]\s*\d+"#, options: .regularExpression) != nil {
        return nil
      }
      if let match = lower.range(of: #"\b(?:p\.|page)\s*(\d+)\b"#, options: .regularExpression) {
        let digits = lower[match].reversed().prefix(while: \.isNumber).reversed()
        if let number = Int(String(digits)), number > 0 { return number % 2 == 1 }
      }
      if lower.contains("title page") { return true }
      return nil
    }

    /// Parse the immutable layout once. A volume reuses the same bounds
    /// for its median paper size, margins, side, and every rendered layer.
    private struct Leaf: Sendable, Equatable {
      let left: Double
      let right: Double
      let top: Double
      let bottom: Double

      init?(in layout: String) {
        guard !layout.isEmpty else { return nil }
        var ns = TEIMarkup.NamespaceStack()
        var foundPoints: String?
        for range in TEIMarkup.tagRanges(in: layout) {
          let token = layout[range]
          guard let info = TEIMarkup.tagInfo(of: token) else { continue }
          if info.isClosing {
            ns.pop(rawName: info.rawName, localName: info.name)
            continue
          }
          let parsedAttrs = (info.name == "zone" || TEIMarkup.NamespaceStack.hasXMLAttribute(in: token))
            ? TEIMarkup.attributes(in: token) : nil
          let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
          let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)
          if isTEI && info.name == "zone", parsedAttrs?["type"] == "leaf" {
            foundPoints = parsedAttrs?["points"]
            break
          }
          if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
            ns.push(
              rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
              parsedAttributes: parsedAttrs)
          }
        }
        guard let rawPoints = foundPoints, let coords = TEIFacsimile.parsePointPairs(rawPoints), coords.count >= 2 else {
          return nil
        }
        var loX = coords[0], hiX = coords[0], loY = coords[1], hiY = coords[1]
        for i in stride(from: 2, to: coords.count, by: 2) {
          loX = min(loX, coords[i]); hiX = max(hiX, coords[i])
          loY = min(loY, coords[i + 1]); hiY = max(hiY, coords[i + 1])
        }
        left = loX; right = hiX; top = loY; bottom = hiY
      }
    }

    /// The leaf's box on the scan in its pixels (its zone, type="leaf").
    var leafBox: (left: Double, top: Double, right: Double, bottom: Double)? {
      guard let leaf, leaf.right > leaf.left, leaf.bottom > leaf.top,
        TEIFacsimile.isValidDimension(frameWidth), TEIFacsimile.isValidDimension(frameHeight),
        let width = TEIFacsimile.validSurfaceSpan(surfaceULX, surfaceLRX),
        let height = TEIFacsimile.validSurfaceSpan(surfaceULY, surfaceLRY)
      else { return nil }
      let fLeft = (leaf.left - surfaceULX) / width
      let fTop = (leaf.top - surfaceULY) / height
      let fRight = (leaf.right - surfaceULX) / width
      let fBottom = (leaf.bottom - surfaceULY) / height
      guard TEIFacsimile.isValidPolygonFraction(fLeft), TEIFacsimile.isValidPolygonFraction(fTop),
        TEIFacsimile.isValidPolygonFraction(fRight), TEIFacsimile.isValidPolygonFraction(fBottom)
      else { return nil }
      let left = fLeft * frameWidth
      let top = fTop * frameHeight
      let right = fRight * frameWidth
      let bottom = fBottom * frameHeight
      guard left.isFinite, top.isFinite, right.isFinite, bottom.isFinite else { return nil }
      return (left, top, right, bottom)
    }

    /// The leaf's width on the scan, in its pixels: its zone (`type="leaf"`,
    /// gnorium-python `facsimile.LEAF`) kept with the scan's structure
    /// (`layout`). The whole scan where it keeps none, as the measuring
    /// takes a scan whose leaf it found no edge of (`layout_measure.leaf_box`).
    public var paperWidth: Double {
      guard let leaf, let width = TEIFacsimile.validSurfaceSpan(surfaceULX, surfaceLRX),
        leaf.right > leaf.left, TEIFacsimile.isValidDimension(frameWidth)
      else { return frameWidth }
      let fLeft = (leaf.left - surfaceULX) / width
      let fRight = (leaf.right - surfaceULX) / width
      guard TEIFacsimile.isValidPolygonFraction(fLeft), TEIFacsimile.isValidPolygonFraction(fRight) else {
        return frameWidth
      }
      let value = (fRight - fLeft) * frameWidth
      return value.isFinite ? value : frameWidth
    }

    /// Fall back independently for each axis when a leaf has no extent.
    public var paperHeight: Double {
      guard let leaf, let height = TEIFacsimile.validSurfaceSpan(surfaceULY, surfaceLRY),
        leaf.bottom > leaf.top, TEIFacsimile.isValidDimension(frameHeight)
      else { return frameHeight }
      let fTop = (leaf.top - surfaceULY) / height
      let fBottom = (leaf.bottom - surfaceULY) / height
      guard TEIFacsimile.isValidPolygonFraction(fTop), TEIFacsimile.isValidPolygonFraction(fBottom) else {
        return frameHeight
      }
      let value = (fBottom - fTop) * frameHeight
      return value.isFinite ? value : frameHeight
    }

    var style: String {
      body > 0 ? "font-size:" + TEIRendition.Length(value: body, unit: "px").text : ""
    }

    /// Its points as a zone writes them: "x1,y1 x2,y2 x3,y3 x4,y4".
    public var pointsText: String {
      stride(from: 0, to: points.count - 1, by: 2).map {
        TEIZone.number(points[$0]) + "," + TEIZone.number(points[$0 + 1])
      }.joined(separator: " ")
    }

    /// The same text block under another id (a page's place in a document).
    func renamed(
      _ id: String, frameURL: String? = nil, label: String? = nil, layout: String? = nil,
      surfaceRendition: String? = nil
    ) -> TEITextBlock {
      TEITextBlock(
        id: id, points: points, surfaceULX: surfaceULX, surfaceULY: surfaceULY, surfaceLRX: surfaceLRX,
        surfaceLRY: surfaceLRY, frameWidth: frameWidth, frameHeight: frameHeight, frameURL: frameURL ?? self.frameURL,
        label: label ?? self.label, body: body, derived: derived, layout: layout ?? self.layout,
        surfaceRendition: surfaceRendition ?? self.surfaceRendition)
    }
  }

  /// A document's facsimile: its zones, and the pieces that keep them with
  /// their pages when a page is handed to the recognition or laid into the
  /// document again.
  public enum TEIFacsimile {
    /// Upper bound on any facsimile coordinate or pixel dimension (1e7 covers
    /// gigapixel scans while keeping areas, percentages, and rounded ints finite).
    static let maxCoordinate: Double = 10_000_000
    /// Lower bound on a surface span so division never overflows to infinity.
    static let minSpan: Double = 1e-6
    /// Allowed surface-fraction range for polygon corners (accommodates minor
    /// deskew overhangs while rejecting wild out-of-surface geometry).
    static let polygonFractionRange: ClosedRange<Double> = -0.5...1.5

    static func isBoundedCoordinate(_ value: Double) -> Bool {
      value.isFinite && abs(value) <= maxCoordinate
    }

    static func isValidDimension(_ value: Double) -> Bool {
      value.isFinite && value > 0 && value <= maxCoordinate
    }

    static func validSurfaceSpan(_ low: Double, _ high: Double) -> Double? {
      guard isBoundedCoordinate(low), isBoundedCoordinate(high) else { return nil }
      let span = high - low
      guard span.isFinite, span >= minSpan, span <= maxCoordinate * 2 else { return nil }
      return span
    }

    static func isValidPolygonFraction(_ value: Double) -> Bool {
      value.isFinite && polygonFractionRange.contains(value)
    }

    static func finiteDouble<S: StringProtocol>(_ raw: S) -> Double? {
      guard let value = Double(raw), isBoundedCoordinate(value) else { return nil }
      return value
    }

    static func parsePointPairs(_ raw: String, pairCount: Int? = nil) -> [Double]? {
      let tokens = raw.split(whereSeparator: \.isWhitespace)
      if let pairCount, tokens.count != pairCount { return nil }
      guard !tokens.isEmpty else { return nil }
      var out: [Double] = []
      out.reserveCapacity(tokens.count * 2)
      for token in tokens {
        let coords = token.split(separator: ",", omittingEmptySubsequences: false)
        guard coords.count == 2, let x = finiteDouble(coords[0]), let y = finiteDouble(coords[1]) else {
          return nil
        }
        out.append(x)
        out.append(y)
      }
      return out
    }

    /// Normalizes raw surface coordinates `[x0, y0, x1, y1, ...]` using the
    /// surface's declared origin and extent `(surfaceULX, surfaceULY)` to
    /// `(surfaceLRX, surfaceLRY)`. Returns `nil` when the surface extent is
    /// non-finite or degenerate (`lrx <= ulx` or `lry <= uly`), when `values`
    /// is empty or has odd length, or when any coordinate is non-finite or
    /// outside allowed surface bounds.
    public static func normalizedCoordinates(
      _ values: [Double],
      surfaceULX: Double, surfaceULY: Double, surfaceLRX: Double, surfaceLRY: Double
    ) -> [Double]? {
      guard !values.isEmpty, values.count % 2 == 0,
        let width = validSurfaceSpan(surfaceULX, surfaceLRX),
        let height = validSurfaceSpan(surfaceULY, surfaceLRY)
      else { return nil }
      var out: [Double] = []
      out.reserveCapacity(values.count)
      for (index, value) in values.enumerated() {
        guard isBoundedCoordinate(value) else { return nil }
        let fraction = index % 2 == 0 ? (value - surfaceULX) / width : (value - surfaceULY) / height
        guard isValidPolygonFraction(fraction) else { return nil }
        out.append(fraction)
      }
      return out
    }

    /// The facsimile blocks of a document, as written ("" where it has none).
    public static func blocks(in xml: String) -> String {
      TEIMarkup.elementSpans(named: "facsimile", in: xml, teiOnly: true).map { xml[$0.full] }.joined()
    }

    /// Every box zone the markup's surfaces hold, in surface order. A zone of
    /// a surface that declares no extent (its coordinates in the image's own
    /// pixels, which only the manifest knows) is left out.
    public static func orderedZones(in markup: String) -> [TEIZone] {
      measurements(in: markup, for: .boxes).boxes
    }

    enum Measurement { case boxes, textBlocks, both }

    struct SurfaceMeasurements {
      let boxes: [TEIZone]
      let blocks: [TEITextBlock]
      let boxIDsByService: [String: Set<String>]
      let boxIDsByLabel: [String: Set<String>]
    }

    /// Boxes and text blocks share the same surface dimensions and zones.
    /// Read one surface at a time so a long book never needs two XML walks
    /// or a tree containing every word polygon at once.
    static func measurements(in markup: String, for part: Measurement) -> (boxes: [TEIZone], blocks: [TEITextBlock]) {
      let measured = surfaceMeasurements(in: markup, for: part)
      return (measured.boxes, measured.blocks)
    }

    static func surfaceMeasurements(in markup: String, for part: Measurement) -> SurfaceMeasurements {
      var boxes: [TEIZone] = []
      var blocks: [TEITextBlock] = []
      var boxIDsByService: [String: Set<String>] = [:]
      var boxIDsByLabel: [String: Set<String>] = [:]
      for span in TEIMarkup.elementSpans(named: "surface", in: markup, teiOnly: true) {
        guard span.closeTag != nil else { continue }
        let written = String(markup[span.full])
        let root = TEIMarkup.document(written, initialBindings: span.outerBindings)
        guard !root.exceededNestingLimit,
          let surface = root.elements.first(where: { $0.isTEI && $0.name == "surface" }),
          let left = finiteDouble(surface.attribute("ulx")), let top = finiteDouble(surface.attribute("uly")),
          let right = finiteDouble(surface.attribute("lrx")), let bottom = finiteDouble(surface.attribute("lry")),
          validSurfaceSpan(left, right) != nil,
          validSurfaceSpan(top, bottom) != nil
        else { continue }
        let surfaceRendition = surface.attribute("rendition")
        var surfaceBoxIDs: Set<String> = []
        if part != .textBlocks {
          for zone in surface.elements where zone.isTEI && zone.name == "zone" {
            let id = zone.attribute("xml:id")
            guard !id.isEmpty, let ulx = finiteDouble(zone.attribute("ulx")), let uly = finiteDouble(zone.attribute("uly")),
              let lrx = finiteDouble(zone.attribute("lrx")), let lry = finiteDouble(zone.attribute("lry")),
              TEIZone.validPercent(
                ulx: ulx, uly: uly, lrx: lrx, lry: lry,
                surfaceULX: left, surfaceULY: top, surfaceLRX: right, surfaceLRY: bottom) != nil
            else { continue }
            surfaceBoxIDs.insert(id)
            boxes.append(
              TEIZone(
                id: id, ulx: ulx, uly: uly, lrx: lrx, lry: lry, surfaceULX: left, surfaceULY: top, surfaceLRX: right,
                surfaceLRY: bottom, type: zone.attribute("type"), rendition: zone.attribute("rendition"),
                surfaceRendition: surfaceRendition))
          }
        }
        guard part != .boxes else { continue }
        let graphic = surface.elements.first { $0.isTEI && $0.name == "graphic" }
        let frameURL = graphic?.attribute("url") ?? ""
        let surfaceLabel = surface.attribute("n")
        if part == .both {
          if !frameURL.isEmpty {
            let sid = TEIRenderer.serviceID(ofFacsimile: frameURL)
            if boxIDsByService[sid] == nil { boxIDsByService[sid] = surfaceBoxIDs }
          } else if !surfaceLabel.isEmpty {
            if boxIDsByLabel[surfaceLabel] == nil { boxIDsByLabel[surfaceLabel] = surfaceBoxIDs }
            let expanded = TEIRenderer.expandedLeafLabel(surfaceLabel)
            if boxIDsByLabel[expanded] == nil { boxIDsByLabel[expanded] = surfaceBoxIDs }
          }
        }
        func pixels(_ name: String) -> Double {
          let text = graphic?.attribute(name) ?? ""
          guard let value = finiteDouble(text.hasSuffix("px") ? String(text.dropLast(2)) : text),
            isValidDimension(value)
          else { return 0 }
          return value
        }
        for zone in surface.elements where zone.isTEI && zone.name == "zone" && zone.attribute("type") == textBlockType {
          guard let coords = parsePointPairs(zone.attribute("points"), pairCount: 4),
            normalizedCoordinates(
              coords, surfaceULX: left, surfaceULY: top, surfaceLRX: right, surfaceLRY: bottom) != nil
          else { continue }
          let body = TEIRendition.Setting(TEIRendition.typeAreaTokens(zone.attribute("style"))).length("font-size")
          let bodyValue = body.flatMap { isValidDimension($0.value) ? $0.value : nil } ?? 0
          blocks.append(
            TEITextBlock(
              id: zone.attribute("xml:id"), points: coords, surfaceULX: left, surfaceULY: top,
              surfaceLRX: right, surfaceLRY: bottom, frameWidth: pixels("width"), frameHeight: pixels("height"),
              frameURL: frameURL, label: surfaceLabel, body: bodyValue,
              derived: zone.attribute("subtype") == derivedSubtype,
              layout: layoutZones(in: written, initialBindings: span.outerBindings),
              surfaceRendition: surfaceRendition))
        }
      }
      return SurfaceMeasurements(
        boxes: boxes, blocks: blocks, boxIDsByService: boxIDsByService, boxIDsByLabel: boxIDsByLabel)
    }

    /// Every zone the markup's surfaces hold, by its `xml:id`. A zone of a
    /// surface that declares no extent (its coordinates in the image's own
    /// pixels, which only the manifest knows) is left out.
    public static func zones(in markup: String) -> [String: TEIZone] {
      indexed(orderedZones(in: markup))
    }

    static func indexed(_ zones: [TEIZone]) -> [String: TEIZone] {
      var found: [String: TEIZone] = [:]
      for zone in zones { found[zone.id] = zone }
      return found
    }

    /// The zone type of a page's measured text block.
    public static let textBlockType = "textblock"
    /// The subtype of a derived text block (`TEITextBlock.derived`).
    public static let derivedSubtype = "derived"
    /// The zone types of the scan's measured layout (`TEITextBlock.layout`).
    public static let layoutTypes: Set<String> = ["block", "line", "word"]
    private static let layoutZoneTypes: Set<String> = ["block", "line", "word", "leaf"]

    /// The layout zones a surface holds (`TEITextBlock.layout`), as
    /// written, in order; "" for none.
    public static func layoutZones(in surface: String) -> String {
      layoutZones(in: surface, initialBindings: [:])
    }

    static func layoutZones(in surface: String, initialBindings: [String: String]) -> String {
      TEIMarkup.elementSpans(named: "zone", in: surface, teiOnly: true, initialBindings: initialBindings)
        .compactMap { span -> Substring? in
          guard let type = TEIMarkup.attributes(in: surface[span.openTag])["type"],
            layoutZoneTypes.contains(type)
          else { return nil }
          return surface[span.full]
        }
        .joined()
    }

    /// One zone of a scan's measured layout (`TEITextBlock.layout`): its
    /// type ("block", "line" or "word"), a block's subtype ("main" or
    /// "marginalia"), its id (a word's, which its `<w>`'s `@facs` names:
    /// `TEIWord.zones`; "" for a block's and a line's), its four corners,
    /// x and y in turn, as fractions of its surface, and a line's baseline
    /// (its `<path type="baseline">`: where its letters sit, from its left
    /// to its right), its two ends the same way; empty where it has none
    /// (a line with no x-height measured, a block, a word).
    public struct LayoutZone: Sendable, Equatable {
      public let type: String
      public let subtype: String
      public let id: String
      public let fractions: [Double]
      public var baseline: [Double] = []
    }

    /// A text block's layout zones (`TEITextBlock.layout`) read, in order;
    /// a zone whose points are not four corners or whose surface extent is
    /// non-finite or degenerate is left out.
    public static func layout(of block: TEITextBlock) -> [LayoutZone] {
      guard !block.layout.isEmpty else { return [] }
      let root = TEIMarkup.document("<surface>" + block.layout + "</surface>")
      guard !root.exceededNestingLimit,
        let surface = root.elements.first(where: { $0.isTEI && $0.name == "surface" }),
        validSurfaceSpan(block.surfaceULX, block.surfaceLRX) != nil,
        validSurfaceSpan(block.surfaceULY, block.surfaceLRY) != nil
      else { return [] }
      return surface.elements.compactMap { zone -> LayoutZone? in
        guard zone.isTEI, zone.name == "zone", layoutTypes.contains(zone.attribute("type")) else { return nil }
        guard let coords = parsePointPairs(zone.attribute("points"), pairCount: 4),
          let pointFractions = normalizedCoordinates(
            coords, surfaceULX: block.surfaceULX, surfaceULY: block.surfaceULY,
            surfaceLRX: block.surfaceLRX, surfaceLRY: block.surfaceLRY)
        else { return nil }
        let path = zone.elements.first { $0.isTEI && $0.name == "path" && $0.attribute("type") == "baseline" }
        let baselineFractions: [Double]
        if let rawBaseline = path?.attribute("points"),
          let endCoords = parsePointPairs(rawBaseline, pairCount: 2),
          let validEnds = normalizedCoordinates(
            endCoords, surfaceULX: block.surfaceULX, surfaceULY: block.surfaceULY,
            surfaceLRX: block.surfaceLRX, surfaceLRY: block.surfaceLRY)
        {
          baselineFractions = validEnds
        } else {
          baselineFractions = []
        }
        return LayoutZone(
          type: zone.attribute("type"), subtype: zone.attribute("subtype"), id: zone.attribute("xml:id"),
          fractions: pointFractions,
          baseline: baselineFractions)
      }
    }

    /// A page's scan layout as the reader's structure overlay reads it: its
    /// text block's measured layout (`layout(of:)` a block) where its
    /// surface keeps one; else the lines its line breaks name (each `<lb
    /// facs>`'s zone: gnorium-python `calibration.base_tei` writes a zone a
    /// measured line, `z-L7`, the box of its corners on the scan, and no
    /// layout zones), the main text's after its text block as its block, a
    /// marginal note's (`<note place>`) after a block of their own, the box
    /// around them. Such a line has no baseline: it is seated on its box's
    /// foot. None where the page has no measured text block.
    public static func layout(of page: TEIPage) -> [LayoutZone] {
      page.structure.layout.value { readLayout(of: page) }
    }

    private static func readLayout(of page: TEIPage) -> [LayoutZone] {
      guard let block = page.textBlock else { return [] }
      let measured = layout(of: block)
      guard measured.isEmpty, block.fractions.count == 8 else { return measured }
      var main: [LayoutZone] = []
      var notes: [[LayoutZone]] = []
      let root = TEIMarkup.document(page.markup, ancestors: page.ancestors)
      guard !root.exceededNestingLimit else { return [] }
      var stack: [(element: TEIMarkup.Element, note: Int?, depth: Int)] = [(root, nil, 0)]
      while let (element, inheritedNote, depth) = stack.popLast() {
        guard !element.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else { continue }
        var note = inheritedNote
        if element.isTEI && element.name == "note", TEIRenderer.marginalArea(of: element.attribute("place")) != nil {
          notes.append([])
          note = notes.count - 1
        }
        if element.isTEI
          && (element.name == "lb"
            || ((element.name == "fw" || element.name == "seg") && !element.attribute("facs").isEmpty))
        {
          for pointer in element.attribute("facs").split(whereSeparator: \.isWhitespace) where pointer.hasPrefix("#") {
            guard let zone = page.zones[String(pointer.dropFirst())], let polygon = zone.normalizedPolygon else {
              continue
            }
            let line = LayoutZone(type: "line", subtype: "", id: "", fractions: polygon)
            if let note { notes[note].append(line) } else { main.append(line) }
          }
        }
        for child in element.elements.reversed() {
          stack.append((child, note, depth + 1))
        }
      }
      guard !main.isEmpty || notes.contains(where: { !$0.isEmpty }) else { return [] }
      var out = [LayoutZone(type: "block", subtype: "main", id: "", fractions: block.fractions)] + main
      for lines in notes where !lines.isEmpty {
        let xs = lines.flatMap { line in stride(from: 0, to: 8, by: 2).map { line.fractions[$0] } }
        let ys = lines.flatMap { line in stride(from: 1, to: 8, by: 2).map { line.fractions[$0] } }
        let (left, top, right, bottom) = (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0)
        out.append(
          LayoutZone(
            type: "block", subtype: "marginalia", id: "", fractions: [left, top, right, top, right, bottom, left, bottom]))
        out += lines
      }
      return out
    }

    /// Every surface's measured text block (`TEITextBlock`), in document
    /// order. A zone whose points are not four corners, or whose surface
    /// declares no extent, is left out.
    public static func textBlocks(in markup: String) -> [TEITextBlock] {
      measurements(in: markup, for: .textBlocks).blocks
    }

    /// The text block of the page that reads `facsimileURL` (labeled
    /// `label`) among a document's: its surface's image's, or, on a
    /// surface with no image, its label's.
    public static func textBlock(of facsimileURL: String, label: String, in blocks: [TEITextBlock]) -> TEITextBlock? {
      let service = TEIRenderer.serviceID(ofFacsimile: facsimileURL)
      return blocks.first { !$0.frameURL.isEmpty && TEIRenderer.serviceID(ofFacsimile: $0.frameURL) == service }
        ?? blocks.first { $0.frameURL.isEmpty && !label.isEmpty && $0.label == label }
    }

    /// The type area every page of a work is set in, its body pages' main text
    /// block (gnorium-python `type_scale.type_area`): the median body type,
    /// measure, height and side margin of its pages' measured text blocks,
    /// each weighted by its block's area, so a title page or an imprint
    /// counts for the little text it holds; lengths in the work's em, its
    /// body type. Nil where no page's type is measured.
    public static func workTypeArea(in document: String) -> TEIWorkTypeArea? {
      typealias Page = (block: TEITextBlock, measure: Double, height: Double)
      let pages = textBlocks(in: blocks(in: document)).compactMap { block -> Page? in
        // A derived block is the type area placed, never a measure of it.
        guard block.body > 0, !block.derived, let size = block.size else { return nil }
        return (block, size.measure, size.height)
      }
      guard !pages.isEmpty else { return nil }
      func median(_ value: (Page) -> Double) -> Double {
        weightedMedian(pages.map { (value($0), $0.measure * $0.height) })
      }
      let body = median { $0.block.body }
      // The leaf's four margins (user, 2026-10-28; gnorium-python
      // `type_scale.type_area`): its head and foot, of its sides the narrower
      // its inner, the wider its outer, each in its own page's em; where no
      // page keeps its leaf, the side margin on every side.
      let leaved = pages.compactMap { page in page.block.margins.map { (page, $0) } }
      guard !leaved.isEmpty else {
        let side = median { max(0, ($0.block.paperWidth - $0.measure) / 2) } / body
        return TEIWorkTypeArea(
          body: body, measure: median { $0.measure } / body, height: median { $0.height } / body, head: side, foot: side,
          inner: side, outer: side, width: median { $0.block.frameWidth } / body)
      }
      func margin(_ pick: ((head: Double, foot: Double, left: Double, right: Double)) -> Double) -> Double {
        weightedMedian(leaved.map { (pick($0.1) / $0.0.block.body, $0.0.measure * $0.0.height) })
      }
      return TEIWorkTypeArea(
        body: body, measure: median { $0.measure } / body, height: median { $0.height } / body,
        head: margin { $0.head }, foot: margin { $0.foot }, inner: margin { min($0.left, $0.right) },
        outer: margin { max($0.left, $0.right) }, width: median { $0.block.frameWidth } / body)
    }

    /// The size of a work's leaves on their scans in pixels: the median
    /// width and height of its measured pages' leaves (`paperWidth`,
    /// `paperHeight`: the scan's own where it keeps no leaf), each weighted
    /// by its main text block's area as the work's type area is (`workTypeArea`), so
    /// its body pages' is the size. Its leaves, never its photographs: a
    /// photograph holds a ruler, a color chart, the next leaf, more or less
    /// of each from page to page (user, 2026-10-26). Nil where none is
    /// measured.
    public static func workPage(of blocks: [TEITextBlock]) -> (width: Double, height: Double)? {
      let pages = blocks.compactMap { block -> (TEITextBlock, Double)? in
        guard block.frameWidth > 0, block.frameHeight > 0, !block.derived, let size = block.size else { return nil }
        return (block, size.measure * size.height)
      }
      guard !pages.isEmpty else { return nil }
      return (
        weightedMedian(pages.map { ($0.0.paperWidth, $0.1) }), weightedMedian(pages.map { ($0.0.paperHeight, $0.1) })
      )
    }

    /// The value at half the total weight, midway between two where the
    /// half falls exactly between them.
    static func weightedMedian(_ values: [(value: Double, weight: Double)]) -> Double {
      let finite = values.filter { $0.value.isFinite && $0.weight.isFinite && $0.weight >= 0 }
      guard !finite.isEmpty else { return 0 }
      let ordered = finite.sorted { $0.value < $1.value }
      let half = ordered.reduce(0) { $0 + $1.weight } / 2
      guard half.isFinite else { return ordered[ordered.count / 2].value }
      var total = 0.0
      for (index, entry) in ordered.enumerated() {
        total += entry.weight
        if total > half { return entry.value }
        if total == half { return index + 1 < ordered.count ? (entry.value + ordered[index + 1].value) / 2 : entry.value }
      }
      return ordered.last?.value ?? 0
    }

    /// `document` with its header's work type area (`TEIRendition.typeAreaID`):
    /// a type area it declares stands—the first type area declared wins, as
    /// everywhere the witness's renditions are joined (`TEIRendition.joined`,
    /// gnorium-python `type_scale.joined`); where it declares none, its
    /// pages' text blocks give it (`workTypeArea`), and none where no page is
    /// measured. A document with no header is as it was.
    public static func declaringTypeArea(_ document: String) -> String {
      if TEIRendition.typeArea(in: TEIRendition.declarations(of: TEIRendition.renditions(of: document))) != nil {
        return document
      }
      var declared = document
      if let old = TEIMarkup.elementSpans(named: "rendition", in: declared, teiOnly: true).first(where: {
        TEIMarkup.attributes(in: declared[$0.openTag])["xml:id"] == TEIRendition.typeAreaID
      }) {
        declared.removeSubrange(expandingLeadingWhitespace(old.full, in: declared))
      }
      if let emptied = TEIMarkup.elementSpans(named: "tagsDecl", in: declared, teiOnly: true).first(where: {
        $0.content.map { declared[$0].allSatisfy(\.isWhitespace) } ?? true
      }) {
        declared.removeSubrange(expandingLeadingWhitespace(emptied.full, in: declared))
      }
      guard let typeArea = workTypeArea(in: declared) else { return declared }
      let rendition = TEIRendition.typeAreaRendition(typeArea)
      if let tagsSpan = TEIMarkup.elementSpans(named: "tagsDecl", in: declared, teiOnly: true).first {
        if let close = tagsSpan.closeTag {
          let lineStart = declared[..<close.lowerBound].lastIndex(of: "\n")
          if let lineStart, declared[declared.index(after: lineStart)..<close.lowerBound].allSatisfy({ $0 == " " }) {
            let indent = String(declared[declared.index(after: lineStart)..<close.lowerBound])
            declared.insert(contentsOf: "  " + rendition + "\n" + indent, at: close.lowerBound)
          } else {
            declared.insert(contentsOf: rendition, at: close.lowerBound)
          }
        } else {
          let expanded = expandSelfClosingTag(declared[tagsSpan.openTag], inserting: rendition)
          declared.replaceSubrange(tagsSpan.full, with: expanded)
        }
      } else if let encSpan = TEIMarkup.elementSpans(named: "encodingDesc", in: declared, teiOnly: true).first {
        let tags = "<tagsDecl>" + rendition + "</tagsDecl>"
        if let close = encSpan.closeTag {
          declared.insert(contentsOf: tags, at: close.lowerBound)
        } else {
          let expanded = expandSelfClosingTag(declared[encSpan.openTag], inserting: tags)
          declared.replaceSubrange(encSpan.full, with: expanded)
        }
      } else if let fileSpan = TEIMarkup.elementSpans(named: "fileDesc", in: declared, teiOnly: true).first {
        declared.insert(
          contentsOf: "<encodingDesc><tagsDecl>" + rendition + "</tagsDecl></encodingDesc>",
          at: fileSpan.full.upperBound)
      }
      return declared
    }

    /// The ids of the zones a page's markup names (`facs="#…"`), in order: a
    /// `@facs` names one zone or several (`#a #b`: a word's pieces on the
    /// scan), and a pointer to anything but a zone of the document (a page
    /// break's image address) is none.
    public static func references(in markup: String) -> [String] {
      references(in: markup[...], tags: TEIMarkup.tagRanges(in: markup[...]))
    }

    static func references(in markup: Substring) -> [String] {
      references(in: markup, tags: TEIMarkup.tagRanges(in: markup))
    }

    static func references(in markup: String, tags: [Range<String.Index>]) -> [String] {
      references(in: markup[...], tags: tags)
    }

    static func references(in markup: Substring, tags: [Range<String.Index>]) -> [String] {
      var refs: [String] = []
      for tagRange in tags {
        let slice = markup[tagRange]
        guard slice.hasPrefix("<"), !slice.hasPrefix("</"), !slice.hasPrefix("<!"), !slice.hasPrefix("<?") else {
          continue
        }
        // Fast UTF-8 precheck before building attribute value ranges.
        guard hasFacsSubstring(in: slice) else { continue }
        let tag = String(slice)
        for range in TEIMarkup.attributeValueRanges(named: "facs", in: tag) {
          let decoded = XMLFormatter.decodingEntities(String(tag[range]))
          for pointer in decoded.split(whereSeparator: \.isWhitespace)
          where pointer.count > 1 && pointer.first == "#" {
            refs.append(String(pointer.dropFirst()))
          }
        }
      }
      return refs
    }

    private static func hasFacsSubstring(in slice: Substring) -> Bool {
      let utf8 = slice.utf8
      var i = utf8.startIndex
      let end = utf8.endIndex
      while i < end {
        if utf8[i] == 0x66 {  // 'f'
          let i1 = utf8.index(after: i)
          if i1 < end && utf8[i1] == 0x61 {  // 'a'
            let i2 = utf8.index(after: i1)
            if i2 < end && utf8[i2] == 0x63 {  // 'c'
              let i3 = utf8.index(after: i2)
              if i3 < end && utf8[i3] == 0x73 {  // 's'
                return true
              }
            }
          }
        }
        utf8.formIndex(after: &i)
      }
      return false
    }

    /// The ids of every zone a facsimile holds, whatever it is: a figure's or
    /// an initial's box, the page's text block, a word's polygon on the scan
    /// (`type="word"`). What a `@facs` may name; `TEIPage.zones` holds the
    /// boxes alone, the zones that are regions of the image.
    public static func zoneIDs(in facsimile: String) -> Set<String> {
      var ids: Set<String> = []
      var ns = TEIMarkup.NamespaceStack()
      for range in TEIMarkup.tagRanges(in: facsimile) {
        let token = facsimile[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if info.isClosing {
          ns.pop(rawName: info.rawName, localName: info.name)
          continue
        }
        let parsedAttrs = (info.name == "zone" || TEIMarkup.NamespaceStack.hasXMLAttribute(in: token))
          ? TEIMarkup.attributes(in: token) : nil
        let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)
        if isTEI && info.name == "zone", let id = parsedAttrs?["xml:id"], !id.isEmpty {
          ids.insert(id)
        }
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
      }
      return ids
    }

    /// A page's markup with the zones it names ahead of it, in a facsimile
    /// of their own: what the recognition is handed as a draft or a known
    /// page, whose service reads the zones back as the boxes the model
    /// writes (gnorium-python `zones_as_bbox`). The markup as it is when it
    /// names none.
    public static func withZones(_ markup: String, zones: [String: TEIZone]) -> String {
      block(for: markup, zones: zones) + markup
    }

    /// A facsimile of the zones a page's markup names, for a document of
    /// that page alone, with the page's measured text block and its image
    /// where it has one; "" where it has neither.
    public static func block(for markup: String, zones: [String: TEIZone], textBlock: TEITextBlock? = nil) -> String {
      let fills = zones.values.filter { $0.type == "fill" }
        .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
      let named = references(in: markup).compactMap { zones[$0] } + fills
      guard !named.isEmpty || textBlock != nil else { return "" }
      var seen: Set<String> = []
      let distinct = named.filter { seen.insert($0.id).inserted }
      return "<facsimile>"
        + surface(distinct, textBlock: textBlock, label: textBlock?.label ?? "", frameURL: textBlock?.frameURL ?? "")
        + "</facsimile>"
    }

    /// A page's facsimile for a document of that page alone (`block`).
    public static func block(for page: TEIPage) -> String {
      block(
        for: page.markup, zones: page.zones,
        textBlock: page.textBlock.map { $0.renamed($0.id, frameURL: page.facsimileURL, label: page.label) })
    }

    /// A page laid into a document in place of a page it holds: `fragment`
    /// (the new page's body) in place of the old page's content, its side's
    /// own page break folded into the page's image break
    /// (`TEIRenderer.layingPage`), and the new page's
    /// zones (its whole TEI, `page`, holds them as `z1`, `z2`…) in the
    /// document's facsimile in place of the old page's surface, each id
    /// prefixed with the page's place (`p3-z1`, gnorium-python
    /// `document_surface`) and the fragment's references renamed to match,
    /// and its renditions joined into the document's header; the work's
    /// type area then declared as the pages laid in give it (`declaringTypeArea`),
    /// unless the caller declares it itself (`declaresTypeArea` false).
    /// The page is found by its place (`position`, counted from 1, in
    /// `TEIRenderer.pageRanges`), never by searching for its text: a blank
    /// page's empty markup is in no document, and identical markup on an
    /// earlier page would be found first (prod, 2026-10-10). Nil when that
    /// place holds no page reading `old`'s image.
    public static func laying(
      page: String, fragment: String, over old: TEIPage, position: Int, in document: String,
      declaresTypeArea: Bool = true
    ) -> String? {
      let laid = laying(
        [Laying(page: page, fragment: fragment, over: old, position: position)], in: document,
        declaresTypeArea: declaresTypeArea)
      return laid.laid.isEmpty ? nil : laid.document
    }

    /// A page to lay into a document (`laying`): its whole TEI, its body,
    /// the page it takes the place of and that page's place, from 1.
    public struct Laying: Sendable {
      public let page: String
      public let fragment: String
      public let old: TEIPage
      public let position: Int

      public init(page: String, fragment: String, over old: TEIPage, position: Int) {
        self.page = page
        self.fragment = fragment
        self.old = old
        self.position = position
      }
    }

    /// Pages laid into a document, each as `laying(page:…)` lays one, in
    /// order, the document read once for all of them: its old surfaces
    /// taken out together, every body laid in one pass
    /// (`TEIRenderer.layingPages`), the new surfaces joined together and
    /// the header declared once. Laying a long book's pages one at a time
    /// read the whole document several times for each (Hamlet's 81: 62
    /// seconds, dev 2026-10-26). The document, and which of `pages` were
    /// laid (by their place in `pages`): a page whose place holds no page
    /// reading its old page's image, or a place already given, is not.
    public static func laying(_ pages: [Laying], in document: String, declaresTypeArea: Bool = true) -> (
      document: String, laid: [Int]
    ) {
      // Each page found by its place, reading its old page's image.
      let frames = TEIRenderer.pageFrames(in: document)
      var chosen: [Int] = []
      var places: Set<Int> = []
      for (number, page) in pages.enumerated() {
        let index = page.position - 1
        guard frames.indices.contains(index),
          TEIRenderer.serviceID(ofFacsimile: frames[index]) == TEIRenderer.serviceID(ofFacsimile: page.old.facsimileURL),
          places.insert(index).inserted
        else { continue }
        chosen.append(number)
      }
      guard !chosen.isEmpty else { return (document, []) }
      // Their old surfaces go in one linear pass; the other pages' zones stay.
      let services = Set(chosen.map { TEIRenderer.serviceID(ofFacsimile: pages[$0].old.facsimileURL) }.filter { !$0.isEmpty })
      let labels = Set(chosen.map { pages[$0].old.label }.filter { !$0.isEmpty })
      var surfaceRemovals: [(range: Range<String.Index>, replacement: String)] = []
      for span in TEIMarkup.elementSpans(named: "surface", in: document, teiOnly: true) {
        let (graphic, label) = surfaceIdentity(of: document[span.full], initialBindings: span.outerBindings)
        let graphicService = TEIRenderer.serviceID(ofFacsimile: graphic)
        let matchesSurface: Bool
        if !graphicService.isEmpty {
          matchesSurface = services.contains(graphicService)
        } else {
          matchesSurface = !label.isEmpty && labels.contains(label)
        }
        if matchesSurface {
          surfaceRemovals.append((span.full, ""))
        }
      }
      var laid = surfaceRemovals.isEmpty ? document : applyRangeReplacements(surfaceRemovals, to: document)
      // Every zone id the document's facsimile holds (its boxes, its text
      // blocks, their layouts' words), read by their ids alone, and each
      // page's as it is laid.
      var taken = zoneIDs(in: blocks(in: laid))
      // The header's renditions, each page's joined in turn.
      let declared = TEIRendition.renditions(of: laid)
      var standing = declared
      var bodies: [(index: Int, markup: String)] = []
      var surfaces = ""
      for number in chosen {
        let laying = pages[number]
        let own = orderedZones(in: laying.page)
        let ownBlock = textBlocks(in: blocks(in: laying.page)).first
        // Its word zones' ids, which its words' `@facs` name.
        let ownWords = ownBlock.map { layoutIDs(in: $0.layout) } ?? []
        let ids = own.map(\.id) + (ownBlock.map { [$0.id] } ?? []) + ownWords
        // An id the page holds already placed (`p3-z-L1`: a base page's
        // line, handed to its explication as its document holds it) keeps
        // it; prefixed again it grew a place each time the page was laid
        // (user, 2026-10-31: Hamlet Q1's title page, `p7-p7-z-L1`).
        let place = "p\(laying.position)-"
        var prefix = place
        var attempt = 1
        while ids.contains(where: { taken.contains(placed($0, prefix: prefix, place: place)) }) {
          attempt += 1
          prefix = "p\(laying.position)-\(attempt)-"
        }
        taken.formUnion(ids.map { placed($0, prefix: prefix, place: place) })
        let named = Set(own.map(\.id) + ownWords)
        let old = laying.old
        let pageSurface = surface(
          own.map {
            TEIZone(
              id: placed($0.id, prefix: prefix, place: place), ulx: $0.ulx, uly: $0.uly, lrx: $0.lrx, lry: $0.lry,
              surfaceULX: $0.surfaceULX, surfaceULY: $0.surfaceULY, surfaceLRX: $0.surfaceLRX,
              surfaceLRY: $0.surfaceLRY, type: $0.type, rendition: $0.rendition,
              surfaceRendition: $0.surfaceRendition)
          },
          textBlock: ownBlock.map {
            $0.renamed(
              placed($0.id, prefix: prefix, place: place), frameURL: old.facsimileURL, label: old.label,
              layout: renamingLayoutIDs(in: $0.layout, prefix: prefix, place: place))
          },
          label: old.label, frameURL: old.facsimileURL)
        // Its renditions made to agree with the document's: a step the page
        // numbers as the document numbers another keeps its own value
        // (`TEIRendition.reconciled`).
        let reconciled = TEIRendition.reconciled(
          TEIRendition.renditions(of: laying.page),
          fragment: renamingPointers(in: laying.fragment, named: named, prefix: prefix, place: place),
          surface: pageSurface, with: standing)
        bodies.append((laying.position - 1, reconciled.fragment))
        surfaces += reconciled.surface
        // The page's renditions joined into the header's (`TEIRendition.merging`):
        // a step the page references declared in the document it is laid in.
        standing = TEIRendition.merging(reconciled.renditions, into: standing)
      }
      // The bodies first (the facsimile precedes them, so their ranges move).
      guard let replaced = TEIRenderer.layingPages(bodies, in: laid) else { return (document, []) }
      laid = replaced
      // An empty facsimile goes; the new surfaces join the one there is, or
      // start one after the header.
      if let firstFac = TEIMarkup.elementSpans(named: "facsimile", in: laid, teiOnly: true).first {
        if surfaces.isEmpty {
          removeEmptyFacsimiles(in: &laid)
        } else if let close = firstFac.closeTag {
          laid.insert(contentsOf: surfaces, at: close.lowerBound)
        } else {
          let expanded = expandSelfClosingTag(laid[firstFac.openTag], inserting: surfaces)
          laid.replaceSubrange(firstFac.full, with: expanded)
        }
      } else if !surfaces.isEmpty {
        _ = insertNewFacsimile(surfaces, into: &laid)
      }
      if standing != declared { laid = TEIRendition.declaring(standing, in: laid) }
      // The work's type area as the pages laid in now give it.
      return (declaresTypeArea ? declaringTypeArea(laid) : laid, chosen)
    }

    /// The ids a text block's layout zones carry (its word zones'), in order.
    static func layoutIDs(in layout: String) -> [String] {
      var ids: [String] = []
      for tagRange in TEIMarkup.tagRanges(in: layout) {
        let tag = String(layout[tagRange])
        for range in TEIMarkup.attributeValueRanges(named: "xml:id", in: tag) {
          let decoded = XMLFormatter.decodingEntities(String(tag[range]))
          if !decoded.isEmpty { ids.append(decoded) }
        }
      }
      return ids
    }

    /// A zone's id as a page laid at `place` (`p3-`) holds it in a
    /// document: `prefix` (the place, or the place and an attempt where it
    /// was taken) before it, unless it already carries the place
    /// (`laying`). When `prefix != place` (collision retry), replace the
    /// existing `place` prefix so retries always advance and never loop.
    static func placed(_ id: String, prefix: String, place: String) -> String {
      if id.hasPrefix(place) {
        return prefix == place ? id : prefix + id.dropFirst(place.count)
      }
      return prefix + id
    }

    /// A text block's layout zones with each id placed (`laying`, `placed`),
    /// assembled in a single ascending pass over tag ranges.
    static func renamingLayoutIDs(in layout: String, prefix: String, place: String) -> String {
      let tagRanges = TEIMarkup.tagRanges(in: layout)
      guard !tagRanges.isEmpty else { return layout }
      var out = ""
      out.reserveCapacity(layout.utf8.count + tagRanges.count * prefix.utf8.count)
      var cursor = layout.startIndex
      var anyChanged = false
      for tagRange in tagRanges {
        let slice = layout[tagRange]
        guard slice.hasPrefix("<"), !slice.hasPrefix("</"), !slice.hasPrefix("<!"), !slice.hasPrefix("<?") else {
          continue
        }
        let tag = String(slice)
        let ranges = TEIMarkup.attributeValueRanges(named: "xml:id", in: tag)
        guard !ranges.isEmpty else { continue }
        var rewrittenTag = ""
        var tagCursor = tag.startIndex
        var tagChanged = false
        for range in ranges {
          let decoded = XMLFormatter.decodingEntities(String(tag[range]))
          guard !decoded.isEmpty else { continue }
          let rewritten = placed(decoded, prefix: prefix, place: place)
          if !tagChanged {
            rewrittenTag.reserveCapacity(tag.utf8.count + prefix.utf8.count)
            tagChanged = true
          }
          rewrittenTag += tag[tagCursor..<range.lowerBound]
          rewrittenTag += XMLFormatter.escapingAttribute(rewritten)
          tagCursor = range.upperBound
        }
        if tagChanged {
          rewrittenTag += tag[tagCursor...]
          out += layout[cursor..<tagRange.lowerBound]
          out += rewrittenTag
          cursor = tagRange.upperBound
          anyChanged = true
        }
      }
      guard anyChanged else { return layout }
      out += layout[cursor...]
      return out
    }

    /// Markup with each `@facs` pointer to one of the `named` zones
    /// prefixed (scanning opening/empty XML tags only) in a single ascending
    /// pass: a `@facs` names one zone or several (`#a #b`: a word's pieces on
    /// the scan).
    static func renamingPointers(in markup: String, named: Set<String>, prefix: String, place: String) -> String {
      guard !named.isEmpty else { return markup }
      let tagRanges = TEIMarkup.tagRanges(in: markup)
      guard !tagRanges.isEmpty else { return markup }
      var out = ""
      out.reserveCapacity(markup.utf8.count + named.count * prefix.utf8.count)
      var cursor = markup.startIndex
      var anyChanged = false
      for tagRange in tagRanges {
        let slice = markup[tagRange]
        guard slice.hasPrefix("<"), !slice.hasPrefix("</"), !slice.hasPrefix("<!"), !slice.hasPrefix("<?"),
          hasFacsSubstring(in: slice)
        else { continue }
        let tag = String(slice)
        let ranges = TEIMarkup.attributeValueRanges(named: "facs", in: tag)
        guard !ranges.isEmpty else { continue }
        var rewrittenTag = ""
        var tagCursor = tag.startIndex
        var tagChanged = false
        for range in ranges {
          let decoded = XMLFormatter.decodingEntities(String(tag[range]))
          var attrChanged = false
          let pointers = decoded.split(whereSeparator: \.isWhitespace).map { pointer -> String in
            guard pointer.hasPrefix("#") else { return String(pointer) }
            let id = String(pointer.dropFirst())
            guard named.contains(id) else { return String(pointer) }
            attrChanged = true
            return "#" + placed(id, prefix: prefix, place: place)
          }
          if attrChanged {
            if !tagChanged {
              rewrittenTag.reserveCapacity(tag.utf8.count + prefix.utf8.count)
              tagChanged = true
            }
            rewrittenTag += tag[tagCursor..<range.lowerBound]
            rewrittenTag += XMLFormatter.escapingAttribute(pointers.joined(separator: " "))
            tagCursor = range.upperBound
          }
        }
        if tagChanged {
          rewrittenTag += tag[tagCursor...]
          out += markup[cursor..<tagRange.lowerBound]
          out += rewrittenTag
          cursor = tagRange.upperBound
          anyChanged = true
        }
      }
      guard anyChanged else { return markup }
      out += markup[cursor...]
      return out
    }

    /// Reads a `<surface>`'s own TEI `<graphic url="..."/>` and opening `n="..."`
    /// label structurally via `TEIMarkup.tagRanges` + `NamespaceStack`, skipping
    /// comments, CDATA, PIs, and non-TEI elements.
    private static func surfaceIdentity(
      of written: Substring, initialBindings: [String: String] = [:]
    ) -> (graphic: String, label: String) {
      var ns = TEIMarkup.NamespaceStack(initialBindings: initialBindings)
      var label = ""
      var graphic = ""
      var foundSurface = false
      for range in TEIMarkup.tagRanges(in: written) {
        let token = written[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if info.isClosing {
          ns.pop(rawName: info.rawName, localName: info.name)
          continue
        }
        let parsedAttrs = (info.name == "surface" || info.name == "graphic"
          || TEIMarkup.NamespaceStack.hasXMLAttribute(in: token))
          ? TEIMarkup.attributes(in: token) : nil
        let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)
        if !foundSurface && isTEI && info.name == "surface" {
          foundSurface = true
          label = parsedAttrs?["n"] ?? ""
        } else if foundSurface && graphic.isEmpty && isTEI && info.name == "graphic" {
          graphic = parsedAttrs?["url"] ?? ""
          break
        }
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
      }
      return (graphic, label)
    }

    /// The range of the surface a document's facsimile holds for a page:
    /// the one whose image reads `facsimileURL`, or, with no image, the one
    /// labeled `label` (as `laying` finds a page's surface); nil for none.
    static func surfaceRange(of facsimileURL: String, label: String, in document: String) -> Range<String.Index>? {
      let service = TEIRenderer.serviceID(ofFacsimile: facsimileURL)
      for span in TEIMarkup.elementSpans(named: "surface", in: document, teiOnly: true) {
        let (graphic, surfaceLabel) = surfaceIdentity(of: document[span.full], initialBindings: span.outerBindings)
        if graphic.isEmpty ? (!label.isEmpty && surfaceLabel == label)
          : TEIRenderer.serviceID(ofFacsimile: graphic) == service
        {
          return span.full
        }
      }
      return nil
    }

    /// A slice of an indexed document keeps the original spelling without
    /// copying the book's XML into a second array of strings. Slices compared
    /// below always belong to the same document.
    struct SurfaceIndex: Sendable {
      private var byService: [String: Substring] = [:]
      private var byLabel: [String: Substring] = [:]

      init(in document: String) {
        for span in TEIMarkup.elementSpans(named: "surface", in: document, teiOnly: true) {
          let slice = document[span.full]
          let (graphic, label) = surfaceIdentity(of: slice, initialBindings: span.outerBindings)
          if graphic.isEmpty {
            if !label.isEmpty, byLabel[label] == nil { byLabel[label] = slice }
          } else {
            let service = TEIRenderer.serviceID(ofFacsimile: graphic)
            if byService[service] == nil { byService[service] = slice }
          }
        }
      }

      func surface(of page: TEIPage, preferImage: Bool) -> String {
        let service = TEIRenderer.serviceID(ofFacsimile: page.facsimileURL)
        let label = byLabel[page.label]
        guard let image = byService[service] else { return label.map(String.init) ?? "" }
        // A single surface follows surfaceRange's document order. A full
        // list has always preferred a service match to a label alone.
        if !preferImage, let label, label.startIndex < image.startIndex { return String(label) }
        return String(image)
      }
    }

    /// The surface a document holds for a page (as surfaceRange finds it).
    /// An edit still resolves ranges in the exact string being mutated.
    public static func surface(of page: TEIPage, in document: String) -> String {
      if let details = TEIRenderer.PageIndex.shared.details(of: document) {
        let index = details.surfaces.value { SurfaceIndex(in: document) }
        return index.surface(of: page, preferImage: false)
      }
      return surfaceRange(of: page.facsimileURL, label: page.label, in: document).map { String(document[$0]) } ?? ""
    }

    /// The surfaces of the requested pages in their order. Read a long
    /// document's facsimile once even when turning through individual leaves.
    public static func surfaces(of pages: [TEIPage], in document: String) -> [String] {
      let index = TEIRenderer.PageIndex.read(\.surfaces, in: document) { SurfaceIndex(in: document) }
      return pages.map { index.surface(of: $0, preferImage: true) }
    }

    /// A headed page (`TEIRendition.headedPage`) with its surface as its
    /// `<facsimile>`, after the header and before the text, a zone a line,
    /// as a document holds it: what a page's XML and its diff show alike
    /// (user, 2026-10-16). As it is with no surface.
    public static func headed(_ headed: String, surface: String) -> String {
      guard !surface.isEmpty,
        let text = TEIMarkup.elementSpans(named: "text", in: headed, teiOnly: true).first?.openTag
      else { return headed }
      var out = headed
      out.insert(contentsOf: XMLFormatter.prettified("<facsimile>" + surface + "</facsimile>") + "\n", at: text.lowerBound)
      return out
    }

    /// `document` with a page's surface `from` (as `surface(of:in:)` gives
    /// it; "" for none) made `to` ("" removes it): a surface added joins
    /// the document's facsimile, or starts one after its header; a
    /// facsimile left empty goes. Nil where the page's surface is not
    /// `from`: something else changed it.
    public static func replacingSurface(_ from: String, with to: String, of page: TEIPage, in document: String)
      -> String?
    {
      var written = document
      let range = surfaceRange(of: page.facsimileURL, label: page.label, in: written)
      if from.isEmpty {
        guard range == nil else { return nil }
        guard !to.isEmpty else { return written }
        if let firstFac = TEIMarkup.elementSpans(named: "facsimile", in: written, teiOnly: true).first {
          if let close = firstFac.closeTag {
            written.insert(contentsOf: to, at: close.lowerBound)
          } else {
            let expanded = expandSelfClosingTag(written[firstFac.openTag], inserting: to)
            written.replaceSubrange(firstFac.full, with: expanded)
          }
        } else if !insertNewFacsimile(to, into: &written) {
          return nil
        }
        return written
      }
      guard let range, written[range] == from else { return nil }
      written.replaceSubrange(range, with: to)
      removeEmptyFacsimiles(in: &written)
      return written
    }

    /// Single-pass index of `<surface>` ranges inside a TEI document, mapping
    /// surface/zone `xml:id`s, `<graphic>` IIIF service IDs, and unillustrated
    /// surface `n` labels to their exact `<surface>...</surface>` ranges in
    /// the source string.
    public struct SurfaceRangeIndex: Sendable {
      /// Surface `xml:id` and descendant `<zone xml:id>` -> enclosing `<surface>` range.
      public let byID: [String: Range<String.Index>]
      /// Normalized `<graphic url>` IIIF service ID -> `<surface>` range.
      public let byService: [String: Range<String.Index>]
      /// Raw and expanded `n` label (for surfaces without `<graphic>`) -> `<surface>` range.
      public let byLabel: [String: Range<String.Index>]
      /// All TEI `<surface>` ranges in ascending document order.
      public let surfaces: [Range<String.Index>]
      /// All TEI `<facsimile>` spans in ascending document order.
      let facsimileSpans: [TEIMarkup.ElementSpan]
      /// Insertion point for a new `<facsimile>` when `facsimileSpans` is empty.
      let newFacsimileInsertionIndex: String.Index?
    }

    /// Indexes all `<facsimile>` and `<surface>` elements in `xml` in one linear
    /// pass without allocating copies of surface markup.
    public static func surfaceIndex(in xml: String) -> SurfaceRangeIndex {
      var byID: [String: Range<String.Index>] = [:]
      var byService: [String: Range<String.Index>] = [:]
      var byLabel: [String: Range<String.Index>] = [:]
      var surfaces: [Range<String.Index>] = []
      var facsimileSpans: [TEIMarkup.ElementSpan] = []

      var ns = TEIMarkup.NamespaceStack()
      var headerDepth = 0
      var headerEnd: String.Index?
      var firstTextStart: String.Index?

      var facDepth = 0
      var facOpenTag: Range<String.Index>?
      var facOuterBindings: [String: String] = [:]

      var surfaceDepth = 0
      var surfaceStart: String.Index?
      var surfaceID = ""
      var surfaceLabel = ""
      var surfaceGraphic = ""
      var surfaceZoneIDs: [String] = []

      func recordSurface(_ fullRange: Range<String.Index>) {
        surfaces.append(fullRange)
        if !surfaceID.isEmpty, byID[surfaceID] == nil {
          byID[surfaceID] = fullRange
        }
        for zid in surfaceZoneIDs where byID[zid] == nil {
          byID[zid] = fullRange
        }
        if !surfaceGraphic.isEmpty {
          let sid = TEIRenderer.serviceID(ofFacsimile: surfaceGraphic)
          if !sid.isEmpty, byService[sid] == nil {
            byService[sid] = fullRange
          }
        } else if !surfaceLabel.isEmpty {
          if byLabel[surfaceLabel] == nil { byLabel[surfaceLabel] = fullRange }
          let expanded = TEIRenderer.expandedLeafLabel(surfaceLabel)
          if byLabel[expanded] == nil { byLabel[expanded] = fullRange }
        }
      }

      for range in TEIMarkup.tagRanges(in: xml) {
        let token = xml[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if info.isClosing {
          let isTEI = ns.isTEI(prefix: info.prefix)
          if isTEI {
            if info.name == "teiHeader", headerDepth > 0 {
              headerDepth -= 1
              if headerDepth == 0 && headerEnd == nil {
                headerEnd = range.upperBound
              }
            } else if info.name == "surface", surfaceDepth > 0 {
              surfaceDepth -= 1
              if surfaceDepth == 0, let start = surfaceStart {
                recordSurface(start..<range.upperBound)
                surfaceStart = nil
                surfaceID = ""
                surfaceLabel = ""
                surfaceGraphic = ""
                surfaceZoneIDs.removeAll(keepingCapacity: true)
              }
            } else if info.name == "facsimile", facDepth > 0 {
              facDepth -= 1
              if facDepth == 0, let openTag = facOpenTag {
                facsimileSpans.append(
                  TEIMarkup.ElementSpan(
                    full: openTag.lowerBound..<range.upperBound,
                    openTag: openTag,
                    content: openTag.upperBound..<range.lowerBound,
                    closeTag: range,
                    outerBindings: facOuterBindings))
                facOpenTag = nil
                facOuterBindings = [:]
              }
            }
          }
          ns.pop(rawName: info.rawName, localName: info.name)
          continue
        }

        if ns.frames.count >= TEIMarkup.maxNestingDepth {
          return SurfaceRangeIndex(
            byID: [:], byService: [:], byLabel: [:], surfaces: [], facsimileSpans: [],
            newFacsimileInsertionIndex: nil)
        }

        let needsAttrs =
          TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
          || info.name == "surface"
          || (surfaceDepth > 0 && (info.name == "graphic" || info.name == "zone"))
        let parsedAttrs = needsAttrs ? TEIMarkup.attributes(in: token) : nil
        let ownBindings = parsedAttrs.map(TEIMarkup.NamespaceStack.namespaceBindings) ?? [:]
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindings: ownBindings)

        if isTEI {
          if info.name == "teiHeader" {
            if info.isSelfClosing {
              if headerEnd == nil { headerEnd = range.upperBound }
            } else {
              headerDepth += 1
            }
          } else if info.name == "text", firstTextStart == nil {
            firstTextStart = range.lowerBound
          } else if info.name == "facsimile" {
            if info.isSelfClosing {
              if facDepth == 0 {
                facsimileSpans.append(
                  TEIMarkup.ElementSpan(
                    full: range, openTag: range, content: nil, closeTag: nil, outerBindings: ns.activeBindings))
              }
            } else {
              if facDepth == 0 {
                facOpenTag = range
                facOuterBindings = ns.activeBindings
              }
              facDepth += 1
            }
          } else if info.name == "surface" {
            if info.isSelfClosing {
              if surfaceDepth == 0 {
                surfaceID = parsedAttrs?["xml:id"] ?? ""
                surfaceLabel = parsedAttrs?["n"] ?? ""
                surfaceGraphic = ""
                surfaceZoneIDs.removeAll(keepingCapacity: true)
                recordSurface(range)
                surfaceID = ""
                surfaceLabel = ""
              }
            } else {
              if surfaceDepth == 0 {
                surfaceStart = range.lowerBound
                surfaceID = parsedAttrs?["xml:id"] ?? ""
                surfaceLabel = parsedAttrs?["n"] ?? ""
                surfaceGraphic = ""
                surfaceZoneIDs.removeAll(keepingCapacity: true)
              }
              surfaceDepth += 1
            }
          } else if surfaceDepth > 0 {
            if info.name == "graphic", surfaceGraphic.isEmpty {
              surfaceGraphic = parsedAttrs?["url"] ?? ""
            } else if info.name == "zone", let zid = parsedAttrs?["xml:id"], !zid.isEmpty {
              surfaceZoneIDs.append(zid)
            }
          }
        }

        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
      }

      return SurfaceRangeIndex(
        byID: byID,
        byService: byService,
        byLabel: byLabel,
        surfaces: surfaces,
        facsimileSpans: facsimileSpans,
        newFacsimileInsertionIndex: headerEnd ?? firstTextStart)
    }

    /// Applies multiple surface replacements, removals (`surfaceXML == ""`),
    /// and additions in ONE ordered linear pass over `xml`, expanding
    /// self-closing `<facsimile/>` blocks, inserting a new `<facsimile>` after
    /// `<teiHeader>` / before `<text>` when none exists, and dropping any
    /// `<facsimile>` left completely empty.
    public static func replacingSurfaces(
      _ edits: [(service: String, surfaceXML: String)], in xml: String
    ) -> String {
      guard !edits.isEmpty else { return xml }
      let index = surfaceIndex(in: xml)

      // Deduplicate edits by normalized service key (latest edit wins, preserving
      // deterministic order for newly added surfaces).
      var order: [String] = []
      var resolvedEdits: [String: (rawService: String, surfaceXML: String)] = [:]
      resolvedEdits.reserveCapacity(edits.count)
      for edit in edits {
        let sid = TEIRenderer.serviceID(ofFacsimile: edit.service)
        let key = sid.isEmpty ? edit.service : sid
        guard !key.isEmpty else { continue }
        if resolvedEdits[key] == nil { order.append(key) }
        resolvedEdits[key] = (edit.service, edit.surfaceXML)
      }
      guard !order.isEmpty else { return xml }

      var surfaceEditsByLower: [String.Index: (range: Range<String.Index>, replacement: String)] = [:]
      var addedSurfaces: [String] = []
      for key in order {
        guard let edit = resolvedEdits[key] else { continue }
        if let existingRange = index.byService[key] ?? index.byLabel[edit.rawService] {
          surfaceEditsByLower[existingRange.lowerBound] = (existingRange, edit.surfaceXML)
        } else if !edit.surfaceXML.isEmpty {
          addedSurfaces.append(edit.surfaceXML)
        }
      }

      guard !surfaceEditsByLower.isEmpty || !addedSurfaces.isEmpty else { return xml }
      let addedJoined = addedSurfaces.joined()

      var replacements: [(range: Range<String.Index>, replacement: String)] = []
      replacements.reserveCapacity(surfaceEditsByLower.count + index.facsimileSpans.count + 1)

      if index.facsimileSpans.isEmpty {
        // No <facsimile> block exists: apply any loose surface edits (if any)
        // plus insert a new <facsimile> for additions.
        for item in surfaceEditsByLower.values {
          replacements.append(item)
        }
        if !addedJoined.isEmpty, let insertAt = index.newFacsimileInsertionIndex {
          replacements.append((insertAt..<insertAt, "\n  <facsimile>" + addedJoined + "</facsimile>"))
        }
      } else {
        // Partition surface edits across <facsimile> blocks so empty blocks can
        // be removed cleanly without overlapping inner surface edits.
        var handledSurfaceStarts: Set<String.Index> = []
        for (facIdx, fac) in index.facsimileSpans.enumerated() {
          let receivesAdditions = (facIdx == 0 && !addedJoined.isEmpty)
          guard let content = fac.content, let closeTag = fac.closeTag else {
            // Self-closing <facsimile/>.
            if receivesAdditions {
              replacements.append((fac.full, expandSelfClosingTag(xml[fac.openTag], inserting: addedJoined)))
            } else {
              replacements.append((expandingLeadingWhitespace(fac.full, in: xml), ""))
            }
            continue
          }

          var innerEdits: [(range: Range<String.Index>, replacement: String)] = []
          for surfaceRange in index.surfaces
          where surfaceRange.lowerBound >= content.lowerBound && surfaceRange.upperBound <= content.upperBound {
            if let edit = surfaceEditsByLower[surfaceRange.lowerBound] {
              innerEdits.append(edit)
              handledSurfaceStarts.insert(surfaceRange.lowerBound)
            }
          }

          // Determine whether `fac` becomes empty (whitespace only) after edits.
          let becomesEmpty: Bool
          if receivesAdditions {
            becomesEmpty = false
          } else {
            var cursor = content.lowerBound
            var allWhitespace = true
            for edit in innerEdits {
              if !xml[cursor..<edit.range.lowerBound].allSatisfy(\.isWhitespace) {
                allWhitespace = false
                break
              }
              if !edit.replacement.allSatisfy(\.isWhitespace) {
                allWhitespace = false
                break
              }
              cursor = edit.range.upperBound
            }
            if allWhitespace {
              allWhitespace = xml[cursor..<content.upperBound].allSatisfy(\.isWhitespace)
            }
            becomesEmpty = allWhitespace
          }

          if becomesEmpty {
            replacements.append((expandingLeadingWhitespace(fac.full, in: xml), ""))
          } else {
            replacements.append(contentsOf: innerEdits)
            if receivesAdditions {
              replacements.append((closeTag.lowerBound..<closeTag.lowerBound, addedJoined))
            }
          }
        }
        // Include any surface edit that stood outside a <facsimile> container.
        for (lower, item) in surfaceEditsByLower where !handledSurfaceStarts.contains(lower) {
          replacements.append(item)
        }
      }

      guard !replacements.isEmpty else { return xml }
      return applyRangeReplacements(replacements, to: xml)
    }

    /// Applies non-overlapping range replacements in one ordered linear pass.
    private static func applyRangeReplacements(
      _ replacements: [(range: Range<String.Index>, replacement: String)],
      to source: String
    ) -> String {
      let ordered = replacements.sorted {
        if $0.range.lowerBound != $1.range.lowerBound {
          return $0.range.lowerBound < $1.range.lowerBound
        }
        return $0.range.upperBound < $1.range.upperBound
      }
      var delta = 0
      for item in ordered {
        delta += item.replacement.utf8.count - source.utf8.distance(from: item.range.lowerBound, to: item.range.upperBound)
      }
      var out = ""
      out.reserveCapacity(max(0, source.utf8.count + delta))
      var cursor = source.startIndex
      for item in ordered {
        guard cursor <= item.range.lowerBound else { continue }
        out += source[cursor..<item.range.lowerBound]
        out += item.replacement
        cursor = item.range.upperBound
      }
      out += source[cursor...]
      return out
    }

    private static func expandingLeadingWhitespace(_ range: Range<String.Index>, in source: String)
      -> Range<String.Index>
    {
      var start = range.lowerBound
      while start > source.startIndex {
        let prev = source.index(before: start)
        if source[prev].isWhitespace { start = prev } else { break }
      }
      return start..<range.upperBound
    }

    private static func expandSelfClosingTag(_ tag: Substring, inserting content: String) -> String {
      guard let info = TEIMarkup.tagInfo(of: tag), tag.hasSuffix("/>") else {
        return String(tag) + content
      }
      var open = tag.dropLast(2)
      while let last = open.last, last.isWhitespace { open = open.dropLast() }
      return String(open) + ">" + content + "</\(info.rawName)>"
    }

    private static func removeEmptyFacsimiles(in xml: inout String) {
      for span in TEIMarkup.elementSpans(named: "facsimile", in: xml, teiOnly: true).reversed() {
        let isEmpty = span.content.map { xml[$0].allSatisfy(\.isWhitespace) } ?? true
        if isEmpty {
          xml.removeSubrange(expandingLeadingWhitespace(span.full, in: xml))
        }
      }
    }

    private static func insertNewFacsimile(_ surfaces: String, into xml: inout String) -> Bool {
      let at =
        TEIMarkup.elementSpans(named: "teiHeader", in: xml, teiOnly: true).first?.full.upperBound
        ?? TEIMarkup.elementSpans(named: "text", in: xml, teiOnly: true).first?.openTag.lowerBound
      guard let at else { return false }
      xml.insert(contentsOf: "\n  <facsimile>" + surfaces + "</facsimile>", at: at)
      return true
    }

    /// One page's surface: its label, its extent, its image (sized where it
    /// has a text block), its zones and its text block; "" with neither.
    static func surface(_ zones: [TEIZone], textBlock: TEITextBlock? = nil, label: String, frameURL: String) -> String {
      let extent: [Double]
      let surfaceRendition: String
      if let first = zones.first {
        extent = [first.surfaceULX, first.surfaceULY, first.surfaceLRX, first.surfaceLRY]
        surfaceRendition = first.surfaceRendition.isEmpty ? (textBlock?.surfaceRendition ?? "") : first.surfaceRendition
      } else if let textBlock {
        extent = [textBlock.surfaceULX, textBlock.surfaceULY, textBlock.surfaceLRX, textBlock.surfaceLRY]
        surfaceRendition = textBlock.surfaceRendition
      } else {
        return ""
      }
      guard validSurfaceSpan(extent[0], extent[2]) != nil, validSurfaceSpan(extent[1], extent[3]) != nil else {
        return ""
      }
      var out = "<surface"
      if !label.isEmpty { out += " n=\"\(XMLFormatter.escapingAttribute(label))\"" }
      if !surfaceRendition.isEmpty { out += " rendition=\"\(XMLFormatter.escapingAttribute(surfaceRendition))\"" }
      out +=
        " ulx=\"\(TEIZone.number(extent[0]))\" uly=\"\(TEIZone.number(extent[1]))\""
        + " lrx=\"\(TEIZone.number(extent[2]))\" lry=\"\(TEIZone.number(extent[3]))\">"
      if let textBlock, textBlock.frameWidth > 0, textBlock.frameHeight > 0 {
        out +=
          "<graphic url=\"\(XMLFormatter.escapingAttribute(frameURL))\" width=\"\(TEIZone.number(textBlock.frameWidth))px\""
          + " height=\"\(TEIZone.number(textBlock.frameHeight))px\"/>"
      } else if !frameURL.isEmpty {
        out += "<graphic url=\"\(XMLFormatter.escapingAttribute(frameURL))\"/>"
      }
      for zone in zones {
        out += "<zone xml:id=\"\(XMLFormatter.escapingAttribute(zone.id))\""
        if !zone.type.isEmpty { out += " type=\"\(XMLFormatter.escapingAttribute(zone.type))\"" }
        if !zone.rendition.isEmpty { out += " rendition=\"\(XMLFormatter.escapingAttribute(zone.rendition))\"" }
        out +=
          " ulx=\"\(TEIZone.number(zone.ulx))\" uly=\"\(TEIZone.number(zone.uly))\""
          + " lrx=\"\(TEIZone.number(zone.lrx))\" lry=\"\(TEIZone.number(zone.lry))\"/>"
      }
      if let textBlock {
        out +=
          "<zone xml:id=\"\(XMLFormatter.escapingAttribute(textBlock.id))\" type=\"\(textBlockType)\""
          + (textBlock.derived ? " subtype=\"\(derivedSubtype)\"" : "")
          + " points=\"\(textBlock.pointsText)\""
          + (textBlock.style.isEmpty ? "" : " style=\"\(textBlock.style)\"") + "/>" + textBlock.layout
      }
      return out + "</surface>"
    }
  }
#endif
