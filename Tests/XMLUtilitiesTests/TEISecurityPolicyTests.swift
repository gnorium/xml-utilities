import Foundation
import XCTest

@testable import XMLUtilities

/// Unit tests covering `TEISecurityPolicy`:
/// - Permits valid headed TEI documents, Hamlet Q1-style `<surface>`/`<zone style="...">`/
///   `<w xml:id>`/`<pc>`/`<choice>`/`<figure>`/`<path type="baseline">`, Presentation MathML
///   inside `<formula>` (including Gnorium's `<annotation-xml encoding="application/tei+xml">`
///   illegible math gap), and lexicographic `<sense>`/`<def xml:lang="...">` markup.
/// - Rejects foreign namespaces (`xhtml`, `svg`, `xlink`, `XInclude`, `XSLT`), active elements,
///   `on*` event attributes, dangerous attributes (`href`, `src`, `action`, `xml:base`),
///   dangerous URI schemes (`javascript:`, `vbscript:`, `data:`, `blob:`, `file:`, `//`),
///   executable CSS values (including escapes, comments, and CDATA inside `<rendition>`),
///   DTD/entity declarations, non-`<?xml ...?>` processing instructions, MathML outside
///   `<formula>`, unsafe `<annotation-xml>`/`<maction>`, and excessive nesting depth.
final class TEISecurityPolicyTests: XCTestCase {

  // MARK: - Valid TEI P5 + MathML-in-<formula> Inputs

  func testAcceptsValidHeadedTEIDocumentWithFacsimileWordsChoicesFiguresAndMathML() {
    let tei = """
      <?xml version="1.0" encoding="UTF-8"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader>
          <fileDesc>
            <titleStmt><title>Hamlet Q1</title></titleStmt>
            <extent><measure unit="image" quantity="1"/></extent>
            <publicationStmt><publisher>Gnorium</publisher></publicationStmt>
            <sourceDesc><bibl><title>The Tragicall Historie of Hamlet</title></bibl></sourceDesc>
          </fileDesc>
          <encodingDesc>
            <tagsDecl>
              <rendition xml:id="text-block" scheme="css" selector="text">font-size:45.89px;inline-size:54.54em;block-size:75.62em;margin:3.99em</rendition>
              <rendition xml:id="size-1" scheme="css">font-size:1.2rem</rendition>
            </tagsDecl>
            <classDecl>
              <taxonomy xml:id="autonomy"><category xml:id="autonomy-0"><catDesc>0</catDesc></category></taxonomy>
            </classDecl>
            <charDecl>
              <glyph xml:id="slong"><glyphName>LATIN SMALL LETTER LONG S</glyphName></glyph>
            </charDecl>
            <appInfo>
              <application ident="measure_page" version="1"><label>sha256:abc</label></application>
            </appInfo>
          </encodingDesc>
          <profileDesc>
            <langUsage><language ident="en">English</language></langUsage>
            <particDesc><listPerson><person xml:id="horatio"><persName>Horatio</persName></person></listPerson></particDesc>
          </profileDesc>
          <revisionDesc>
            <change who="#gnorium">Calibrated.</change>
          </revisionDesc>
        </teiHeader>
        <facsimile>
          <surface n="p. 1" ulx="0" uly="0" lrx="1000" lry="1000" style="font-size:20.00px">
            <graphic url="https://example.org/iiif/p1/full/max/0/default.jpg" width="2000px" height="3000px"/>
            <zone xml:id="p1-z-L1" type="line" points="100,100 900,100 900,140 100,140" style="font-size:18px">
              <path type="baseline" points="100,135 900,135"/>
            </zone>
            <zone xml:id="p1-wz1" ulx="100" uly="100" lrx="220" lry="140"/>
            <zone xml:id="p1-z-fig-1" ulx="200" uly="300" lrx="600" lry="700"/>
          </surface>
        </facsimile>
        <text>
          <body>
            <pb n="p. 1" facs="https://example.org/iiif/p1/full/max/0/default.jpg"/>
            <sp who="#horatio">
              <speaker><w xml:id="w1.1" facs="#p1-wz1">Hor</w><pc>.</pc></speaker>
              <l rendition="#size-1">
                <lb facs="#p1-z-L1"/>
                <s ana="#autonomy-0">
                  <w xml:id="w1.2" lemma="history" class="noun"><choice><orig>Hi<g ref="#slong">ſ</g>torie</orig><reg>history</reg></choice></w>
                  <pc>.</pc>
                </s>
              </l>
            </sp>
            <figure facs="#p1-z-fig-1" style="inline-size:18.4em;block-size:20.1em;margin-inline-start:3.9em">
              <graphic url="/mission-control/calibration-figures/z-fig-1.svg?image=https%3A%2F%2Fexample.org%2Fiiif%2Fp1" mimeType="image/svg+xml"/>
              <figDesc>Woodcut printer's device.</figDesc>
            </figure>
            <p>
              <formula notation="mathml">
                <math xmlns="http://www.w3.org/1998/Math/MathML" display="inline">
                  <semantics>
                    <mrow>
                      <mi>sin</mi>
                      <mo rspace="0.1667em">&#x2061;</mo>
                      <mi>x</mi>
                      <mo>+</mo>
                      <mfrac><mn>1</mn><mn>2</mn></mfrac>
                      <semantics>
                        <mrow/>
                        <annotation-xml encoding="application/tei+xml">
                          <gap xmlns="http://www.tei-c.org/ns/1.0" reason="illegible"/>
                        </annotation-xml>
                      </semantics>
                    </mrow>
                    <annotation encoding="application/x-tex">\\sin x + \\frac{1}{2} \\text{[?]}</annotation>
                  </semantics>
                </math>
              </formula>
            </p>
          </body>
        </text>
      </TEI>
      """

    XCTAssertNil(TEISecurityPolicy.validate(tei, context: .document))
    XCTAssertNil(TEISecurityPolicy.validate(tei, context: .page))
  }

