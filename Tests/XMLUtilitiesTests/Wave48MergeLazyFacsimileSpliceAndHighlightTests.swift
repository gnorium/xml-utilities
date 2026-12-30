import XCTest

@testable import XMLUtilities

/// Verification and performance regression tests for Wave 48 WP-48C:
/// - F02: Iterative worklist `ThreeWayMerge` with balanced duplicate anchors and cumulative work budget.
/// - F04: Reusable `TEIRenderer.PageRangeIndex` and lazy selective-facsimile `pageDocument` / `excerpt`.
/// - F05: Single-pass `TEIRenderer.replacingPages`, `TEIFacsimile.surfaceIndex`, `replacingSurfaces`, and `laying`.
/// - F09: `TEIProjection.PageWordIndex` and sorted-interval endpoint-sweep highlighting.
final class Wave48MergeLazyFacsimileSpliceAndHighlightTests: XCTestCase {

  // MARK: - F02: ThreeWayMerge Iterative Worklist, Balanced Anchors & Work Budget

  /// Reproduces the Audit #48 F02 adversarial 15,001-line case: 5,000 distinct
  /// repeated line pairs in descending lexical order separated and bracketed by
  /// version-specific lines. Previously incurred ~4,334 nested recursive frames
  /// and ~73.7M occurrence-map visits; now balances splits iteratively in milliseconds.
  func testAdversarial15001LineDescendingPairsCompletesRapidlyWithBalancedSplits() {
    let pairCount = 5_000
    var baseLines: [String] = []
    var ourLines: [String] = []
    var theirLines: [String] = []
    baseLines.reserveCapacity(pairCount * 3 + 1)
    ourLines.reserveCapacity(pairCount * 3 + 1)
    theirLines.reserveCapacity(pairCount * 3 + 1)

    for i in 0..<pairCount {
      let label = String(format: "pair_%04d", pairCount - 1 - i)
      let baseSep = "sep_base_\(i)"
      baseLines.append(baseSep)
      baseLines.append(label)
      baseLines.append(label)

      // Ours edits even separators; theirs edits odd separators. Because every
      // separator is flanked by unchanged `pair_XXXX` lines, all 5,000 edits
      // must merge cleanly with zero conflicts.
      ourLines.append(i.isMultiple(of: 2) ? "sep_ours_\(i)" : baseSep)
      ourLines.append(label)
      ourLines.append(label)

      theirLines.append(i.isMultiple(of: 2) ? baseSep : "sep_theirs_\(i)")
      theirLines.append(label)
      theirLines.append(label)
    }
    baseLines.append("sep_base_tail")
    ourLines.append("sep_ours_tail")
    theirLines.append("sep_base_tail")

    XCTAssertEqual(baseLines.count, 15_001)

    let base = baseLines.joined(separator: "\n")
    let ours = ourLines.joined(separator: "\n")
    let theirs = theirLines.joined(separator: "\n")

    let clock = ContinuousClock()
    var outcome: ThreeWayMerge.Outcome = .conflict(lines: [])
    let elapsed = clock.measure {
      outcome = ThreeWayMerge.merge(base: base, ours: ours, theirs: theirs, exact: true)
    }

    XCTAssertLessThan(elapsed, Duration.seconds(3), "Adversarial 15,001-line merge took \(elapsed)")
    guard case .merged(let merged) = outcome else {
      return XCTFail("Expected clean merge on disjoint edits separated by unchanged duplicate pairs")
    }
    let resultLines = ThreeWayMerge.lines(of: merged, exact: true)
    XCTAssertEqual(resultLines.count, 15_001)
    XCTAssertEqual(resultLines[0], "sep_ours_0")
    XCTAssertEqual(resultLines[3], "sep_theirs_1")
    XCTAssertEqual(resultLines[15_000], "sep_ours_tail")
  }

