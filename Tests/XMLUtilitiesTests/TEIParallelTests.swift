import XCTest
import XMLUtilities

/// A translation as a TEI parallel text: the source's skeleton, every
/// element pointing back at its source with `@corresp`, only the text
/// replaced—and a translation that loses a placeholder refused.
final class TEIParallelTests: XCTestCase {
  let source = """
    <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><div type="book">\
    <pb n="1r" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
    <head>Libro di abacho</head>\
    <p xml:id="rule">Qui comincia la regola<lb/>del <hi rend="italic">tre</hi>, x <formula notation="TeX">x^2</formula>.</p>\
    <fw type="catch">Della</fw>\
    <pb n="1v" facs="https://example.org/iiif/p2/full/1300,/0/default.jpg"/>\
    <p>Della compagnia.</p></div></body></text></TEI>
    """

  private func english() -> [[String: String]] {
    [
      ["s1": "Book of the abacus", "s2": "Here begins the rule⟦1⟧of ⟦2⟧three⟦3⟧, x ⟦4⟧."],
      ["s1": "On partnership."],
    ]
  }

  func testAPageIsReadAsItsBlocksWithEveryInnerElementAPlaceholder() {
    let parallel = TEIParallel(source: source)
    XCTAssertEqual(parallel.pages.count, 2)
    let first = parallel.pages[0].segments
    XCTAssertEqual(first.map(\.key), ["s1", "s2"], "The catchword is kept whole, not translated.")
    XCTAssertEqual(first.map(\.element), ["head", "p"])
    XCTAssertEqual(first[0].text, "Libro di abacho")
    XCTAssertEqual(first[1].text, "Qui comincia la regola⟦1⟧del ⟦2⟧tre⟦3⟧, x ⟦4⟧.")
    XCTAssertEqual(first[1].placeholders, 4)
  }

