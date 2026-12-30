import Foundation
import XCTest

@testable import XMLUtilities

/// Wave 50 `WP-50A` unit tests for `XMLUtilities`:
/// - `F06`: `ThreeWayMerge` preserves mixed-content indentation & trailing whitespace
///   under both default (`exact: true`) and decoupled-key (`exact: false`) modes.
/// - `F07`: `XMLFormatter.bytesEqual` and `XMLFormatter.equalsFormattedOrRaw`
///   distinguish canonically equivalent NFC vs NFD UTF-8 spellings.
/// - `F08`: `TEIParallel` preserves inherited `xmlns:*` bindings onto `<TEI>` and
///   enforces namespace-aware XML validation (`validateWellFormedXML`, `check`).
/// - `F09`: `TEIParallel.assembleDocument(includedPages:...)` keeps enclosing
///   ancestors balanced across omitted pages (only A, only B, middle omitted, empty).
/// - `F22`: CDATA sections are classified as literal character data in `TEIParallel`.
/// - `F23`: Interior inline spaces inserted or removed by translations are honored
///   without corrupting outer formatting whitespace or `xml:space="preserve"` blocks.
/// - `F24`: Injective `⟦` → `⟦⟦` placeholder escaping survives literal `⟦1⟧` notation.
/// - `F25`: `<mfenced>` lowers to MathML Core `<mrow>`/`<mo>` and `<menclose>`
///   preserves radical (`<msqrt>`) and enclosure notations with synchronized policy.
final class Wave50XMLMergeParallelAndMathMLTests: XCTestCase {
  private let resp = TEIParallel.Responsibility(
    language: "en", languageName: "English", translator: "gnorium serenade s1",
    model: "deepseek/test", source: "madrigal m1")

  // MARK: - F06: Byte-Exact Mixed-Content Whitespace Preservation

  func testF06ThreeWayMergePreservesSignificantMixedContentWhitespace() {
    let base = "<p xml:space=\"preserve\">A\n  B  \nC</p>"
    let ours = "<p xml:space=\"preserve\">X\n  B  \nC</p>"
    let theirs = "<p xml:space=\"preserve\">A\n  B  \nY</p>"
    let expected = "<p xml:space=\"preserve\">X\n  B  \nY</p>"

    // Default (`exact: true`) preserves leading indentation and trailing spaces verbatim.
    if case .merged(let mergedDefault) = ThreeWayMerge.merge(base: base, ours: ours, theirs: theirs) {
      XCTAssertEqual(Array(mergedDefault.utf8), Array(expected.utf8))
    } else {
      XCTFail("Expected clean default merge preserving xml:space=\"preserve\" whitespace")
    }

    // Even with `exact: false`, comparison keys are decoupled from raw output lines so
    // the anchor line `"  B  "` is NEVER reconstructed from a trimmed string.
    if case .merged(let mergedInsensitive) = ThreeWayMerge.merge(
      base: base, ours: ours, theirs: theirs, exact: false)
    {
      XCTAssertEqual(Array(mergedInsensitive.utf8), Array(expected.utf8))
    } else {
      XCTFail("Expected clean exact:false merge preserving raw anchor line bytes")
    }

    // Conflicting whitespace-only edits on the same sync line under `exact: false` conflict
    // rather than silently dropping one side's whitespace edit.
    let oursWS = "<p xml:space=\"preserve\">A\n    B  \nC</p>"
    let theirsWS = "<p xml:space=\"preserve\">A\n  B    \nC</p>"
    if case .conflict(let lines) = ThreeWayMerge.merge(base: base, ours: oursWS, theirs: theirsWS, exact: false) {
      XCTAssertEqual(lines, ["  B  "])
    } else {
      XCTFail("Expected conflict when both sides make different whitespace edits to the same sync line")
    }
  }

  // MARK: - F07: Byte-Exact Equality Helpers

