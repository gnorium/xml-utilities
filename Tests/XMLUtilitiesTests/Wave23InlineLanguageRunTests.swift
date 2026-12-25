import XCTest

@testable import XMLUtilities

/// Regression tests for Wave 23 WP-23C (Audit #28 Finding #23):
/// inline TEI `xml:lang` inheritance, explicit `xml:lang=""` resets to the
/// document root language, and `TEILine.Run.language` propagation across text,
/// `<supplied>` brackets, horizontal `<space/>`, `<formula>`, `<table>`, and
/// `<choice>` runs.
final class Wave23InlineLanguageRunTests: XCTestCase {

  func testInlineForeignLanguageAndEmptyXmlLangResetToDocumentRoot() throws {
    let xml = #"""
      <text xml:lang="eng"><body><p>See <foreign xml:lang="ara">مرحبا!</foreign> and <foreign xml:lang="heb"><w xml:lang="">back</w></foreign></p></body></text>
      """#
    let lines = TEIRenderer.lines(in: xml)
    XCTAssertEqual(lines.count, 1)
    let runs = lines[0].runs
    XCTAssertEqual(runs.map(\.text), ["See ", "مرحبا!", " and ", "back"])
    XCTAssertEqual(runs.map(\.language), ["eng", "ara", "eng", "eng"])

    // Nested language switches restore their parent scope when closed, and
    // whitespace-only `xml:lang="  "` resets to the document root language.
    let nested = #"""
      <text xml:lang="eng"><body><p><foreign xml:lang="ara"><w>سلام</w><pc>!</pc><seg xml:lang="lat">pax</seg><w>عالم</w><w xml:lang="  ">home</w></foreign></p></body></text>
      """#
    let nestedRuns = try XCTUnwrap(TEIRenderer.lines(in: nested).first?.runs)
    XCTAssertEqual(nestedRuns.map(\.text), ["سلام", "!", "pax", "عالم", "home"])
    XCTAssertEqual(nestedRuns.map(\.language), ["ara", "ara", "lat", "ara", "eng"])
  }

  func testHeaderLangUsageBaselineAndCrossPageInheritedLanguage() throws {
    let xml = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader>
          <profileDesc>
            <langUsage>
              <language ident="eng">English</language>
            </langUsage>
          </profileDesc>
        </teiHeader>
        <text><body>
          <pb n="1" facs="https://example.org/iiif/p1/full/max/0/default.jpg"/>
          <p>Start <foreign xml:lang="ara"><w>سلام</w>
          <pb n="2" facs="https://example.org/iiif/p2/full/max/0/default.jpg"/>
          <w>عالم</w><pc>!</pc></foreign> <foreign xml:lang="heb"><w xml:lang="">end</w></foreign></p>
        </body></text>
      </TEI>
      """#
    let pages = TEIRenderer.pages(in: xml, marksWords: true)
    XCTAssertEqual(pages.count, 2)
    XCTAssertEqual(pages[0].documentLanguage, "eng")
    XCTAssertEqual(pages[1].documentLanguage, "eng")

    let page1Runs = pages[0].lines.flatMap(\.runs)
    XCTAssertEqual(page1Runs.map(\.text), ["Start", " ", "سلام"])
    XCTAssertEqual(page1Runs.map(\.language), ["eng", "eng", "ara"])

    let page2Runs = pages[1].lines.flatMap(\.runs)
    XCTAssertEqual(page2Runs.map(\.text), ["عالم", "!", " ", "end"])
    XCTAssertEqual(page2Runs.map(\.language), ["ara", "ara", "eng", "eng"])
  }