  func testAcceptsPageFragmentsSenseAndTranslationContexts() {
    let fragment = """
      <pb n="2" facs="https://example.org/iiif/p2/full/max/0/default.jpg"/>
      <p rendition="#size-1"><w xml:id="w2.1" xml:lang="en" xml:space="preserve">Word</w><pc>,</pc> <ref target="urn:uuid:11111111-2222-3333-4444-555555555555">ref</ref>.</p>
      """
    XCTAssertNil(TEISecurityPolicy.validate(fragment, context: .page))

    let sense = ##"<sense xml:id="s-1" corresp="urn:uuid:11111111-2222-3333-4444-555555555555"><def>A unit of speech.</def><def xml:lang="fr">Unité.</def><note type="usage">See <ptr target="#s-2"/>.</note></sense>"##
    XCTAssertNil(TEISecurityPolicy.validate(sense, context: .sense))
    XCTAssertNil(TEISecurityPolicy.validate(sense, context: .page))

    let translation = #"<def xml:lang="fr">Unité de <hi rend="italic">langue</hi>.</def>"#
    XCTAssertNil(TEISecurityPolicy.validate(translation, context: .translation))
    XCTAssertNil(TEISecurityPolicy.validate(translation, context: .page))

    // Lexicographic support & frequency `ana` identifier tokens are permitted.
    let lexicoDoc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <text><body>
          <entry xml:lang="en">
            <form type="lemma"><orth>word</orth></form>
            <gramGrp><pos>noun</pos></gramGrp>
            <measure type="frequency" quantity="12.5" ana="corpus-count">10/800</measure>
            <note type="support" ana="title,origin"><bibl corresp="urn:uuid:11111111-2222-3333-4444-555555555555"><biblScope unit="locus">p. 1</biblScope></bibl></note>
            <sense xml:id="s-1"><def>A unit of language.</def></sense>
          </entry>
        </body></text>
      </TEI>
      """
    XCTAssertNil(TEISecurityPolicy.validate(lexicoDoc, context: .document))
  }

  func testContextEnforcesExpectedRootElement() {
    XCTAssertNotNil(TEISecurityPolicy.validate("<p>Not a document root</p>", context: .document))
    XCTAssertNotNil(TEISecurityPolicy.validate("<def>Not a sense</def>", context: .sense))
    XCTAssertNotNil(TEISecurityPolicy.validate("<sense><def>Not a bare def</def></sense>", context: .translation))
  }

  // MARK: - Foreign Namespaces & Active Elements

  func testRejectsXHTMLScriptSVGXLinkXIncludeAndXSLTNamespaces() {
    let payloads = [
      #"<script xmlns="http://www.w3.org/1999/xhtml">alert(1)</script>"#,
      #"<p><xhtml:script xmlns:xhtml="http://www.w3.org/1999/xhtml">alert(1)</xhtml:script></p>"#,
      #"<p xmlns="http://www.w3.org/1999/xhtml">innocent tag in xhtml namespace</p>"#,
      #"<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"/>"#,
      #"<p><svg:svg xmlns:svg="http://www.w3.org/2000/svg"><svg:script>alert(1)</svg:script></svg:svg></p>"#,
      #"<p xlink:href="javascript:alert(1)" xmlns:xlink="http://www.w3.org/1999/xlink">click</p>"#,
      #"<p><xi:include xmlns:xi="http://www.w3.org/2001/XInclude" href="file:///etc/passwd"/></p>"#,
      #"<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" version="1.0"/>"#,
    ]
    for payload in payloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for foreign namespace payload: \(payload)")
    }
  }

  func testRejectsActiveAndUnknownElementsInTEINamespace() {
    let payloads = [
      "<script>alert(1)</script>",
      #"<iframe src="https://evil.example"/>"#,
      "<object/>",
      "<embed/>",
      "<svg/>",
      "<style>body{display:none}</style>",
      "<a/>",
      "<img/>",
      "<link/>",
      "<meta/>",
      "<base/>",
      "<foreignObject/>",
      "<animate/>",
    ]
    for payload in payloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for element payload: \(payload)")
    }
  }

  func testRejectsMathMLOutsideFormulaAndUnsafeMathMLElements() {
    // MathML outside <formula>
    XCTAssertNotNil(
      TEISecurityPolicy.validate(
        #"<p><math xmlns="http://www.w3.org/1998/Math/MathML"><mi>x</mi></math></p>"#,
        context: .page))
    // <maction> inside <formula><math>
    XCTAssertNotNil(
      TEISecurityPolicy.validate(
        #"<p><formula><math xmlns="http://www.w3.org/1998/Math/MathML"><maction actiontype="toggle"><mi>x</mi></maction></math></formula></p>"#,
        context: .page))
    // <annotation-xml encoding="text/html"> HTML integration point
    XCTAssertNotNil(
      TEISecurityPolicy.validate(
        #"<p><formula><math xmlns="http://www.w3.org/1998/Math/MathML"><semantics><mrow/><annotation-xml encoding="text/html"><p>html</p></annotation-xml></semantics></math></formula></p>"#,
        context: .page))
    // <annotation-xml> without application/tei+xml encoding
    XCTAssertNotNil(
      TEISecurityPolicy.validate(
        #"<p><formula><math xmlns="http://www.w3.org/1998/Math/MathML"><semantics><mrow/><annotation-xml><mi>x</mi></annotation-xml></semantics></math></formula></p>"#,
        context: .page))
    // <annotation-xml encoding="application/tei+xml"> containing non-gap element
    XCTAssertNotNil(
      TEISecurityPolicy.validate(
        #"<p><formula><math xmlns="http://www.w3.org/1998/Math/MathML"><semantics><mrow/><annotation-xml encoding="application/tei+xml"><p xmlns="http://www.tei-c.org/ns/1.0">bad</p></annotation-xml></semantics></math></formula></p>"#,
        context: .page))
  }

  // MARK: - Attributes, URIs & CSS

  func testRejectsEventHandlersBlockedAttributesAndPrefixedAttributes() {
    let payloads = [
      #"<p onclick="alert(1)">hi</p>"#,
      #"<p ONLOAD="alert(1)">hi</p>"#,
      #"<p onerror="alert(1)">hi</p>"#,
      #"<p href="https://example.org">hi</p>"#,
      #"<p src="https://example.org/x.js">hi</p>"#,
      #"<form action="https://evil.example">hi</form>"#,
      #"<p formaction="https://evil.example">hi</p>"#,
      #"<p data="https://evil.example">hi</p>"#,
      #"<p srcdoc="&lt;script&gt;alert(1)&lt;/script&gt;">hi</p>"#,
      #"<p xml:base="https://evil.example/">hi</p>"#,
      #"<p tei:onclick="alert(1)" xmlns:tei="http://www.tei-c.org/ns/1.0">hi</p>"#,
    ]
    for payload in payloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for attribute payload: \(payload)")
    }
  }

  func testRejectsDangerousURISchemesAndObfuscations() {
    let payloads = [
      #"<ref target="javascript:alert(1)">x</ref>"#,
      #"<ref target="JAVASCRIPT:alert(1)">x</ref>"#,
      #"<ref target="java&#x09;script:alert(1)">x</ref>"#,
      #"<ref target="&#x0A;javascript:alert(1)">x</ref>"#,
      #"<ref target="vbscript:msgbox(1)">x</ref>"#,
      #"<ref target="data:text/html,&lt;script&gt;alert(1)&lt;/script&gt;">x</ref>"#,
      #"<ref target="blob:https://example.org/123">x</ref>"#,
      #"<ref target="file:///etc/passwd">x</ref>"#,
      #"<ref target="//evil.example/payload">x</ref>"#,
      #"<ref target="/\evil.example/payload">x</ref>"#,
      #"<graphic url="javascript:alert(1)"/>"#,
      #"<pb n="1" facs="https://example.org/ok javascript:alert(1)"/>"#,
      ##"<ref target="#s1&#xA0;javascript:alert(1)">x</ref>"##,
      ##"<ref target="#s1&#x2000;javascript:alert(1)">x</ref>"##,
      ##"<ref target="#s1&#x3000;javascript:alert(1)">x</ref>"##,
      ##"<pb n="1" facs="#z1&#xA0;#z2"/>"##,
      #"<note ana="javascript:alert(1)">x</note>"#,
    ]
    for payload in payloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for URI payload: \(payload)")
    }

    // Valid ASCII-space-separated multi-URI attributes remain permitted.
    XCTAssertNil(TEISecurityPolicy.validate(##"<w facs="#z1 #z2">word</w>"##, context: .page))
    XCTAssertNil(
      TEISecurityPolicy.validate(
        ##"<ref target="#s1 https://example.org/note">ref</ref>"##, context: .page))
  }

  func testRejectsDangerousCSSInStyleAttributeAndRenditionElement() {
    let payloads = [
      #"<p style="background:url(javascript:alert(1))">x</p>"#,
      #"<p style="background: URL ( 'https://evil.example/p.png' )">x</p>"#,
      #"<p style="width:expression(alert(1))">x</p>"#,
      #"<p style="@import 'https://evil.example/x.css'">x</p>"#,
      #"<p style="behavior:url(#default#VML)">x</p>"#,
      #"<p style="-moz-binding:url(https://evil.example/xbl.xml#x)">x</p>"#,
      #"<p style="background:\75 rl(https://evil.example/x.png)">x</p>"#,
      #"<p style="background:u/**/rl(https://evil.example/x.png)">x</p>"#,
      #"<p style="background:u&#x09;rl(https://evil.example/x.png)">x</p>"#,
      #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><encodingDesc><tagsDecl><rendition xml:id="r1" scheme="css">background:url(https://evil.example/track.png)</rendition></tagsDecl></encodingDesc></teiHeader><text><body/></text></TEI>"#,
      #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><encodingDesc><tagsDecl><rendition xml:id="r1" scheme="css"><![CDATA[background:url(javascript:alert(1))]]></rendition></tagsDecl></encodingDesc></teiHeader><text><body/></text></TEI>"#,
    ]
    for payload in payloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for CSS payload: \(payload)")
    }
  }

  // MARK: - DTD / Entities / Processing Instructions / Nesting Depth

  func testRejectsDTDEntityDeclarationsAndProcessingInstructions() {
    let payloads = [
      #"<!DOCTYPE foo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><TEI><text><body><p>&xxe;</p></body></text></TEI>"#,
      #"<!doctype html><TEI><text><body/></text></TEI>"#,
      #"<?xml-stylesheet type="text/xsl" href="evil.xsl"?><TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body/></text></TEI>"#,
      #"<?xml version="1.0" encoding="UTF-8"?><?xml-stylesheet type="text/css" href="evil.css"?><TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body/></text></TEI>"#,
      #"<p>hello</p><?xml-stylesheet type="text/xsl" href="evil.xsl"?>"#,
      #"<p>hello</p><?xml version="1.0"?>"#,
    ]
    for payload in payloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for DTD/PI payload: \(payload)")
    }
  }

  func testRejectsWrapperBreakoutAndExcessiveNestingDepth() {
    // Attempt to break out of the synthetic <page> wrapper in .page context.
    let breakout = #"</page><script xmlns="http://www.w3.org/1999/xhtml">alert(1)</script><page>"#
    XCTAssertNotNil(TEISecurityPolicy.validate(breakout, context: .page))

    // Depth 256 passes; depth 257 is rejected.
    let okNested = String(repeating: "<div>", count: 256) + String(repeating: "</div>", count: 256)
    XCTAssertNil(TEISecurityPolicy.validate(okNested, context: .page))

    let tooDeep = String(repeating: "<div>", count: 257) + String(repeating: "</div>", count: 257)
    XCTAssertNotNil(TEISecurityPolicy.validate(tooDeep, context: .page))
  }

  func testAcceptsPhysicalDimensionsAndRecordingHeaderElements() {
    let header = """
      <teiHeader xmlns="http://www.tei-c.org/ns/1.0">
        <fileDesc>
          <titleStmt><title>Hamlet Q1</title></titleStmt>
          <publicationStmt><publisher>Gnorium</publisher></publicationStmt>
          <sourceDesc>
            <msDesc>
              <msIdentifier>
                <repository>huntington</repository>
                <idno type="accession">69304</idno>
              </msIdentifier>
              <physDesc>
                <objectDesc>
                  <supportDesc>
                    <extent><dimensions unit="in"><height>6.625</height><width>4.75</width></dimensions></extent>
                  </supportDesc>
                </objectDesc>
              </physDesc>
            </msDesc>
            <recordingStmt><recording type="audio"/></recordingStmt>
          </sourceDesc>
        </fileDesc>
      </teiHeader>
      """
    XCTAssertNil(TEISecurityPolicy.validate(header, context: .header))

    let doc = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        \(header)
        <text><body><p>Text</p></body></text>
      </TEI>
      """
    XCTAssertNil(TEISecurityPolicy.validate(doc, context: .document))
    XCTAssertNotNil(TEISecurityPolicy.validate("<dimensions><script>alert(1)</script></dimensions>", context: .page))
    XCTAssertNotNil(TEISecurityPolicy.validate("<teiHeader><dimensions><script>alert(1)</script></dimensions></teiHeader>", context: .header))
  }