  func testATranslationKeepsTheSkeletonAndPointsAtItsSourceOneToOne() throws {
    let parallel = TEIParallel(source: source)
    let texts = english()
    let pages = try parallel.pages.indices.map { try parallel.translatedPage($0, texts: texts[$0]) }
    let translation = parallel.document(
      pages: pages, title: "Libro di abacho, in English",
      responsibility: .init(
        language: "en", languageName: "English", translator: "gnorium madrigal m1", model: "deepseek/x",
        source: "proposal p1"))

    XCTAssertEqual(TEIParallel.check(translation: translation, of: source), [])
    XCTAssertEqual(TEIParallel.skeleton(of: translation), TEIParallel.skeleton(of: source))
    XCTAssertTrue(translation.contains(#"<text xml:lang="en" type="translation">"#))
    XCTAssertTrue(translation.contains(##"<head corresp="#p1.e2">Book of the abacus</head>"##))
    XCTAssertTrue(translation.contains(##"<p xml:id="rule" corresp="#rule">Here begins the rule<lb corresp="#p1.e4"/>"##))
    XCTAssertTrue(translation.contains(##"<formula notation="TeX" corresp="#p1.e6">x^2</formula>"##), "A formula is kept.")
    XCTAssertTrue(translation.contains(##"<fw type="catch" corresp="#p1.e7">Della</fw>"##))
    XCTAssertTrue(translation.contains("<langUsage><language ident=\"en\">English</language>"))
    XCTAssertTrue(translation.contains("<bibl>proposal p1</bibl>"))
    XCTAssertTrue(translation.contains(##"<div type="book" corresp="#e1">"##), "Before the first page.")
    XCTAssertTrue(translation.contains(##"<p corresp="#p2.e2">On partnership.</p>"##), "Pointers count by page.")

    // Read as the reader reads it: a heading is a heading in either.
    let read = TEIRenderer.pages(in: translation)
    XCTAssertEqual(read.count, 2)
    XCTAssertEqual(read[0].lines.first?.text, "Book of the abacus")
    XCTAssertEqual(
      "\(read[0].lines.first?.kind ?? .text)", "\(TEIRenderer.pages(in: source)[0].lines.first?.kind ?? .text)")
  }

  func testATranslationThatLosesAPlaceholderOrASegmentIsRefused() throws {
    let parallel = TEIParallel(source: source)
    let lost = ["s1": "Book of the abacus", "s2": "Here begins the rule of three, x ⟦4⟧."]
    XCTAssertThrowsError(try parallel.translatedPage(0, texts: lost))
    XCTAssertEqual(
      TEIParallel.violations(of: ["s1": "On partnership.", "s9": "?"], for: parallel.pages[1].segments),
      ["segment s9 is not on the page"])
    XCTAssertEqual(
      TEIParallel.violations(of: [:], for: parallel.pages[1].segments), ["segment s1 (p) is missing"])

    // Placeholder-only and whitespace-between-placeholder translations must be refused
    // so structural placeholders cannot silently erase all source text.
    let inlineSource = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <p>Hello <hi>world</hi></p>\
      </body></text></TEI>
      """
    let inlineParallel = TEIParallel(source: inlineSource)
    let inlineSegments = inlineParallel.pages[0].segments
    XCTAssertEqual(inlineSegments.map(\.text), ["Hello ⟦1⟧world⟦2⟧"])

    for blank in ["⟦1⟧⟦2⟧", "  ⟦1⟧ \n\t ⟦2⟧  "] {
      XCTAssertFalse(
        TEIParallel.violations(of: ["s1": blank], for: inlineSegments).isEmpty,
        "Expected placeholder-only translation to be rejected: \(blank)")
      XCTAssertThrowsError(
        try TEIParallel.strictPageSegments(entries: [(key: "s1", text: blank)], for: inlineSegments))
      XCTAssertThrowsError(try inlineParallel.translatedPage(0, texts: ["s1": blank])) { error in
        XCTAssertTrue(error is TEIParallel.Broken)
      }
    }

    // Escaped literal bracket notation remains valid non-empty translated text.
    let literalBracket = "⟦1⟧⟦⟦1⟧⟦2⟧"
    XCTAssertEqual(TEIParallel.violations(of: ["s1": literalBracket], for: inlineSegments), [])
    XCTAssertEqual(
      try TEIParallel.strictPageSegments(entries: [(key: "s1", text: literalBracket)], for: inlineSegments),
      ["s1": literalBracket])
    let translatedLiteral = try inlineParallel.translatedPage(0, texts: ["s1": literalBracket])
    XCTAssertTrue(translatedLiteral.contains(">⟦1⟧</hi>"), translatedLiteral)
  }

  func testTranslatedTextCanAddNoMarkup() throws {
    let parallel = TEIParallel(source: source)
    let page = try parallel.translatedPage(1, texts: ["s1": "On <b>partnership</b> & shares."])
    XCTAssertTrue(page.contains("On &lt;b&gt;partnership&lt;/b&gt; &amp; shares."))
  }

  /// A dictionary entry carries its definitions and its English prose, and
  /// keeps its forms, its quotes and their sources, its equivalents and
  /// its labels as they are.
  func testADictionaryEntryCarriesOnlyItsDefinitionsAndEnglishProse() throws {
    let entry = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><entry xml:id="haus">\
      <form type="lemma"><orth>Haus</orth><pron>haʊs</pron></form>\
      <gramGrp><pos>noun</pos></gramGrp>\
      <sense xml:id="haus-1"><usg type="dom">architecture</usg>\
      <def>A building for people to <hi rend="italic">live</hi> in.</def>\
      <cit type="translation"><quote>house</quote></cit>\
      <cit type="quote"><quote>Das Haus ist alt.</quote><bibl><date when="1905">1905</date></bibl></cit>\
      </sense>\
      <etym>From Middle High German <mentioned>hūs</mentioned>.</etym>\
      </entry></body></text></TEI>
      """
    let parallel = TEIParallel(source: entry, profile: .dictionary)
    XCTAssertEqual(parallel.pages.count, 1, "An entry has no pages: it is one.")
    let segments = parallel.pages[0].segments
    XCTAssertEqual(segments.map(\.element), ["def", "etym"])
    XCTAssertEqual(segments[0].text, "A building for people to ⟦1⟧live⟦2⟧ in.")
    XCTAssertEqual(segments[1].text, "From Middle High German ⟦1⟧.")

    let german = try parallel.translatedPage(
      0, texts: ["s1": "Ein Gebäude, in dem Menschen ⟦1⟧wohnen⟦2⟧.", "s2": "Aus dem Mittelhochdeutschen ⟦1⟧."])
    let translation = parallel.document(
      pages: [german], title: "Haus",
      responsibility: .init(language: "de", languageName: "German", translator: "t", model: "m", source: "s"))
    XCTAssertEqual(TEIParallel.check(translation: translation, of: entry), [])
    // Carried: the definition and the etymology's prose.
    XCTAssertTrue(translation.contains(">Ein Gebäude, in dem Menschen <hi rend=\"italic\" corresp=\"#e10\">wohnen</hi>.</def>"))
    XCTAssertTrue(translation.contains(">Aus dem Mittelhochdeutschen <mentioned corresp=\"#e18\">hūs</mentioned>.</etym>"))
    // Untouched: the forms, the title, the equivalent, the quote and
    // its source, the labels.
    for kept in [">Haus</orth>", ">haʊs</pron>", ">noun</pos>", ">architecture</usg>", ">house</quote>",
      ">Das Haus ist alt.</quote>", ">1905</date>"]
    {
      XCTAssertTrue(translation.contains(kept), kept)
    }
  }

  func testACheckFindsABrokenAlignment() {
    let parallel = TEIParallel(source: source)
    let pages = (try? parallel.pages.indices.map { try parallel.translatedPage($0, texts: english()[$0]) }) ?? []
    let translation = parallel.document(
      pages: pages, title: "t",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))
    let broken = translation.replacingOccurrences(of: ##"corresp="#p1.e2""##, with: ##"corresp="#p1.e4""##)
    XCTAssertFalse(TEIParallel.check(translation: broken, of: source).isEmpty)
  }

  func testCollidingTrailingIIIFSegmentsProduceUniqueCorrespPointers() throws {
    let colliding = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="https://example.org/iiif/itemA/canvas/full/max/0/default.jpg"/><p>First.</p>\
      <pb n="2" facs="https://example.org/iiif/itemB/canvas/full/max/0/default.jpg"/><p>Second.</p>\
      </body></text></TEI>
      """
    let parallel = TEIParallel(source: colliding)
    XCTAssertEqual(parallel.pages.count, 2)
    XCTAssertNotEqual(parallel.pages[0].segments[0].pointer, parallel.pages[1].segments[0].pointer)
    let p0 = try parallel.translatedPage(0, texts: ["s1": "One."])
    let p1 = try parallel.translatedPage(1, texts: ["s1": "Two."])
    let translation = parallel.document(
      pages: [p0, p1], title: "t",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))
    XCTAssertEqual(TEIParallel.check(translation: translation, of: colliding), [])
  }

  func testValidateTranslatedPageParityWithStandingSegmentsUsesCorrespRatherThanSyntheticPointer() throws {
    let sourceDoc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1r" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
      <head>Titolo</head>\
      <p xml:id="src-p1">Testo <hi rend="italic">uno</hi>.</p>\
      </body></text></TEI>
      """
    let sourceParallel = TEIParallel(source: sourceDoc)
    let sourceSegments = sourceParallel.pages[0].segments
    let translatedPage = try sourceParallel.translatedPage(
      0, texts: ["s1": "Title", "s2": "Text ⟦1⟧one⟦2⟧."])
    let translatedDoc = sourceParallel.document(
      pages: [translatedPage], title: "T",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))

    // Extract standing segments from the translated document; their `@corresp` points at source elements
    // (e.g. `#src-p1`), which can differ from a block's synthetic positional pointer (`#p1.e3`).
    let standingWithoutXMLID = translatedDoc.replacingOccurrences(of: #" xml:id="src-p1""#, with: "")
    let standingParallel = TEIParallel(source: standingWithoutXMLID)
    let standingSegments = standingParallel.pages[0].segments
    XCTAssertEqual(standingSegments.count, 2)
    XCTAssertEqual(standingSegments[1].corresp, "#src-p1")
    XCTAssertNotEqual(standingSegments[1].pointer, standingSegments[1].corresp)

    let standingPageMarkup = translatedPage.replacingOccurrences(of: #" xml:id="src-p1""#, with: "")
    let validEdit = standingPageMarkup.replacingOccurrences(of: "Text ", with: "Revised ")
    XCTAssertEqual(
      TEIParallel.validateTranslatedPageParity(
        proposedMarkup: validEdit,
        label: "1r",
        facsimileURL: "https://example.org/iiif/p1/full/1300,/0/default.jpg",
        standingSegments: standingSegments,
        sourceSegments: sourceSegments),
      [])

    let mutatedCorresp = validEdit.replacingOccurrences(of: ##"corresp="#src-p1""##, with: ##"corresp="#wrong""##)
    let violations = TEIParallel.validateTranslatedPageParity(
      proposedMarkup: mutatedCorresp,
      label: "1r",
      facsimileURL: "https://example.org/iiif/p1/full/1300,/0/default.jpg",
      standingSegments: standingSegments,
      sourceSegments: nil)
    XCTAssertFalse(violations.isEmpty)
    XCTAssertTrue(violations.contains { $0.contains("#src-p1") && $0.contains("#wrong") }, "\(violations)")
  }

  func testMathMLFormulaIdentityTranslationPreservesForeignSubtreeAndPassesPolicy() throws {
    let mathBlock = """
      <math xmlns="http://www.w3.org/1998/Math/MathML" display="inline">\
      <semantics><mrow><mi>x</mi><mo>+</mo><mn>1</mn>\
      <semantics><mrow/><annotation-xml encoding="application/tei+xml">\
      <gap xmlns="http://www.tei-c.org/ns/1.0" reason="illegible"/>\
      </annotation-xml></semantics></mrow>\
      <annotation encoding="application/x-tex">x+1</annotation></semantics></math>
      """
    let prefixedMath = """
      <m:math xmlns:m="http://www.w3.org/1998/Math/MathML"><m:mrow><m:mi>y</m:mi></m:mrow></m:math>
      """
    let mathSource = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1r" facs="https://example.org/iiif/m1/full/1300,/0/default.jpg"/>\
      <p>Let <formula notation="mathml">\(mathBlock)</formula> and <formula notation="mathml">\(prefixedMath)</formula> hold.</p>\
      </body></text></TEI>
      """

    let parallel = TEIParallel(source: mathSource)
    let segments = parallel.pages[0].segments
    XCTAssertEqual(segments.map(\.text), ["Let ⟦1⟧ and ⟦2⟧ hold."])
    let identity = Dictionary(uniqueKeysWithValues: segments.map { ($0.key, $0.text) })
    let page = try parallel.translatedPage(0, texts: identity)
    let doc = parallel.document(
      pages: [page], title: "MathML",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))

    XCTAssertEqual(TEIParallel.check(translation: doc, of: mathSource), [], doc)
    XCTAssertNil(TEISecurityPolicy.validate(doc, context: .document), doc)
    XCTAssertTrue(doc.contains(##"<formula notation="mathml" corresp="#m1.e3">"##), doc)
    XCTAssertTrue(doc.contains(mathBlock), "MathML subtree must remain byte-for-byte unchanged: \(doc)")
    XCTAssertTrue(doc.contains(prefixedMath), "Prefixed MathML subtree must remain unchanged: \(doc)")

    // Injecting an unqualified corresp attribute onto a MathML element fails both checks.
    let corrupted = doc.replacingOccurrences(of: "<mi>x</mi>", with: ##"<mi corresp="#m1.e99">x</mi>"##)
    XCTAssertFalse(TEIParallel.check(translation: corrupted, of: mathSource).isEmpty)
    XCTAssertNotNil(TEISecurityPolicy.validate(corrupted, context: .document))
  }

  func testDictionaryProfileTreatsForeignInlineSpansAsOpaquePlaceholders() throws {
    let entry = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><entry xml:id="salut">\
      <sense xml:id="salut-1">\
      <def>A <foreign xml:lang="fr">bonjour</foreign> greeting.</def>\
      <note xml:lang="en">See <foreign xml:lang="fr">bonjour</foreign> and <hi xml:lang="de">Hallo <emph>Welt</emph></hi> or <foreign xml:lang="en">hello</foreign>.</note>\
      <note xml:lang="en"><foreign xml:lang="fr">seulement français</foreign></note>\
      <etym xml:lang="en">From French <foreign xml:lang="fr">bon jour</foreign>.</etym>\
      </sense></entry></body></text></TEI>
      """

    let parallel = TEIParallel(source: entry, profile: .dictionary)
    let segments = parallel.pages[0].segments
    XCTAssertEqual(segments.map(\.element), ["def", "note", "etym"])
    XCTAssertEqual(segments[0].text, "A ⟦1⟧bonjour⟦2⟧ greeting.")
    XCTAssertEqual(segments[1].text, "See ⟦1⟧ and ⟦2⟧ or ⟦3⟧hello⟦4⟧.")
    XCTAssertEqual(segments[2].text, "From French ⟦1⟧.")
    XCTAssertFalse(segments[1].text.contains("bonjour"))
    XCTAssertFalse(segments[1].text.contains("Hallo"))
    XCTAssertFalse(segments[2].text.contains("bon jour"))

    let translated = try parallel.translatedPage(
      0,
      texts: [
        "s1": "Eine ⟦1⟧bonjour⟦2⟧ Begrüßung.",
        "s2": "Siehe ⟦1⟧ und ⟦2⟧ oder ⟦3⟧hallo⟦4⟧.",
        "s3": "Aus dem Französischen ⟦1⟧.",
      ])
    let doc = parallel.document(
      pages: [translated], title: "salut",
      responsibility: .init(language: "de", languageName: "German", translator: "t", model: "m", source: "s"))
    XCTAssertEqual(TEIParallel.check(translation: doc, of: entry), [], doc)
    XCTAssertTrue(doc.contains(#">bonjour</foreign> und <hi xml:lang="de""#), doc)
    XCTAssertTrue(doc.contains(##">Hallo <emph corresp="#e8">Welt</emph></hi>"##), doc)
    XCTAssertTrue(doc.contains(#">seulement français</foreign>"#), doc)
    XCTAssertTrue(doc.contains(#">bon jour</foreign>.</etym>"#), doc)

    // Foreign inline span crossing a page break inside an English note stays opaque on both pages.
    let crossPage = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><note xml:lang="en">\
      <pb n="1" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>See <foreign xml:lang="fr">bon\
      <pb n="2" facs="https://example.org/iiif/p2/full/1300,/0/default.jpg"/>jour</foreign> here.\
      </note></body></text></TEI>
      """
    let crossParallel = TEIParallel(source: crossPage, profile: .dictionary)
    XCTAssertEqual(crossParallel.pages.map { $0.segments.map(\.text) }, [["See ⟦1⟧"], ["⟦1⟧ here.⟦2⟧"]])
  }

  func testFragmentScannerConsumesCommentsInsidePairedEmptyMilestones() throws {
    let fragment =
      #"<pb facs="https://example.org/iiif/a/full/max/0/default.jpg"><!--scan--></pb>"#
      + #"<p>Old<lb> <!--note--> </lb>text</p>"#
      + #"<pb facs="https://example.org/iiif/b/full/max/0/default.jpg"> <!--c1--> <!--c2--> </pb><p>Next</p>"#
    let parallel = TEIParallel(source: fragment)
    XCTAssertEqual(parallel.pages.count, 2)
    XCTAssertEqual(parallel.pages[0].segments.map(\.text), ["Old⟦1⟧text"])
    XCTAssertEqual(parallel.pages[1].segments.map(\.text), ["Next"])
    XCTAssertEqual(
      parallel.rawPage(0),
      #"<pb facs="https://example.org/iiif/a/full/max/0/default.jpg"><!--scan--></pb><p>Old<lb> <!--note--> </lb>text</p>"#)

    let p0 = try parallel.translatedPage(0, texts: ["s1": "New⟦1⟧words"])
    let p1 = try parallel.translatedPage(1, texts: ["s1": "After"])
    XCTAssertTrue(p0.contains(##"corresp="#a.e1"><!--scan--></pb>"##), p0)
    XCTAssertTrue(p0.contains(##"<lb corresp="#a.e3"> <!--note--> </lb>words</p>"##), p0)
    XCTAssertTrue(p1.contains(##"corresp="#b.e1"> <!--c1--> <!--c2--> </pb>"##), p1)

    let doc = parallel.document(
      pages: [p0, p1], title: "T",
      responsibility: .init(language: "en", languageName: "English", translator: "t", model: "m", source: "s"))
    XCTAssertEqual(TEIParallel.validateWellFormedXML(doc), [], doc)

    let qualified =
      #"<t:pb xmlns:t="http://www.tei-c.org/ns/1.0" facs="https://example.org/iiif/q/full/max/0/default.jpg"><!--q--></t:pb><t:p xmlns:t="http://www.tei-c.org/ns/1.0">One</t:p>"#
    let qualifiedParallel = TEIParallel(source: qualified)
    XCTAssertEqual(qualifiedParallel.pages.count, 1)
    XCTAssertEqual(qualifiedParallel.pages[0].segments.map(\.text), ["One"])
    XCTAssertTrue(qualifiedParallel.rawPage(0).hasPrefix(#"<t:pb xmlns:t="http://www.tei-c.org/ns/1.0" facs="https://example.org/iiif/q/full/max/0/default.jpg"><!--q--></t:pb>"#))
  }
}