  func testSuppliedBracketsSpaceMathChoiceAndTablePropagateLanguage() throws {
    let xml = #"""
      <text xml:lang="eng"><body>
        <p><foreign xml:lang="ara">مرح<supplied>با</supplied><space quantity="2"/><choice><orig>سلام</orig><reg>peace</reg></choice></foreign> <supplied xml:lang="heb">שלום</supplied> <choice xml:lang="san-Latn"><orig>dharma</orig><reg>dharma</reg></choice></p>
        <p><foreign xml:lang="ara"><formula><math xmlns="http://www.w3.org/1998/Math/MathML"><mrow><mi>x</mi><mtext xml:lang="lat">plus</mtext><mtext xml:lang="">one</mtext></mrow></math></formula></foreign></p>
        <table xml:lang="ara">
          <head>عنوان</head>
          <row xml:lang="heb">
            <cell>שלום</cell>
            <cell xml:lang="">home</cell>
          </row>
        </table>
      </body></text>
      """#
    let lines = TEIRenderer.lines(in: xml)
    XCTAssertEqual(lines.count, 3)

    // Line 0: supplied brackets, horizontal space, and choice inherit or adopt xml:lang.
    let firstRuns = lines[0].runs
    let araBracketRuns = firstRuns.filter { $0.rend.contains("supplied") && $0.language == "ara" }
    XCTAssertEqual(araBracketRuns.map(\.text), ["[", "با", "]"])

    let hebBracketRuns = firstRuns.filter { $0.rend.contains("supplied") && $0.language == "heb" }
    XCTAssertEqual(hebBracketRuns.map(\.text), ["[", "שלום", "]"])

    let spaceRun = try XCTUnwrap(firstRuns.first { if case .space = $0.kind { true } else { false } })
    XCTAssertEqual(spaceRun.language, "ara")

    let sanskritRun = try XCTUnwrap(firstRuns.first { $0.text == "dharma" })
    XCTAssertEqual(sanskritRun.language, "san-Latn")

    // Line 1: formula outer run and MathML token runs propagate and reset language.
    let mathRun = try XCTUnwrap(lines[1].runs.first)
    XCTAssertEqual(mathRun.language, "ara")
    guard case .math(let formula) = mathRun.kind else {
      return XCTFail("Expected .math run")
    }
    XCTAssertEqual(formula.runs.map(\.text), ["x", "plus", "one"])
    XCTAssertEqual(formula.runs.map(\.language), ["ara", "lat", "eng"])

    // Line 2: table caption and cells inherit and reset language.
    guard case .table(let table) = lines[2].kind else {
      return XCTFail("Expected .table line")
    }
    XCTAssertEqual(table.caption.flatMap(\.runs).map(\.language), ["ara"])
    XCTAssertEqual(table.rows.count, 1)
    XCTAssertEqual(table.rows[0].cells[0].lines.flatMap(\.runs).map(\.language), ["heb"])
    XCTAssertEqual(table.rows[0].cells[1].lines.flatMap(\.runs).map(\.language), ["eng"])
  }

  func testRunHelpersAndFragmentWithoutDocumentLanguagePreserveLanguage() throws {
    XCTAssertEqual(TEILine.Run(text: "plain").language, "")

    let original = TEILine.Run(text: "سلام", rend: "italic", language: "ara")
    let copied = original.with(text: "عالم", preserved: true)
    XCTAssertEqual(copied.text, "عالم")
    XCTAssertTrue(copied.preserved)
    XCTAssertEqual(copied.language, "ara")

    let normalized = TEIRenderer.spaced([
      TEILine.Run(text: "  سلام  ", language: "ara"),
      TEILine.Run(text: "  world  ", language: "eng"),
    ])
    XCTAssertEqual(normalized.map(\.text), ["سلام ", "world"])
    XCTAssertEqual(normalized.map(\.language), ["ara", "eng"])

    // Without a document baseline language, outer runs remain "" and `xml:lang=""` resets to "".
    let fragment = #"<p>See <foreign xml:lang="ara">مرحبا!<w xml:lang="">reset</w></foreign></p>"#
    let fragmentRuns = try XCTUnwrap(TEIRenderer.lines(in: fragment).first?.runs)
    XCTAssertEqual(fragmentRuns.map(\.text), ["See ", "مرحبا!", "reset"])
    XCTAssertEqual(fragmentRuns.map(\.language), ["", "ara", ""])
  }
}