  // MARK: - Combining-Mark URI/CSS Sanitization & Empty Rendition Scheme

  func testRejectsCombiningMarkProtocolRelativeAndBackslashURIBypasses() {
    let hostileURIs = [
      #"<ref target="//&#x0301;evil.example/payload">x</ref>"#,
      #"<ref target="/\&#x0301;evil.example/payload">x</ref>"#,
      #"<ref target="/safe\&#x0301;evil">x</ref>"#,
      #"<ref target="https://evil.example/\&#x0301;x">x</ref>"#,
      #"<ref target="https:///&#x0301;evil.example">x</ref>"#,
      #"<ref target="http:///&#x0301;evil.example">x</ref>"#,
      #"<ref target="https://">x</ref>"#,
      #"<ref target="http://">x</ref>"#,
      #"<ref target="urn:uuid:">x</ref>"#,
      ##"<ref target="#s1 &#x0301;javascript:alert(1)">x</ref>"##,
      ##"<graphic url="//&#x0301;evil.example/img.png"/>"##,
      ##"<pb n="1" facs="/\&#x0301;evil.example/p1.jpg"/>"##,
    ]
    for payload in hostileURIs {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for combining-mark URI payload: \(payload)")
    }

    // Direct UTF-8 byte checks in TEIRenderer.isSafeURL.
    XCTAssertFalse(TEIRenderer.isSafeURL("//\u{0301}evil.example/p.jpg"))
    XCTAssertFalse(TEIRenderer.isSafeURL("/\\\u{0301}evil.example/p.jpg"))
    XCTAssertFalse(TEIRenderer.isSafeURL("/images\\\u{0301}p.jpg"))
    XCTAssertFalse(TEIRenderer.isSafeURL("https:///\u{0301}evil.example"))
    XCTAssertFalse(TEIRenderer.isSafeURL("http:///\u{0301}evil.example"))
    XCTAssertFalse(TEIRenderer.isSafeURL("https://"))
    XCTAssertFalse(TEIRenderer.isSafeURL("http://"))
    XCTAssertFalse(TEIRenderer.isSafeURL("/path#frag", allowFragment: false))
    XCTAssertTrue(TEIRenderer.isSafeURL("https://example.org/iiif/p1/full/max/0/default.jpg"))
    XCTAssertTrue(TEIRenderer.isSafeURL("HTTPS://example.org/iiif/p1"))
    XCTAssertTrue(TEIRenderer.isSafeURL("http://example.org/iiif/p1"))
    XCTAssertTrue(TEIRenderer.isSafeURL("/images/p1.svg"))
    XCTAssertTrue(TEIRenderer.isSafeURL("/"))
    XCTAssertTrue(TEIRenderer.isSafeURL("/path#frag", allowFragment: true))
  }

