#if SERVER
  import Foundation

  /// A figure's drawing (`TEILine.Kind.figure`'s `graphic`), read from the
  /// SVG it is filed as (gnorium-python `calibration.figure_trace`: an
  /// `<svg>` of `<path>`s, one per ink, each filled `currentColor`) and
  /// served as the reader references it (`referenced`): the reader draws
  /// it with `<use href="…#figure">`, so it paints in the page's ink from
  /// the first frame, stays one cached request, and keeps the page small
  /// (user, 2026-10-31: an `<img>` of it painted `currentColor` black until
  /// the client inlined it, and inlining it put a cover's 600 KB of paths
  /// in every load).
  ///
  /// Only what a drawing is is read: the SVG's size and view box, and each
  /// path's outline, fill, fill rule and ink class. Anything else the text
  /// holds (another element, a script, a handler) is never carried over,
  /// and the drawing is written again from these values, escaped as any
  /// attribute is.
  public struct TEIDrawing: Sendable, Equatable {
    public struct Path: Sendable, Equatable {
      /// Its ink's class (`ink-red`), "" for the print layer.
      public let ink: String
      public let fill: String
      public let fillRule: String
      public let d: String

      public init(ink: String, fill: String, fillRule: String, d: String) {
        self.ink = ink
        self.fill = fill
        self.fillRule = fillRule
        self.d = d
      }
    }

    public let width: String
    public let height: String
    public let viewBox: String
    public let paths: [Path]

    /// The id of the drawing in the file it is served as (`referenced`),
    /// which the reader's `<use>` names.
    public static let fragment = "figure"

    /// The W3C SVG XML namespace required on the root `<svg>` and every
    /// traversed drawable element.
    public static let svgNamespace = "http://www.w3.org/2000/svg"

    /// The custom property a reader sets an ink's color in (`--tei-ink-red`
    /// for `ink-red`): a page's style never reaches into a drawing used
    /// from another file, but an inherited property does.
    public static func inkProperty(_ ink: String) -> String { "--tei-\(ink)" }

    /// The file the reader references it in: a `<symbol>` (`fragment`) of
    /// its paths at its view box, stretched to the box it is used in as the
    /// figure's image filled its setting, used once so the file shows alone
    /// too. Its print is `currentColor`, the reader's `<use>`'s; another
    /// ink its class and its reader's property (`inkProperty`), else the
    /// print's color.
    public var referenced: String {
      func attribute(_ name: String, _ value: String) -> String {
        value.isEmpty ? "" : " \(name)=\"\(XMLFormatter.escapingAttribute(value))\""
      }
      let safeWidth = Self.sanitizeLength(width)
      let safeHeight = Self.sanitizeLength(height)
      let safeViewBox = Self.sanitizeViewBox(viewBox)
      let paths = paths.map { path in
        let safeInk = Self.isValidInkToken(path.ink) ? path.ink : ""
        let safeFill = Self.sanitizeFill(path.fill)
        let safeFillRule = Self.sanitizeFillRule(path.fillRule)
        let ink = safeInk.isEmpty ? "" : attribute("class", safeInk) + attribute("style", "fill:var(\(Self.inkProperty(safeInk)),currentColor)")
        return "<path" + ink + attribute("fill", safeFill) + attribute("fill-rule", safeFillRule) + attribute("d", path.d) + "/>"
      }.joined()
      return "<svg xmlns=\"http://www.w3.org/2000/svg\"" + attribute("width", safeWidth) + attribute("height", safeHeight)
        + attribute("viewBox", safeViewBox) + "><symbol id=\"\(Self.fragment)\"" + attribute("viewBox", safeViewBox)
        + " preserveAspectRatio=\"none\">" + paths + "</symbol><use href=\"#\(Self.fragment)\" width=\"100%\" height=\"100%\"/></svg>"
    }

    private static func isSVGElement(_ element: TEIMarkup.Element, named localName: String) -> Bool {
      element.namespaceURI == Self.svgNamespace && element.name == localName
    }

    /// The drawing `svg` is; nil where it is not an SVG-namespace `<svg>` or
    /// draws no SVG-namespace `<path>`.
    public init?(svg: String) {
      let root = TEIMarkup.document(svg)
      guard root.elements.count == 1,
        let element = root.elements.first,
        Self.isSVGElement(element, named: "svg")
      else { return nil }
      var paths: [Path] = []
      func collect(_ parent: TEIMarkup.Element) {
        for child in parent.elements {
          guard child.namespaceURI == Self.svgNamespace else { continue }
          if child.name == "path" {
            let d = child.attribute("d")
            guard !d.isEmpty else { continue }
            let ink = child.attribute("class").split(separator: " ")
              .map(String.init)
              .first { Self.isValidInkToken($0) } ?? ""
            paths.append(.init(
              ink: ink,
              fill: Self.sanitizeFill(child.attribute("fill")),
              fillRule: Self.sanitizeFillRule(child.attribute("fill-rule")),
              d: d))
          } else if child.name == "g" {
            collect(child)
          }
        }
      }
      collect(element)
      guard !paths.isEmpty else { return nil }
      width = Self.sanitizeLength(element.attribute("width"))
      height = Self.sanitizeLength(element.attribute("height"))
      viewBox = Self.sanitizeViewBox(element.attribute("viewBox"))
      self.paths = paths
    }

    private static func isValidInkToken(_ token: String) -> Bool {
      guard token.hasPrefix("ink-"), token.count > 4 else { return false }
      return token.utf8.allSatisfy { b in
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
          || (b >= 0x30 && b <= 0x39) || b == 0x2D || b == 0x5F
      }
    }

    /// Allowlists safe SVG `fill` values (`currentColor`, `none`, or `#RGB`/`#RGBA`/`#RRGGBB`/`#RRGGBBAA`),
    /// stripping paint-server `url(...)` and arbitrary CSS functions.
    private static func sanitizeFill(_ raw: String) -> String {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return "" }
      let lowered = trimmed.lowercased()
      if lowered == "currentcolor" { return "currentColor" }
      if lowered == "none" { return "none" }
      if trimmed.hasPrefix("#") {
        let hex = trimmed.dropFirst()
        let count = hex.count
        if (count == 3 || count == 4 || count == 6 || count == 8),
          hex.utf8.allSatisfy({ b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)
          })
        {
          return trimmed
        }
      }
      return ""
    }

    private static func sanitizeFillRule(_ raw: String) -> String {
      let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      return (lowered == "nonzero" || lowered == "evenodd") ? lowered : ""
    }

    private static func sanitizeLength(_ raw: String) -> String {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return "" }
      let units = ["px", "pt", "rem", "em", "mm", "cm", "in", "%"]
      var numberPart = trimmed
      var matchedUnit = ""
      for unit in units where trimmed.hasSuffix(unit) {
        numberPart = String(trimmed.dropLast(unit.count))
        matchedUnit = unit
        break
      }
      guard !numberPart.isEmpty,
        numberPart.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2E }),
        let value = Double(numberPart), value.isFinite, value >= 0
      else { return "" }
      return numberPart + matchedUnit
    }

    private static func sanitizeViewBox(_ raw: String) -> String {
      let parts = raw.split(whereSeparator: { $0.isWhitespace || $0 == "," })
      guard parts.count == 4 else { return "" }
      var values: [Double] = []
      values.reserveCapacity(4)
      for part in parts {
        guard let v = Double(part), v.isFinite else { return "" }
        values.append(v)
      }
      guard values[2] >= 0, values[3] >= 0 else { return "" }
      return parts.joined(separator: " ")
    }
  }
#endif