  /// Verifies that `ThreeWayMerge` enforces one cumulative work budget across
  /// both `base -> ours` and `base -> theirs` alignments, returning an explicit
  /// `.conflict(lines:)` when exhausted rather than unbounded CPU work.
  func testThreeWayMergeEnforcesCumulativeWorkBudgetAndReturnsConflict() {
    let n = 400
    let base = (0..<n).map { "base_\($0)" }.joined(separator: "\n")
    let ours = (0..<n).map { $0 % 4 == 0 ? "ours_\($0)" : "base_\($0)" }.joined(separator: "\n")
    let theirs = (0..<n).map { $0 % 4 == 2 ? "theirs_\($0)" : "base_\($0)" }.joined(separator: "\n")

    // Generous budget succeeds cleanly.
    if case .merged(let text) = ThreeWayMerge.merge(
      base: base, ours: ours, theirs: theirs, exact: true, workBudget: ThreeWayMerge.maxWorkUnits)
    {
      let mergedLines = ThreeWayMerge.lines(of: text, exact: true)
      XCTAssertEqual(mergedLines.count, n)
      XCTAssertEqual(mergedLines[0], "ours_0")
      XCTAssertEqual(mergedLines[1], "base_1")
      XCTAssertEqual(mergedLines[2], "theirs_2")
      XCTAssertEqual(mergedLines[3], "base_3")
    } else {
      XCTFail("Expected merge to succeed within default workBudget")
    }

    // Tight budget that exhausts before completing both passes returns `.conflict`.
    let exhausted = ThreeWayMerge.merge(base: base, ours: ours, theirs: theirs, exact: true, workBudget: 500)
    if case .conflict(let lines) = exhausted {
      XCTAssertEqual(lines, [ThreeWayMerge.budgetExhaustedConflictMarker])
    } else {
      XCTFail("Expected `.conflict` when cumulative work budget is exhausted")
    }

    // Zero budget on non-trivial differing inputs also cleanly conflicts.
    let zeroBudget = ThreeWayMerge.merge(base: base, ours: ours, theirs: theirs, exact: true, workBudget: 0)
    if case .conflict(let lines) = zeroBudget {
      XCTAssertEqual(lines, [ThreeWayMerge.budgetExhaustedConflictMarker])
    } else {
      XCTFail("Expected `.conflict` on zero work budget")
    }
  }

  // MARK: - F04: PageRangeIndex & Lazy Selective Facsimile Extraction

  private func makeBook(pageCount: Int, paddingBytesPerSurface: Int = 256) -> String {
    let pad = String(repeating: "x", count: paddingBytesPerSurface)
    var out = ""
    out.reserveCapacity(pageCount * (paddingBytesPerSurface + 320))
    out += #"<TEI xmlns="http://www.tei-c.org/ns/1.0">"#
    out += #"<teiHeader><fileDesc><titleStmt><title>Big Book</title></titleStmt></fileDesc></teiHeader>"#
    out += "<facsimile>"
    for i in 0..<pageCount {
      out +=
        #"<surface xml:id="surf-\#(i)" n="p. \#(i + 1)" ulx="0" uly="0" lrx="1000" lry="1000">"#
        + #"<graphic url="https://example.org/iiif/p\#(i)/full/max/0/default.jpg" width="1000px" height="1500px"/>"#
        + #"<zone xml:id="p\#(i)-z1" type="figure" ulx="100" uly="100" lrx="400" lry="400"/>"#
        + #"<!-- \#(pad) -->"#
        + "</surface>"
    }
    out += "</facsimile><text><body>"
    for i in 0..<pageCount {
      out +=
        "\n<pb n=\"p. \(i + 1)\" facs=\"https://example.org/iiif/p\(i)/full/max/0/default.jpg\"/>"
        + "\n<p><w xml:id=\"w\(i)\">Page\(i)</w><figure facs=\"#p\(i)-z1\"/></p>"
    }
    out += "\n</body></text></TEI>"
    return out
  }

