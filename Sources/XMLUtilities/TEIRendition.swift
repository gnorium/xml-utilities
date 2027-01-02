#if SERVER
import Foundation

/// The type area a work's pages are set in (`TEIRendition.typeAreaRendition`): its
/// body type on its scans, in their pixels per em, and in that em the main
/// text block's measure and height and the leaf's four margins around a
/// page's content (user, 2026-10-28: its head and foot, its inner margin at
/// the fold and its outer at the fore-edge; gnorium-python `WorkTypeArea`).
public struct TEIWorkTypeArea: Sendable, Equatable {
  public let body: Double
  public let measure: Double
  public let height: Double
  public let head: Double
  public let foot: Double
  public let inner: Double
  public let outer: Double
  /// The width of the work's scans in its em (`max-inline-size`; gnorium-python
  /// `WorkTypeArea.width`, user, 2026-10-18): the book is set in one type, so a
  /// scan of it, at any resolution, has its em as its width over this. 0
  /// where the type area does not declare it.
  public let width: Double

  public init(
    body: Double, measure: Double, height: Double, head: Double, foot: Double, inner: Double, outer: Double,
    width: Double = 0
  ) {
    self.body = body
    self.measure = measure
    self.height = height
    self.head = head
    self.foot = foot
    self.inner = inner
    self.outer = outer
    self.width = width
  }

  /// The smallest of its margins: by how much more a leaf must be larger
  /// to be a page of its own size (`TEIPage.typeArea`).
  public var leastMargin: Double { min(head, foot, inner, outer) }

  /// Its margins as CSS's `margin` in em, a recto's (head, right: its
  /// outer, foot, left: its inner; gnorium-python
  /// `facsimile.margin_shorthand`), one length where the four are one.
  func marginShorthand(_ text: (Double) -> String) -> String {
    let sides = [head, outer, foot, inner].map(text)
    return Set(sides).count == 1 ? sides[0] : sides.joined(separator: " ")
  }
}

/// The type area one page is set in (`TEIPage.typeArea`), in em of its work's body
/// type: the main text block's measure and height, and the leaf's margins
/// around the page's content, its inner one at the fold—a recto's left, a
/// verso's right (`recto`: its own leaf's narrower side, user,
/// 2026-10-28); and, for a page genuinely larger than its work's (a plate,
/// a foldout), its own size (0 for any other page).
public struct TEIPageTypeArea: Sendable, Equatable {
  public let measure: Double
  public let height: Double
  public let head: Double
  public let foot: Double
  public let inner: Double
  public let outer: Double
  public let recto: Bool
  public let pageWidth: Double
  public let pageHeight: Double

  public init(
    measure: Double, height: Double, head: Double, foot: Double, inner: Double, outer: Double, recto: Bool = true,
    pageWidth: Double = 0, pageHeight: Double = 0
  ) {
    self.measure = measure
    self.height = height
    self.head = head
    self.foot = foot
    self.inner = inner
    self.outer = outer
    self.recto = recto
    self.pageWidth = pageWidth
    self.pageHeight = pageHeight
  }

  /// Its left margin: a recto's inner, a verso's outer.
  public var left: Double { recto ? inner : outer }
  /// Its right margin: a recto's outer, a verso's inner.
  public var right: Double { recto ? outer : inner }
}

/// A bounded subset of standard TEI CSS rendition, describing source layout.
/// No positioning, text coordinates, URLs, arbitrary selectors or fonts.
public enum TEIRendition {
  public static let properties = [
    "font-size", "line-height", "letter-spacing", "word-spacing", "text-indent", "margin-top", "margin-bottom",
    "margin-left", "margin-right", "margin-block-start", "margin-block-end", "margin-inline-start",
    "margin-inline-end", "text-align", "font-weight", "font-style", "font-variant-caps", "font-variant-numeric",
    "column-gap", "grid-template-columns",
    "inline-size", "block-size", "border-style", "border-inline-style", "border-block-style",
    "border-inline-start-style", "border-inline-end-style", "border-block-start-style", "border-block-end-style",
    "border-color", "border-inline-color", "border-block-color", "border-inline-start-color",
    "border-inline-end-color", "border-block-start-color", "border-block-end-color",
    "padding", "padding-block", "padding-inline", "padding-block-start",
    "padding-block-end", "padding-inline-start", "padding-inline-end", "background-color",
    // A display line shaped to its print (gnorium-python `base_tei._shape`): the face's width axis, and a
    // scale about its baseline (`translateY(<em>)scale(<s>)` or `scale(<x>,<y>)`, one token: a rend's
    // tokens part at white space).
    "font-stretch", "transform", "writing-mode", "direction",
  ]

  /// The least and most a shaped line's scale may be on either axis, and the face's width axis in percent
  /// (the edition face's narrowest is 62.5%). gnorium-python's `tei_encoding.TRANSFORM_SCALES` and
  /// `FONT_STRETCHES`.
  public static let transformScales: ClosedRange<Double> = 0.25...4
  public static let fontStretches: ClosedRange<Double> = 50...200

  /// The properties CSS inherits: a child's own declaration of one
  /// overrides its parent's, and where it has none it takes its parent's.
  static let inherited: Set<String> = [
    "font-size", "line-height", "letter-spacing", "word-spacing", "text-indent", "text-align", "font-weight",
    "font-style", "font-variant-caps", "font-variant-numeric", "writing-mode", "direction",
  ]
  /// A block's inline margins: its box's, which the boxes inside it stand
  /// within.
  static let inlineMargins: Set<String> = ["margin-left", "margin-right", "margin-inline-start", "margin-inline-end"]
  /// A block's margin before it: its first child's collapses with it.
  static let startMargins: Set<String> = ["margin-top", "margin-block-start"]
  /// A block's margin after it: its last child's collapses with it.
  static let endMargins: Set<String> = ["margin-bottom", "margin-block-end"]
  /// The CSS border-style properties accepted on TEI blocks: shorthand
  /// `border-style` plus logical axis and per-side border styles.
  public static let borderStyleProperties: Set<String> = [
    "border-style", "border-inline-style", "border-block-style", "border-inline-start-style",
    "border-inline-end-style", "border-block-start-style", "border-block-end-style",
  ]
  /// The CSS border-color properties accepted on TEI blocks: shorthand
  /// `border-color` plus logical axis and per-side border colors.
  public static let borderColorProperties: Set<String> = [
    "border-color", "border-inline-color", "border-block-color", "border-inline-start-color",
    "border-inline-end-color", "border-block-start-color", "border-block-end-color",
  ]
  /// What draws a block's box—a printed rule around it (`borderStyleProperties`,
  /// named `borderColorProperties`), its inset (`padding…`), its measure (`inline-size`),
  /// its own ground (a shaded box, a tinted panel: `background-color`)—and places
  /// it: its own box's, which no child takes.
  public static let boxProperties: Set<String> = borderStyleProperties.union(borderColorProperties).union([
    "padding", "padding-block", "padding-inline", "padding-block-start", "padding-block-end",
    "padding-inline-start", "padding-inline-end", "inline-size", "block-size", "background-color",
  ])

  /// The largest length a CSS length (and a `<space>`'s) may measure in
  /// `unit`: in the body type's em, twice the page-em bounds they replace.
  /// gnorium-python's `tei_encoding._length_bound`.
  public static func lengthBound(unit: String) -> Double {
    unit == "px" || unit == "pt" ? 1024 : 64
  }

  public static func valid(property: String, value: String) -> Bool {
    if property == "text-align" { return ["left", "right", "center", "justify", "start", "end"].contains(value) }
    if property == "font-weight" { return ["normal", "bold", "400", "600", "700"].contains(value) }
    if property == "font-style" { return ["normal", "italic"].contains(value) }
    if property == "font-variant-caps" { return ["normal", "small-caps"].contains(value) }
    // Old-style or lining figures, as the print sets its numerals (the
    // edition face's onum and lnum).
    if property == "font-variant-numeric" { return ["normal", "oldstyle-nums", "lining-nums"].contains(value) }
    if property == "writing-mode" { return ["horizontal-tb", "vertical-lr", "vertical-rl"].contains(value) }
    if property == "direction" { return ["ltr", "rtl"].contains(value) }
    if borderStyleProperties.contains(property) {
      return ["none", "solid", "double", "dotted", "dashed"].contains(value)
    }
    // Named border ink: strictly one of the 13 canonical ISCC–NBS ink names
    // (`TEIRenderer.inks`), painted via the theme-aware OKLCH palette rather
    // than raw hex or browser color keywords.
    if borderColorProperties.contains(property) { return TEIRenderer.inks.contains(value) }
    // A region's own ground (user, 2026-10-25: gnorium-python
    // `base_tei.fills`), drawn as encoded in every theme: "#rrggbb" only.
    if property == "background-color" { return isHexColor(value) }
    if property == "grid-template-columns" {
      return parsedColumnTracks(value, allowComma: false) != nil
    }
    if property == "font-stretch" {
      guard value.hasSuffix("%"), let number = plainNumber(String(value.dropLast())) else { return false }
      return fontStretches.contains(number)
    }
    if property == "transform" {
      // translateY(<em>)scale(<s>) or scale(<x>,<y>), as a rend's tokens lowercase it.
      let text = value.lowercased()
      guard text.hasPrefix("translatey("), text.hasSuffix(")"), let close = text.firstIndex(of: ")") else { return false }
      let lift = text[text.index(text.startIndex, offsetBy: 11)..<close]
      let rest = text[text.index(after: close)...]
      guard lift.hasSuffix("em"), rest.hasPrefix("scale(") else { return false }
      let liftText = String(lift.dropLast(2))
      guard let move = plainNumber(liftText.hasPrefix("-") ? String(liftText.dropFirst()) : liftText),
        move <= lengthBound(unit: "em")
      else { return false }
      let parts = rest.dropFirst(6).dropLast().split(separator: ",", omittingEmptySubsequences: false).map(String.init)
      let numbers = parts.compactMap(plainNumber)
      return (1...2).contains(parts.count) && numbers.count == parts.count && numbers.allSatisfy(transformScales.contains)
    }
    guard properties.contains(property), let length = Length(value) else { return false }
    let (number, unit) = (length.value, length.unit)
    switch property {
    case "font-size":
      return bodyEm(of: length).map(fontSizes.contains) ?? false
    case "line-height":
      if unit == "" || unit == "em" { return (0.75...3).contains(number) }
      if unit == "%" { return (75...300).contains(number) }
      // A step of the witness's type scale, in rem (gnorium-python
      // `type_scale`): a relative line-height's bounds at the font-size
      // bounds.
      if unit == "rem" { return (0.75 * fontSizes.lowerBound...3 * fontSizes.upperBound).contains(number) }
      return false
    case "inline-size", "block-size":
      // A rule's or a type area's measure (a page's text block's height): up
      // to a page's, never negative. Lengths are in the body type's em
      // (user, 2026-10-14), a page some sixty of them wide and eighty
      // tall: twice the page-em bounds they replace.
      if unit == "" { return number == 0 }
      if unit == "%" { return (0...100).contains(number) }
      if unit == "em" || unit == "rem" { return (0...128).contains(number) }
      if unit == "px" || unit == "pt" { return (0...2048).contains(number) }
      return (0...64).contains(number)
    case "margin-top", "margin-bottom", "margin-left", "margin-right",
      "margin-block-start", "margin-block-end", "margin-inline-start", "margin-inline-end":
      // Margins position lines and hanging marginals across a type area whose
      // `inline-size`/`block-size` reaches up to 128em/rem (2048px/pt), and may
      // be negative for overhanging margin notes.
      if unit == "" { return number == 0 }
      let bound: Double
      if unit == "em" || unit == "rem" {
        bound = 128
      } else if unit == "px" || unit == "pt" {
        bound = 2048
      } else {
        bound = lengthBound(unit: unit)
      }
      return abs(number) <= bound
    default:
      if unit == "" { return number == 0 }
      let bound = lengthBound(unit: unit)
      // A margin may be negative: a note in a margin placed over the
      // type area's empty part, by its measured white (user, 2026-10-14).
      return abs(number) <= bound
        && (number >= 0 || ["text-indent", "letter-spacing", "word-spacing"].contains(property) || property.hasPrefix("margin"))
    }
  }

  /// The type sizes a page may set, in em of the work's body type (its
  /// 1em, the renderer's 16 px): each written value, and each element's size as the
  /// cascade computes it (`cascade`), so a size written inside a smaller
  /// one is held to the same bounds (user, 2026-10-14). gnorium-python's
  /// `tei_encoding.FONT_SIZES`.
  public static let fontSizes: ClosedRange<Double> = 0.5...6

  /// A font-size in em of the body type: em and rem as written (the
  /// page's font is the root's, the body type), % of it, px of its 16, pt
  /// as CSS's 4/3 px; nil for a unit a font-size does not take.
  static func bodyEm(of size: Length) -> Double? {
    switch size.unit {
    case "em", "rem": return size.value
    case "%": return size.value / 100
    case "px": return size.value / 16
    case "pt": return size.value / 12
    default: return nil
    }
  }

  /// The font-size a cascaded rend (`cascade`) computes, in em: 1
  /// where it sets none; nil when non-positive or invalid.
  public static func fontSize(of rend: String) -> Double? {
    guard let size = Setting(rend).length("font-size") else { return 1 }
    guard let em = bodyEm(of: size), em.isFinite, em > 0 else { return nil }
    return em
  }

  /// The leading a rend sets its lines at, in em of its own type: a
  /// line-height as a number or in em as written, a percentage over a
  /// hundred, a step of the type scale (rem, the body type's em) over its
  /// font-size (`fontSize`); nil where it sets none `css(from:)` draws
  /// (Hamlet Q1 p. 3's heading, 0.7294em, under the bounds, is drawn at
  /// the reader's), or none it can compare. Under 1, its lines stand
  /// closer than its type is tall: the pitch of lines that never wrap (a
  /// line placed by its zone is its box's height, `TEIPage.placedByZone`),
  /// which a reflowed line that wraps sets solid (TEIView, user
  /// 2026-11-03).
  public static func leading(of rend: String) -> Double? {
    let setting = Setting(rend)
    guard let value = setting.value("line-height"), valid(property: "line-height", value: value),
      let height = Length(value)
    else { return nil }
    switch height.unit {
    case "", "em": return height.value
    case "%": return height.value / 100
    case "rem":
      guard let size = fontSize(of: rend), size > 0 else { return nil }
      return height.value / size
    default: return nil
    }
  }

