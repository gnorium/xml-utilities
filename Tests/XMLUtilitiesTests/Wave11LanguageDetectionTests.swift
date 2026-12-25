import XCTest
import XMLUtilities

/// Regression tests for Wave 11 WP-11J (Audit #16 Finding #25):
/// comment-safe, token-aware TEI language detection across `<text xml:lang>`
/// and `<langUsage>` → `<language ident>`.
final class Wave11LanguageDetectionTests: XCTestCase {

  func testCommentedOutLanguageBeforeActualLanguageDoesNotHijackDetection() {
    let xml = """
      <TEI>
        <teiHeader>
          <profileDesc>
            <langUsage>
              <!-- <language ident="eng"/> -->
              <language ident="heb">Hebrew</language>
            </langUsage>
          </profileDesc>
        </teiHeader>
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: xml), "heb")

    let multilineComment = """
      <TEI>
        <teiHeader>
          <langUsage>
            <!--
              </langUsage>
              <language ident="eng">English</language>
            -->
            <language ident="ara">Arabic</language>
          </langUsage>
        </teiHeader>
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: multilineComment), "ara")
  }

  func testCommentedOutLangUsageBlockIsIgnored() {
    let xml = """
      <TEI>
        <teiHeader>
          <profileDesc>
            <!-- <langUsage><language ident="eng">English</language></langUsage> -->
            <langUsage>
              <language ident="heb">Hebrew</language>
            </langUsage>
          </profileDesc>
        </teiHeader>
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: xml), "heb")
  }

  func testCommentedOutTextXmlLangIsIgnored() {
    let fallbackToHeader = """
      <TEI>
        <teiHeader>
          <langUsage>
            <language ident="heb">Hebrew</language>
          </langUsage>
        </teiHeader>
        <!-- <text xml:lang="eng"> -->
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: fallbackToHeader), "heb")

    let realTextOverride = """
      <TEI>
        <teiHeader>
          <langUsage>
            <language ident="eng">English</language>
          </langUsage>
        </teiHeader>
        <!-- <text xml:lang="ara"/> -->
        <text xml:lang="mnc-Mong"><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: realTextOverride), "mnc-Mong")
  }

  func testSingleQuotedMultilineAndSelfClosingLanguageTags() {
    let singleQuotedSelfClosing = """
      <TEI>
        <teiHeader>
          <langUsage>
            <language ident='heb'/>
          </langUsage>
        </teiHeader>
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: singleQuotedSelfClosing), "heb")

    let multilineSelfClosing = """
      <TEI>
        <teiHeader>
          <langUsage>
            <!-- <language ident='eng'/> -->
            <language
              usage='100'
              ident = 'mnc-Mong'
            />
          </langUsage>
        </teiHeader>
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: multilineSelfClosing), "mnc-Mong")

    let multilineWithGreaterThanInAttribute = """
      <TEI>
        <teiHeader>
          <langUsage>
            <language
              usage="primary > secondary"
              ident="ara"
            >Arabic</language>
          </langUsage>
        </teiHeader>
        <text><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: multilineWithGreaterThanInAttribute), "ara")

    let multilineSingleQuotedText = """
      <TEI>
        <teiHeader>
          <langUsage><language ident="eng"/></langUsage>
        </teiHeader>
        <text
          xml:lang = 'mn-Mong'
        />
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: multilineSingleQuotedText), "mn-Mong")
  }

  func testTextXmlLangTakesPrecedenceOverLangUsage() {
    let xml = """
      <TEI>
        <teiHeader>
          <langUsage>
            <language ident="heb">Hebrew</language>
          </langUsage>
        </teiHeader>
        <text xml:lang="eng"><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: xml), "eng")

    let emptyTextLangFallsBack = """
      <TEI>
        <teiHeader>
          <langUsage>
            <language ident="heb">Hebrew</language>
          </langUsage>
        </teiHeader>
        <text xml:lang="  "><body/></text>
      </TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: emptyTextLangFallsBack), "heb")
  }

  func testFirstNonEmptyTEILanguageInsideLangUsageWinsAndNonElementSourcesAreIgnored() {
    let xml = """
      <tei:TEI xmlns:tei="http://www.tei-c.org/ns/1.0" xmlns:x="http://example.org/other">
        <tei:teiHeader>
          <tei:profileDesc>
            <?editor <tei:language ident="eng"/> ?>
            <x:langUsage><x:language ident="fra"/></x:langUsage>
            <tei:langUsage/>
            <tei:language ident="deu"/>
            <tei:langUsage>
              <![CDATA[<tei:language ident="spa"/>]]>
              <tei:language>Unspecified</tei:language>
              <tei:language ident="">Empty</tei:language>
              <x:language ident="ita"/>
              <tei:language ident="heb">Hebrew</tei:language>
              <tei:language ident="eng">English</tei:language>
            </tei:langUsage>
          </tei:profileDesc>
        </tei:teiHeader>
        <tei:text><tei:body/></tei:text>
      </tei:TEI>
      """
    XCTAssertEqual(TEIRenderer.language(in: xml), "heb")
  }
}