  func testF07XMLFormatterByteEqualityDistinguishesNFCAndNFD() {
    let nfc = "<p>caf\u{E9}</p>"
    let nfd = "<p>cafe\u{301}</p>"
    XCTAssertEqual(nfc, nfd, "Sanity: Swift String.== canonically equates NFC and NFD")
    XCTAssertFalse(XMLFormatter.bytesEqual(nfc, nfd))
    XCTAssertFalse(XMLFormatter.equalsFormattedOrRaw(nfc, nfd))
    XCTAssertTrue(XMLFormatter.bytesEqual(nfc, nfc))
    XCTAssertTrue(XMLFormatter.equalsFormattedOrRaw("<div><p>caf\u{E9}</p></div>", "<div>\n  <p>caf\u{E9}</p>\n</div>"))
    XCTAssertFalse(XMLFormatter.equalsFormattedOrRaw("<div><p>caf\u{E9}</p></div>", "<div>\n  <p>cafe\u{301}</p>\n</div>"))
  }

  // MARK: - F08: Inherited XML Namespace Bindings & Namespace-Aware Validation

  func testF08PrefixedTEISourcePreservesInheritedNamespacesAndValidates() throws {
    let source = """
      <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0">
        <t:text><t:body>
          <t:pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>
          <t:p>Bonjour</t:p>
        </t:body></t:text>
      </t:TEI>
      """
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, 1)
    XCTAssertEqual(parallel.pages[0].segments.map(\.text), ["Bonjour"])

    let p0 = try parallel.translatedPage(0, texts: ["s1": "Hello"])
    let doc = parallel.document(pages: [p0], title: "Test", responsibility: resp)
    XCTAssertTrue(doc.contains(#"xmlns:t="http://www.tei-c.org/ns/1.0""#), doc)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(doc), [])
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [])

    let assembled = parallel.assembleDocument(
      includedPages: [(index: 0, content: p0)], title: "Test", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(assembled), [])
    XCTAssertEqual(TEIParallel.check(translation: assembled, of: source), [])

    // Removing the inherited xmlns:t binding must fail both validateWellFormedXML and check.
    let unbound = doc.replacingOccurrences(of: #" xmlns:t="http://www.tei-c.org/ns/1.0""#, with: "")
    XCTAssertFalse(TEIParallel.validateWellFormedXML(unbound).isEmpty)
    XCTAssertFalse(TEIParallel.check(translation: unbound, of: source).isEmpty)
  }

  // MARK: - F09: Ancestor-Balanced Partial Translation Assembly

  func testF09PartialTranslationBalancesEnclosingAncestorsAcrossOmittedPages() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="A" facs="https://example.org/iiif/A/full/1300,/0/default.jpg"/>\
      <div xml:id="d1"><p>First</p>\
      <pb n="B" facs="https://example.org/iiif/B/full/1300,/0/default.jpg"/>\
      <p>Second</p></div>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, 2)
    let pageA = try parallel.translatedPage(0, texts: ["s1": "One"])
    let pageB = try parallel.translatedPage(1, texts: ["s1": "Two"])

