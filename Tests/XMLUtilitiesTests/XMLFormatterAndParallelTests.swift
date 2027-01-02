import Foundation
import XCTest

@testable import XMLUtilities

/// Unit tests for XML formatting, XML 1.0 escaping, and TEI parallel assembly:
/// - Bottom-up cached `PrettyNode` metrics eliminate exponential `2^depth` edge recursion.
/// - XML 1.0 §2.11 / §3.3.3 literal attribute whitespace normalization preserves numeric refs.
/// - XML 1.0 Fifth Edition `Char` production enforced in decoding and strict escaping.
/// - UTF-8 byte-based CDATA and tag-delimiter handling preserves combining marks after `[`.
/// - Preserved trailing whitespace inside self-closing `<pb ... />` round-trips skeleton checks.
/// - `<front>`, `<body>`, and `<back>` page correspondence via `TEIRenderer.outerTextPageSpans(in:)`.
/// - Opaque elements (e.g. `<figure>`) stay untranslatable across page breaks until closed.
/// - Inherited `xml:space="preserve"` unwinds cleanly at `</div>` and honors inner `xml:space="default"`.
/// - Dictionary profile respects `xml:lang`, propagates English `<note>`/`<etym>` into `<p>`, keeps `<title>` opaque.
/// - `A&#13;B` under `xml:space="preserve"` preserves `&#13;` through `escapeXMLTextStrict`.
/// - Partial assembly sorts out-of-order pages and rejects out-of-bounds or duplicate indices.
final class XMLFormatterAndParallelTests: XCTestCase {
  private let resp = TEIParallel.Responsibility(
    language: "en", languageName: "English", translator: "gnorium madrigal m1",
    model: "deepseek/test", source: "proposal p1")

  // MARK: - Linear-Time Nested Inline Formatting

  func testF42ThirtyNestedInlineElementsFormatInLinearTime() {
    let depth = 30
    let markup =
      "<div>"
      + String(repeating: "<hi>", count: depth)
      + "x"
      + String(repeating: "</hi>", count: depth)
      + "</div>"
    let expected =
      "<div>\n  "
      + String(repeating: "<hi>", count: depth)
      + "x"
      + String(repeating: "</hi>", count: depth)
      + "\n</div>"
    XCTAssertEqual(XMLFormatter.formatted(markup), expected)
    XCTAssertEqual(XMLFormatter.prettified(markup), expected)
  }

  // MARK: - XML 1.0 Attribute Whitespace Normalization

  func testF43AttributeNormalizationCollapsesLiteralWhitespaceAndPreservesNumericRefs() {
    let tag = "<p a=\"x\ty\nz\r\nw\rv\" b=\"x&#9;y&#10;z&#13;w\" c=\"\r\n&#9;\">"
    XCTAssertEqual(XMLFormatter.attribute("a", in: tag), "x y z w v")
    XCTAssertEqual(XMLFormatter.attribute("b", in: tag), "x\ty\nz\rw")
    XCTAssertEqual(XMLFormatter.attribute("c", in: tag), " \t")
    let attrs = TEIMarkup.attributes(in: tag)
    XCTAssertEqual(attrs["a"], "x y z w v")
    XCTAssertEqual(attrs["b"], "x\ty\nz\rw")
    // Source value byte ranges remain untouched.
    let ranges = TEIMarkup.attributeValueRanges(named: "a", in: tag)
    XCTAssertEqual(ranges.count, 1)
    XCTAssertEqual(String(tag[ranges[0]]), "x\ty\nz\r\nw\rv")
  }

  // MARK: - XML 1.0 Char Production & Strict Escaping