  func test500PageBookLazyPageDocumentIncludesOnlyOwnSurface() throws {
    let book = makeBook(pageCount: 500, paddingBytesPerSurface: 512)
    let index = TEIRenderer.buildPageRangeIndex(in: book)

    XCTAssertEqual(index.header, #"<teiHeader><fileDesc><titleStmt><title>Big Book</title></titleStmt></fileDesc></teiHeader>"#)
    XCTAssertEqual(index.ranges.count, 500)
    XCTAssertEqual(index.serviceToIndex.count, 500)
    XCTAssertEqual(index.serviceToIndex["https://example.org/iiif/p250"], 250)
    XCTAssertEqual(index.surfaceByService.count, 500)
    XCTAssertNotNil(index.surfaceByID["surf-250"])
    XCTAssertNotNil(index.surfaceByID["p250-z1"])

    let page250 = try XCTUnwrap(TEIRenderer.pageDocument(at: 250, in: book, index: index))
    XCTAssertTrue(page250.contains(#"xml:id="surf-250""#))
    XCTAssertTrue(page250.contains(#"xml:id="p250-z1""#))
    XCTAssertTrue(page250.contains("Page250"))
    XCTAssertFalse(page250.contains(#"xml:id="surf-0""#), "Must not copy unrelated page 0 surface")
    XCTAssertFalse(page250.contains(#"xml:id="surf-249""#), "Must not copy unrelated page 249 surface")
    XCTAssertFalse(page250.contains(#"xml:id="surf-251""#), "Must not copy unrelated page 251 surface")
    XCTAssertFalse(page250.contains("teiHeader"), "Single-page document omits teiHeader (available on index.header)")
    XCTAssertNil(TEIRenderer.pageDocument(at: -1, in: book, index: index))
    XCTAssertNil(TEIRenderer.pageDocument(at: 500, in: book, index: index))

    // `pageDocuments(in:)` uses selective facsimiles so total output stays O(book size),
    // never O(pages * totalFacsimileSize).
    let docs = TEIRenderer.pageDocuments(in: book)
    XCTAssertEqual(docs.count, 500)
    let totalBytes = docs.reduce(0) { $0 + $1.xml.utf8.count }
    XCTAssertLessThan(
      totalBytes, book.utf8.count * 2,
      "Selective pageDocuments should remain linear in book size, got \(totalBytes) vs book \(book.utf8.count)")

    // `excerpt` also carries only the included window's surfaces.
    let excerpt = try XCTUnwrap(TEIRenderer.excerpt(of: book, around: "https://example.org/iiif/p10", radius: 1))
    XCTAssertTrue(excerpt.contains(#"xml:id="surf-9""#))
    XCTAssertTrue(excerpt.contains(#"xml:id="surf-10""#))
    XCTAssertTrue(excerpt.contains(#"xml:id="surf-11""#))
    XCTAssertFalse(excerpt.contains(#"xml:id="surf-8""#))
    XCTAssertFalse(excerpt.contains(#"xml:id="surf-12""#))
    XCTAssertEqual(TEIRenderer.pages(in: excerpt).map(\.label), ["p. 10", "p. 11", "p. 12"])
  }

  func testPageDocumentSelectiveFacsimileHandlesLabelSurfacesCrossSurfaceZonesAndPrefixedTEI() throws {
    let xml = """
      <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0">\
      <t:teiHeader><t:fileDesc/></t:teiHeader>\
      <t:facsimile>\
      <t:surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000"><t:graphic url="https://example.org/iiif/a/full/max/0/default.jpg"/><t:zone xml:id="z-a" ulx="10" uly="10" lrx="50" lry="50"/></t:surface>\
      <t:surface n="1v" ulx="0" uly="0" lrx="500" lry="500"><t:zone xml:id="z-b" ulx="20" uly="20" lrx="60" lry="60"/></t:surface>\
      <t:surface xml:id="shared-surf" n="extra" ulx="0" uly="0" lrx="500" lry="500"><t:zone xml:id="z-extra" ulx="5" uly="5" lrx="15" lry="15"/></t:surface>\
      </t:facsimile>\
      <t:text><t:body>\
      <t:pb n="1r" facs="https://example.org/iiif/a/full/max/0/default.jpg"/><t:p><t:figure facs="#z-a"/><t:figure facs="#z-extra"/></t:p>\
      <t:pb n="1v" facs="https://example.org/iiif/b/full/max/0/default.jpg"/><t:p><t:figure facs="#z-b"/></t:p>\
      </t:body></t:text></t:TEI>
      """
    let index = TEIRenderer.buildPageRangeIndex(in: xml)
    XCTAssertEqual(index.ranges.map(\.range), TEIRenderer.pageRanges(in: xml))

    let page0 = try XCTUnwrap(TEIRenderer.pageDocument(at: 0, in: xml, index: index))
    XCTAssertTrue(page0.contains("<t:facsimile>"))
    XCTAssertTrue(page0.contains("</t:facsimile>"))
    XCTAssertTrue(page0.contains(#"xml:id="z-a""#))
    XCTAssertTrue(page0.contains(#"xml:id="z-extra""#))
    XCTAssertFalse(page0.contains(#"xml:id="z-b""#))

    let page1 = try XCTUnwrap(TEIRenderer.pageDocument(at: 1, in: xml, index: index))
    XCTAssertTrue(page1.contains(#"xml:id="z-b""#))
    XCTAssertFalse(page1.contains(#"xml:id="z-a""#))
    XCTAssertFalse(page1.contains(#"xml:id="z-extra""#))
  }

  // MARK: - F05: Single-Pass Batch `replacingPages` & `replacingSurfaces`

  func testBatchReplacingPagesMatchesSequentialReplacingPageByteForByte() throws {
    var book = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>"#
    for i in 0..<40 {
      let body = i.isMultiple(of: 5) ? "" : "\n  <p><w>Old\(i)</w></p>"
      book += "\n<pb n=\"\(i + 1)\" facs=\"https://example.org/iiif/p\(i)/full/max/0/default.jpg\"/>\(body)"
    }
    book += "\n</body></text></TEI>"

    // Out-of-order edits hitting normal pages, blank pages, first page, and last page.
    let edits: [(index: Int, fragment: String)] = [
      (39, "<p><w>LastNew</w></p>"),
      (0, "<p><w>FirstNew</w></p>"),
      (5, "<p><w>FilledBlank5</w></p>"),
      (12, "<div><p><w>Mid12A</w></p><p><w>Mid12B</w></p></div>"),
      (20, "<p><w>FilledBlank20</w></p>"),
      (33, ""),
    ]

    let index = TEIRenderer.buildPageRangeIndex(in: book)
    let batched = TEIRenderer.replacingPages(edits, in: book, index: index)

    var sequential = book
    for edit in edits {
      sequential = try XCTUnwrap(TEIRenderer.replacingPage(edit.index, with: edit.fragment, in: sequential))
    }

    XCTAssertEqual(batched, sequential)
  }

  func testBatchReplacingSurfacesMatchesSequentialReplacingSurfaceByteForByte() throws {
    let s0 = "https://example.org/iiif/p0"
    let s1 = "https://example.org/iiif/p1"
    let s2 = "https://example.org/iiif/p2"
    let s3 = "https://example.org/iiif/p3"

    func surface(_ id: String, service: String, label: String) -> String {
      #"<surface n="\#(label)" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="\#(service)/full/max/0/default.jpg"/><zone xml:id="\#(id)" ulx="10" uly="10" lrx="50" lry="50"/></surface>"#
    }

    let orig0 = surface("z0", service: s0, label: "1")
    let orig1 = surface("z1", service: s1, label: "2")
    let orig2 = surface("z2", service: s2, label: "3")
    let new0 = surface("z0-new", service: s0, label: "1")
    let new3 = surface("z3-new", service: s3, label: "4")

    let doc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc/></teiHeader>
        <facsimile>\(orig0)\(orig1)\(orig2)</facsimile>
        <text><body>
          <pb n="1" facs="\(s0)/full/max/0/default.jpg"/><p>Zero</p>
          <pb n="2" facs="\(s1)/full/max/0/default.jpg"/><p>One</p>
          <pb n="3" facs="\(s2)/full/max/0/default.jpg"/><p>Two</p>
          <pb n="4" facs="\(s3)/full/max/0/default.jpg"/><p>Three</p>
        </body></text>
      </TEI>
      """

    // Replace s0, delete s1, add s3 in one pass (passed in unsorted order).
    let batched = TEIFacsimile.replacingSurfaces(
      [(service: s3, surfaceXML: new3), (service: s1, surfaceXML: ""), (service: s0, surfaceXML: new0)],
      in: doc)

    let pages = TEIRenderer.pages(in: doc)
    var sequential = doc
    sequential = try XCTUnwrap(TEIFacsimile.replacingSurface(orig0, with: new0, of: pages[0], in: sequential))
    sequential = try XCTUnwrap(TEIFacsimile.replacingSurface(orig1, with: "", of: pages[1], in: sequential))
    sequential = try XCTUnwrap(TEIFacsimile.replacingSurface("", with: new3, of: pages[3], in: sequential))
    XCTAssertEqual(batched, sequential)

    // Deleting ALL surfaces removes the empty `<facsimile>` wrapper cleanly.
    let allRemoved = TEIFacsimile.replacingSurfaces(
      [(service: s0, surfaceXML: ""), (service: s1, surfaceXML: ""), (service: s2, surfaceXML: "")],
      in: doc)
    XCTAssertTrue(TEIFacsimile.blocks(in: allRemoved).isEmpty)
    XCTAssertFalse(allRemoved.contains("<facsimile"))

    // Adding a surface to a document without `<facsimile>` inserts one after `<teiHeader>`.
    let noFacDoc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc/></teiHeader>
        <text><body><pb n="4" facs="\(s3)/full/max/0/default.jpg"/><p>Three</p></body></text>
      </TEI>
      """
    let inserted = TEIFacsimile.replacingSurfaces([(service: s3, surfaceXML: new3)], in: noFacDoc)
    let insertedSeq = try XCTUnwrap(
      TEIFacsimile.replacingSurface("", with: new3, of: try XCTUnwrap(TEIRenderer.pages(in: noFacDoc).first), in: noFacDoc))
    XCTAssertEqual(inserted, insertedSeq)

    // Self-closing `<facsimile/>` expands cleanly on addition.
    let selfClosingDoc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader/>
        <facsimile/>
        <text><body><pb n="4" facs="\(s3)/full/max/0/default.jpg"/><p>Three</p></body></text>
      </TEI>
      """
    let expanded = TEIFacsimile.replacingSurfaces([(service: s3, surfaceXML: new3)], in: selfClosingDoc)
    let expandedSeq = try XCTUnwrap(
      TEIFacsimile.replacingSurface(
        "", with: new3, of: try XCTUnwrap(TEIRenderer.pages(in: selfClosingDoc).first), in: selfClosingDoc))
    XCTAssertEqual(expanded, expandedSeq)
  }

  func testSinglePassRenamingLayoutIDsAndPointersHandlesDenseWordZones() {
    var layout = ""
    var markup = "<p>"
    var named: Set<String> = []
    for i in 1...400 {
      let id = "wz\(i)"
      named.insert(id)
      layout += #"<zone type="word" xml:id="\#(id)" points="1,1 2,1 2,2 1,2"/>"#
      markup += ##"<w xml:id="w\##(i)" facs="#\##(id)">word\##(i)</w> "##
    }
    markup += "</p>"

    let renamedLayout = TEIFacsimile.renamingLayoutIDs(in: layout, prefix: "p7-", place: "p7-")
    let renamedMarkup = TEIFacsimile.renamingPointers(in: markup, named: named, prefix: "p7-", place: "p7-")

    XCTAssertTrue(renamedLayout.contains(#"xml:id="p7-wz1""#))
    XCTAssertTrue(renamedLayout.contains(#"xml:id="p7-wz400""#))
    XCTAssertFalse(renamedLayout.contains(#"xml:id="wz1""#))
    XCTAssertTrue(renamedMarkup.contains(##"facs="#p7-wz1""##))
    XCTAssertTrue(renamedMarkup.contains(##"facs="#p7-wz400""##))
    XCTAssertFalse(renamedMarkup.contains(##"facs="#wz1""##))
  }

  // MARK: - F09: PageWordIndex & Sorted-Interval Endpoint-Sweep Highlighting

  private static func legacyHighlight(at offset: Int, in highlights: [TEIHighlight]) -> TEIHighlight.Kind? {
    let holding = highlights.filter { $0.range.contains(offset) }
    return holding.contains { $0.kind == .title } ? .title : holding.first?.kind
  }

  private static func legacyInside(at offset: Int, in highlights: [TEIHighlight]) -> TEIHighlight.Kind? {
    let inside = highlights.filter { $0.range.lowerBound < offset && offset < $0.range.upperBound }
    return inside.contains { $0.kind == .title } ? .title : inside.first?.kind
  }

  private struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed }
    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }
    mutating func nextInt(upperBound: Int) -> Int { Int(next() % UInt64(upperBound)) }
  }

  func testSortedIntervalHighlightMapMatchesLegacyReferenceExhaustively() {
    // Explicit tricky cases: overlapping title+sentence, adjacent touching spans,
    // empty spans, single-scalar spans, and nested spans.
    let explicitCases: [[TEIHighlight]] = [
      [],
      [.init(0..<10, kind: .sentence)],
      [.init(0..<20, kind: .sentence), .init(5..<10, kind: .title), .init(8..<12, kind: .title), .init(15..<25, kind: .sentence)],
      [.init(0..<5, kind: .sentence), .init(5..<10, kind: .sentence)],
      [.init(0..<5, kind: .title), .init(5..<10, kind: .title), .init(0..<10, kind: .sentence)],
      [.init(4..<5, kind: .title), .init(0..<10, kind: .sentence)],
      [.init(3..<3, kind: .title), .init(2..<6, kind: .sentence)],
    ]

    for highlights in explicitCases {
      let map = TEIRenderer.HighlightMap(highlights)
      for offset in -1...26 {
        XCTAssertEqual(map.at(offset), Self.legacyHighlight(at: offset, in: highlights), "at(\(offset)) mismatch")
        XCTAssertEqual(map.inside(offset), Self.legacyInside(at: offset, in: highlights), "inside(\(offset)) mismatch")
      }
    }

    // Randomized property verification across 200 trials.
    var rng = SplitMix64(seed: 0x48C0_F090_2026_1225)
    for trial in 0..<200 {
      let count = rng.nextInt(upperBound: 16)
      var highlights: [TEIHighlight] = []
      highlights.reserveCapacity(count)
      for _ in 0..<count {
        let a = rng.nextInt(upperBound: 40)
        let b = a + rng.nextInt(upperBound: 12)
        let kind: TEIHighlight.Kind = rng.nextInt(upperBound: 3) == 0 ? .title : .sentence
        highlights.append(.init(a..<b, kind: kind))
      }
      let map = TEIRenderer.HighlightMap(highlights)
      for offset in 0..<52 {
        XCTAssertEqual(
          map.at(offset), Self.legacyHighlight(at: offset, in: highlights),
          "Trial \(trial) at(\(offset)) mismatch")
        XCTAssertEqual(
          map.inside(offset), Self.legacyInside(at: offset, in: highlights),
          "Trial \(trial) inside(\(offset)) mismatch")
      }
    }
  }

  func testSortedIntervalHighlightingPreservesSuppliedBoundaryAndCombiningMarks() {
    // Two adjacent title highlights meeting exactly at `<supplied>X</supplied>`
    // inside a surrounding sentence highlight: `<supplied>` borders both titles
    // and sits strictly inside the sentence, so it must render as `.sentence`, not `.title`.
    let markup = #"<p><s><w>Alpha</w><supplied>X</supplied><w>Beta</w> e\#("\u{0301}")end</s></p>"#
    // Projection scalars: "AlphaBeta e\u{0301}end" -> "Alpha" = 0..<5, "Beta" = 5..<9,
    // supplied stands at offset 5 (counted = false), "e\u{0301}" = 10..<12.
    let highlights: [TEIHighlight] = [
      .init(0..<15, kind: .sentence),
      .init(0..<5, kind: .title),
      .init(5..<9, kind: .title),
      .init(10..<12, kind: .title),
    ]
    let lines = TEIRenderer.lines(in: markup, highlights: highlights, marksWords: true)
    let runs = lines.flatMap(\.runs)
    XCTAssertEqual(runs.first { $0.text == "Alpha" }?.highlight, .title)
    XCTAssertEqual(runs.first { $0.text == "X" }?.highlight, .sentence)
    XCTAssertEqual(runs.first { $0.text == "Beta" }?.highlight, .title)
    XCTAssertEqual(runs.first { $0.text == "e\u{0301}" }?.highlight, .title)
    XCTAssertEqual(runs.first { $0.text == "end" }?.highlight, .sentence)
    XCTAssertEqual(runs.first { $0.text == "[" }?.highlight, .sentence)
    XCTAssertEqual(runs.first { $0.text == "]" }?.highlight, .sentence)
  }

  func testPageWordIndexAndDenseHighlightsScaleLinearly() throws {
    let wordCount = 1_500
    var body = "<p>"
    for s in 0..<150 {
      body += "<s xml:id=\"s\(s)\">"
      for j in 0..<10 {
        let i = s * 10 + j
        let idAttr = i.isMultiple(of: 2) ? "xml:id=\"w\(i)\"" : "facs=\"#wz\(i)\""
        body += "<w \(idAttr)>word\(i)</w>"
        if j < 9 { body += " " }
      }
      body += ".</s> "
    }
    body += "</p>"
    let xml = #"<TEI><text><body><pb n="1" facs="https://example.org/iiif/dense/full/max/0/default.jpg"/>"# + body + "</body></text></TEI>"
    let pages = TEIRenderer.pages(in: xml)
    let page = try XCTUnwrap(pages.first)
    let wordIndex = TEIRenderer.wordIndex(of: page)

    // Verify O(1) lookup parity for both `xml:id` and `@facs` fallback keys.
    XCTAssertEqual(wordIndex.words.count, wordCount + 150)  // 1500 words + 150 trailing periods
    XCTAssertEqual(wordIndex.word(forID: "w0")?.surface, "word0")
    XCTAssertEqual(wordIndex.word(forID: "wz1")?.surface, "word1")
    XCTAssertEqual(wordIndex.word(forID: "w1498")?.surface, "word1498")
    XCTAssertEqual(wordIndex.word(forID: "wz1499")?.surface, "word1499")

    // Resolve 300 selected IDs and render 400 overlapping highlights quickly.
    let targetIDs = (0..<300).map { i -> String in
      let idx = i * 5
      return idx.isMultiple(of: 2) ? "w\(idx)" : "wz\(idx)"
    }
    let clock = ContinuousClock()
    var renderedRuns = 0
    let elapsed = clock.measure {
      let spans = TEIRenderer.quoteSpans(of: targetIDs, on: page) ?? []
      let marks = TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/dense", spans: spans) ?? [:]
      let frameMarks = marks["https://example.org/iiif/dense"] ?? []
      let lines = TEIRenderer.lines(in: page.markup, highlights: frameMarks, marksWords: true)
      renderedRuns = lines.flatMap(\.runs).count
    }

    XCTAssertGreaterThan(renderedRuns, 300)
    XCTAssertLessThan(elapsed, Duration.seconds(2), "Dense PageWordIndex + highlight rendering took \(elapsed)")
  }
}