    // Only A included: opened `<div>` must be closed cleanly.
    let onlyA = parallel.assembleDocument(includedPages: [(index: 0, content: pageA)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(onlyA), [], onlyA)
    XCTAssertTrue(onlyA.contains(">One</p></div>"), onlyA)
    XCTAssertFalse(onlyA.contains("Two"), onlyA)

    // Only B included: enclosing `<div xml:id="d1">` must be reopened before B.
    let onlyB = parallel.assembleDocument(includedPages: [(index: 1, content: pageB)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(onlyB), [], onlyB)
    XCTAssertTrue(onlyB.contains(##"<div xml:id="d1" corresp="#d1"><pb n="B""##), onlyB)
    XCTAssertTrue(onlyB.contains(">Two</p></div>"), onlyB)
    XCTAssertFalse(onlyB.contains("One"), onlyB)

    // Both A and B included: full source skeleton matches 1-to-1.
    let both = parallel.assembleDocument(
      includedPages: [(index: 0, content: pageA), (index: 1, content: pageB)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: both, of: source), [], both)

    // Empty included pages produces a valid empty translation document.
    let empty = parallel.assembleDocument(includedPages: [], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(empty), [], empty)
  }

  func testF09MiddlePageOmittedBalancesDistinctAndSharedAncestorsAndPrefixedTags() throws {
    // Two distinct <div>s separated on an omitted middle page B.
    let splitDivs = """
      <t:TEI xmlns:t="http://www.tei-c.org/ns/1.0"><t:text><t:body>\
      <t:pb facs="https://example.org/iiif/A/full/1300,/0/default.jpg"/><t:div n="1"><t:p>P1</t:p>\
      <t:pb facs="https://example.org/iiif/B/full/1300,/0/default.jpg"/><t:p>P2</t:p></t:div><t:div n="2"><t:p>P3</t:p>\
      <t:pb facs="https://example.org/iiif/C/full/1300,/0/default.jpg"/><t:p>P4</t:p></t:div>\
      </t:body></t:text></t:TEI>
      """
    let pSplit = TEIParallel(source: splitDivs)
    let pA = try pSplit.translatedPage(0, texts: ["s1": "E1"])
    let pC = try pSplit.translatedPage(2, texts: ["s1": "E4"])
    let assembledSplit = pSplit.assembleDocument(
      includedPages: [(index: 0, content: pA), (index: 2, content: pC)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(assembledSplit), [], assembledSplit)
    XCTAssertTrue(assembledSplit.contains("</t:div><t:div n=\"2\""), assembledSplit)

    // One shared <div xml:id="shared"> spanning A, B, and C with B omitted stays open continuously (no duplicate xml:id).
    let sharedDiv = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/A/full/1300,/0/default.jpg"/><div xml:id="shared"><p>P1</p>\
      <pb facs="https://example.org/iiif/B/full/1300,/0/default.jpg"/><p>P2</p>\
      <pb facs="https://example.org/iiif/C/full/1300,/0/default.jpg"/><p>P3</p></div>\
      </body></text></TEI>
      """
    let pShared = TEIParallel(source: sharedDiv)
    let sA = try pShared.translatedPage(0, texts: ["s1": "One"])
    let sC = try pShared.translatedPage(2, texts: ["s1": "Three"])
    let assembledShared = pShared.assembleDocument(
      includedPages: [(index: 0, content: sA), (index: 2, content: sC)], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(assembledShared), [], assembledShared)
    let idOccurrences = assembledShared.components(separatedBy: #"xml:id="shared""#).count - 1
    XCTAssertEqual(idOccurrences, 1, "Shared ancestor xml:id must not be duplicated across omitted middle page")
  }

  // MARK: - F22: CDATA as Literal Character Data

  func testF22CDATAOnlyPageProducesTranslatableSegmentWithoutEntityDecoding() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p><![CDATA[Bonjour]]></p>\
      <p><![CDATA[<literal> &lt;]]></p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    let segments = parallel.pages[0].segments
    XCTAssertFalse(segments.isEmpty)
    XCTAssertEqual(segments.map(\.text), ["Bonjour", "<literal> &lt;"])

    let translated = try parallel.translatedPage(0, texts: ["s1": "Hello", "s2": "<literal> &lt; translated"])
    XCTAssertTrue(translated.contains(">Hello</p>"), translated)
    XCTAssertTrue(translated.contains(">&lt;literal&gt; &amp;lt; translated</p>"), translated)

    let doc = parallel.document(pages: [translated], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: doc, of: source), [], doc)
    let rendered = TEIRenderer.pages(in: doc)
    XCTAssertEqual(rendered.first?.lines.map(\.text), ["Hello", "<literal> &lt; translated"])
  }

  // MARK: - F23: Semantic Inline Whitespace Preservation

  func testF23InlineWhitespaceInsertionRemovalAndOuterFormatting() throws {
    // 1. Inserting a space where the source had adjacent inline tags.
    let adjacent = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p><hi>red</hi><hi>fox</hi></p>\
      </body></text></TEI>
      """
    let pAdj = TEIParallel(source: adjacent)
    XCTAssertEqual(pAdj.pages[0].segments.map(\.text), ["⟦1⟧red⟦2⟧⟦3⟧fox⟦4⟧"])
    let spacedOut = try pAdj.translatedPage(0, texts: ["s1": "⟦1⟧red⟦2⟧ ⟦3⟧fox⟦4⟧"])
    XCTAssertTrue(spacedOut.contains("</hi> <hi "), spacedOut)
    let spacedDoc = pAdj.document(pages: [spacedOut], title: "T", responsibility: resp)
    XCTAssertEqual(TEIRenderer.pages(in: spacedDoc).first?.lines.first?.text, "red fox")

    // 2. Deliberately removing an inline space between tags (e.g. German compound).
    let separated = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p><hi>red</hi> <hi>fox</hi></p>\
      </body></text></TEI>
      """
    let pSep = TEIParallel(source: separated)
    XCTAssertEqual(pSep.pages[0].segments.map(\.text), ["⟦1⟧red⟦2⟧ ⟦3⟧fox⟦4⟧"])
    let joinedOut = try pSep.translatedPage(0, texts: ["s1": "⟦1⟧rot⟦2⟧⟦3⟧fuchs⟦4⟧"])
    XCTAssertTrue(joinedOut.contains("</hi><hi "), joinedOut)
    let joinedDoc = pSep.document(pages: [joinedOut], title: "T", responsibility: resp)
    XCTAssertEqual(TEIRenderer.pages(in: joinedDoc).first?.lines.first?.text, "rotfuchs")

    // 3. Outer formatting whitespace on a non-preserve block is preserved when trimmed from segment text.
    let formatted = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p>\n  <hi>red</hi>\n</p>\
      </body></text></TEI>
      """
    let pFmt = TEIParallel(source: formatted)
    XCTAssertEqual(pFmt.pages[0].segments.map(\.text), ["⟦1⟧red⟦2⟧"])
    let keptOuter = try pFmt.translatedPage(0, texts: ["s1": "⟦1⟧rot⟦2⟧"])
    XCTAssertTrue(keptOuter.contains(">\n  <hi "), keptOuter)
    XCTAssertTrue(keptOuter.contains("</hi>\n</p>"), keptOuter)

    // 4. `xml:space="preserve"` preserves leading and trailing spaces verbatim.
    let preserved = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p xml:space="preserve">  <hi>A</hi><hi>B</hi>  </p>\
      </body></text></TEI>
      """
    let pPres = TEIParallel(source: preserved)
    XCTAssertEqual(pPres.pages[0].segments.map(\.text), ["  ⟦1⟧A⟦2⟧⟦3⟧B⟦4⟧  "])
    let presOut = try pPres.translatedPage(0, texts: ["s1": "  ⟦1⟧A⟦2⟧ ⟦3⟧B⟦4⟧  "])
    XCTAssertTrue(presOut.contains(">  <hi "), presOut)
    XCTAssertTrue(presOut.contains("</hi> <hi "), presOut)
    XCTAssertTrue(presOut.contains("</hi>  </p>"), presOut)
  }

  // MARK: - F24: Injective Placeholder Escaping

  func testF24LiteralEditorialPlaceholderNotationRoundTripsInjectively() throws {
    let source = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p>List ⟦1⟧</p>\
      <p>A ⟦⟦1⟧ <hi>B</hi> ⟦2⟧</p>\
      <p>Edge ⟦<hi>C</hi></p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: source)
    let segments = parallel.pages[0].segments
    XCTAssertEqual(segments.count, 3)

    // Segment 1: 0 structural placeholders, escaped literal `⟦1⟧` -> `⟦⟦1⟧`.
    XCTAssertEqual(segments[0].placeholders, 0)
    XCTAssertEqual(segments[0].text, "List ⟦⟦1⟧")
    XCTAssertEqual(TEIParallel.placeholders(in: segments[0].text), [])

    // Segment 2: 2 structural placeholders (`<hi>`, `</hi>`), literal `⟦⟦1⟧` and `⟦2⟧` escaped.
    XCTAssertEqual(segments[1].placeholders, 2)
    XCTAssertEqual(segments[1].text, "A ⟦⟦⟦⟦1⟧ ⟦1⟧B⟦2⟧ ⟦⟦2⟧")
    XCTAssertEqual(TEIParallel.placeholders(in: segments[1].text), [1, 2])

    // Segment 3: literal `⟦` immediately abutting structural placeholder `⟦1⟧` (`⟦⟦⟦1⟧`).
    XCTAssertEqual(segments[2].placeholders, 2)
    XCTAssertEqual(segments[2].text, "Edge ⟦⟦⟦1⟧C⟦2⟧")
    XCTAssertEqual(TEIParallel.placeholders(in: segments[2].text), [1, 2])

    // Identity round-trip passes validation and restores exact literal text.
    let identityTexts = Dictionary(uniqueKeysWithValues: segments.map { ($0.key, $0.text) })
    XCTAssertEqual(TEIParallel.violations(of: identityTexts, for: segments), [])
    let identityPage = try parallel.translatedPage(0, texts: identityTexts)
    let identityDoc = parallel.document(pages: [identityPage], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: identityDoc, of: source), [])
    XCTAssertEqual(
      TEIRenderer.pages(in: identityDoc).first?.lines.map(\.text),
      ["List ⟦1⟧", "A ⟦⟦1⟧ B ⟦2⟧", "Edge ⟦C"])

    // Translated round-trip also restores literal delimiters verbatim.
    let translatedPage = try parallel.translatedPage(
      0,
      texts: [
        "s1": "Liste ⟦⟦1⟧",
        "s2": "X ⟦⟦⟦⟦1⟧ ⟦1⟧Y⟦2⟧ ⟦⟦2⟧",
        "s3": "Bord ⟦⟦⟦1⟧Z⟦2⟧",
      ])
    let translatedDoc = parallel.document(pages: [translatedPage], title: "T", responsibility: resp)
    XCTAssertEqual(TEIParallel.check(translation: translatedDoc, of: source), [])
    XCTAssertEqual(
      TEIRenderer.pages(in: translatedDoc).first?.lines.map(\.text),
      ["Liste ⟦1⟧", "X ⟦⟦1⟧ Y ⟦2⟧", "Bord ⟦Z"])
  }

  // MARK: - F25: MathML <mfenced> & <menclose> Normalization & Policy Synchronization

  func testF25MathMLMencloseAndMfencedNormalizeWithoutLosingSemantics() throws {
    let mathNS = #"xmlns="http://www.w3.org/1998/Math/MathML""#

    // 1. `<menclose notation="updiagonalstrike">` preserves strikeout via `.enclose` and round-trips markup.
    let strikeXML = #"<p><formula notation="mathml"><math \#(mathNS)><menclose notation="updiagonalstrike"><mn>1</mn></menclose></math></formula></p>"#
    XCTAssertNil(TEISecurityPolicy.validate(strikeXML, context: .page))
    let strikeLines = TEIRenderer.lines(in: strikeXML)
    guard case .math(let strikeFormula) = try XCTUnwrap(strikeLines.first?.runs.first).kind else {
      return XCTFail("Expected math run for menclose updiagonalstrike")
    }
    guard case .enclose(let notations, _, let children) = strikeFormula.content.first else {
      return XCTFail("Expected .enclose node, got \(strikeFormula.content)")
    }
    XCTAssertEqual(notations, ["updiagonalstrike"])
    XCTAssertEqual(children.flatMap(\.runs).map(\.text), ["1"])
    XCTAssertTrue(strikeFormula.markup.contains(#"<menclose notation="updiagonalstrike"><mn>1</mn></menclose>"#))
    let roundTrippedStrike = try XCTUnwrap(TEIRenderer.math(markup: strikeFormula.markup))
    XCTAssertEqual(roundTrippedStrike, strikeFormula)

    // 2. `<menclose notation="radical">` lowers directly to MathML Core `<msqrt>`.
    let radicalXML = #"<p><formula notation="mathml"><math \#(mathNS)><menclose notation="radical"><mi>x</mi></menclose></math></formula></p>"#
    XCTAssertNil(TEISecurityPolicy.validate(radicalXML, context: .page))
    guard case .math(let radicalFormula) = try XCTUnwrap(TEIRenderer.lines(in: radicalXML).first?.runs.first).kind else {
      return XCTFail("Expected math run for menclose radical")
    }
    guard case .element(let radName, _, let radChildren) = radicalFormula.content.first else {
      return XCTFail("Expected <msqrt> element for menclose radical")
    }
    XCTAssertEqual(radName, "msqrt")
    XCTAssertEqual(radChildren.flatMap(\.runs).map(\.text), ["x"])

    // 3. `<menclose>` with omitted notation defaults to `"longdiv"` per MathML spec.
    let defaultEncloseXML = #"<p><formula notation="mathml"><math \#(mathNS)><menclose><mn>42</mn></menclose></math></formula></p>"#
    XCTAssertNil(TEISecurityPolicy.validate(defaultEncloseXML, context: .page))
    guard case .math(let defaultFormula) = try XCTUnwrap(TEIRenderer.lines(in: defaultEncloseXML).first?.runs.first).kind,
      case .enclose(let defaultNotations, _, _) = defaultFormula.content.first
    else {
      return XCTFail("Expected .enclose with default longdiv notation")
    }
    XCTAssertEqual(defaultNotations, ["longdiv"])

    // 4. `<mfenced open="[" close="]" separators=";,">` lowers into MathML Core `<mrow>` with explicit `<mo>` fences & separators.
    let fencedXML = #"<p><formula notation="mathml"><math \#(mathNS)><mfenced open="[" close="]" separators=";,"><mi>a</mi><mi>b</mi><mi>c</mi></mfenced></math></formula></p>"#
    XCTAssertNil(TEISecurityPolicy.validate(fencedXML, context: .page))
    let fencedLines = TEIRenderer.lines(in: fencedXML)
    XCTAssertEqual(fencedLines.first?.text, "[a;b,c]")
    guard case .math(let fencedFormula) = try XCTUnwrap(fencedLines.first?.runs.first).kind,
      case .element(let rowName, _, let rowChildren) = fencedFormula.content.first
    else {
      return XCTFail("Expected lowered <mrow> for <mfenced>")
    }
    XCTAssertEqual(rowName, "mrow")
    XCTAssertEqual(rowChildren.count, 7)
    XCTAssertEqual(rowChildren.flatMap(\.runs).map(\.text), ["[", "a", ";", "b", ",", "c", "]"])
    XCTAssertTrue(fencedFormula.markup.contains(#"<mo fence="true" stretchy="true">[</mo>"#))
    XCTAssertTrue(fencedFormula.markup.contains(#"<mo separator="true">;</mo>"#))
    XCTAssertTrue(fencedFormula.markup.contains(#"<mo separator="true">,</mo>"#))
    XCTAssertTrue(fencedFormula.markup.contains(#"<mo fence="true" stretchy="true">]</mo>"#))

    // 5. Explicit empty `close=""` omits closing fence while preserving default `,` separator.
    let halfOpenXML = #"<p><formula notation="mathml"><math \#(mathNS)><mfenced open="{" close=""><mi>a</mi><mi>b</mi></mfenced></math></formula></p>"#
    XCTAssertNil(TEISecurityPolicy.validate(halfOpenXML, context: .page))
    let halfOpenLines = TEIRenderer.lines(in: halfOpenXML)
    XCTAssertEqual(halfOpenLines.first?.text, "{a,b")

    // 6. Security policy rejects unknown MathML attributes and malformed menclose notation tokens.
    let unknownAttr = #"<p><formula notation="mathml"><math \#(mathNS)><mi data-evil="1">x</mi></math></formula></p>"#
    XCTAssertNotNil(TEISecurityPolicy.validate(unknownAttr, context: .page))
    let badNotation = #"<p><formula notation="mathml"><math \#(mathNS)><menclose notation="box;alert(1)"><mn>1</mn></menclose></math></formula></p>"#
    XCTAssertNotNil(TEISecurityPolicy.validate(badNotation, context: .page))
    let misplacedOpen = #"<p><formula notation="mathml"><math \#(mathNS)><mrow open="["><mi>x</mi></mrow></math></formula></p>"#
    XCTAssertNotNil(TEISecurityPolicy.validate(misplacedOpen, context: .page))
  }
}
