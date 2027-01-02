#if SERVER
  import XCTest
  @testable import XMLUtilities

  /// Regression tests for TEI page snapshots, page spans, and facsimile extraction:
  /// - UTF-8 byte-based CDATA recognition preserving combining marks after `[`
  /// - Paired empty `<pb ...></pb>` (including qualified `<t:pb></t:pb>`) treated as one atomic marker
  /// - Ancestor-stack terminal page boundary excluding closing containers and trailing comments/PIs
  /// - Snapshot v2 token hashing inherited `xml:lang`, `xml:space`, namespace bindings, ancestor context, and header context
  /// - Exact normalized-zero IEEE-754 hex `bitPattern` coordinates in snapshot v2 token
  /// - Exact UTF-8 byte equality in `TEIFacsimile.replacingSurface` compare-and-replace
  /// - Inherited TEI namespace bindings preserved across facsimile/layout/header extraction
  /// - Injective `xml:id` prefixing across all retained document IDs and pointer-bearing attributes
  /// - Service-first unique-label surface resolution refusing ambiguous mutation targets
  /// - Final-page `xml:space="preserve"` captured before closing container pop & XML 4-byte whitespace trimming
  /// - Local `#id` `facs` on `<pb>` resolved and deduplicated in standalone page documents
  /// - Implicit `fill` zones restricted strictly to `ownZoneIDs` in UTF-8 byte order
  /// - Mutually exclusive zone partitioning preventing duplicate rectangular word zone emission
  /// - Raw `1r` and expanded `1 recto` parity across individual, batch, and mutation surface lookups
  /// - Exact unchanged-document fast path and `(service, occurrence)` matching in `formattingPages`
  /// - Positive 1-based position guard before subtraction in `TEIFacsimile.laying` (incl. `Int.min`)
  /// - `TEIRenderer.outerTextPageSpans(in:)` partitioning `<front>`, `<body>`, and `<back>` identically to `pages(in:)`
  /// - Monotonic linear-time facsimile replacement across many single-surface `<facsimile>` blocks
  final class TEIPageSnapshotAndFacsimileTests: XCTestCase {
    private static let serviceA = "https://example.org/iiif/p1"
    private static let serviceB = "https://example.org/iiif/p2"
    private static let serviceC = "https://example.org/iiif/p3"

    // MARK: - CDATA UTF-8 byte recognition

    func testHasMarkupRecognizesCDATAStartingWithCombiningMark() {
      let cdataWithMark = "<![CDATA[\u{0301}]]>"
      XCTAssertTrue(TEIRenderer.hasMarkup(cdataWithMark))
      XCTAssertFalse(TEIRenderer.hasMarkup("<![CDATA[ \t\r\n]]>"))
      XCTAssertTrue(TEIRenderer.hasMarkup("<![CDATA[\u{00A0}]]>"))
    }

    // MARK: - Paired empty <pb></pb> atomic marker

    func testPairedEmptyPageBreakRemainsClosedAcrossIndexingExtractionAndReplacement() throws {
      let xml = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><pb facs="\#(Self.serviceA)"></pb><p>x</p></body></text></TEI>"#
      let spans = TEIRenderer.outerTextPageSpans(in: xml)
      XCTAssertEqual(spans.count, 1)
      let bytes = Array(xml.utf8)
      XCTAssertEqual(String(decoding: bytes[spans[0].markerRange], as: UTF8.self), #"<pb facs="\#(Self.serviceA)"></pb>"#)
      XCTAssertEqual(String(decoding: bytes[spans[0].contentRange], as: UTF8.self), "<p>x</p>")

      let replaced = try XCTUnwrap(TEIRenderer.replacingPage(0, with: "<p>y</p>", in: xml))
      XCTAssertEqual(
        replaced,
        #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><pb facs="\#(Self.serviceA)"></pb><p>y</p></body></text></TEI>"#)

      let docs = TEIRenderer.pageDocuments(in: xml)
      XCTAssertEqual(docs.count, 1)
      XCTAssertFalse(docs[0].xml.contains("</pb>"))
      XCTAssertTrue(docs[0].xml.contains("<body><p>x</p></body>"))

      // Prefix-qualified paired empty <t:pb></t:pb>
      let qualified = #"<t:TEI xmlns:t="http://www.tei-c.org/ns/1.0"><t:text><t:body><t:pb n="1r" facs="\#(Self.serviceA)"></t:pb><t:p>q</t:p></t:body></t:text></t:TEI>"#
      let qSpans = TEIRenderer.outerTextPageSpans(in: qualified)
      XCTAssertEqual(qSpans.count, 1)
      let qBytes = Array(qualified.utf8)
      XCTAssertEqual(
        String(decoding: qBytes[qSpans[0].markerRange], as: UTF8.self),
        #"<t:pb n="1r" facs="\#(Self.serviceA)"></t:pb>"#)
      let qSide = TEIRenderer.openingSideBreak(of: #"<t:pb n="1v"></t:pb><t:p>hi</t:p>"#)
      XCTAssertEqual(qSide.tag, #"<t:pb n="1v"></t:pb>"#)
      XCTAssertEqual(qSide.rest, "<t:p>hi</t:p>")
      let laid = try XCTUnwrap(TEIRenderer.layingPage(0, with: #"<t:pb n="1r"></t:pb><t:p>z</t:p>"#, in: qualified))
      XCTAssertTrue(laid.contains(#"<t:pb n="1r" facs="\#(Self.serviceA)"></t:pb>"#))
      XCTAssertFalse(laid.contains("</t:pb facs="))
    }

    // MARK: - Trailing comment does not expand editable range into </body>

    func testTrailingCommentAfterClosingContainerExcludedFromEditableRange() throws {
      let xml = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><pb facs="\#(Self.serviceA)"/><p>x</p></body><!--end--></text></TEI>"#
      let ranges = TEIRenderer.pageRanges(in: xml)
      XCTAssertEqual(ranges.count, 1)
      XCTAssertEqual(String(xml[ranges[0]]), "<p>x</p>")
      let replaced = try XCTUnwrap(TEIRenderer.replacingPage(0, with: "<p>y</p>", in: xml))
      XCTAssertEqual(
        replaced,
        #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><pb facs="\#(Self.serviceA)"/><p>y</p></body><!--end--></text></TEI>"#)
      XCTAssertEqual(TEIRenderer.withoutTrailingStructure("</body><!--end-->"), "")
      XCTAssertEqual(TEIRenderer.withoutTrailingStructure("<p>a</p><!--keep-->"), "<p>a</p><!--keep-->")
    }

    // MARK: - Snapshot v2 hashes inherited semantics and header context

    func testSnapshotTokenV2DetectsInheritedLangSpaceNamespacesAncestorsAndHeader() throws {
      func makeDoc(
        textLang: String = "fr",
        bodySpace: String = "default",
        ancestor: String = "div",
        headerLang: String = "fr",
        headerProfile: String = #"<creation><date>1600</date></creation>"#
      ) -> (page: TEIPage, header: String) {
        let header = """
          <teiHeader><profileDesc><langUsage><language ident="\(headerLang)">Lang</language></langUsage>\
          \(headerProfile)</profileDesc></teiHeader>
          """
        let xml = """
          <TEI xmlns="http://www.tei-c.org/ns/1.0">\(header)\
          <text xml:lang="\(textLang)"><body xml:space="\(bodySpace)"><\(ancestor)>\
          <pb n="1" facs="\(Self.serviceA)"/><p>Bonjour</p>\
          </\(ancestor)></body></text></TEI>
          """
        return (TEIRenderer.pages(in: xml)[0], header)
      }

      let base = makeDoc()
      let baseToken = TEIPageSnapshot.token(of: base.page, header: base.header)
      XCTAssertTrue(baseToken.hasPrefix("v2:"))
      XCTAssertEqual(baseToken.count, 35)
      let hex = baseToken.dropFirst(3)
      XCTAssertTrue(hex.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) })

      // Identical reparse produces identical token.
      let again = makeDoc()
      XCTAssertEqual(TEIPageSnapshot.token(of: again.page, header: again.header), baseToken)

      // Inherited xml:lang change invalidates snapshot.
      let changedLang = makeDoc(textLang: "en")
      XCTAssertNotEqual(TEIPageSnapshot.token(of: changedLang.page, header: base.header), baseToken)

      // Inherited xml:space change invalidates snapshot.
      let changedSpace = makeDoc(bodySpace: "preserve")
      XCTAssertNotEqual(TEIPageSnapshot.token(of: changedSpace.page, header: base.header), baseToken)

      // Ancestor element context change invalidates snapshot.
      let changedAncestor = makeDoc(ancestor: "note")
      XCTAssertNotEqual(TEIPageSnapshot.token(of: changedAncestor.page, header: base.header), baseToken)

      // Header langUsage/profileDesc change invalidates snapshot.
      let changedHeaderLang = makeDoc(headerLang: "en")
      XCTAssertNotEqual(TEIPageSnapshot.token(of: base.page, header: changedHeaderLang.header), baseToken)
      let changedProfile = makeDoc(headerProfile: #"<creation><date>1700</date></creation>"#)
      XCTAssertNotEqual(TEIPageSnapshot.token(of: base.page, header: changedProfile.header), baseToken)

      // Inherited namespace bindings change invalidates snapshot.
      let withPrefix = TEIPage(
        label: base.page.label, facsimileURL: base.page.facsimileURL, lines: [], markup: base.page.markup,
        zones: base.page.zones, renditions: base.page.renditions, documentLanguage: base.page.documentLanguage,
        inheritedLang: base.page.inheritedLang, inheritedSpace: base.page.inheritedSpace,
        namespaceBindings: [(prefix: "", uri: TEIMarkup.teiNamespace), (prefix: "t", uri: TEIMarkup.teiNamespace)],
        ancestorContext: base.page.ancestorContext)
      XCTAssertNotEqual(TEIPageSnapshot.token(of: withPrefix, header: base.header), baseToken)
    }

    // MARK: - Exact hex bitPattern coordinates without %.6f rounding loss

    func testSnapshotTokenDistinguishesSubMicroCoordinatesAndNormalizesNegativeZero() {
      let zoneA = TEIZone(
        id: "z1", ulx: 0.0000001, uly: 0.0, lrx: 0.0000019, lry: 0.000002,
        surfaceULX: 0.0, surfaceULY: 0.0, surfaceLRX: 0.000002, surfaceLRY: 0.000002)
      let zoneB = TEIZone(
        id: "z1", ulx: 0.0000004, uly: 0.0, lrx: 0.0000019, lry: 0.000002,
        surfaceULX: 0.0, surfaceULY: 0.0, surfaceLRX: 0.000002, surfaceLRY: 0.000002)
      let zoneNegZero = TEIZone(
        id: "z1", ulx: 0.0000001, uly: -0.0, lrx: 0.0000019, lry: 0.000002,
        surfaceULX: -0.0, surfaceULY: 0.0, surfaceLRX: 0.000002, surfaceLRY: 0.000002)
      let pageA = TEIPage(label: "1", facsimileURL: Self.serviceA, lines: [], markup: "<p>a</p>", zones: ["z1": zoneA])
      let pageB = TEIPage(label: "1", facsimileURL: Self.serviceA, lines: [], markup: "<p>a</p>", zones: ["z1": zoneB])
      let pageNegZero = TEIPage(
        label: "1", facsimileURL: Self.serviceA, lines: [], markup: "<p>a</p>", zones: ["z1": zoneNegZero])
      XCTAssertNotEqual(TEIPageSnapshot.token(of: pageA), TEIPageSnapshot.token(of: pageB))
      XCTAssertEqual(TEIPageSnapshot.token(of: pageA), TEIPageSnapshot.token(of: pageNegZero))
    }

    // MARK: - Facsimile compare-and-replace rejects stale NFC vs NFD UTF-8 bytes

    func testReplacingSurfaceComparesExactUTF8Bytes() throws {
      let precomposed = "\u{00E9}"  // é
      let decomposed = "e\u{0301}"
      let oldSurface = #"<surface n="1" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="\#(Self.serviceA)"/><desc>\#(precomposed)</desc></surface>"#
      let liveSurface = #"<surface n="1" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="\#(Self.serviceA)"/><desc>\#(decomposed)</desc></surface>"#
      let doc = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><facsimile>\#(liveSurface)</facsimile><text><body><pb n="1" facs="\#(Self.serviceA)"/></body></text></TEI>"#
      let page = try XCTUnwrap(TEIRenderer.pages(in: doc).first)
      XCTAssertNil(TEIFacsimile.replacingSurface(oldSurface, with: "", of: page, in: doc))
      XCTAssertNotNil(TEIFacsimile.replacingSurface(liveSurface, with: "", of: page, in: doc))
    }

    // MARK: - Inherited TEI namespace bindings preserved in facsimile & header extraction

    func testInheritedPrefixedTEINamespacesSurviveFacsimileExtraction() throws {
      let xml = """
        <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0">
          <t:teiHeader><t:profileDesc><t:langUsage><t:language ident="lat">Latin</t:language></t:langUsage></t:profileDesc></t:teiHeader>
          <t:facsimile>
            <t:surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
              <t:graphic url="\(Self.serviceA)" width="1000px" height="1000px"/>
              <t:zone xml:id="z1" type="figure" ulx="100" uly="100" lrx="300" lry="300"/>
              <t:zone xml:id="tb" type="textblock" points="50,50 950,50 950,950 50,950" style="font-size:20px"/>
              <t:zone xml:id="w1" type="word" points="100,200 300,200 300,260 100,260"/>
            </t:surface>
          </t:facsimile>
          <t:text><t:body><t:pb n="1r" facs="\(Self.serviceA)"/><t:p><t:w facs="#w1">Ave</t:w></t:p></t:body></t:text>
        </t:TEI>
        """
      let extracted = TEIFacsimile.blocks(in: xml)
      XCTAssertTrue(extracted.contains(#"xmlns:t="http://www.tei-c.org/ns/1.0""#))
      let zones = TEIFacsimile.zones(in: extracted)
      XCTAssertNotNil(zones["z1"])
      XCTAssertEqual(TEIFacsimile.zoneIDs(in: extracted), ["z1", "tb", "w1"])

      let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
      XCTAssertNotNil(page.zones["z1"])
      let block = try XCTUnwrap(page.textBlock)
      XCTAssertEqual(TEIFacsimile.layout(of: block).map(\.id), ["w1"])

      let changedHeaderXML = xml.replacingOccurrences(of: #"ident="lat""#, with: #"ident="grc""#)
      XCTAssertNotEqual(TEIPageSnapshot.token(of: page, header: xml), TEIPageSnapshot.token(of: page, header: changedHeaderXML))
    }

    // MARK: - Injective xml:id prefixing & full pointer rewriting

    func testLayingBuildsInjectiveIDMapAndRewritesAllPointerAttributes() throws {
      let document = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile></facsimile>
          <text><body><p xml:id="p1-existing">Keep</p><pb n="1" facs="\(Self.serviceA)"/></body></text>
        </TEI>
        """
      let pageXML = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile><surface ulx="0" uly="0" lrx="1000" lry="1000">
            <zone xml:id="z1" type="figure" ulx="10" uly="10" lrx="50" lry="50"/>
            <zone xml:id="p1-z1" type="figure" ulx="60" uly="10" lrx="100" lry="50"/>
            <zone xml:id="existing" type="figure" ulx="110" uly="10" lrx="150" lry="50"/>
          </surface></facsimile>
          <text><body><pb n="1" facs="\(Self.serviceA)"/></body></text>
        </TEI>
        """
      let fragment = ##"<p><w facs="#z1" corresp="#p1-z1" sameAs="#existing" next="#z1" prev="#p1-z1" target="#existing">A</w></p>"##
      let oldPage = try XCTUnwrap(TEIRenderer.pages(in: document).first)
      let laid = try XCTUnwrap(TEIFacsimile.laying(page: pageXML, fragment: fragment, over: oldPage, position: 1, in: document))
      let zones = TEIFacsimile.orderedZones(in: laid)
      XCTAssertEqual(zones.count, 3)
      XCTAssertEqual(Set(zones.map(\.id)).count, 3, "all generated zone IDs must be distinct")
      XCTAssertFalse(zones.map(\.id).contains("p1-existing"), "must not collide with non-facsimile document xml:id")
      XCTAssertFalse(zones.map(\.id).contains(""))
      XCTAssertTrue(laid.contains(##"corresp="#p1-2-z1""##))
      XCTAssertTrue(laid.contains(##"sameAs="#p1-2-existing""##))
      XCTAssertTrue(laid.contains(##"next="#p1-z1""##))
      XCTAssertTrue(laid.contains(##"prev="#p1-2-z1""##))
      XCTAssertTrue(laid.contains(##"target="#p1-2-existing""##))
    }

    // MARK: - Service-first unique-label resolution & 1r / 1 recto parity

    func testServiceFirstResolverDoesNotRemoveSharedLabelSurfaceAndMatchesExpandedLabels() throws {
      let doc = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000"><graphic url="\(Self.serviceA)"/></surface>
            <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000"><zone xml:id="keep-b" ulx="1" uly="1" lrx="5" lry="5"/></surface>
          </facsimile>
          <text><body><pb n="1" facs="\(Self.serviceA)"/></body></text>
        </TEI>
        """
      let pageA = try XCTUnwrap(TEIRenderer.pages(in: doc).first)
      let replacementPage = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><facsimile/><text><body><pb n="1" facs="\#(Self.serviceA)"/></body></text></TEI>"#
      let laid = try XCTUnwrap(TEIFacsimile.laying(page: replacementPage, fragment: "<p>New</p>", over: pageA, position: 1, in: doc))
      XCTAssertTrue(laid.contains("keep-b"), "updating surface A must never delete unillustrated surface B sharing label 1")

      // Expanded label lookup parity ("1r" <-> "1 recto")
      let unillustrated = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000"><zone xml:id="z-1r" ulx="1" uly="1" lrx="5" lry="5"/></surface>
          </facsimile>
          <text><body><pb n="1r" facs="\(Self.serviceB)"/></body></text>
        </TEI>
        """
      let page1r = try XCTUnwrap(TEIRenderer.pages(in: unillustrated).first)
      XCTAssertEqual(page1r.label, "1 recto")
      let single = TEIFacsimile.surface(of: page1r, in: unillustrated)
      let batch = TEIFacsimile.surfaces(of: [page1r], in: unillustrated)[0]
      XCTAssertTrue(single.contains("z-1r"))
      XCTAssertEqual(single, batch)

      // Ambiguous unillustrated label rejects mutation
      let ambiguous = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000"><zone xml:id="dup-1" ulx="1" uly="1" lrx="5" lry="5"/></surface>
            <surface n="1 recto" ulx="0" uly="0" lrx="1000" lry="1000"><zone xml:id="dup-2" ulx="1" uly="1" lrx="5" lry="5"/></surface>
          </facsimile>
          <text><body><pb n="1r" facs="\(Self.serviceB)"/></body></text>
        </TEI>
        """
      let ambPage = try XCTUnwrap(TEIRenderer.pages(in: ambiguous).first)
      XCTAssertEqual(TEIFacsimile.surface(of: ambPage, in: ambiguous), "")
      let ambReplaced = TEIFacsimile.replacingSurfaces([(service: "1r", surfaceXML: "")], in: ambiguous)
      XCTAssertEqual(ambReplaced, ambiguous)
    }

    // MARK: - Final-page xml:space="preserve" & XML 4-byte whitespace

    func testFinalPagePreservesTrailingSpacesAndNBSP() throws {
      let xml = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body xml:space="preserve"><pb facs="\#(Self.serviceA)"/>x  </body></text></TEI>"#
      let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
      XCTAssertTrue(page.trailingSpacePreserved)
      XCTAssertEqual(page.effectiveMarkup, "x  ")
      XCTAssertEqual(page.lines.first?.text, "x  ")

      let nbspXML = "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><text><body><pb facs=\"\(Self.serviceA)\"/>\u{00A0}x\u{00A0}</body></text></TEI>"
      let nbspPage = try XCTUnwrap(TEIRenderer.pages(in: nbspXML).first)
      XCTAssertEqual(nbspPage.markup, "\u{00A0}x\u{00A0}")
    }

    // MARK: - Local #id facs on <pb> resolved in standalone page documents

    func testStandalonePageDocumentResolvesLocalPageBreakSurfaceReference() {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface xml:id="B49r" n="49r" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\(Self.serviceA)"/>
            </surface>
          </facsimile>
          <text><body><pb n="49r" facs="#B49r"/><p>Folio text</p></body></text>
        </TEI>
        """
      let docs = TEIRenderer.pageDocuments(in: xml)
      XCTAssertEqual(docs.count, 1)
      XCTAssertTrue(docs[0].xml.contains(#"xml:id="B49r""#))
    }

    // MARK: - Implicit fills restricted to ownZoneIDs

    func testPageBlockExcludesImplicitFillsFromOtherPages() {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1" ulx="0" uly="0" lrx="500" lry="500">
              <graphic url="\(Self.serviceA)"/>
              <zone xml:id="fill-b" type="fill" ulx="10" uly="10" lrx="50" lry="50"/>
              <zone xml:id="fill-a" type="fill" ulx="60" uly="10" lrx="100" lry="50"/>
            </surface>
            <surface n="2" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\(Self.serviceB)"/>
            </surface>
          </facsimile>
          <text><body>
            <pb n="1" facs="\(Self.serviceA)"/><p>One</p>
            <pb n="2" facs="\(Self.serviceB)"/><p>Two</p>
          </body></text>
        </TEI>
        """
      let pages = TEIRenderer.pages(in: xml)
      let block1 = TEIFacsimile.block(for: pages[0])
      let block2 = TEIFacsimile.block(for: pages[1])
      XCTAssertTrue(block1.contains("fill-a") && block1.contains("fill-b"))
      // Deterministic UTF-8 byte ordering: fill-a before fill-b.
      XCTAssertLessThan(block1.range(of: "fill-a")!.lowerBound, block1.range(of: "fill-b")!.lowerBound)
      XCTAssertFalse(block2.contains("fill-a"))
      XCTAssertFalse(block2.contains("fill-b"))
    }

    // MARK: - Word zone with both ulx/lry and points emitted once

    func testRectangularWordZoneIsNeverEmittedTwice() throws {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\(Self.serviceA)" width="1000px" height="1000px"/>
              <zone xml:id="tb" type="textblock" points="0,0 1000,0 1000,1000 0,1000" style="font-size:20px"/>
              <zone xml:id="w" type="word" ulx="10" uly="20" lrx="50" lry="40" points="10,20 50,20 50,40 10,40"/>
            </surface>
          </facsimile>
          <text><body><pb n="1" facs="\(Self.serviceA)"/><p><w facs="#w">Word</w></p></body></text>
        </TEI>
        """
      let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
      let pageBlock = TEIFacsimile.block(for: page)
      XCTAssertEqual(pageBlock.components(separatedBy: #"xml:id="w""#).count - 1, 1)
      let laid = try XCTUnwrap(
        TEIFacsimile.laying(page: xml, fragment: ##"<p><w facs="#w">Word</w></p>"##, over: page, position: 1, in: xml))
      XCTAssertEqual(laid.components(separatedBy: #"xml:id="p1-w""#).count - 1, 1)
    }

    // MARK: - formattingPages fast path and repeated-service occurrence matching

    func testFormattingPagesKeepsRepeatedServiceUnchangedPagesUntouched() {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><fileDesc><titleStmt><title>A</title></titleStmt></fileDesc></teiHeader>
          <text><body>
            <pb n="1" facs="\(Self.serviceA)"/><p>First</p>
            <pb n="2" facs="\(Self.serviceA)"/><p>   Second   <span>x</span>   </p>
          </body></text>
        </TEI>
        """
      XCTAssertEqual(TEIRenderer.formattingPages(in: xml, since: xml), xml)
      let headerChanged = xml.replacingOccurrences(of: "<title>A</title>", with: "<title>B</title>")
      let result = TEIRenderer.formattingPages(in: headerChanged, since: xml)
      XCTAssertEqual(result, headerChanged)
    }

    // MARK: - Int.min position guard in TEIFacsimile.laying

    func testLayingRejectsExtremeNonPositivePositionsWithoutTrapping() {
      let xml = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><pb n="1" facs="\#(Self.serviceA)"/></body></text></TEI>"#
      let page = TEIRenderer.pages(in: xml)[0]
      let out = TEIFacsimile.laying(
        [
          TEIFacsimile.Laying(page: xml, fragment: "<p>a</p>", over: page, position: Int.min),
          TEIFacsimile.Laying(page: xml, fragment: "<p>b</p>", over: page, position: 0),
        ],
        in: xml)
      XCTAssertTrue(out.laid.isEmpty)
      XCTAssertEqual(out.document, xml)
    }

    func testSearchSpaceUTF8LengthRejectsNegativeIndex() {
      XCTAssertEqual(TEISearchNormalization.searchSpaceUTF8Length(in: [0x20], at: -1), 0)
    }

    // MARK: - outerTextPageSpans across front, body, and back matter

    func testOuterTextPageSpansCoversFrontBodyAndBackMatchingPages() {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <text xml:lang="fr">
            <front><pb n="1r" facs="\(Self.serviceA)"/><p>Front</p></front>
            <body xml:space="preserve"><pb n="2r" facs="\(Self.serviceB)"/><p>Body</p></body>
            <back><pb n="3r" facs="\(Self.serviceC)"/><p>Back</p></back>
          </text>
        </TEI>
        """
      let spans = TEIRenderer.outerTextPageSpans(in: xml)
      let pages = TEIRenderer.pages(in: xml)
      XCTAssertEqual(spans.count, 3)
      XCTAssertEqual(spans.count, pages.count)
      XCTAssertEqual(spans.map(\.division), ["front", "body", "back"])
      XCTAssertEqual(spans.map(\.index), [0, 1, 2])
      XCTAssertEqual(spans.map(\.inheritedSpacePreserve), [false, true, false])
      XCTAssertEqual(spans.map(\.inheritedLang), ["fr", "fr", "fr"])
    }

    // MARK: - Linear scaling of replacingSurfaces across many single-surface facsimile blocks

    func testReplacingSurfacesHandlesManySingleSurfaceFacsimileBlocks() {
      let count = 600
      var xml = #"<TEI xmlns="http://www.tei-c.org/ns/1.0">"#
      var edits: [(service: String, surfaceXML: String)] = []
      edits.reserveCapacity(count)
      for i in 0..<count {
        let svc = "https://example.org/iiif/p\(i)"
        xml += #"<facsimile><surface n="\#(i)" ulx="0" uly="0" lrx="100" lry="100"><graphic url="\#(svc)"/></surface></facsimile>"#
        edits.append((service: svc, surfaceXML: ""))
      }
      xml += "<text><body></body></text></TEI>"
      let cleaned = TEIFacsimile.replacingSurfaces(edits, in: xml)
      XCTAssertEqual(cleaned, #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body></body></text></TEI>"#)
    }

    func testCommentedPairedEmptyPageBreaksRemainAtomicAcrossScanners() throws {
      let xml = """
        <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0"><t:text><t:body>\
        <t:pb n="1r" facs="\(Self.serviceA)"><!--scan--> <!--note--></t:pb><t:p>alpha</t:p>\
        <t:pb n="1v" facs="\(Self.serviceB)"><!--second--></t:pb><t:p>beta</t:p>\
        </t:body></t:text></t:TEI>
        """
      let spans = TEIRenderer.outerTextPageSpans(in: xml)
      XCTAssertEqual(spans.count, 2)
      let bytes = Array(xml.utf8)
      XCTAssertEqual(
        String(decoding: bytes[spans[0].markerRange], as: UTF8.self),
        #"<t:pb n="1r" facs="\#(Self.serviceA)"><!--scan--> <!--note--></t:pb>"#)
      XCTAssertEqual(
        String(decoding: bytes[spans[1].markerRange], as: UTF8.self),
        #"<t:pb n="1v" facs="\#(Self.serviceB)"><!--second--></t:pb>"#)

      let index = TEIRenderer.buildPageRangeIndex(in: xml)
      XCTAssertEqual(index.ranges.count, 2)
      XCTAssertEqual(String(xml[index.ranges[0].range]), "<t:p>alpha</t:p>")
      XCTAssertEqual(String(xml[index.ranges[1].range]), "<t:p>beta</t:p>")

      let pageDoc = try XCTUnwrap(TEIRenderer.pageDocument(at: 0, in: xml, index: index))
      XCTAssertEqual(TEIParallel.validateWellFormedXML(pageDoc), [], pageDoc)
      let replaced = try XCTUnwrap(TEIRenderer.replacingPage(0, with: "<t:p>gamma</t:p>", in: xml))
      XCTAssertEqual(TEIParallel.validateWellFormedXML(replaced), [], replaced)
      XCTAssertFalse(replaced.contains("alpha"))
      XCTAssertTrue(replaced.contains("<t:p>gamma</t:p>"))

      let sideInput = #"<pb n="2r"><!--c1--> <!--c2--></pb><p>body</p>"#
      let split = TEIRenderer.openingSideBreak(of: sideInput)
      XCTAssertEqual(split.tag, #"<pb n="2r"><!--c1--> <!--c2--></pb>"#)
      XCTAssertEqual(split.rest, "<p>body</p>")

      let simpleDoc = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
        <pb n="1r" facs="\(Self.serviceA)"><!--open--></pb><p>old</p>\
        </body></text></TEI>
        """
      let laid = try XCTUnwrap(TEIRenderer.layingPage(0, with: sideInput, in: simpleDoc))
      XCTAssertEqual(TEIParallel.validateWellFormedXML(laid), [], laid)
      XCTAssertEqual(TEIRenderer.pages(in: laid).first?.lines.map(\.text), ["body"])
    }

    func testSelectiveFacsimileMaterializesSurfaceGrpNamespaceBindings() throws {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surfaceGrp xmlns:t="http://www.tei-c.org/ns/1.0" xmlns:x="urn:extra" xmlns="urn:local-surface">
              <t:surface xml:id="s1" ulx="0" uly="0" lrx="1000" lry="1000">
                <t:graphic url="\(Self.serviceA)/full/max/0/default.jpg"/>
                <t:zone xml:id="z1" ulx="10" uly="20" lrx="300" lry="400" x:tag="kept"/>
                <custom>meta</custom>
              </t:surface>
            </surfaceGrp>
          </facsimile>
          <text><body>
            <pb n="1r" facs="\(Self.serviceA)/full/max/0/default.jpg"/>
            <p><w facs="#z1">word</w></p>
          </body></text>
        </TEI>
        """
      let index = TEIRenderer.buildPageRangeIndex(in: xml)
      let pageDoc = try XCTUnwrap(TEIRenderer.pageDocument(at: 0, in: xml, index: index))
      XCTAssertEqual(TEIParallel.validateWellFormedXML(pageDoc), [], pageDoc)
      XCTAssertTrue(pageDoc.contains(#"xmlns:t="http://www.tei-c.org/ns/1.0""#), pageDoc)
      XCTAssertTrue(pageDoc.contains(#"xmlns:x="urn:extra""#), pageDoc)
      XCTAssertTrue(pageDoc.contains(#"xmlns="urn:local-surface""#), pageDoc)
      let zones = TEIFacsimile.zones(in: TEIFacsimile.blocks(in: pageDoc))
      XCTAssertNotNil(zones["z1"])

      let excerpt = try XCTUnwrap(TEIRenderer.excerpt(of: xml, around: Self.serviceA))
      XCTAssertEqual(TEIParallel.validateWellFormedXML(excerpt), [], excerpt)
      XCTAssertNotNil(TEIFacsimile.zones(in: TEIFacsimile.blocks(in: excerpt))["z1"])
    }

    // MARK: - Points-only word zones on uncalibrated surfaces without textblock

    func testPointsOnlyWordZonesWithoutTextBlockParseNormalizeAndRoundTrip() throws {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1r" ulx="100" uly="200" lrx="1100" lry="1200">
              <graphic url="\(Self.serviceA)" width="1000px" height="1000px"/>
              <zone xml:id="w1" type="word" points="200,304 400,300 402,350 202,354"/>
              <zone xml:id="w2" type="word" points="420,300 600,296 602,346 422,350"/>
              <zone xml:id="bad-short" type="word" points="200,300 400,300"/>
              <zone xml:id="bad-flat" type="word" points="200,300 300,300 400,300 250,300"/>
              <zone xml:id="bad-oob" type="word" points="9000,9000 9100,9000 9100,9100 9000,9100"/>
            </surface>
          </facsimile>
          <text><body>
            <pb n="1r" facs="\(Self.serviceA)"/>
            <p><w facs="#w1">Hello</w> <w facs="#w2">world</w></p>
          </body></text>
        </TEI>
        """
      let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
      XCTAssertNil(page.textBlock)
      let w1 = try XCTUnwrap(page.zones["w1"])
      let w2 = try XCTUnwrap(page.zones["w2"])
      XCTAssertNil(page.zones["bad-short"])
      XCTAssertNil(page.zones["bad-flat"])
      XCTAssertNil(page.zones["bad-oob"])

      // Clamped AABB and exact skewed 4-corner polygon both normalize against surface bounds (100,200)-(1100,1200).
      XCTAssertEqual(w1.ulx, 200, accuracy: 1e-9)
      XCTAssertEqual(w1.uly, 300, accuracy: 1e-9)
      XCTAssertEqual(w1.lrx, 402, accuracy: 1e-9)
      XCTAssertEqual(w1.lry, 354, accuracy: 1e-9)
      let poly1 = try XCTUnwrap(w1.normalizedPolygon)
      let expectedPoly1 = [0.1, 0.104, 0.3, 0.1, 0.302, 0.15, 0.102, 0.154]
      XCTAssertEqual(poly1.count, expectedPoly1.count)
      for (actual, expected) in zip(poly1, expectedPoly1) {
        XCTAssertEqual(actual, expected, accuracy: 1e-9)
      }
      XCTAssertEqual(w2.ulx, 420, accuracy: 1e-9)

      // Word zones resolve cleanly for highlighting even without a textblock.
      let wordZones = TEIFacsimile.wordZones(of: page)
      XCTAssertEqual(wordZones.map(\.id), ["w1", "w2"])
      XCTAssertEqual(wordZones[0].fractions.count, expectedPoly1.count)
      for (actual, expected) in zip(wordZones[0].fractions, expectedPoly1) {
        XCTAssertEqual(actual, expected, accuracy: 1e-9)
      }
      XCTAssertEqual(wordZones[0].block, wordZones[1].block)
      XCTAssertEqual(wordZones[0].line, wordZones[1].line)

      // Round-trip via TEIFacsimile.block(for:) preserves `@points` and snapshot detects vertex edits.
      let blockXML = TEIFacsimile.block(for: page)
      XCTAssertTrue(blockXML.contains(#"xml:id="w1" type="word" points="200,304 400,300 402,350 202,354""#), blockXML)
      let tweakedXML = xml.replacingOccurrences(
        of: "200,304 400,300 402,350 202,354",
        with: "200,305 400,300 402,350 202,354")
      let tweakedPage = try XCTUnwrap(TEIRenderer.pages(in: tweakedXML).first)
      XCTAssertNotEqual(TEIPageSnapshot.token(of: page), TEIPageSnapshot.token(of: tweakedPage))
    }
  }
#endif