  func testRejectsCombiningMarkCSSSanitizationBypasses() {
    let hostileCSSPayloads = [
      #"<p style="background:url(&#x0301;'https://evil.example/x.png')">x</p>"#,
      #"<p style="background:url( &#x0301;'https://evil.example/x.png')">x</p>"#,
      #"<p style="background:\&#x0301;75 rl(https://evil.example/x.png)">x</p>"#,
      #"<p style="background:u/*&#x0301;*/&#x0301;rl(https://evil.example/x.png)">x</p>"#,
      #"<p style="width:expression(&#x0301;alert(1))">x</p>"#,
      #"<p style="@import&#x0301; 'https://evil.example/x.css'">x</p>"#,
      #"<p style="@charset&#x0301; 'utf-8'">x</p>"#,
      #"<p style="background:image-set(&#x0301;'x.png' 1x)">x</p>"#,
      #"<p style="background:-webkit-image-set(&#x0301;'x.png' 1x)">x</p>"#,
      #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><encodingDesc><tagsDecl><rendition xml:id="r1" scheme="css">background:u/*&#x0301;*/&#x0301;rl(https://evil.example/track.png)</rendition></tagsDecl></encodingDesc></teiHeader><text><body/></text></TEI>"#,
      "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><teiHeader><encodingDesc><tagsDecl><rendition xml:id=\"r1\" scheme=\"css\"><![CDATA[background:url(\u{0301}'https://evil.example/track.png')]]></rendition></tagsDecl></encodingDesc></teiHeader><text><body/></text></TEI>",
    ]
    for payload in hostileCSSPayloads {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(payload, context: .page),
        "Expected rejection for combining-mark CSS payload: \(payload)")
    }
  }

  func testValidatesCSSInEmptyWhitespaceAndCaseInsensitiveRenditionScheme() {
    func renditionDoc(schemeAttr: String, body: String) -> String {
      """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="r1"\(schemeAttr)>\(body)</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <text><body/></text>
      </TEI>
      """
    }

    let cssSchemes = [
      #" scheme="""#,
      #" scheme="   ""#,
      #" scheme=" CSS ""#,
      "",
    ]
    for attr in cssSchemes {
      XCTAssertNotNil(
        TEISecurityPolicy.validate(
          renditionDoc(schemeAttr: attr, body: "background:url(https://evil.example/p.png)"),
          context: .document
        ),
        "Expected rejection for executable CSS in <rendition\(attr)>"
      )
      XCTAssertNotNil(
        TEISecurityPolicy.validate(
          renditionDoc(schemeAttr: attr, body: "<![CDATA[background:url(javascript:alert(1))]]>"),
          context: .document
        ),
        "Expected rejection for CDATA CSS in <rendition\(attr)>"
      )
      XCTAssertNil(
        TEISecurityPolicy.validate(
          renditionDoc(schemeAttr: attr, body: "font-style:italic;font-size:1.1em"),
          context: .document
        ),
        "Expected safe CSS to pass in <rendition\(attr)>"
      )
    }

    // Non-CSS prose schemes remain allowed without CSS validation.
    XCTAssertNil(
      TEISecurityPolicy.validate(
        renditionDoc(schemeAttr: #" scheme="free""#, body: "Set in italic type (see url(note))."),
        context: .document
      )
    )
  }
}