  func testF44XML10CharValidationRejectsIllegalScalarsInDecodingAndStrictEscaping() throws {
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x00)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x01)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x08)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x09)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x0A)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x0B)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x0C)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x0D)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x1F)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x20)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0xD7FF)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0xE000)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0xFFFD)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0xFFFE)!))
    XCTAssertFalse(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0xFFFF)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x10000)!))
    XCTAssertTrue(XMLFormatter.isValidXML10Scalar(Unicode.Scalar(0x10FFFF)!))

    // Illegal numeric character references must not decode into invalid XML 1.0 scalars.
    XCTAssertFalse(XMLFormatter.decodingEntities("&#0;").unicodeScalars.contains(Unicode.Scalar(0x00)!))
    XCTAssertFalse(XMLFormatter.decodingEntities("&#x1;").unicodeScalars.contains(Unicode.Scalar(0x01)!))
    XCTAssertFalse(XMLFormatter.decodingEntities("&#xFFFE;").unicodeScalars.contains(Unicode.Scalar(0xFFFE)!))
    XCTAssertEqual(XMLFormatter.decodingEntities("&#0;"), "&#0;")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#x0B;"), "&#x0B;")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#xD;"), "\r")

    // Strict text escaping encodes CR as &#13; and preserves LF/TAB.
    XCTAssertEqual(try XMLFormatter.escapeXMLTextStrict("a\tb\nc\rd&<>"), "a\tb\nc&#13;d&amp;&lt;&gt;")
    XCTAssertThrowsError(try XMLFormatter.escapeXMLTextStrict("a\u{0001}b")) { error in
      XCTAssertEqual(
        error as? XMLFormatter.XMLCharacterError,
        XMLFormatter.XMLCharacterError(scalarValue: 0x01, byteOffset: 1))
    }
    XCTAssertThrowsError(try XMLFormatter.escapeXMLTextStrict("\u{00E9}\u{0000}")) { error in
      XCTAssertEqual(
        error as? XMLFormatter.XMLCharacterError,
        XMLFormatter.XMLCharacterError(scalarValue: 0x00, byteOffset: 2))
    }

    // Strict attribute escaping encodes TAB/LF/CR and rejects illegal scalars.
    XCTAssertEqual(
      try XMLFormatter.escapeXMLAttributeStrict("a\tb\nc\rd&<>\"'"),
      "a&#9;b&#10;c&#13;d&amp;&lt;&gt;&quot;&apos;")
    XCTAssertThrowsError(try XMLFormatter.escapeXMLAttributeStrict("ok\u{000B}")) { error in
      XCTAssertEqual(
        error as? XMLFormatter.XMLCharacterError,
        XMLFormatter.XMLCharacterError(scalarValue: 0x0B, byteOffset: 2))
    }
  }

  // MARK: - UTF-8 Byte-Based CDATA Handling

  func testF45CDATAWithLeadingCombiningMarkPreservesBytes() throws {
    let source =
      "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><text><body>"
      + "<pb facs=\"https://example.org/iiif/p1\"/>"
      + "<p><![CDATA[\u{0301}x]]></p>"
      + "</body></text></TEI>"
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, 1)
    XCTAssertEqual(parallel.pages[0].segments.count, 1)
    XCTAssertEqual(
      Array(parallel.pages[0].segments[0].text.utf8),
      Array("\u{0301}x".utf8))
    let p0 = try parallel.translatedPage(0, texts: ["s1": "\u{0301}x"])
    let doc = parallel.document(pages: [p0], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [])
  }

  // MARK: - Self-Closing Marker Whitespace Preservation

  func testF61SelfClosingMarkerTrailingWhitespacePreservedInCloneAndSkeleton() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/A" />\
      <p>Hello<lb /></p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    let page = try parallel.translatedPage(0, texts: ["s1": "Bonjour⟦1⟧"])
    XCTAssertTrue(page.contains(##"<pb facs="https://example.org/iiif/A" corresp="#A.e1" />"##), page)
    XCTAssertTrue(page.contains(##"<lb corresp="#A.e3" />"##), page)
    let doc = parallel.document(pages: [page], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [], doc)
    XCTAssertEqual(TEIParallel.skeleton(of: doc), TEIParallel.skeleton(of: source))
  }

  // MARK: - Front, Body, and Back Page Correspondence

  func testF62FrontBodyAndBackPagesStayAlignedWithTEIRenderer() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text>\
      <front><pb n="1r" facs="https://example.org/iiif/p1"/><p>Front</p></front>\
      <body><pb n="2r" facs="https://example.org/iiif/p2"/><p>Body</p></body>\
      <back><pb n="3r" facs="https://example.org/iiif/p3"/><p>Back</p></back>\
      </text></TEI>
      """
    let spans = TEIRenderer.outerTextPageSpans(in: source)
    XCTAssertEqual(spans.map(\.division), ["front", "body", "back"])
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, TEIRenderer.pages(in: source).count)
    XCTAssertEqual(parallel.pages.count, 3)

    let p0 = try parallel.translatedPage(0, texts: ["s1": "Avant"])
    let p1 = try parallel.translatedPage(1, texts: ["s1": "Corps"])
    let p2 = try parallel.translatedPage(2, texts: ["s1": "Arrière"])
    let doc = parallel.document(pages: [p0, p1, p2], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [], doc)
    XCTAssertEqual(TEIRenderer.pages(in: doc).count, 3)
  }

  // MARK: - Cross-Page Opaque Elements

  func testF63OpaqueFigureSuppressesFigDescAcrossPageBreak() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1"/>\
      <figure><head>Plate 1</head>\
      <pb n="2" facs="https://example.org/iiif/p2"/>\
      <figDesc>A map of London</figDesc></figure>\
      <p>After figure.</p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, 2)
    XCTAssertTrue(parallel.pages[0].segments.isEmpty)
    XCTAssertEqual(parallel.pages[1].segments.map(\.element), ["p"])
    XCTAssertEqual(parallel.pages[1].segments.map(\.text), ["After figure."])

    let p0 = try parallel.translatedPage(0, texts: [:])
    let p1 = try parallel.translatedPage(1, texts: ["s1": "Après la figure."])
    let doc = parallel.document(pages: [p0, p1], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [], doc)
    XCTAssertTrue(doc.contains("A map of London"), doc)
  }

  // MARK: - Inherited xml:space Unwinding & Override

  func testF64InheritedXMLSpaceUnwindsAtCloseAndHonorsDefaultOverride() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1"/>\
      <div xml:space="preserve"><p>A  B</p>\
      <pb n="2" facs="https://example.org/iiif/p2"/>\
      <p>C  D</p></div>\
      <p>E  F</p>\
      <p xml:space="preserve">G  <hi xml:space="default">H  I</hi>  J</p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages[0].segments.map(\.text), ["A  B"])
    XCTAssertEqual(parallel.pages[1].segments.map(\.text), ["C  D", "E F", "G  ⟦1⟧H I⟦2⟧  J"])
  }

  // MARK: - Dictionary Eligibility, Language & Opaque Title

  func testF65DictionaryProfileFiltersLanguagePropagatesNestedParagraphsAndKeepsTitleOpaque() throws {
    let entry = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><entry xml:id="e1">\
      <def>A clear definition.</def>\
      <note xml:lang="de"><p>Deutsche Notiz.</p></note>\
      <note xml:lang="en"><p>See <title>OED</title> for usage.</p><p xml:lang="fr">Note française.</p></note>\
      <etym xml:lang="de">Deutscher Ursprung.</etym>\
      <etym xml:lang="en"><p>From <mentioned>hūs</mentioned>.</p></etym>\
      </entry></body></text></TEI>
      """
    let parallel = TEIParallel(source: entry, profile: .dictionary)
    let segments = parallel.pages[0].segments
    XCTAssertEqual(segments.map(\.element), ["def", "p", "p"])
    XCTAssertEqual(segments.map(\.text), ["A clear definition.", "See ⟦1⟧ for usage.", "From ⟦1⟧."])
    XCTAssertEqual(segments.map(\.placeholders), [0, 1, 1])

    let translated = try parallel.translatedPage(
      0,
      texts: [
        "s1": "Eine klare Definition.",
        "s2": "Siehe ⟦1⟧ zum Gebrauch.",
        "s3": "Aus ⟦1⟧.",
      ])
    let doc = parallel.document(pages: [translated], title: "e1", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: entry), [], doc)
    XCTAssertTrue(doc.contains("Deutsche Notiz."), doc)
    XCTAssertTrue(doc.contains("Note française."), doc)
    XCTAssertTrue(doc.contains("Deutscher Ursprung."), doc)
    XCTAssertTrue(doc.contains(">OED</title>"), doc)
  }

  // MARK: - Carriage Return Reference Preservation

  func testF66IdentityTranslationPreservesCarriageReturnReferenceUnderPreserveSpace() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1"/>\
      <p xml:space="preserve">A&#13;B</p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages[0].segments[0].text, "A\rB")
    let page = try parallel.translatedPage(0, texts: ["s1": "A\rB"])
    XCTAssertTrue(page.contains("A&#13;B"), page)
    XCTAssertFalse(page.contains("A\rB"), page)
    XCTAssertThrowsError(try parallel.translatedPage(0, texts: ["s1": "A\u{0001}B"])) { error in
      XCTAssertTrue(error is XMLFormatter.XMLCharacterError)
    }
  }

  // MARK: - Ordered & Validated Partial Document Assembly

  func testF67PartialAssemblySortsOutOfOrderAndRejectsDuplicatesAndOutOfBounds() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><div xml:id="root">\
      <pb n="1" facs="https://example.org/iiif/A"/><p>First</p>\
      <pb n="2" facs="https://example.org/iiif/B"/><p>Second</p>\
      </div></body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    let p0 = try parallel.translatedPage(0, texts: ["s1": "One"])
    let p1 = try parallel.translatedPage(1, texts: ["s1": "Two"])

    // Out-of-order input emits prelude + page 0 + page 1 in ascending source order.
    let reordered = parallel.assembleDocument(
      includedPages: [(index: 1, content: p1), (index: 0, content: p0)],
      title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: reordered, of: source), [], reordered)

    let validated = try parallel.assembleDocument(
      validatingIncludedPages: [(index: 1, content: p1), (index: 0, content: p0)],
      title: "T", responsibility: resp)
    XCTAssertEqual(validated, reordered)

    // Duplicates and out-of-bounds indices are rejected by the throwing validator.
    XCTAssertThrowsError(
      try parallel.assembleDocument(
        validatingIncludedPages: [(index: 0, content: p0), (index: 0, content: p0)],
        title: "T", responsibility: resp))
    XCTAssertThrowsError(
      try parallel.assembleDocument(
        validatingIncludedPages: [(index: 2, content: p0)],
        title: "T", responsibility: resp))
  }

  // MARK: - Inherited Whitespace & Default Namespace Context Across Assembly

  func testTranslationAssemblyPreservesInheritedBodyAndTextXMLSpace() throws {
    let bodyPreserved = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body xml:space="preserve">\
      <pb n="1" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p>A  B</p>\
      <pb n="2" facs="https://example.org/iiif/p2/full/1300,/0/default.jpg"/>\
      <p>C  D</p>\
      </body></text></TEI>
      """
    let bp = TEIParallel(source: bodyPreserved)
    XCTAssertEqual(bp.pages.map { $0.segments.map(\.text) }, [["A  B"], ["C  D"]])
    let bp0 = try bp.translatedPage(0, texts: ["s1": "A  B"])
    let bp1 = try bp.translatedPage(1, texts: ["s1": "C  D"])

    let fullBody = bp.document(pages: [bp0, bp1], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: fullBody, of: bodyPreserved), [], fullBody)
    XCTAssertEqual(TEIRenderer.pages(in: fullBody).map { $0.lines.map(\.text) }, [["A  B"], ["C  D"]])
    XCTAssertEqual(TEIParallel(source: fullBody).pages.map { $0.segments.map(\.text) }, [["A  B"], ["C  D"]])

    let partialBody = bp.assembleDocument(includedPages: [(index: 1, content: bp1)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(partialBody), [], partialBody)
    XCTAssertEqual(TEIRenderer.pages(in: partialBody).map { $0.lines.map(\.text) }, [["C  D"]])

    // Preserved whitespace inherited from `<text>` propagates to `<front>` while `<body xml:space="default">` overrides it.
    let textPreserved = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text xml:space="preserve">\
      <front><pb n="1" facs="https://example.org/iiif/f1/full/1300,/0/default.jpg"/><p>Front  A</p></front>\
      <body xml:space="default"><pb n="2" facs="https://example.org/iiif/b1/full/1300,/0/default.jpg"/><p>Body  B</p></body>\
      </text></TEI>
      """
    let tp = TEIParallel(source: textPreserved)
    XCTAssertEqual(tp.pages.map { $0.segments.map(\.text) }, [["Front  A"], ["Body B"]])
    let tp0 = try tp.translatedPage(0, texts: ["s1": "Front  A"])
    let tp1 = try tp.translatedPage(1, texts: ["s1": "Body B"])

    let fullText = tp.document(pages: [tp0, tp1], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: fullText, of: textPreserved), [], fullText)
    XCTAssertEqual(TEIRenderer.pages(in: fullText).map { $0.lines.map(\.text) }, [["Front  A"], ["Body B"]])

    let partialFront = tp.assembleDocument(includedPages: [(index: 0, content: tp0)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(partialFront), [], partialFront)
    XCTAssertEqual(TEIRenderer.pages(in: partialFront).map { $0.lines.map(\.text) }, [["Front  A"]])
  }

  func testTranslationAssemblyPreservesForeignDefaultNamespaceUnderPrefixedTEI() throws {
    let source = """
      <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0" xmlns="urn:other">\
      <t:text><t:body xml:space="preserve">\
      <t:pb n="1" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <t:p>A  B <lb>not-tei-lb</lb></t:p>\
      <t:pb n="2" facs="https://example.org/iiif/p2/full/1300,/0/default.jpg"/>\
      <t:p>C  D <figure>not-tei-figure</figure></t:p>\
      </t:body></t:text></t:TEI>
      """
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, 2)
    let p0 = try parallel.translatedPage(0, texts: ["s1": parallel.pages[0].segments[0].text])
    let p1 = try parallel.translatedPage(1, texts: ["s1": parallel.pages[1].segments[0].text])

    func firstElement(named name: String, in element: TEIMarkup.Element) -> TEIMarkup.Element? {
      if element.name == name { return element }
      for child in element.elements {
        if let found = firstElement(named: name, in: child) { return found }
      }
      return nil
    }

    let full = parallel.document(pages: [p0, p1], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(full), [], full)
    XCTAssertEqual(TEIParallel.check(translation: full, of: source), [], full)
    XCTAssertTrue(full.contains(#"<t:body xmlns="urn:other" xml:space="preserve">"#), full)
    let parsedFull = TEIMarkup.document(full)
    let foreignLB = try XCTUnwrap(firstElement(named: "lb", in: parsedFull))
    XCTAssertEqual(foreignLB.namespaceURI, "urn:other")
    XCTAssertFalse(foreignLB.isTEI)
    let foreignFigure = try XCTUnwrap(firstElement(named: "figure", in: parsedFull))
    XCTAssertEqual(foreignFigure.namespaceURI, "urn:other")
    XCTAssertFalse(foreignFigure.isTEI)
    XCTAssertEqual(
      TEIRenderer.pages(in: full).map { $0.lines.map(\.text) },
      [["A  B not-tei-lb"], ["C  D not-tei-figure"]])

    let partial = parallel.assembleDocument(includedPages: [(index: 1, content: p1)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(partial), [], partial)
    let parsedPartial = TEIMarkup.document(partial)
    let partialFigure = try XCTUnwrap(firstElement(named: "figure", in: parsedPartial))
    XCTAssertEqual(partialFigure.namespaceURI, "urn:other")
    XCTAssertFalse(partialFigure.isTEI)

    // Outer `<t:text>` assembly with `<t:front>` + `<t:body>` and foreign default namespace.
    let multiDivision = """
      <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0" xmlns="urn:other"><t:text>\
      <t:front><t:pb n="1" facs="https://example.org/iiif/f1/full/1300,/0/default.jpg"/><t:p>Front <note>x</note></t:p></t:front>\
      <t:body><t:pb n="2" facs="https://example.org/iiif/b1/full/1300,/0/default.jpg"/><t:p>Body <note>y</note></t:p></t:body>\
      </t:text></t:TEI>
      """
    let mdParallel = TEIParallel(source: multiDivision)
    let md0 = try mdParallel.translatedPage(0, texts: ["s1": mdParallel.pages[0].segments[0].text])
    let md1 = try mdParallel.translatedPage(1, texts: ["s1": mdParallel.pages[1].segments[0].text])
    let mdFull = mdParallel.document(pages: [md0, md1], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(mdFull), [], mdFull)
    XCTAssertEqual(TEIParallel.check(translation: mdFull, of: multiDivision), [], mdFull)
    let mdPartial = mdParallel.assembleDocument(
      includedPages: [(index: 1, content: md1)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(mdPartial), [], mdPartial)
    let parsedMDPartial = TEIMarkup.document(mdPartial)
    let partialNote = try XCTUnwrap(firstElement(named: "note", in: parsedMDPartial))
    XCTAssertEqual(partialNote.namespaceURI, "urn:other")
    XCTAssertFalse(partialNote.isTEI)
  }

  // MARK: - XML 1.0 Line-Ending Normalization Across Literal CR, CRLF, CDATA, and &#13;

  func testIdentityTranslationNormalizesLiteralLineEndingsAndPreservesNumericCR() throws {
    let source =
      "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><text><body>"
      + "<pb n=\"1\" facs=\"https://example.org/iiif/p1/full/1300,/0/default.jpg\"/>"
      + "<p xml:space=\"preserve\">Alpha\r\nBeta\rGamma<![CDATA[\r\nDelta\rEpsilon]]>Zeta&#13;Eta</p>"
      + "</body></text></TEI>"
    let parallel = TEIParallel(source: source)
    let segment = try XCTUnwrap(parallel.pages.first?.segments.first)
    let expectedText = "Alpha\nBeta\nGamma\nDelta\nEpsilonZeta\rEta"
    XCTAssertEqual(Array(segment.text.unicodeScalars), Array(expectedText.unicodeScalars))

    let page = try parallel.translatedPage(0, texts: ["s1": segment.text])
    let doc = parallel.document(pages: [page], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [], doc)
    XCTAssertTrue(page.contains("Alpha\nBeta\nGamma\nDelta\nEpsilonZeta&#13;Eta"), page)

    let sourcePage = try XCTUnwrap(TEIRenderer.pages(in: source).first)
    let translatedPage = try XCTUnwrap(TEIRenderer.pages(in: doc).first)
    let sourceProjection = TEIProjection.of(markup: sourcePage.markup)
    let translatedProjection = TEIProjection.of(markup: translatedPage.markup)
    XCTAssertEqual(sourceProjection.scalars, translatedProjection.scalars)
    XCTAssertEqual(sourceProjection.units.map(\.surface), translatedProjection.units.map(\.surface))
    XCTAssertEqual(sourceProjection.units.map(\.ranges), translatedProjection.units.map(\.ranges))
  }
}