  private static func parsedColumnTracks(_ value: String, allowComma: Bool) -> [Length]? {
    let rawParts: [Substring]
    if allowComma && value.contains(",") {
      guard !value.contains(where: \.isWhitespace) else { return nil }
      rawParts = value.split(separator: ",", omittingEmptySubsequences: false)
    } else {
      rawParts = value.split(whereSeparator: \.isWhitespace)
    }
    guard (1...12).contains(rawParts.count) else { return nil }
    var tracks: [Length] = []
    tracks.reserveCapacity(rawParts.count)
    for part in rawParts {
      let text = String(part)
      guard !text.isEmpty, let length = Length(text), length.unit == "em",
        length.value.isFinite, length.value > 0, length.value <= 128
      else { return nil }
      tracks.append(length)
    }
    return tracks
  }

  public static func tokens(_ css: String) -> String {
    css.split(separator: ";").compactMap { declaration -> String? in
      let pair = declaration.split(separator: ":", maxSplits: 1)
      guard pair.count == 2 else { return nil }
      let name = pair[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if name == "grid-template-columns" {
        guard let tracks = parsedColumnTracks(value, allowComma: false) else { return nil }
        let encoded = tracks.map(\.text).joined(separator: ",")
        return "css:grid-template-columns=\(encoded)"
      }
      guard valid(property: name, value: value) else { return nil }
      return "css:\(name)=\(value)"
    }.joined(separator: " ")
  }

  /// The CSS a rend's `css:` tokens declare; with `only`, just those
  /// properties, with `excluding`, all but those.
  ///
  /// A box set with a letter-spacing ends that much before its box's end:
  /// CSS spaces after every letter, its last one too, where the print
  /// spaces only between them. So it is set that much past its end
  /// (`margin-inline-end` less its letter-spacing, the margin it declares
  /// kept beside it), and a tracked line centered or set right stands on
  /// its ink as the print's does, never half a gap (or a whole one) toward
  /// its start (Hamlet Q1 p. 3's "HAMLET", 0.576em: user, 2026-10-30).
  /// Every box the renderer styles from a rend is one box, its rend the
  /// cascade's (`cascade`), so a letter-spacing is made good once, by the
  /// box it is drawn in; the ink measures (artifact-core `InkExtent`,
  /// gnorium-python `layout_preview`) read glyphs, never the space after.
  public static func css(from rend: String, only: Set<String>? = nil, excluding: Set<String> = []) -> String {
    renderedCSS(from: rend, only: only, excluding: excluding, applyingCompensation: true)
  }

  /// Renders validated CSS declarations from `rend`; set `applyingCompensation`
  /// to `false` when serializing source headers so letter-spacing compensation
  /// is applied strictly once during final rendering.
  public static func renderedCSS(
    from rend: String, only: Set<String>? = nil, excluding: Set<String> = [],
    applyingCompensation: Bool = true
  ) -> String {
    var declarations: [(name: String, value: String)] = []
    for token in rend.split(whereSeparator: \.isWhitespace) {
      guard token.hasPrefix("css:") else { continue }
      let pair = token.dropFirst(4).split(separator: "=", maxSplits: 1)
      guard pair.count == 2 else { continue }
      let name = String(pair[0])
      let rawValue = String(pair[1])
      let cssValue =
        name == "grid-template-columns"
        ? (parsedColumnTracks(rawValue, allowComma: true)?.map(\.text).joined(separator: " ") ?? "")
        : rawValue
      guard valid(property: name, value: cssValue) else { continue }
      guard only?.contains(name) ?? true, !excluding.contains(name) else { continue }
      declarations.append((name, cssValue))
    }
    let end = "margin-inline-end"
    if applyingCompensation, only?.contains(end) ?? true, !excluding.contains(end),
      let spacing = declarations.last(where: { $0.name == "letter-spacing" }).flatMap({ Length($0.value) }),
      spacing.value != 0
    {
      let made: String
      if let declared = declarations.last(where: { $0.name == end }) {
        made =
          Length(declared.value).flatMap { Length.combine($0, spacing, -) }?.text
          ?? "calc(\(declared.value) - \(spacing.text))"
        declarations.removeAll { $0.name == end }
      } else {
        made = Length(value: -spacing.value, unit: spacing.unit).text
      }
      declarations.append((end, made))
    }
    return declarations.map { "\($0.name):\($0.value);" }.joined()
  }

  /// The work's type area's rendition (gnorium-python `facsimile.type_area_rendition`,
  /// user, 2026-10-14): the work's body type on its scans (`font-size`, in
  /// the scans' pixels, as its surfaces' graphics count them: type set on
  /// an image shown at its own pixels), and in that em the main text block
  /// every page of the text is set in—its measure (`inline-size`) and its
  /// height (`block-size`)—and the margin around a page's content
  /// (`margin`): the medians of its pages' measured main text blocks
  /// (`TEIFacsimile.workTypeArea`). TEI's own CSS rendition of `<text>` in the
  /// header's `<tagsDecl>`, so a document carries it and a page drawn alone
  /// is handed it with the rest (`header`); derived, written again whenever
  /// a page is laid in. Every em the TEI writes is this body type's.
  public static let typeAreaID = "text-block"

  public static func typeAreaRendition(_ typeArea: TEIWorkTypeArea) -> String {
    "<rendition xml:id=\"\(typeAreaID)\" scheme=\"css\" selector=\"text\">"
      + "font-size:\(Length(value: typeArea.body, unit: "px").text);inline-size:\(Length(value: typeArea.measure, unit: "em").text);"
      + "block-size:\(Length(value: typeArea.height, unit: "em").text);margin:\(typeArea.marginShorthand { Length(value: $0, unit: "em").text })"
      + (typeArea.width > 0 ? ";max-inline-size:\(Length(value: typeArea.width, unit: "em").text)" : "") + "</rendition>"
  }

  /// The work's type area the renditions declare (`typeAreaID`); nil where they
  /// declare none, or one without its body type.
  public static func typeArea(in definitions: [String: String]) -> TEIWorkTypeArea? {
    guard let rend = definitions[typeAreaID] else { return nil }
    let setting = Setting(rend)
    guard let body = setting.length("font-size"), body.unit == "px", body.value > 0,
      let measure = setting.length("inline-size"), measure.unit == "em", measure.value > 0,
      let height = setting.length("block-size"), height.unit == "em", height.value > 0,
      let margins = marginSides(setting.value("margin") ?? "")
    else { return nil }
    let width = setting.length("max-inline-size")
    return TEIWorkTypeArea(
      body: body.value, measure: measure.value, height: height.value, head: margins.top, foot: margins.bottom,
      inner: margins.left, outer: margins.right, width: width?.unit == "em" ? width?.value ?? 0 : 0)
  }

  /// CSS's `margin` shorthand in em (one to four lengths: every side; head
  /// and foot, sides; head, sides, foot; head, right, foot, left) as its
  /// four sides (gnorium-python `type_scale.margin_sides`); nil where it is
  /// no such. A type area's is a recto's: its left its inner, its right its
  /// outer.
  static func marginSides(_ value: String) -> (top: Double, right: Double, bottom: Double, left: Double)? {
    // Its lengths apart by white, or by commas in a rend token (`typeAreaTokens`), which white would part.
    let parts = value.split { $0.isWhitespace || $0 == "," }.map { Length(String($0).lowercased()) }
    guard (1...4).contains(parts.count), parts.allSatisfy({ $0?.unit == "em" && ($0?.value ?? -1) >= 0 }) else { return nil }
    let values = parts.compactMap { $0?.value }
    switch values.count {
    case 1: return (values[0], values[0], values[0], values[0])
    case 2: return (values[0], values[1], values[0], values[1])
    case 3: return (values[0], values[1], values[2], values[1])
    default: return (values[0], values[1], values[2], values[3])
    }
  }

  /// The work's type area's declarations as tokens: its geometry lengths in
  /// their required units (`typeArea(in:)`) alongside any supported non-geometry
  /// CSS rendition declarations (such as `writing-mode` and `direction`).
  static func typeAreaTokens(_ css: String) -> String {
    let units = ["font-size": "px", "inline-size": "em", "block-size": "em", "margin": "em", "max-inline-size": "em"]
    return css.split(separator: ";").compactMap { declaration -> String? in
      let pair = declaration.split(separator: ":", maxSplits: 1)
      guard pair.count == 2 else { return nil }
      let name = pair[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if let unit = units[name] {
        if name == "margin" {
          return marginSides(value) == nil
            ? nil
            : "css:\(name)=\(value.split { $0.isWhitespace || $0 == "," }.joined(separator: ","))"
        }
        guard let length = Length(value), length.unit == unit, length.value >= 0 else { return nil }
        return "css:\(name)=\(value)"
      }
      guard valid(property: name, value: value) else { return nil }
      return "css:\(name)=\(value)"
    }.joined(separator: " ")
  }

  /// Serializes validated original (uncompensated) rendition declarations as
  /// a `<teiHeader><encodingDesc><tagsDecl>...</tagsDecl></encodingDesc></teiHeader>`
  /// block. Final rendering applies letter-spacing compensation once via
  /// `renderedCSS(from:applyingCompensation: true)` / `css(from:)`.
  public static func serializeHeader(_ definitions: [String: String]) -> String {
    guard !definitions.isEmpty else { return "" }
    let entries = definitions.keys.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }.map { id in
      let selector = id == typeAreaID ? " selector=\"text\"" : ""
      let declared: String
      if id == typeAreaID {
        let extra = renderedCSS(
          from: definitions[id] ?? "", excluding: typeAreaFieldNames, applyingCompensation: false)
        if let area = typeArea(in: definitions) {
          let base = typeAreaDeclarations(area)
          declared = extra.isEmpty ? base : base + ";" + extra
        } else {
          declared = extra
        }
      } else {
        declared = renderedCSS(from: definitions[id] ?? "", applyingCompensation: false)
      }
      return "<rendition xml:id=\"\(XMLFormatter.escapingAttribute(id))\" scheme=\"css\"\(selector)>\(XMLFormatter.escapingText(declared))</rendition>"
    }.joined()
    return XMLFormatter.prettified("<teiHeader><encodingDesc><tagsDecl>" + entries + "</tagsDecl></encodingDesc></teiHeader>")
  }

  public static func header(_ definitions: [String: String]) -> String {
    serializeHeader(definitions)
  }

  /// The work's type area's declarations as its rendition writes them.
  static func typeAreaDeclarations(_ typeArea: TEIWorkTypeArea) -> String {
    let rendition = typeAreaRendition(typeArea)
    guard let open = rendition.firstIndex(of: ">"), let close = rendition.range(of: "</rendition>") else { return "" }
    return String(rendition[rendition.index(after: open)..<close.lowerBound])
  }

  /// The renditions a TEI document, page or header declares (its work
  /// type area and type scale among them), as `TEIPage.renditions` keeps them.
  public static func declarations(of xml: String) -> [String: String] {
    var out: [String: String] = [:]
    let exact = exactDeclarations(of: xml)
    out.reserveCapacity(exact.count)
    for entry in exact.values {
      out[entry.id] = entry.tokens
    }
    return out
  }

  /// Byte-exact rendition map keyed by UTF-8 bytes of `xml:id` so canonically
  /// equivalent XML identifiers (`é` vs `e\u{0301}`) remain distinct.
  static func exactDeclarations(of xml: String) -> [[UInt8]: (id: String, tokens: String)] {
    // A manuscript can have tens of thousands of word zones but just a
    // few declarations in the header. Keep the full parser for fragments,
    // later declarations (including qualified names), and ambiguous ends.
    if xml.utf8.count >= TEIRenderer.PageIndex.threshold,
      let close = xml.range(of: "</teiHeader>", options: .literal),
      xml.range(of: "<rendition", options: .literal, range: close.upperBound..<xml.endIndex) == nil,
      xml.range(of: ":rendition", options: .literal, range: close.upperBound..<xml.endIndex) == nil
    {
      let prefix = String(xml[..<close.upperBound])
      if !prefix.contains("<!--"), !prefix.contains("<![CDATA["), !prefix.contains("<!DOCTYPE") {
        return exactDeclarations(in: TEIMarkup.document(prefix))
      }
    }
    return exactDeclarations(in: TEIMarkup.document(xml))
  }

  // MARK: - The witness's renditions in a header

  /// The kinds of a type scale's step, in the order a header declares them,
  /// and the CSS property each sets (gnorium-python `type_scale.KINDS`,
  /// `PROPERTY`).
  static let stepKinds = ["size", "leading", "indent", "gap"]
  static let stepProperty = [
    "size": "font-size", "leading": "line-height", "indent": "text-indent", "gap": "margin-block-start",
  ]

  /// The renditions a page's or a document's header declares across every
  /// `<tagsDecl>` container in document order; "" where it declares none
  /// (gnorium-python `type_scale.renditions_of`).
  public static func renditions(of tei: String) -> String {
    let containers = TEIMarkup.elementSpans(named: "tagsDecl", in: tei, teiOnly: true)
    guard !containers.isEmpty else { return "" }
    return containers.flatMap { declared in
      renditionElements(
        in: String(tei[declared.full]),
        initialBindings: declared.outerBindings,
        exactInitialBindings: declared.exactOuterBindings)
    }.joined()
  }

  /// Each `<rendition>` element in `markup`, as written, carrying any
  /// inherited namespace prefix declarations needed for it to remain valid
  /// standalone.
  static func renditionElements(
    in markup: String, initialBindings: [String: String] = [:],
    exactInitialBindings: [TEIMarkup.NamespaceBinding] = []
  ) -> [String] {
    TEIMarkup.elementSpans(
      named: "rendition", in: markup, teiOnly: true,
      initialBindings: initialBindings, exactInitialBindings: exactInitialBindings
    ).map {
      preservingBindings(
        String(markup[$0.full]), openTag: String(markup[$0.openTag]), bindings: $0.exactOuterBindings)
    }
  }

  /// Injects missing `xmlns:<prefix>="..."` declarations onto `element`'s
  /// opening tag for every non-`"xml"` prefix referenced within `element` that
  /// was inherited from `bindings`.
  private static func preservingBindings(
    _ element: String, openTag: String, bindings: [TEIMarkup.NamespaceBinding]
  ) -> String {
    guard !bindings.isEmpty else { return element }
    var bindingByBytes: [[UInt8]: TEIMarkup.NamespaceBinding] = [:]
    bindingByBytes.reserveCapacity(bindings.count)
    for binding in bindings {
      bindingByBytes[Array(binding.prefix.utf8)] = binding
    }
    var ownByBytes: [[UInt8]: String] = [:]
    for binding in TEIMarkup.NamespaceStack.exactNamespaceBindings(in: openTag[...]) {
      ownByBytes[Array(binding.prefix.utf8)] = binding.uri
    }
    var referencedPrefixes: [[UInt8]: String] = [:]
    for tagRange in TEIMarkup.tagRanges(in: element) {
      guard let info = TEIMarkup.tagInfo(of: element[tagRange]),
        let prefix = info.prefix, !prefix.isEmpty, !XMLFormatter.bytesEqual(prefix, "xml")
      else { continue }
      let keyBytes = Array(prefix.utf8)
      if referencedPrefixes[keyBytes] == nil {
        referencedPrefixes[keyBytes] = prefix
      }
    }
    guard !referencedPrefixes.isEmpty else { return element }
    var missing: [String] = []
    let sortedPrefixes = referencedPrefixes.values.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    for prefix in sortedPrefixes {
      let keyBytes = Array(prefix.utf8)
      guard ownByBytes[keyBytes] == nil, let inherited = bindingByBytes[keyBytes], !inherited.uri.isEmpty else {
        continue
      }
      missing.append(" xmlns:\(prefix)=\"\(XMLFormatter.escapingAttribute(inherited.uri))\"")
    }
    guard !missing.isEmpty, let openRange = element.range(of: openTag) else { return element }
    var updatedOpen = openTag
    if updatedOpen.hasSuffix("/>") {
      updatedOpen.insert(contentsOf: missing.joined(), at: updatedOpen.index(updatedOpen.endIndex, offsetBy: -2))
    } else if updatedOpen.hasSuffix(">") {
      updatedOpen.insert(contentsOf: missing.joined(), at: updatedOpen.index(before: updatedOpen.endIndex))
    } else {
      return element
    }
    var out = element
    out.replaceSubrange(openRange, with: updatedOpen)
    return out
  }

  /// Resolves incoming `<rendition>` elements in their own source context and
  /// adapts their namespace declarations for insertion under `inScope`, adding
  /// `xmlns="http://www.tei-c.org/ns/1.0"` on unprefixed `<rendition>` elements
  /// when the destination has a non-TEI default namespace.
  private static func adaptingBindings(_ renditions: String, to inScope: [TEIMarkup.NamespaceBinding]) -> String {
    let spans = TEIMarkup.elementSpans(named: "rendition", in: renditions, teiOnly: true)
    guard !spans.isEmpty else { return renditions }
    var destByBytes: [[UInt8]: TEIMarkup.NamespaceBinding] = [:]
    destByBytes.reserveCapacity(inScope.count)
    for binding in inScope {
      destByBytes[Array(binding.prefix.utf8)] = binding
    }
    let destDefault = destByBytes[[]]?.uri
    var text = renditions
    for span in spans.reversed() {
      var open = String(text[span.openTag])
      guard let info = TEIMarkup.tagInfo(of: open[...]) else { continue }
      var ownByBytes: [[UInt8]: String] = [:]
      for binding in TEIMarkup.NamespaceStack.exactNamespaceBindings(in: open[...]) {
        ownByBytes[Array(binding.prefix.utf8)] = binding.uri
      }
      var attr = ""
      if info.prefix == nil {
        if let destDefault, !XMLFormatter.bytesEqual(destDefault, TEIMarkup.teiNamespace),
          ownByBytes[[]] == nil
        {
          attr += " xmlns=\"\(TEIMarkup.teiNamespace)\""
        }
      } else if let prefix = info.prefix, !XMLFormatter.bytesEqual(prefix, "xml") {
        let pBytes = Array(prefix.utf8)
        if ownByBytes[pBytes] == nil {
          let destURI = destByBytes[pBytes]?.uri
          if destURI == nil || !XMLFormatter.bytesEqual(destURI!, TEIMarkup.teiNamespace) {
            attr += " xmlns:\(prefix)=\"\(TEIMarkup.teiNamespace)\""
          }
        }
      }
      guard !attr.isEmpty else { continue }
      if open.hasSuffix("/>") {
        open.insert(contentsOf: attr, at: open.index(open.endIndex, offsetBy: -2))
      } else if open.hasSuffix(">") {
        open.insert(contentsOf: attr, at: open.index(before: open.endIndex))
      }
      text.replaceSubrange(span.openTag, with: open)
    }
    return text
  }

  fileprivate enum ParsedRendition {
    case typeArea(TEIWorkTypeArea)
    case step(id: String, kind: String, value: Double)
    case other(id: String)
  }

  private static let typeAreaFieldNames: Set<String> = [
    "font-size", "inline-size", "block-size", "margin", "max-inline-size",
  ]

  private static func parseScaleLength(_ value: String?, unit: String) -> Double? {
    guard let value,
      let length = Length(value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()),
      length.unit == unit
    else { return nil }
    return length.value
  }

  /// Classifies a single `<rendition>` element as a pure work type area, a pure
  /// single-property `rem` scale step, or another declaration that must pass
  /// through `kept` verbatim. Multi-property, non-`rem`, malformed, or
  /// incomplete declarations never lose properties or drop out silently.
  fileprivate static func classify(_ written: String) -> ParsedRendition? {
    guard let span = TEIMarkup.elementSpans(named: "rendition", in: written, teiOnly: true).first,
      let element = read(written), !element.id.isEmpty
    else { return nil }
    let id = element.id
    let openAttrs = TEIMarkup.attributes(in: written[span.openTag])
    let scheme = openAttrs["scheme"] ?? ""
    guard scheme.isEmpty || scheme == "css" else { return .other(id: id) }
    var css: [String: String] = [:]
    var declarationCount = 0
    for rawDeclaration in element.text.split(separator: ";") {
      let trimmed = rawDeclaration.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.isEmpty { continue }
      let pair = trimmed.split(separator: ":", maxSplits: 1)
      guard pair.count == 2 else { return .other(id: id) }
      let name = pair[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, !value.isEmpty, css[name] == nil else { return .other(id: id) }
      css[name] = value
      declarationCount += 1
    }
    if id == typeAreaID {
      let selector = openAttrs["selector"] ?? ""
      guard (selector.isEmpty || selector == "text"),
        css.keys.allSatisfy({ typeAreaFieldNames.contains($0) }),
        let body = parseScaleLength(css["font-size"], unit: "px"), body > 0,
        let measure = parseScaleLength(css["inline-size"], unit: "em"), measure > 0,
        let height = parseScaleLength(css["block-size"], unit: "em"), height > 0,
        let margins = marginSides(css["margin"] ?? "")
      else { return .other(id: id) }
      let width: Double
      if let rawWidth = css["max-inline-size"] {
        guard let parsedWidth = parseScaleLength(rawWidth, unit: "em"), parsedWidth >= 0 else {
          return .other(id: id)
        }
        width = parsedWidth
      } else {
        width = 0
      }
      return .typeArea(
        TEIWorkTypeArea(
          body: body, measure: measure, height: height, head: margins.top, foot: margins.bottom,
          inner: margins.left, outer: margins.right, width: width))
    }
    if let step = parseStep(id),
      (openAttrs["selector"] ?? "").isEmpty,
      declarationCount == 1,
      let expectedProperty = stepProperty[step.kind],
      let value = parseScaleLength(css[expectedProperty], unit: "rem")
    {
      return .step(id: id, kind: step.kind, value: value)
    }
    return .other(id: id)
  }

  fileprivate static func serializeJoined(
    typeArea: TEIWorkTypeArea?, steps: [(id: String, kind: String, value: Double)]
  ) -> String {
    func order(_ step: (id: String, kind: String, value: Double)) -> (Int, Int) {
      (stepKinds.firstIndex(of: step.kind) ?? 0, parseStep(step.id)?.number ?? 0)
    }
    let header = typeArea.map { typeArea in
      "<rendition xml:id=\"\(typeAreaID)\" scheme=\"css\" selector=\"text\">"
        + "font-size:\(String(format: "%.2f", typeArea.body))px;inline-size:\(String(format: "%.2f", typeArea.measure))em;"
        + "block-size:\(String(format: "%.2f", typeArea.height))em;margin:\(typeArea.marginShorthand { String(format: "%.2f", $0) + "em" })"
        + (typeArea.width > 0 ? ";max-inline-size:\(String(format: "%.2f", typeArea.width))em" : "") + "</rendition>"
    } ?? ""
    return header
      + steps.sorted { order($0) < order($1) }.map { step in
        "<rendition xml:id=\"\(step.id)\" scheme=\"css\">\(stepProperty[step.kind] ?? ""):\(Length(value: step.value, unit: "rem").text)</rendition>"
      }.joined()
  }

  /// The witness's renditions over several declarations (each
  /// `renditions(of:)` a header): the first type area declared, and every step,
  /// the first declaration of an id kept—a later measurement only adds
  /// steps. As a header declares them: the type area first, then each kind's
  /// steps in id order; any other rendition is no part of them.
  /// gnorium-python `type_scale.joined(declared).xml`, the reference.
  public static func joined(_ declared: [String]) -> String {
    var typeArea: TEIWorkTypeArea?
    var steps: [(id: String, kind: String, value: Double)] = []
    var seenIDs: Set<[UInt8]> = []
    let typeAreaBytes = Array(typeAreaID.utf8)
    for renditions in declared {
      for written in renditionElements(in: renditions) {
        guard let parsed = classify(written) else { continue }
        switch parsed {
        case .typeArea(let area):
          if seenIDs.insert(typeAreaBytes).inserted {
            typeArea = area
          }
        case .step(let id, let kind, let value):
          if seenIDs.insert(Array(id.utf8)).inserted {
            steps.append((id, kind, value))
          }
        case .other(let id):
          seenIDs.insert(Array(id.utf8))
        }
      }
    }
    return serializeJoined(typeArea: typeArea, steps: steps)
  }

  /// The type area and steps `renditions` declare (gnorium-python
  /// `type_scale.parse`): the work's type area (`typeAreaID`), its body type in px
  /// and its lengths in em, and each step (`size-1`…), its value in rem;
  /// a rendition that is neither (including non-`rem` or multi-property
  /// declarations) is no part of them and passes through `kept` verbatim.
  static func scale(of renditions: String) -> (typeArea: TEIWorkTypeArea?, steps: [(id: String, kind: String, value: Double)]) {
    var typeArea: TEIWorkTypeArea?
    var steps: [(id: String, kind: String, value: Double)] = []
    var seenIDs: Set<[UInt8]> = []
    let typeAreaBytes = Array(typeAreaID.utf8)
    for written in renditionElements(in: renditions) {
      guard let parsed = classify(written) else { continue }
      switch parsed {
      case .typeArea(let area):
        if seenIDs.insert(typeAreaBytes).inserted {
          typeArea = area
        }
      case .step(let id, let kind, let value):
        if seenIDs.insert(Array(id.utf8)).inserted {
          steps.append((id, kind, value))
        }
      case .other(let id):
        seenIDs.insert(Array(id.utf8))
      }
    }
    return (typeArea, steps)
  }

  /// `document` with `renditions` as its header's `<tagsDecl>`, in place of
  /// any it had: in its `<encodingDesc>`, one made after its `<fileDesc>`
  /// (or a header made) where it has none (gnorium-python
  /// `type_scale.with_renditions`, for a document), one element per line,
  /// indented with the header it stands in (user, 2026-10-26). No renditions,
  /// none.
  public static func declaring(_ renditions: String, in document: String) -> String {
    func expandingLeadingWhitespace(_ range: Range<String.Index>, in source: String) -> Range<String.Index> {
      var start = range.lowerBound
      while start > source.startIndex {
        let prev = source.index(before: start)
        if source[prev].isWhitespace { start = prev } else { break }
      }
      return start..<range.upperBound
    }
    func isEmptyElement(_ span: TEIMarkup.ElementSpan, in source: String) -> Bool {
      guard let content = span.content else { return true }
      return source[content].allSatisfy(\.isWhitespace)
    }
    func firstOpeningTag(
      named target: String, in source: String
    ) -> (range: Range<String.Index>, innerBindings: [TEIMarkup.NamespaceBinding], prefix: String?)? {
      var ns = TEIMarkup.NamespaceStack()
      for range in TEIMarkup.tagRanges(in: source) {
        let token = source[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if info.isClosing {
          ns.pop(rawName: info.rawName, localName: info.name)
          continue
        }
        if ns.frames.count >= TEIMarkup.maxNestingDepth { return nil }
        let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
        let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
        let parsedAttrs = hasXML ? TEIMarkup.attributes(in: token) : nil
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
        if isTEI && !info.isSelfClosing && XMLFormatter.bytesEqual(info.name, target) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
          return (range, ns.exactActiveBindings, info.prefix)
        }
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
      }
      return nil
    }
    func firstClosingTag(named target: String, in source: String) -> Range<String.Index>? {
      var ns = TEIMarkup.NamespaceStack()
      for range in TEIMarkup.tagRanges(in: source) {
        let token = source[range]
        guard let info = TEIMarkup.tagInfo(of: token) else { continue }
        if info.isClosing {
          let isMatch = XMLFormatter.bytesEqual(info.name, target) && ns.isTEI(prefix: info.prefix)
          ns.pop(rawName: info.rawName, localName: info.name)
          if isMatch { return range }
          continue
        }
        if ns.frames.count >= TEIMarkup.maxNestingDepth { return nil }
        let hasXML = TEIMarkup.NamespaceStack.hasXMLAttribute(in: token)
        let exactOwn = hasXML ? TEIMarkup.NamespaceStack.exactNamespaceBindings(in: token) : []
        let parsedAttrs = hasXML ? TEIMarkup.attributes(in: token) : nil
        let isTEI = ns.isTEI(prefix: info.prefix, ownBindingList: exactOwn)
        if !info.isSelfClosing && !(isTEI && TEIMarkup.emptyElements.contains(info.name)) {
          ns.push(
            rawName: info.rawName, localName: info.name, prefix: info.prefix, token: token,
            parsedAttributes: parsedAttrs)
        }
      }
      return nil
    }

    func lineIndent(at index: String.Index, in source: String) -> String? {
      let start = source[..<index].lastIndex(of: "\n").map { source.index(after: $0) } ?? source.startIndex
      let lead = source[start..<index]
      return lead.allSatisfy({ $0 == " " }) ? String(lead) : nil
    }
    func formatted(_ markup: String, indent: String) -> String {
      XMLFormatter.prettified(markup).replacingOccurrences(of: "\n", with: "\n" + indent)
    }
    func innerBindings(of span: TEIMarkup.ElementSpan, in source: String) -> [TEIMarkup.NamespaceBinding] {
      var merged: [[UInt8]: TEIMarkup.NamespaceBinding] = [:]
      for b in span.exactOuterBindings { merged[Array(b.prefix.utf8)] = b }
      for b in TEIMarkup.NamespaceStack.exactNamespaceBindings(in: source[span.openTag]) {
        merged[Array(b.prefix.utf8)] = b
      }
      return merged.values.sorted { lhs, rhs in
        if !XMLFormatter.bytesEqual(lhs.prefix, rhs.prefix) {
          return lhs.prefix.utf8.lexicographicallyPrecedes(rhs.prefix.utf8)
        }
        return lhs.uri.utf8.lexicographicallyPrecedes(rhs.uri.utf8)
      }
    }
    func teiWrapped(
      names: [String], inner: String, inScope: [TEIMarkup.NamespaceBinding], preferredPrefix: String?
    ) -> String {
      var byBytes: [[UInt8]: TEIMarkup.NamespaceBinding] = [:]
      for b in inScope { byBytes[Array(b.prefix.utf8)] = b }
      let destDefault = byBytes[[]]?.uri
      let hasForeignDefault = destDefault != nil && !XMLFormatter.bytesEqual(destDefault!, TEIMarkup.teiNamespace)
      guard hasForeignDefault else {
        var result = adaptingBindings(inner, to: inScope)
        for name in names.reversed() {
          result = "<\(name)>\(result)</\(name)>"
        }
        return result
      }
      let activeTEIPrefix: String? = {
        if let preferred = preferredPrefix,
          let bound = byBytes[Array(preferred.utf8)],
          XMLFormatter.bytesEqual(bound.uri, TEIMarkup.teiNamespace)
        {
          return preferred
        }
        return inScope.first {
          !$0.prefix.isEmpty && !XMLFormatter.bytesEqual($0.prefix, "xml")
            && XMLFormatter.bytesEqual($0.uri, TEIMarkup.teiNamespace)
        }?.prefix
      }()
      if let prefix = activeTEIPrefix {
        var result = adaptingBindings(inner, to: inScope)
        for name in names.reversed() {
          result = "<\(prefix):\(name)>\(result)</\(prefix):\(name)>"
        }
        return result
      }
      // No TEI prefix is in scope under a foreign default namespace: redeclare
      // the TEI default namespace on the outermost wrapper so it and every
      // descendant sit in the TEI namespace.
      var childScope = inScope.filter { !$0.prefix.isEmpty }
      childScope.append(TEIMarkup.NamespaceBinding(prefix: "", uri: TEIMarkup.teiNamespace))
      var result = adaptingBindings(inner, to: childScope)
      for (offset, name) in names.reversed().enumerated() {
        let isOutermost = offset == names.count - 1
        let nsAttr = isOutermost ? " xmlns=\"\(TEIMarkup.teiNamespace)\"" : ""
        result = "<\(name)\(nsAttr)>\(result)</\(name)>"
      }
      return result
    }
    func rebuildingContent(
      of span: TEIMarkup.ElementSpan, in source: String, inserting rendered: String,
      wrapperIndent: String, childIndent: String
    ) -> String {
      guard let contentRange = span.content else { return "" }
      var content = String(source[contentRange])
      let bindings = innerBindings(of: span, in: source)
      for local in TEIMarkup.elementSpans(
        named: "rendition", in: content, teiOnly: true, exactInitialBindings: bindings
      ).reversed() {
        content.removeSubrange(expandingLeadingWhitespace(local.full, in: content))
      }
      if !rendered.isEmpty {
        if content.allSatisfy(\.isWhitespace) {
          content = "\n" + childIndent + rendered + "\n" + wrapperIndent
        } else {
          while let last = content.last, last.isWhitespace {
            content.removeLast()
          }
          content += "\n" + childIndent + rendered + "\n" + wrapperIndent
        }
      }
      return content
    }
    func shouldPreserveTagsDecl(_ span: TEIMarkup.ElementSpan, in source: String) -> Bool {
      if !TEIMarkup.attributes(in: source[span.openTag]).isEmpty { return true }
      guard let contentRange = span.content else { return false }
      var remaining = String(source[contentRange])
      let bindings = innerBindings(of: span, in: source)
      for rSpan in TEIMarkup.elementSpans(
        named: "rendition", in: remaining, teiOnly: true, exactInitialBindings: bindings
      ).reversed() {
        remaining.removeSubrange(rSpan.full)
      }
      return !remaining.allSatisfy(\.isWhitespace)
    }
    func expandSelfClosing(_ openTag: Substring, with body: String) -> String {
      guard let info = TEIMarkup.tagInfo(of: openTag), openTag.hasSuffix("/>") else {
        return String(openTag) + body
      }
      let open = String(openTag.dropLast(2)) + ">"
      return open + body + "</\(info.rawName)>"
    }

    var text = document
    let tagsDeclSpans = TEIMarkup.elementSpans(named: "tagsDecl", in: text, teiOnly: true)
    let preservedIndices = tagsDeclSpans.indices.filter { shouldPreserveTagsDecl(tagsDeclSpans[$0], in: text) }
    if let targetIdx = preservedIndices.first {
      // Preserve wrapper attributes and non-rendition children, replacing only
      // `<rendition>` elements.
      for i in tagsDeclSpans.indices.reversed() {
        let span = tagsDeclSpans[i]
        if preservedIndices.contains(i) {
          let bindings = innerBindings(of: span, in: text)
          let wrapperIndent = lineIndent(at: span.full.lowerBound, in: text) ?? ""
          let childIndent = wrapperIndent + "  "
          let rendered: String
          if i == targetIdx, !renditions.isEmpty {
            rendered = formatted(adaptingBindings(renditions, to: bindings), indent: childIndent)
          } else {
            rendered = ""
          }
          if let contentRange = span.content {
            let rebuilt = rebuildingContent(
              of: span, in: text, inserting: rendered,
              wrapperIndent: wrapperIndent, childIndent: childIndent)
            text.replaceSubrange(contentRange, with: rebuilt)
          } else if !rendered.isEmpty {
            text.replaceSubrange(
              span.full,
              with: expandSelfClosing(text[span.openTag], with: "\n" + childIndent + rendered + "\n" + wrapperIndent))
          }
        } else {
          text.removeSubrange(expandingLeadingWhitespace(span.full, in: text))
        }
      }
      return text
    }

    for span in tagsDeclSpans.reversed() {
      text.removeSubrange(expandingLeadingWhitespace(span.full, in: text))
    }
    if let empty = TEIMarkup.elementSpans(named: "encodingDesc", in: text, teiOnly: true).first(where: {
      isEmptyElement($0, in: text) && TEIMarkup.attributes(in: text[$0.openTag]).isEmpty
    }) {
      text.removeSubrange(expandingLeadingWhitespace(empty.full, in: text))
    }
    guard !renditions.isEmpty else { return text }
    let headerSpan = TEIMarkup.elementSpans(named: "teiHeader", in: text, teiOnly: true).first
    let headerPrefix = headerSpan.flatMap { TEIMarkup.tagInfo(of: text[$0.openTag])?.prefix }
    let headerIndent = headerSpan.flatMap { lineIndent(at: $0.full.lowerBound, in: text) } ?? ""
    if let emptyHeader = headerSpan, isEmptyElement(emptyHeader, in: text) {
      let indent = lineIndent(at: emptyHeader.full.lowerBound, in: text) ?? ""
      if TEIMarkup.attributes(in: text[emptyHeader.openTag]).isEmpty {
        let wrapped = teiWrapped(
          names: ["teiHeader", "encodingDesc", "tagsDecl"], inner: renditions,
          inScope: emptyHeader.exactOuterBindings, preferredPrefix: headerPrefix)
        text.replaceSubrange(emptyHeader.full, with: formatted(wrapped, indent: indent))
      } else {
        let bindings = innerBindings(of: emptyHeader, in: text)
        let wrapped = teiWrapped(
          names: ["encodingDesc", "tagsDecl"], inner: renditions,
          inScope: bindings, preferredPrefix: headerPrefix)
        let inner = "\n" + indent + "  " + formatted(wrapped, indent: indent + "  ") + "\n" + indent
        if emptyHeader.closeTag == nil {
          text.replaceSubrange(emptyHeader.full, with: expandSelfClosing(text[emptyHeader.openTag], with: inner))
        } else {
          text.replaceSubrange(emptyHeader.content!, with: inner)
        }
      }
    } else if let encodingSpan = TEIMarkup.elementSpans(named: "encodingDesc", in: text, teiOnly: true).first {
      let indent = (lineIndent(at: encodingSpan.full.lowerBound, in: text) ?? headerIndent + "  ") + "  "
      let bindings = innerBindings(of: encodingSpan, in: text)
      let encPrefix = TEIMarkup.tagInfo(of: text[encodingSpan.openTag])?.prefix ?? headerPrefix
      let tags = teiWrapped(
        names: ["tagsDecl"], inner: renditions, inScope: bindings, preferredPrefix: encPrefix)
      if encodingSpan.closeTag == nil {
        let wrapperIndent = lineIndent(at: encodingSpan.full.lowerBound, in: text) ?? headerIndent + "  "
        text.replaceSubrange(
          encodingSpan.full,
          with: expandSelfClosing(
            text[encodingSpan.openTag], with: "\n" + indent + formatted(tags, indent: indent) + "\n" + wrapperIndent))
      } else {
        text.insert(contentsOf: "\n" + indent + formatted(tags, indent: indent), at: encodingSpan.openTag.upperBound)
      }
    } else if let anchor = firstClosingTag(named: "fileDesc", in: text) ?? firstOpeningTag(named: "teiHeader", in: text)?.range {
      let indent = headerIndent + "  "
      let bindings = headerSpan.map { innerBindings(of: $0, in: text) } ?? []
      let wrapped = teiWrapped(
        names: ["encodingDesc", "tagsDecl"], inner: renditions,
        inScope: bindings, preferredPrefix: headerPrefix)
      text.insert(
        contentsOf: "\n" + indent + formatted(wrapped, indent: indent),
        at: anchor.upperBound)
    } else if let opening = firstOpeningTag(named: "TEI", in: text) {
      let prefix = text[opening.range.upperBound...].hasPrefix("\n") ? "\n" : ""
      let wrapped = teiWrapped(
        names: ["teiHeader", "encodingDesc", "tagsDecl"], inner: renditions,
        inScope: opening.innerBindings, preferredPrefix: opening.prefix)
      text.insert(
        contentsOf: prefix + formatted(wrapped, indent: ""),
        at: opening.range.upperBound)
    }
    return text
  }

  /// `document` with a page's renditions (`renditions`, as a page's header
  /// declares them) joined into its header's (`joined`): its type area where it
  /// declares none, its steps beside the document's, a step the document
  /// declares keeping its id and value—as the assembly joins its pages'
  /// (gnorium-python `concatenate_tei`). The document as it was where the
  /// page declares none, or nothing the document does not.
  public static func joining(_ renditions: String, into document: String) -> String {
    guard !renditions.isEmpty else { return document }
    let standing = self.renditions(of: document)
    let merged = merging(renditions, into: standing)
    return XMLFormatter.bytesEqual(merged, standing) ? document : declaring(merged, in: document)
  }

  /// A header's renditions (`standing`, as `renditions(of:)` reads them)
  /// with a page's joined in (`joined`, then the others `kept`), as
  /// `joining` declares them: the header's alone where the page declares
  /// none.
  static func merging(_ renditions: String, into standing: String) -> String {
    guard !renditions.isEmpty else { return standing }
    return joined([standing, renditions]) + kept([standing, renditions])
  }

  /// The renditions of `declared` (each `renditions(of:)` a header) that
  /// are neither the work's type area nor a step of the scale (`joined` leaves
  /// them out): a furniture role's placement (`fw-header`), a centering
  /// step (`align-center-1`), a display line's spacing or place, a block's
  /// indent, the tracking steps, a space's character (gnorium-python
  /// `calibration.scale`). Each as written, the first declaration of an
  /// id kept, in the order declared: a reader's document declares every
  /// rendition its pages reference, or a page's line is set without it.
  public static func kept(_ declared: [String]) -> String {
    var seenIDs: Set<[UInt8]> = []
    let typeAreaBytes = Array(typeAreaID.utf8)
    var out = ""
    for renditions in declared {
      for written in renditionElements(in: renditions) {
        guard let parsed = classify(written) else { continue }
        switch parsed {
        case .typeArea:
          seenIDs.insert(typeAreaBytes)
        case .step(let id, _, _):
          seenIDs.insert(Array(id.utf8))
        case .other(let id):
          if seenIDs.insert(Array(id.utf8)).inserted {
            out += written
          }
        }
      }
    }
    return out
  }

  /// Parses a scale step id (`size-N`, `leading-N`, `indent-N`, `gap-N` with
  /// `N` matching `[1-9][0-9]*`) in O(L) UTF-8 bytes without regex overhead.
  static func parseStep(_ id: String) -> (kind: String, number: Int?)? {
    let utf8 = id.utf8
    let kind: String
    let afterDash: String.UTF8View.Index
    if utf8.starts(with: "size-".utf8) {
      kind = "size"
      afterDash = utf8.index(utf8.startIndex, offsetBy: 5)
    } else if utf8.starts(with: "leading-".utf8) {
      kind = "leading"
      afterDash = utf8.index(utf8.startIndex, offsetBy: 8)
    } else if utf8.starts(with: "indent-".utf8) {
      kind = "indent"
      afterDash = utf8.index(utf8.startIndex, offsetBy: 7)
    } else if utf8.starts(with: "gap-".utf8) {
      kind = "gap"
      afterDash = utf8.index(utf8.startIndex, offsetBy: 4)
    } else {
      return nil
    }
    guard afterDash < utf8.endIndex else { return nil }
    let first = utf8[afterDash]
    guard first >= 0x31 && first <= 0x39 else { return nil }
    var number: Int? = Int(first - 0x30)
    var i = utf8.index(after: afterDash)
    while i < utf8.endIndex {
      let b = utf8[i]
      guard b >= 0x30 && b <= 0x39 else { return nil }
      if let current = number {
        let digit = Int(b - 0x30)
        let (mul, overflow1) = current.multipliedReportingOverflow(by: 10)
        let (sum, overflow2) = mul.addingReportingOverflow(digit)
        number = (overflow1 || overflow2) ? nil : sum
      }
      utf8.formIndex(after: &i)
    }
    return (kind, number)
  }

  /// Whether `id` names a step of the type scale (`size-1`, `leading-2`…).
  static func isStep(_ id: String) -> Bool {
    parseStep(id) != nil
  }

  /// Whether `id` is owned by measured scale/type-area operations (`text-block`
  /// or `size-N` / `leading-N` / `indent-N` / `gap-N`) rather than independent
  /// declarations such as `#emphasis`.
  public static func isScaleOrTypeAreaID(_ id: String) -> Bool {
    id == typeAreaID || isStep(id)
  }

  /// A single `<rendition xml:id="...">` declaration extracted from `<tagsDecl>`.
  public struct Declaration: Sendable, Equatable {
    public let id: String
    public let raw: String
    public let normalized: String

    public init(id: String, raw: String, normalized: String) {
      self.id = id
      self.raw = raw
      self.normalized = normalized
    }
  }

  /// Reversible byte-exact delta for one `<rendition xml:id="...">` declaration.
  public struct DeclarationDelta: Codable, Sendable, Equatable {
    public let id: String
    public let before: String?
    public let after: String?

    public init(id: String, before: String?, after: String?) {
      self.id = id
      self.before = before
      self.after = after
    }

    public var isNoOp: Bool {
      switch (before, after) {
      case (nil, nil): return true
      case (let a?, let b?): return a.utf8.elementsEqual(b.utf8)
      default: return false
      }
    }
  }

  /// Result of merging per-ID `<rendition>` deltas into a standing `<tagsDecl>`.
  public enum MergeResult: Sendable, Equatable {
    case merged(String, applied: [DeclarationDelta])
    case conflict(ids: [String])
  }

  /// Ordered `<rendition>` declarations with an `xml:id`, keeping the first
  /// declaration per byte-exact ID (matching `joined` / `kept`).
  public static func orderedDeclarations(of renditions: String) -> [Declaration] {
    var seen: Set<[UInt8]> = []
    var out: [Declaration] = []
    for written in renditionElements(in: renditions) {
      let id = identifier(of: written)
      guard !id.isEmpty, seen.insert(Array(id.utf8)).inserted else { continue }
      out.append(Declaration(id: id, raw: written, normalized: declaration(of: written)))
    }
    return out
  }

  /// Byte-exact map of UTF-8 `xml:id` bytes to its `<rendition>` declaration.
  static func exactDeclarationMap(of renditions: String) -> [[UInt8]: Declaration] {
    var out: [[UInt8]: Declaration] = [:]
    for decl in orderedDeclarations(of: renditions) {
      let key = Array(decl.id.utf8)
      if out[key] == nil {
        out[key] = decl
      }
    }
    return out
  }

  /// Map of `xml:id` to its `<rendition>` declaration.
  public static func declarationMap(of renditions: String) -> [String: Declaration] {
    var out: [String: Declaration] = [:]
    for decl in orderedDeclarations(of: renditions) where out[decl.id] == nil {
      out[decl.id] = decl
    }
    return out
  }

  /// Computes exact per-ID deltas between `before` and `after`, optionally
  /// restricting comparisons to `ownedIDs` so unrelated declarations (such as
  /// `#emphasis`) are never touched.
  public static func diffDeclarations(
    from before: String,
    to after: String,
    ownedIDs: Set<String>? = nil
  ) -> [DeclarationDelta] {
    let beforeMap = exactDeclarationMap(of: before)
    let afterMap = exactDeclarationMap(of: after)
    let ownedBytes = ownedIDs.map { Set($0.map { Array($0.utf8) }) }
    var allByBytes: [[UInt8]: String] = [:]
    for (k, v) in beforeMap { allByBytes[k] = v.id }
    for (k, v) in afterMap where allByBytes[k] == nil { allByBytes[k] = v.id }
    let sortedKeys = allByBytes.keys.sorted { $0.lexicographicallyPrecedes($1) }
    var out: [DeclarationDelta] = []
    for key in sortedKeys {
      if let ownedBytes, !ownedBytes.contains(key) { continue }
      guard let id = allByBytes[key] else { continue }
      let prev = beforeMap[key]?.raw
      let next = afterMap[key]?.raw
      let delta = DeclarationDelta(id: id, before: prev, after: next)
      if !delta.isNoOp {
        out.append(delta)
      }
    }
    return out
  }

  /// Applies per-ID deltas (forwards or backwards) onto `standing`, preserving
  /// every untouched declaration in place and reporting conflicts when an ID
  /// diverged from its expected preimage or carries conflicting intra-revision
  /// edits. No-op deltas already matching the target state are
  /// omitted from `applied`.
  public static func mergeDeclarations(
    deltas: [DeclarationDelta],
    into standing: String,
    forwards: Bool = true
  ) -> MergeResult {
    func rawEquals(_ lhs: String?, _ rhs: String?) -> Bool {
      switch (lhs, rhs) {
      case (nil, nil): return true
      case (let a?, let b?): return a.utf8.elementsEqual(b.utf8)
      default: return false
      }
    }

    let orderedDeltas = forwards ? deltas : Array(deltas.reversed())
    var targetByID: [[UInt8]: String?] = [:]
    var conflicts: [[UInt8]: String] = [:]
    for delta in orderedDeltas {
      let key = Array(delta.id.utf8)
      let target = forwards ? delta.after : delta.before
      if let existing = targetByID[key] {
        if !rawEquals(existing, target) {
          conflicts[key] = delta.id
        }
      } else {
        targetByID[key] = target
      }
    }
    if !conflicts.isEmpty {
      return .conflict(ids: conflicts.values.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) })
    }

    var entries = orderedDeclarations(of: standing)
    var indexByID: [[UInt8]: Int] = [:]
    for (idx, entry) in entries.enumerated() {
      indexByID[Array(entry.id.utf8)] = idx
    }
    var removedIDs: Set<[UInt8]> = []
    var applied: [DeclarationDelta] = []

    for delta in orderedDeltas {
      if delta.isNoOp { continue }
      let key = Array(delta.id.utf8)
      let expected = forwards ? delta.before : delta.after
      let target = forwards ? delta.after : delta.before
      let current: String?
      if let idx = indexByID[key], !removedIDs.contains(key) {
        current = entries[idx].raw
      } else {
        current = nil
      }
      if rawEquals(current, target) {
        // Already at target (e.g., overlapping identical edit): omit from applied.
        continue
      }
      guard rawEquals(current, expected) else {
        conflicts[key] = delta.id
        continue
      }
      if let target {
        let replacement = Declaration(id: delta.id, raw: target, normalized: declaration(of: target))
        if let idx = indexByID[key] {
          entries[idx] = replacement
          removedIDs.remove(key)
        } else {
          indexByID[key] = entries.count
          entries.append(replacement)
        }
      } else if indexByID[key] != nil {
        removedIDs.insert(key)
      }
      applied.append(DeclarationDelta(id: delta.id, before: current, after: target))
    }

    if !conflicts.isEmpty {
      return .conflict(ids: conflicts.values.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) })
    }
    let merged = entries.filter { !removedIDs.contains(Array($0.id.utf8)) }.map(\.raw).joined()
    return .merged(merged, applied: applied)
  }

  /// Three-way per-ID merge of `base -> theirs` into `ours`.
  public static func mergeDeclarations(
    base: String,
    ours: String,
    theirs: String,
    ownedIDs: Set<String>? = nil
  ) -> MergeResult {
    let deltas = diffDeclarations(from: base, to: theirs, ownedIDs: ownedIDs)
    return mergeDeclarations(deltas: deltas, into: ours, forwards: true)
  }

  /// Returns sorted unique rendition IDs (without leading `#`) referenced by
  /// `rendition="..."` attributes in `markup` that are absent from `declared`.
  public static func unresolvedReferences(in markup: String, declared renditions: String) -> [String] {
    let known = Set(orderedDeclarations(of: renditions).map { Array($0.id.utf8) })
    var missing: [[UInt8]: String] = [:]
    for tagRange in TEIMarkup.tagRanges(in: markup) {
      let slice = markup[tagRange]
      guard slice.hasPrefix("<"), !slice.hasPrefix("</"), !slice.hasPrefix("<!"), !slice.hasPrefix("<?") else {
        continue
      }
      let tag = String(slice)
      for range in TEIMarkup.attributeValueRanges(named: "rendition", in: tag) {
        let decoded = XMLFormatter.decodingEntities(String(tag[range]))
        for token in decoded.split(whereSeparator: \.isWhitespace) where token.hasPrefix("#") {
          let id = String(token.dropFirst())
          let key = Array(id.utf8)
          if !id.isEmpty, !known.contains(key), missing[key] == nil {
            missing[key] = id
          }
        }
      }
    }
    return missing.values.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
  }

  /// A written `<rendition>`'s `xml:id` and its text: its opening tag's
  /// attributes and the text it holds, read without parsing it as a
  /// document where it holds no markup and no character reference (laying
  /// a long book's pages read every rendition of its header for each page:
  /// Hamlet's 81, dev 2026-10-26); parsed where it does. Nil where it is no
  /// rendition.
  static func read(_ written: String) -> (id: String, text: String)? {
    guard let span = TEIMarkup.elementSpans(named: "rendition", in: written, teiOnly: true).first else {
      return nil
    }
    let id = TEIMarkup.attributes(in: written[span.openTag])["xml:id"] ?? ""
    guard let contentRange = span.content else { return (id, "") }
    let content = written[contentRange]
    guard content.contains("<") else { return (id, XMLFormatter.decodingEntities(String(content))) }
    let root = TEIMarkup.document(
      written, initialBindings: span.outerBindings, exactInitialBindings: span.exactOuterBindings)
    guard !root.exceededNestingLimit,
      let element = root.elements.first(where: { $0.isTEI && $0.name == "rendition" })
    else { return nil }
    return (element.attribute("xml:id"), element.textContent)
  }

  /// A written `<rendition>`'s `xml:id`; "" where it has none.
  static func identifier(of written: String) -> String {
    read(written)?.id ?? ""
  }

  /// A written `<rendition>`'s declaration, compared as a header's are
  /// read (`tokens`, the type area's `typeAreaTokens`), else as written.
  static func declaration(of written: String) -> String {
    guard let element = read(written) else { return "" }
    let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let read = element.id == typeAreaID ? typeAreaTokens(text) : tokens(text)
    return read.isEmpty ? text : read
  }

  /// A page's renditions made to agree with the document it is laid into
  /// (`TEIFacsimile.laying`): a page is encoded under the scale of that
  /// page alone (gnorium-python `base_tei`), so its `size-2` may be another
  /// size than the document's `size-2` (a halftone's header numbers the
  /// witness's steps). Where the document declares a page's id otherwise,
  /// the page's references to it name the document's rendition that
  /// declares the same, else a new id (a step the next number of its kind,
  /// any other its id and the next free number): every line keeps the
  /// setting it was encoded with. An id the document does not declare, or
  /// declares alike, is kept. The page's renditions to join (`joining`) and
  /// its fragment with its `rendition` pointers renamed.
  public static func reconciled(_ renditions: String, fragment: String, with document: String) -> (
    renditions: String, fragment: String
  ) {
    let result = reconciled(renditions, fragment: fragment, surface: "", with: document)
    return (result.renditions, result.fragment)
  }

  /// Incremental rendition reconciler and header merger shared by single-page
  /// `reconciled(_:fragment:surface:with:)` and multi-page `TEIFacsimile.laying`.
  /// Maintains standing declarations, taken IDs, per-kind step maxima, alike-ID
  /// lookup buckets, and merged scale/kept declarations across pages in O(1) per
  /// rendition so laying N pages serializes the header once at the end.
  struct Reconciler {
    private struct AlikeKey: Hashable {
      let declaration: String
      let stepKind: String
    }

    private var standing: [[UInt8]: String] = [:]
    private var taken: Set<[UInt8]> = []
    private var maxStepByKind: [String: Int] = [:]
    private var smallestIDByBucket: [AlikeKey: String] = [:]

    private var typeArea: TEIWorkTypeArea?
    private var steps: [(id: String, kind: String, value: Double)] = []
    private var keptRenditions: [String] = []
    private var mergedSeenIDs: Set<[UInt8]> = []
    private(set) var hasReconciledInput = false

    init(initialRenditions: String) {
      for written in TEIRendition.renditionElements(in: initialRenditions) {
        guard let element = TEIRendition.read(written) else { continue }
        let id = element.id
        if !id.isEmpty {
          let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
          let tokensRead = id == TEIRendition.typeAreaID ? TEIRendition.typeAreaTokens(text) : TEIRendition.tokens(text)
          let declared = tokensRead.isEmpty ? text : tokensRead
          registerStanding(id: id, declared: declared)
        }
        recordMerged(written: written, parsed: TEIRendition.classify(written))
      }
    }

    private mutating func registerStanding(id: String, declared: String) {
      guard !id.isEmpty else { return }
      let idBytes = Array(id.utf8)
      taken.insert(idBytes)
      if let step = TEIRendition.parseStep(id), let num = step.number {
        if let prev = maxStepByKind[step.kind] {
          if num > prev { maxStepByKind[step.kind] = num }
        } else {
          maxStepByKind[step.kind] = num
        }
      }
      if standing[idBytes] == nil {
        standing[idBytes] = declared
        let key = AlikeKey(declaration: declared, stepKind: TEIRendition.parseStep(id)?.kind ?? "")
        if let existing = smallestIDByBucket[key] {
          if id.utf8.lexicographicallyPrecedes(existing.utf8) { smallestIDByBucket[key] = id }
        } else {
          smallestIDByBucket[key] = id
        }
      }
    }

    private mutating func recordMerged(written: String, parsed: ParsedRendition?) {
      guard let parsed else { return }
      switch parsed {
      case .typeArea(let area):
        if mergedSeenIDs.insert(Array(TEIRendition.typeAreaID.utf8)).inserted {
          typeArea = area
        }
      case .step(let id, let kind, let value):
        if mergedSeenIDs.insert(Array(id.utf8)).inserted {
          steps.append((id, kind, value))
        }
      case .other(let id):
        if mergedSeenIDs.insert(Array(id.utf8)).inserted {
          keptRenditions.append(written)
        }
      }
    }

    mutating func reconcile(
      renditions: String, fragment: String, surface: String
    ) -> (renditions: String, fragment: String, surface: String) {
      let ownElements = TEIRendition.renditionElements(in: renditions)
      guard !ownElements.isEmpty else { return ("", fragment, surface) }
      hasReconciledInput = true

      struct OwnItem {
        let written: String
        let id: String
        let declared: String
        let parsed: ParsedRendition?
      }

      var own: [OwnItem] = []
      own.reserveCapacity(ownElements.count)
      var ownIDs: Set<[UInt8]> = []
      ownIDs.reserveCapacity(ownElements.count)
      var ownMaxStepByKind: [String: Int] = [:]

      for written in ownElements {
        let element = TEIRendition.read(written)
        let id = element?.id ?? ""
        let declared: String
        if let element {
          let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
          let tokensRead = id == TEIRendition.typeAreaID ? TEIRendition.typeAreaTokens(text) : TEIRendition.tokens(text)
          declared = tokensRead.isEmpty ? text : tokensRead
        } else {
          declared = ""
        }
        let parsed = TEIRendition.classify(written)
        own.append(OwnItem(written: written, id: id, declared: declared, parsed: parsed))
        if !id.isEmpty {
          ownIDs.insert(Array(id.utf8))
          if let step = TEIRendition.parseStep(id), let num = step.number {
            if let prev = ownMaxStepByKind[step.kind] {
              if num > prev { ownMaxStepByKind[step.kind] = num }
            } else {
              ownMaxStepByKind[step.kind] = num
            }
          }
        }
      }

      var renamed: [[UInt8]: String] = [:]
      var pageOut = ""
      var deferred: [OwnItem] = []
      deferred.reserveCapacity(own.count)
      var mergedItems: [(written: String, parsed: ParsedRendition?)] = []
      mergedItems.reserveCapacity(own.count)

      for item in own {
        let id = item.id
        let idBytes = Array(id.utf8)
        let declared = item.declared
        guard !id.isEmpty, id != TEIRendition.typeAreaID, let theirs = standing[idBytes], theirs != declared else {
          pageOut += item.written
          deferred.append(item)
          mergedItems.append((item.written, item.parsed))
          continue
        }
        let stepKind = TEIRendition.parseStep(id)?.kind ?? ""
        if let alike = smallestIDByBucket[AlikeKey(declaration: declared, stepKind: stepKind)] {
          renamed[idBytes] = alike
          continue
        }
        let stem = stepKind.isEmpty ? id + "-" : stepKind + "-"
        var number = 1
        if !stepKind.isEmpty {
          let highest = max(maxStepByKind[stepKind] ?? 0, ownMaxStepByKind[stepKind] ?? 0)
          number = highest < Int.max ? highest + 1 : 1
        }
        while taken.contains(Array((stem + String(number)).utf8))
          || ownIDs.contains(Array((stem + String(number)).utf8))
        {
          number = number < Int.max ? number + 1 : 1
        }
        let fresh = stem + String(number)
        let rewritten = TEIRendition.replacingOpeningXMLID(in: item.written, from: id, to: fresh)
        renamed[idBytes] = fresh
        registerStanding(id: fresh, declared: declared)
        mergedItems.append((rewritten, TEIRendition.classify(rewritten)))
        pageOut += rewritten
      }

      for item in deferred where !item.id.isEmpty {
        registerStanding(id: item.id, declared: item.declared)
      }
      for entry in mergedItems {
        recordMerged(written: entry.written, parsed: entry.parsed)
      }

      guard !renamed.isEmpty else { return (pageOut, fragment, surface) }
      return (
        pageOut,
        TEIRendition.renamingRenditionPointers(in: fragment, renamedByBytes: renamed),
        surface.isEmpty ? "" : TEIRendition.renamingRenditionPointers(in: surface, renamedByBytes: renamed)
      )
    }

    func serialized() -> String {
      TEIRendition.serializeJoined(typeArea: typeArea, steps: steps) + keptRenditions.joined()
    }
  }

  /// `reconciled(_:fragment:with:)`, renaming `rendition` pointers on the
  /// page's `surface` (`#ground-…`, `#fill-…`) alongside its `fragment`.
  static func reconciled(_ renditions: String, fragment: String, surface: String, with document: String) -> (
    renditions: String, fragment: String, surface: String
  ) {
    var reconciler = Reconciler(initialRenditions: document)
    return reconciler.reconcile(renditions: renditions, fragment: fragment, surface: surface)
  }

  /// Replaces `xml:id` strictly inside the opening `<rendition ...>` tag,
  /// matching either quote style, optional whitespace around `=`, and
  /// entity-encoded values while XML-escaping `newID`.
  fileprivate static func replacingOpeningXMLID(in written: String, from oldID: String, to newID: String) -> String {
    guard let openTag = TEIMarkup.elementSpans(named: "rendition", in: written, teiOnly: true).first?.openTag else {
      return written
    }
    var tag = String(written[openTag])
    let ranges = TEIMarkup.attributeValueRanges(named: "xml:id", in: tag)
    let escapedNew = XMLFormatter.escapingAttribute(newID)
    for valueRange in ranges {
      let rawValue = String(tag[valueRange])
      if XMLFormatter.bytesEqual(XMLFormatter.decodingEntities(rawValue), oldID) {
        tag.replaceSubrange(valueRange, with: escapedNew)
        return String(written[..<openTag.lowerBound]) + tag + String(written[openTag.upperBound...])
      }
    }
    return written
  }

  /// `markup` with each `rendition` pointer (`#id`) to an id of `renamed`
  /// naming its new id instead, modifying only opening/empty XML tags in a
  /// single ascending O(M) forward pass.
  static func renamingRenditionPointers(in markup: String, _ renamed: [String: String]) -> String {
    var byBytes: [[UInt8]: String] = [:]
    byBytes.reserveCapacity(renamed.count)
    for (k, v) in renamed { byBytes[Array(k.utf8)] = v }
    return renamingRenditionPointers(in: markup, renamedByBytes: byBytes)
  }

  static func renamingRenditionPointers(in markup: String, renamedByBytes renamed: [[UInt8]: String]) -> String {
    guard !renamed.isEmpty else { return markup }
    let tagRanges = TEIMarkup.tagRanges(in: markup)
    guard !tagRanges.isEmpty else { return markup }
    var out = ""
    out.reserveCapacity(markup.utf8.count)
    var cursor = markup.startIndex
    var anyChanged = false
    for tagRange in tagRanges {
      let slice = markup[tagRange]
      guard slice.utf8.first == 0x3C, !slice.hasPrefix("</"), !slice.hasPrefix("<!"), !slice.hasPrefix("<?"),
        slice.utf8.contains(0x3D)
      else { continue }
      let tag = String(slice)
      let ranges = TEIMarkup.attributeValueRanges(named: "rendition", in: tag)
      guard !ranges.isEmpty else { continue }
      var pending: [(range: Range<String.Index>, replacement: String)] = []
      for range in ranges {
        let decoded = XMLFormatter.decodingEntities(String(tag[range]))
        var attrChanged = false
        let pointers = decoded.split(whereSeparator: \.isWhitespace).map { pointer -> String in
          guard pointer.hasPrefix("#"), let to = renamed[Array(pointer.dropFirst().utf8)] else {
            return String(pointer)
          }
          attrChanged = true
          return "#" + to
        }
        if attrChanged {
          pending.append((range, XMLFormatter.escapingAttribute(pointers.joined(separator: " "))))
        }
      }
      guard !pending.isEmpty else { continue }
      var rewrittenTag = ""
      rewrittenTag.reserveCapacity(tag.utf8.count)
      var tagCursor = tag.startIndex
      for item in pending {
        guard tagCursor <= item.range.lowerBound else { continue }
        rewrittenTag += tag[tagCursor..<item.range.lowerBound]
        rewrittenTag += item.replacement
        tagCursor = item.range.upperBound
      }
      rewrittenTag += tag[tagCursor...]
      out += markup[cursor..<tagRange.lowerBound]
      out += rewrittenTag
      cursor = tagRange.upperBound
      anyChanged = true
    }
    guard anyChanged else { return markup }
    out += markup[cursor...]
    return out
  }

  /// `document` with `renditions` (a page's header's, as a person edited
  /// it) laid over its header's: each type area and step `renditions` declares
  /// in place of the document's, the document's others kept (`joined`,
  /// `renditions` first). The document as it was where that declares
  /// nothing new—read as the witness's renditions, not as written.
  public static func overriding(_ renditions: String, into document: String) -> String {
    guard !renditions.isEmpty else { return document }
    let standing = self.renditions(of: document)
    let merged = joined([renditions, standing]) + kept([renditions, standing])
    return XMLFormatter.bytesEqual(merged, joined([standing]) + kept([standing]))
      ? document : declaring(merged, in: document)
  }

  /// A page as one TEI document, as every view of a single page shows it
  /// (user, 2026-10-14) and as an explication keeps a page (gnorium-python
  /// `tei_review.headed`): its document's renditions as the header's
  /// `<tagsDecl>` (`joined`, one per line), then the page's fragment as the
  /// body, on lines of its own. A document declaring none, no header. A
  /// document stores one header and the fragments (`PageSplice.posted`
  /// splits an edit of this back).
  public static func headedPage(_ fragment: String, renditions: String) -> String {
    let body = "<text><body>\n" + fragment + "\n</body></text>\n</TEI>"
    let open = "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\">\n"
    let declared = joined([renditions]) + kept([renditions])
    guard !declared.isEmpty else { return open + body }
    let lines = renditionElements(in: declared).joined(separator: "\n")
    return open + "<teiHeader><encodingDesc><tagsDecl>\n" + lines + "\n</tagsDecl></encodingDesc></teiHeader>\n" + body
  }

  /// The body's leading, in rem (gnorium-python `type_scale`: the leading
  /// of the size step that holds the body type, 1rem): the `leading-N` of
  /// the `size-N` nearest 1rem in proportion (type is cut in proportional
  /// steps), from a document's declarations (`declarations(in:)`): the
  /// book's, whatever the page sets (a title page set in display sizes
  /// alone is paired by the body's leading, as gnorium-python
  /// `tei_review._leading` pairs it: Skeat image 3, its 0.825rem lines'
  /// 1.2857rem leading made its quarter a line off); only where they declare
  /// no such pair, the `#leading-*` paired on the same element in the page
  /// (`markup`) with the `#size-*` nearest 1rem; nil where neither has one.
  public static func bodyLeading(in declarations: [String: String], markup: String = "") -> Double? {
    if let declared = declaredBodyLeading(in: declarations) { return declared }
    if !markup.isEmpty {
      var best: (leading: Double, distance: Double, id: String)?
      for tagRange in TEIMarkup.tagRanges(in: markup) {
        let slice = markup[tagRange]
        guard slice.hasPrefix("<"), !slice.hasPrefix("</"), !slice.hasPrefix("<!"), !slice.hasPrefix("<?") else {
          continue
        }
        let tag = String(slice)
        for range in TEIMarkup.attributeValueRanges(named: "rendition", in: tag) {
          let decoded = XMLFormatter.decodingEntities(String(tag[range]))
          let ids = decoded.split(whereSeparator: \.isWhitespace).compactMap {
            $0.hasPrefix("#") ? String($0.dropFirst()) : nil
          }
          guard let sizeID = ids.first(where: { $0.hasPrefix("size-") }),
            let leadingID = ids.first(where: { $0.hasPrefix("leading-") }),
            let sizeTokens = declarations[sizeID],
            let size = Setting(sizeTokens).length("font-size"), size.unit == "rem", size.value > 0,
            let leadingTokens = declarations[leadingID],
            let leading = Setting(leadingTokens).length("line-height"), leading.unit == "rem", leading.value > 0
          else { continue }
          let distance = abs(log(size.value))
          if best.map({ isBetterSizeCandidate((distance, sizeID), than: ($0.distance, $0.id)) }) ?? true {
            best = (leading.value, distance, sizeID)
          }
        }
      }
      if let best { return best.leading }
    }
    return nil
  }

  /// Deterministic tie-breaker for `bodyLeading`: `(distance, numericSuffix, utf8Key)`.
  private static func isBetterSizeCandidate(
    _ lhs: (distance: Double, id: String), than rhs: (distance: Double, id: String)
  ) -> Bool {
    if lhs.distance != rhs.distance { return lhs.distance < rhs.distance }
    func numericSuffix(_ id: String) -> Int? {
      let suffix = id.dropFirst("size-".count)
      guard !suffix.isEmpty, suffix.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
      return Int(suffix)
    }
    switch (numericSuffix(lhs.id), numericSuffix(rhs.id)) {
    case (let a?, let b?) where a != b: return a < b
    case (_?, nil): return true
    case (nil, _?): return false
    default: return lhs.id.utf8.lexicographicallyPrecedes(rhs.id.utf8)
    }
  }

  /// The leading of the declared size step nearest 1rem (`bodyLeading`).
  private static func declaredBodyLeading(in declarations: [String: String]) -> Double? {
    // Of the sizes with a leading, the nearest 1rem (gnorium-python `type_scale._body_size`).
    var nearest: (leading: Double, distance: Double, id: String)?
    for (id, tokens) in declarations where id.hasPrefix("size-") {
      guard let size = Setting(tokens).length("font-size"), size.unit == "rem", size.value > 0,
        let led = declarations["leading-" + id.dropFirst("size-".count)],
        let leading = Setting(led).length("line-height"), leading.unit == "rem"
      else { continue }
      let distance = abs(log(size.value))
      if nearest.map({ isBetterSizeCandidate((distance, id), than: ($0.distance, $0.id)) }) ?? true {
        nearest = (leading.value, distance, id)
      }
    }
    return nearest?.leading
  }

  static func declarations(in root: TEIMarkup.Element) -> [String: String] {
    let exact = exactDeclarations(in: root)
    var result: [String: String] = [:]
    result.reserveCapacity(exact.count)
    for entry in exact.values {
      result[entry.id] = entry.tokens
    }
    return result
  }

  static func exactDeclarations(in root: TEIMarkup.Element) -> [[UInt8]: (id: String, tokens: String)] {
    guard !root.exceededNestingLimit else { return [:] }
    var result: [[UInt8]: (id: String, tokens: String)] = [:]
    var stack: [(node: TEIMarkup.Element, depth: Int)] = [(root, 0)]
    while let (node, depth) = stack.popLast() {
      guard !node.exceededNestingLimit, depth <= TEIMarkup.maxNestingDepth else { continue }
      if node.isTEI, node.name == "rendition", ["", "css"].contains(node.attribute("scheme")), !node.attribute("xml:id").isEmpty {
        let id = node.attribute("xml:id")
        let value = XMLFormatter.bytesEqual(id, typeAreaID) ? typeAreaTokens(node.textContent) : tokens(node.textContent)
        result[Array(id.utf8)] = (id: id, tokens: value)
      }
      for case .element(let child) in node.children.reversed() {
        stack.append((child, depth + 1))
      }
    }
    return result
  }

  // MARK: - Cascade

  /// A CSS length as a rend writes it: a number and its unit ("" for none).
  struct Length {
    let value: Double
    let unit: String

    init(value: Double, unit: String) {
      self.value = value
      self.unit = unit
    }

    private static let lengthRegex = try! NSRegularExpression(
      pattern: #"^(-?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+))(em|rem|%|px|pt|mm|cm|in|pc)?$"#)

    init?(_ text: String) {
      guard let match = Self.lengthRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
        let range = Range(match.range(at: 1), in: text), let number = Double(text[range]), number.isFinite
      else { return nil }
      value = number
      unit = Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? ""
    }

    /// As a rend writes it: at most four decimals, no trailing zeros.
    var text: String {
      guard value.isFinite else { return "0" + unit }
      let scaled = value * 10_000
      let rounded = scaled.isFinite ? scaled.rounded() / 10_000 : value
      var number = String(format: "%.4f", rounded)
      while number.hasSuffix("0") { number.removeLast() }
      if number.hasSuffix(".") { number.removeLast() }
      if number == "-0" { number = "0" }
      return number + unit
    }

    /// The same length in an element whose font is `factor` times this
    /// one's: an em counts the element's own font.
    func within(factor: Double) -> Length {
      unit == "em" && factor != 0 ? Length(value: value / factor, unit: unit) : self
    }

    /// The two side by side, where their units allow: nil where they
    /// differ and neither is zero.
    static func combine(_ a: Length, _ b: Length, _ operation: (Double, Double) -> Double) -> Length? {
      if a.unit == b.unit { return Length(value: operation(a.value, b.value), unit: a.unit) }
      if a.value == 0 { return Length(value: operation(0, b.value), unit: b.unit) }
      if b.value == 0 { return Length(value: operation(a.value, 0), unit: a.unit) }
      if let ax = absolutePixels(a), let bx = absolutePixels(b) {
        return Length(value: operation(ax, bx), unit: "px")
      }
      return nil
    }

    private static func absolutePixels(_ length: Length) -> Double? {
      switch length.unit {
      case "px": return length.value
      case "pt": return length.value * (96.0 / 72.0)
      case "pc": return length.value * 16.0
      case "in": return length.value * 96.0
      case "cm": return length.value * (96.0 / 2.54)
      case "mm": return length.value * (96.0 / 25.4)
      default: return nil
      }
    }

    /// CSS2 §8.3.1 margin collapsing across an adjoining margin chain:
    /// tracks the largest positive margin and most negative margin separately
    /// after unit conversion, returning their sum.
    static func collapseMargins(_ margins: [Length]) -> Length? {
      guard let first = margins.first else { return nil }
      var maxPositive = Length(value: max(first.value, 0), unit: first.unit)
      var minNegative = Length(value: min(first.value, 0), unit: first.unit)
      for margin in margins.dropFirst() {
        let pos = Length(value: max(margin.value, 0), unit: margin.unit)
        let neg = Length(value: min(margin.value, 0), unit: margin.unit)
        guard let nextPos = combine(maxPositive, pos, max),
          let nextNeg = combine(minNegative, neg, min)
        else { return nil }
        maxPositive = nextPos
        minNegative = nextNeg
      }
      return combine(maxPositive, minNegative, +)
    }

    static func collapseMargin(_ a: Length, _ b: Length) -> Length? {
      collapseMargins([a, b])
    }
  }

  /// A rend read as its tokens, each keyed by what it sets: a later token
  /// of the same key sets it again. Margin overrides move after competing
  /// logical/physical declarations in the same side group so source precedence
  /// stays deterministic.
  struct Setting {
    var entries: [(key: String, token: String)] = []

    init(_ rend: String) {
      for token in rend.split(whereSeparator: \.isWhitespace).map(String.init) {
        setMarginPreservingOrder(Self.key(of: token), token)
      }
    }

    static func key(of token: String) -> String {
      if token.hasPrefix("css:") { return "css:" + (token.dropFirst(4).split(separator: "=").first.map(String.init) ?? "") }
      for family in ["align(", "indent(", "color("] where token.hasPrefix(family) { return family }
      if TEIRenderer.typefaces.contains(token) { return "typeface" }
      if token == "larger" || token == "smaller" { return "size" }
      return token
    }

    private static func marginGroup(of key: String) -> Set<String>? {
      guard key.hasPrefix("css:") else { return nil }
      let property = String(key.dropFirst(4))
      if TEIRendition.startMargins.contains(property) { return TEIRendition.startMargins }
      if TEIRendition.endMargins.contains(property) { return TEIRendition.endMargins }
      if TEIRendition.inlineMargins.contains(property) { return TEIRendition.inlineMargins }
      return nil
    }

    var rend: String { entries.map(\.token).joined(separator: " ") }

    func value(_ property: String) -> String? {
      entries.first { $0.key == "css:" + property }.map { String($0.token.dropFirst(5 + property.count)) }
    }

    func length(_ property: String) -> Length? { value(property).flatMap(Length.init) }

    mutating func set(_ key: String, _ token: String) {
      if let index = entries.firstIndex(where: { $0.key == key }) {
        entries[index].token = token
      } else {
        entries.append((key, token))
      }
    }

    mutating func setMarginPreservingOrder(_ key: String, _ token: String) {
      if let index = entries.firstIndex(where: { $0.key == key }) {
        if let group = Self.marginGroup(of: key),
          entries[(index + 1)...].contains(where: {
            $0.key.hasPrefix("css:") && group.contains(String($0.key.dropFirst(4)))
          })
        {
          entries.remove(at: index)
          entries.append((key, token))
        } else {
          entries[index].token = token
        }
      } else {
        entries.append((key, token))
      }
    }

    mutating func set(_ property: String, _ length: Length) {
      set("css:" + property, "css:\(property)=\(length.text)")
    }

    mutating func remove(_ properties: Set<String>) {
      entries.removeAll { $0.key.hasPrefix("css:") && properties.contains(String($0.key.dropFirst(4))) }
    }

    /// How many times its parent's its font is, where its own font-size
    /// is relative (em, %): 1 where it sets none, nil where it sets one
    /// absolutely.
    var relativeFont: Double? {
      guard let size = length("font-size") else { return 1 }
      switch size.unit {
      case "em": return size.value
      case "%": return size.value / 100
      default: return nil
      }
    }
  }

  /// What places or boxes a block's lines: its margins, measure, box,
  /// indent, alignment and leading.
  static let placing: Set<String> = boxProperties.union(inlineMargins).union(startMargins).union(endMargins)
    .union(["text-indent", "text-align", "line-height", "column-gap", "grid-template-columns"])

  /// A block's rend as its words carry it where it begins within a
  /// measured line (`TEIRenderer.measuredWrappers`): its type and ink only.
  /// What places its lines (`placing`) cannot move a line already begun.
  public static func asInline(_ rend: String) -> String {
    var setting = Setting(rend)
    setting.remove(placing)
    setting.entries.removeAll { $0.key == "align(" || $0.key == "indent(" }
    return setting.rend
  }

  /// A block's rend as a measured wrapper or reopened continuation of the same
  /// block takes it on a later line (`TEIRenderer.measuredWrappers`,
  /// `TEIRenderer.begin`): its opening margin (`margin-top`,
  /// `margin-block-start`) and first-line indent (`text-indent`, `indent(...)`)
  /// are its first line's alone, never re-applied after a mid-block vertical
  /// `<space/>` or wrapper boundary (gnorium-python
  /// `tei_encoding._FIRST_LINE_ONLY`; dev, 2026-11-10 & 2026-12-23).
  public static func laterLine(_ rend: String) -> String {
    var setting = Setting(rend)
    setting.remove(startMargins.union(["text-indent"]))
    setting.entries.removeAll { $0.key == "indent(" }
    return setting.rend
  }

  /// Whether a rend places the lines it sets (`placing`, an alignment, an
  /// indent), beyond their type and ink.
  public static func placesLines(_ rend: String) -> Bool {
    Setting(rend).entries.contains {
      $0.key == "align(" || $0.key == "indent(" || ($0.key.hasPrefix("css:") && placing.contains(String($0.key.dropFirst(4))))
    }
  }

  /// How a child's setting meets the one around it.
  public enum Placement: Sendable {
    /// A block inside a block (a paragraph in a division): `first` where
    /// nothing of its parent's comes before it, so the parent's margin
    /// before it collapses with its own.
    case block(first: Bool)
    /// A phrase set in its parent's lines: its own settings override its
    /// parent's, property by property.
    case inline
  }

  /// A child element's rend combined with its parent's as CSS cascades
  /// them (user, 2026-10-13): what the child does not set it takes from
  /// its parent—an inherited property as computed (an em length counted
  /// in the parent's font, read again in the child's), the parent's inline
  /// margins as the box it stands in (added to its own), the parent's
  /// margin before it at its first block (collapsed with its own)—and
  /// what it sets overrides the same property only. Its font-size in em
  /// or % counts its parent's; a length in rem is the body type's
  /// (`inEm`). The parent's box and its margin after
  /// it are its own box's, never passed on (`closing(_:within:)`). A
  /// keyword overrides the parent's of its kind (an alignment, an indent,
  /// an ink, a typeface, a step of size); any other is kept beside it.
  public static func cascade(_ parent: String, _ child: String, _ placement: Placement = .block(first: false)) -> String {
    let rawRemFontSize = Setting(child).length("font-size").flatMap { $0.unit == "rem" ? $0 : nil }
    let child = inEm(child, within: parent)
    guard !parent.isEmpty else { return child }
    var own = Setting(child)
    var result = Setting(parent)
    // A size the cascade computes outside the page's bounds (`fontSizes`)
    // is no size, as a written one outside them is not (`valid`): the
    // child keeps its parent's.
    var exactRemFontEm: Double?
    if let remSize = rawRemFontSize {
      if remSize.value.isFinite, fontSizes.contains(remSize.value) {
        exactRemFontEm = remSize.value
      } else {
        own.remove(["font-size"])
      }
    } else if let size = own.length("font-size") {
      let computed = result.length("font-size").flatMap { around in
        own.relativeFont.map { Length(value: around.value * $0, unit: around.unit) }
      } ?? size
      if !(bodyEm(of: computed).map(fontSizes.contains) ?? false) { own.remove(["font-size"]) }
    }
    let factor = own.relativeFont
    let parentEm = fontSize(of: parent)
    let effectiveFactor: Double
    if let exactRemFontEm, let parentEm, parentEm.isFinite, parentEm > 0 {
      effectiveFactor = exactRemFontEm / parentEm
    } else if let factor, factor.isFinite, factor > 0 {
      effectiveFactor = factor
    } else if let ownSize = own.length("font-size"), let ownEm = bodyEm(of: ownSize),
      let parentEm, parentEm.isFinite, parentEm > 0, ownEm.isFinite, ownEm > 0
    {
      effectiveFactor = ownEm / parentEm
    } else {
      effectiveFactor = 1
    }
    func inheritLineHeight(_ length: Length) -> Length {
      // Preserve unitless multipliers as multipliers; resolve percentages and
      // relative lengths in the parent's coordinate system before inheritance.
      if length.unit == "" { return length }
      let resolved = length.unit == "%" ? Length(value: length.value / 100, unit: "em") : length
      if resolved.unit == "em", effectiveFactor.isFinite, effectiveFactor > 0 {
        let scaled = resolved.value / effectiveFactor
        if scaled.isFinite {
          if (0.75...3).contains(scaled) {
            return Length(value: scaled, unit: "em")
          }
          if let parentEm, parentEm.isFinite, parentEm > 0 {
            let inRem = resolved.value * parentEm
            if inRem.isFinite, (0.75 * fontSizes.lowerBound...3 * fontSizes.upperBound).contains(inRem) {
              return Length(value: inRem, unit: "rem")
            }
          }
          return Length(value: scaled, unit: "em")
        }
      }
      return resolved
    }
    if case .block(let first) = placement {
      // The parent's own box: its box properties, its margin after it, and its
      // margin before it unless this is its first block.
      result.remove(boxProperties.union(endMargins).union(["column-gap", "grid-template-columns"]))
      if !first { result.remove(startMargins) }
      // Walk in source order so logical/physical margin order never shifts.
      for entry in result.entries where entry.key.hasPrefix("css:") {
        let property = String(entry.key.dropFirst(4))
        guard property != "font-size",
          inherited.contains(property) || inlineMargins.contains(property) || startMargins.contains(property),
          let length = result.length(property)
        else { continue }
        if property == "line-height" {
          result.set(property, inheritLineHeight(length))
        } else if effectiveFactor != 1 {
          result.set(property, length.within(factor: effectiveFactor))
        }
      }
    } else {
      for entry in result.entries where entry.key.hasPrefix("css:") {
        let property = String(entry.key.dropFirst(4))
        guard property != "font-size", inherited.contains(property), let length = result.length(property) else {
          continue
        }
        if property == "line-height" {
          if length.unit == "%" || effectiveFactor != 1 {
            result.set(property, inheritLineHeight(length))
          }
        } else if effectiveFactor != 1 {
          result.set(property, length.within(factor: effectiveFactor))
        }
      }
    }
    for entry in own.entries {
      let property = entry.key.hasPrefix("css:") ? String(entry.key.dropFirst(4)) : ""
      switch property {
      case "font-size":
        if let exactRemFontEm {
          if let parentSize = result.length("font-size") {
            switch parentSize.unit {
            case "px": result.set(property, Length(value: exactRemFontEm * 16, unit: "px"))
            case "pt": result.set(property, Length(value: exactRemFontEm * 12, unit: "pt"))
            case "%": result.set(property, Length(value: exactRemFontEm * 100, unit: "%"))
            default: result.set(property, Length(value: exactRemFontEm, unit: "em"))
            }
          } else {
            result.set(property, Length(value: exactRemFontEm, unit: "em"))
          }
        } else if let parentSize = result.length("font-size"), let factor {
          result.set(property, Length(value: parentSize.value * factor, unit: parentSize.unit))
        } else {
          result.set(entry.key, entry.token)
        }
      case _ where inlineMargins.contains(property) && placement.isBlock:
        if let mine = own.length(property), let theirs = result.length(property),
          let sum = Length.combine(theirs, mine, +)
        {
          result.setMarginPreservingOrder(entry.key, "css:\(property)=\(sum.text)")
        } else {
          result.setMarginPreservingOrder(entry.key, entry.token)
        }
      case _ where startMargins.contains(property) && placement.isBlock:
        if let mine = own.length(property), let theirs = result.length(property),
          let collapsed = Length.collapseMargin(theirs, mine)
        {
          result.setMarginPreservingOrder(entry.key, "css:\(property)=\(collapsed.text)")
        } else {
          result.setMarginPreservingOrder(entry.key, entry.token)
        }
      case _ where endMargins.contains(property):
        result.setMarginPreservingOrder(entry.key, entry.token)
      default:
        result.set(entry.key, entry.token)
      }
    }
    return result.rend
  }

  /// A child's rend with its lengths in rem—the steps of its witness's
  /// type scale (gnorium-python `type_scale`), in the body type, CSS's root
  /// em: the `<text>` the work's type area sets at the body type—as em of its
  /// own font, as the cascade counts them: its font-size over its parent's
  /// computed font (`fontSize(of:)`), every other length over its own accepted
  /// font (falling back to the parent's when a child font-size is rejected as
  /// out of bounds). A step means one size wherever it is referenced.
  static func inEm(_ rend: String, within parent: String) -> String {
    var own = Setting(rend)
    let rem = own.entries.compactMap { entry -> String? in
      guard entry.key.hasPrefix("css:") else { return nil }
      let property = String(entry.key.dropFirst(4))
      return own.length(property)?.unit == "rem" ? property : nil
    }
    guard !rem.isEmpty else { return rend }
    let rawAround = fontSize(of: parent) ?? 1
    let around = (rawAround.isFinite && rawAround > 0) ? rawAround : 1
    var acceptedFont: Double?
    if let size = own.length("font-size") {
      if size.unit == "rem" {
        if size.value.isFinite, fontSizes.contains(size.value) {
          acceptedFont = size.value
          let scaled = size.value / around
          if scaled.isFinite, scaled > 0 {
            own.set("font-size", Length(value: scaled, unit: "em"))
          }
        } else {
          own.remove(["font-size"])
        }
      } else if let rel = own.relativeFont {
        let computed = around * rel
        if computed.isFinite, fontSizes.contains(computed) {
          acceptedFont = computed
        } else {
          own.remove(["font-size"])
        }
      } else if let absEm = bodyEm(of: size), absEm.isFinite, fontSizes.contains(absEm) {
        acceptedFont = absEm
      } else {
        own.remove(["font-size"])
      }
    }
    let font = acceptedFont ?? around
    for property in rem where property != "font-size" {
      guard let length = own.length(property), font > 0 else { continue }
      let scaled = length.value / font
      guard scaled.isFinite else { continue }
      own.set(property, Length(value: scaled, unit: "em"))
    }
    return own.rend
  }

  /// A block's rend at the end of `parent`, the last of its blocks: the
  /// parent's margin after it collapses with the block's own (CSS2 §8.3.1),
  /// counted in the block's font. Declaration order is preserved from
  /// `parent` followed by `inner`'s overrides.
  public static func closing(_ rend: String, within parent: String) -> String {
    let outer = Setting(parent)
    let inner = Setting(rend)
    guard let factor = font(of: inner, within: outer) else { return rend }
    var inheritedEndMargins: [(key: String, token: String)] = []
    var collapsedByProperty: [String: Length] = [:]
    for entry in outer.entries where entry.key.hasPrefix("css:") {
      let property = String(entry.key.dropFirst(4))
      guard endMargins.contains(property),
        let theirs = outer.length(property)?.within(factor: factor)
      else { continue }
      if let mine = inner.length(property) {
        if let collapsed = Length.collapseMargin(theirs, mine) {
          collapsedByProperty[property] = collapsed
        }
      } else {
        inheritedEndMargins.append((entry.key, "css:\(property)=\(theirs.text)"))
      }
    }
    var result = Setting("")
    var insertedInherited = false
    for entry in inner.entries {
      let property = entry.key.hasPrefix("css:") ? String(entry.key.dropFirst(4)) : ""
      if endMargins.contains(property) && !insertedInherited {
        result.entries.append(contentsOf: inheritedEndMargins)
        insertedInherited = true
      }
      if let collapsed = collapsedByProperty[property] {
        result.entries.append((entry.key, "css:\(property)=\(collapsed.text)"))
      } else {
        result.entries.append(entry)
      }
    }
    if !insertedInherited {
      result.entries.append(contentsOf: inheritedEndMargins)
    }
    return result.rend
  }

  /// How many times `outer`'s font a cascaded `inner`'s is: nil where
  /// their sizes are not in one unit.
  private static func font(of inner: Setting, within outer: Setting) -> Double? {
    switch (inner.length("font-size"), outer.length("font-size")) {
    case (nil, nil): return 1
    case (let size?, nil): return size.unit == "em" ? size.value : size.unit == "%" ? size.value / 100 : nil
    case (let size?, let around?) where size.unit == around.unit && around.value != 0: return size.value / around.value
    default: return nil
    }
  }

  /// A box's own setting, counted in the font around it: its border, inset,
  /// measure and margins, an em of its own font read in the font of what
  /// it stands in (the page's, where `rend`'s font-size is relative to it).
  public static func box(of rend: String) -> String {
    let setting = Setting(rend)
    var box = Setting("")
    let factor = setting.relativeFont ?? 1
    let own = boxProperties.union(inlineMargins).union(startMargins).union(endMargins)
    for entry in setting.entries where entry.key.hasPrefix("css:") && own.contains(String(entry.key.dropFirst(4))) {
      let property = String(entry.key.dropFirst(4))
      guard let value = setting.value(property) else { continue }
      if let length = Length(value) {
        box.set(property, Length(value: length.unit == "em" ? length.value * factor : length.value, unit: length.unit))
      } else {
        box.set("css:" + property, "css:\(property)=\(value)")
      }
    }
    // Its alignment too: a boxed block set centered (an owner's pasted
    // bookplate regularized to the head's middle, user, 2026-10-14) is a
    // box centered, not only its lines.
    for entry in setting.entries where entry.key == "align(" { box.set(entry.key, entry.token) }
    return box.rend
  }

  /// A block's rend inside a column container that draws the container's
  /// inline margins itself (`columnMargins(of:)`): the block's own, less
  /// the container's it took by cascade.
  public static func inColumns(_ rend: String, of container: String) -> String {
    let outer = Setting(container)
    var inner = Setting(rend)
    guard let factor = font(of: inner, within: outer) else { return rend }
    for property in inlineMargins {
      guard let theirs = outer.length(property)?.within(factor: factor), let mine = inner.length(property),
        let rest = Length.combine(mine, theirs, -)
      else { continue }
      if abs(rest.value) < 0.0001 { inner.remove([property]) } else { inner.set(property, rest) }
    }
    return inner.rend
  }

  /// What a boxed block's lines take of its setting: all but the box's
  /// own setting (`box(of:)`), which the box draws.
  public static func inside(box rend: String) -> String {
    var setting = Setting(rend)
    setting.remove(boxProperties.union(inlineMargins).union(startMargins).union(endMargins))
    return setting.rend
  }

  /// Whether a rend draws a box around its block: a printed rule
  /// (`borderStyleProperties`) or a ground of its own (`background-color`).
  public static func drawsBox(_ rend: String) -> Bool {
    let setting = Setting(rend)
    if let bg = setting.value("background-color"), valid(property: "background-color", value: bg) { return true }
    return borderStyleProperties.contains { property in
      guard let style = setting.value(property), valid(property: property, value: style) else { return false }
      return style != "none"
    }
  }

  /// Whether a value is a color as "#rrggbb": six hexadecimal digits.
  /// A non-negative decimal number written plainly ("1.25", ".5"), no sign, exponent or unit.
  static func plainNumber(_ text: String) -> Double? {
    guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
      text.filter({ $0 == "." }).count <= 1, text != "."
    else { return nil }
    return Double(text)
  }

  static func isHexColor(_ value: String) -> Bool {
    let scalars = Array(value.unicodeScalars)
    guard scalars.count == 7, scalars[0] == "#" else { return false }
    return scalars.dropFirst().allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) || ("A"..."F").contains($0) }
  }

  /// A column container's gap, counted in the font around it, as `box(of:)`
  /// counts a box's: nil where it sets none.
  public static func columnGap(of rend: String) -> String? {
    let setting = Setting(rend)
    guard let raw = setting.value("column-gap"), valid(property: "column-gap", value: raw),
      let gap = Length(raw)
    else { return nil }
    let factor = setting.relativeFont.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
    let scaled = gap.unit == "em" ? gap.value * factor : gap.value
    guard scaled.isFinite else { return nil }
    let text = Length(value: scaled, unit: gap.unit).text
    return valid(property: "column-gap", value: text) ? text : nil
  }

  /// A column container's explicit measured column tracks, scaled to the font
  /// around it, as `columnGap(of:)` scales the gap: nil where none are set.
  public static func columnTracks(of rend: String) -> String? {
    let setting = Setting(rend)
    guard let raw = setting.value("grid-template-columns"),
      let tracks = parsedColumnTracks(raw, allowComma: true)
    else { return nil }
    let factor = setting.relativeFont.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
    var scaledTracks: [String] = []
    scaledTracks.reserveCapacity(tracks.count)
    for track in tracks {
      let scaled = track.value * factor
      guard scaled.isFinite, scaled > 0, scaled <= 128 else { return nil }
      scaledTracks.append(Length(value: scaled, unit: "em").text)
    }
    let text = scaledTracks.joined(separator: " ")
    return valid(property: "grid-template-columns", value: text) ? text : nil
  }

  /// A column container's inline margins, counted in the font around it.
  public static func columnMargins(of rend: String) -> String {
    let setting = Setting(rend)
    let factor = setting.relativeFont.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
    // Logical and physical sides can refer to the same edge in either direction.
    // Keep cascade order when converting the container's margins to padding.
    return setting.entries.compactMap { entry -> String? in
      guard entry.key.hasPrefix("css:") else { return nil }
      let property = String(entry.key.dropFirst(4))
      guard inlineMargins.contains(property), let raw = setting.value(property), valid(property: property, value: raw),
        let length = Length(raw)
      else { return nil }
      let scaled = length.unit == "em" ? length.value * factor : length.value
      guard scaled.isFinite else { return nil }
      let outerText = Length(value: scaled, unit: length.unit).text
      guard valid(property: property, value: outerText) else { return nil }
      // Drawn as the container's padding (`TEIView`): its columns stand
      // within it.
      let padding = property.replacingOccurrences(of: "margin", with: "padding")
      return "\(padding):\(outerText);"
    }.joined()
  }
}

extension TEIRendition.Placement {
  var isBlock: Bool {
    if case .block = self { return true }
    return false
  }
}
#endif
