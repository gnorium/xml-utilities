import XCTest
@testable import XMLUtilities

final class TEIRenditionTests: XCTestCase {
  func testBoundedStandardStyleAndNamedRendition() throws {
    XCTAssertEqual(TEIRendition.tokens("font-size:2em;position:absolute;letter-spacing:.08em"), "css:font-size=2em css:letter-spacing=.08em")
    XCTAssertFalse(TEIRendition.valid(property: "font-size", value: "999px"))
    let xml = ##"<TEI><teiHeader><encodingDesc><tagsDecl><rendition xml:id="title" scheme="css">font-size:2em;letter-spacing:.08em</rendition></tagsDecl></encodingDesc></teiHeader><text><body><pb n="1" facs="https://example.org/page/full/max/0/default.jpg"/><head rendition="#title" style="line-height:1.2">Title<lb/></head></body></text></TEI>"##
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    let line = try XCTUnwrap(page.lines.first)
    XCTAssertTrue(line.rend.contains("css:font-size=2em"))
    XCTAssertTrue(line.rend.contains("css:line-height=1.2"))
    XCTAssertEqual(line.text, "Title")
    XCTAssertFalse(page.renditions.isEmpty)
    XCTAssertTrue(TEIRendition.header(page.renditions).contains("font-size:2em"))
  }

  /// A block's style cascades as CSS's does: a division's size, leading,
  /// indent and margins reach its paragraphs, whose own rend adds to them.
  /// Old-style or lining figures, as the print sets its numerals.
  func testNumeralsTakeOldStyleOrLiningFigures() {
    XCTAssertTrue(TEIRendition.valid(property: "font-variant-numeric", value: "oldstyle-nums"))
    XCTAssertTrue(TEIRendition.valid(property: "font-variant-numeric", value: "lining-nums"))
    XCTAssertFalse(TEIRendition.valid(property: "font-variant-numeric", value: "tabular-nums"))
    // A note over the type area's empty part keeps its measured, negative white.
    XCTAssertTrue(TEIRendition.valid(property: "margin-block-end", value: "-14.5em"))
    XCTAssertFalse(TEIRendition.valid(property: "padding", value: "-1em"))
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("font-variant-numeric:oldstyle-nums")),
      "font-variant-numeric:oldstyle-nums;")
  }

  /// A display line shaped to its print (gnorium-python `base_tei._shape`, Hamlet Q1's title page,
  /// 2026-10-31): the face's width axis and one scale about its baseline, bounded; nothing else of a transform.
  func testADisplayLineIsShapedByItsWidthAxisAndOneScale() {
    XCTAssertTrue(TEIRendition.valid(property: "font-stretch", value: "62.5%"))
    XCTAssertFalse(TEIRendition.valid(property: "font-stretch", value: "40%"))
    XCTAssertFalse(TEIRendition.valid(property: "font-stretch", value: "condensed"))
    XCTAssertTrue(TEIRendition.valid(property: "transform", value: "translatey(-0.1737em)scale(1.4477)"))
    XCTAssertTrue(TEIRendition.valid(property: "transform", value: "translatey(-0.1467em)scale(1.2214,1.3785)"))
    XCTAssertFalse(TEIRendition.valid(property: "transform", value: "scale(1.2)"))
    XCTAssertFalse(TEIRendition.valid(property: "transform", value: "translatey(-0.1em)scale()"))
    XCTAssertFalse(TEIRendition.valid(property: "transform", value: "translatey(-0.1em)scale(9)"))
    XCTAssertFalse(TEIRendition.valid(property: "transform", value: "translatey(-0.1em)scale(9,1)"))
    XCTAssertFalse(TEIRendition.valid(property: "transform", value: "translatey(-0.1em)scale(1,1,1)"))
    XCTAssertFalse(TEIRendition.valid(property: "transform", value: "translatey(-0.1em)rotate(5deg)"))
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("font-stretch:62.5%;transform:translateY(-0.1737em)scale(1.4477)")),
      "font-stretch:62.5%;transform:translatey(-0.1737em)scale(1.4477);")
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("font-stretch:62.5%;transform:translateY(-0.1467em)scale(1.2214,1.3785)")),
      "font-stretch:62.5%;transform:translatey(-0.1467em)scale(1.2214,1.3785);")
  }

  /// A tracked box is set past its end by its letter-spacing, the space
  /// CSS leaves after its last letter, so a centered or right-set tracked
  /// line stands on its ink (Hamlet Q1 p. 3's "HAMLET", user, 2026-10-30);
  /// a declared end margin is kept beside it.
  func testATrackedBoxIsSetPastItsEndByItsLetterSpacing() throws {
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("font-size:2em;letter-spacing:0.576em")),
      "font-size:2em;letter-spacing:0.576em;margin-inline-end:-0.576em;")
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("letter-spacing:0.5em;margin-inline-end:2em")),
      "letter-spacing:0.5em;margin-inline-end:1.5em;")
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("letter-spacing:2px;margin-inline-end:1em")),
      "letter-spacing:2px;margin-inline-end:calc(1em - 2px);")
    // Condensed type ends short of its box the other way.
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("letter-spacing:-0.02em")),
      "letter-spacing:-0.02em;margin-inline-end:0.02em;")
    // None, or none drawn: nothing to make good.
    XCTAssertEqual(TEIRendition.css(from: TEIRendition.tokens("letter-spacing:0em")), "letter-spacing:0em;")
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("letter-spacing:0.5em"), excluding: ["margin-inline-end"]),
      "letter-spacing:0.5em;")
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("letter-spacing:0.5em;font-size:2em"), only: ["font-size"]),
      "font-size:2em;")
    // A rendered line: its block's tracking made good once, on the box
    // it is drawn in.
    let xml = ##"<TEI><teiHeader><encodingDesc><tagsDecl><rendition xml:id="tracking-1" scheme="css">letter-spacing:0.576em</rendition></tagsDecl></encodingDesc></teiHeader><text><body><pb n="1" facs="https://example.org/page/full/max/0/default.jpg"/><ab rendition="#tracking-1" rend="align(center)">HAMLET<lb/></ab></body></text></TEI>"##
    let line = try XCTUnwrap(TEIRenderer.pages(in: xml).first?.lines.first)
    XCTAssertTrue(TEIRendition.css(from: line.rend).hasSuffix("letter-spacing:0.576em;margin-inline-end:-0.576em;"))
  }

  /// The work's type area's rendition keeps its body type in the scans' pixels
  /// and its lengths in that em, whatever a page's text may write.
  func testTheWorksTypeAreaKeepsItsBodyTypeAndMargin() {
    let typeArea = TEIWorkTypeArea(body: 44.78, measure: 54.8, height: 64.86, head: 4.07, foot: 4.07, inner: 4.07, outer: 4.07)
    let rendition = TEIRendition.typeAreaRendition(typeArea)
    XCTAssertEqual(
      rendition,
      #"<rendition xml:id="text-block" scheme="css" selector="text">font-size:44.78px;inline-size:54.8em;block-size:64.86em;margin:4.07em</rendition>"#)
    let document = "<TEI><teiHeader><encodingDesc><tagsDecl>" + rendition
      + "</tagsDecl></encodingDesc></teiHeader><text><body><pb n=\"1\" facs=\"https://example.org/a.jpg\"/><p>A</p></body></text></TEI>"
    let read = try! XCTUnwrap(TEIRenderer.pages(in: document).first).renditions
    XCTAssertEqual(TEIRendition.typeArea(in: read), typeArea)
    XCTAssertTrue(TEIRendition.header(read).contains(">font-size:44.78px;inline-size:54.8em;block-size:64.86em;margin:4.07em<"))
    // The scans' width in that em, where it is declared (the book's one em).
    let wide = TEIWorkTypeArea(body: 44.78, measure: 54.8, height: 64.86, head: 4.07, foot: 4.07, inner: 4.07, outer: 4.07, width: 61.45)
    XCTAssertTrue(TEIRendition.typeAreaRendition(wide).hasSuffix("margin:4.07em;max-inline-size:61.45em</rendition>"))
    // The leaf's four margins (user, 2026-10-28), a recto's: head, right (its
    // outer), foot, left (its inner), as gnorium-python declares them, read back.
    let leaf = TEIWorkTypeArea(body: 44.78, measure: 54.8, height: 64.86, head: 7.3, foot: 11.5, inner: 10.4, outer: 12.7)
    let declared = TEIRendition.typeAreaRendition(leaf)
    XCTAssertTrue(declared.contains("margin:7.3em 12.7em 11.5em 10.4em<"))
    let fourSided = "<TEI><teiHeader><encodingDesc><tagsDecl>" + declared
      + "</tagsDecl></encodingDesc></teiHeader><text><body><pb n=\"1\" facs=\"https://example.org/a.jpg\"/><p>A</p></body></text></TEI>"
    let leafRead = try! XCTUnwrap(TEIRenderer.pages(in: fourSided).first).renditions
    XCTAssertEqual(TEIRendition.typeArea(in: leafRead), leaf)
    XCTAssertTrue(TEIRendition.header(leafRead).contains(";margin:7.3em 12.7em 11.5em 10.4em<"))
    let wideDocument = "<TEI><teiHeader><encodingDesc><tagsDecl>" + TEIRendition.typeAreaRendition(wide)
      + "</tagsDecl></encodingDesc></teiHeader><text><body><pb n=\"1\" facs=\"https://example.org/a.jpg\"/><p>A</p></body></text></TEI>"
    let wideRead = try! XCTUnwrap(TEIRenderer.pages(in: wideDocument).first).renditions
    XCTAssertEqual(TEIRendition.typeArea(in: wideRead), wide)
    // Without its body type, no type area.
    XCTAssertNil(TEIRendition.typeArea(in: [TEIRendition.typeAreaID: "css:inline-size=35.2em css:block-size=44.72em"]))
  }

  func testDivisionStyleCascadesToItsParagraphs() {
    let lines = TEIRenderer.lines(
      in: #"<div style="font-size:0.75em;line-height:1.35;margin-inline-start:2em;text-indent:2em"><p rend="align(justify)">One<lb/>two</p><p style="font-size:0.8em;margin-inline-start:1em">Three</p></div>"#)
    XCTAssertEqual(lines[0].rend, "css:font-size=0.75em css:line-height=1.35 css:margin-inline-start=2em css:text-indent=2em align(justify)")
    XCTAssertEqual(lines[1].rend, lines[0].rend)
    // em counts the paragraph's own font, 0.8 of the division's: the
    // division's 2em margin and indent are 2.5 of its em.
    XCTAssertEqual(lines[2].rend, "css:font-size=0.6em css:line-height=1.35 css:margin-inline-start=3.5em css:text-indent=2.5em")
  }

  /// A witness's type scale (gnorium-python `type_scale`): steps in rem,
  /// the body type, declared in the header and referenced by `@rendition`.
  /// A step is one size wherever it stands: inside a block set at 0.8em, a
  /// 1.2rem paragraph is 1.5 of its em and computes to 1.2em of the page,
  /// its 1.8rem leading and 0.6rem indent counted in its own font.
  func testScaleStepsInRemAreTheBodyTypeWhereverTheyStand() throws {
    XCTAssertTrue(TEIRendition.valid(property: "line-height", value: "1.8rem"))
    // A relative line-height's bounds at the font-size bounds (three times six).
    XCTAssertTrue(TEIRendition.valid(property: "line-height", value: "13rem"))
    XCTAssertFalse(TEIRendition.valid(property: "line-height", value: "19rem"))
    let header = ##"<teiHeader><encodingDesc><tagsDecl><rendition xml:id="size-1" scheme="css">font-size:1.2rem</rendition><rendition xml:id="leading-1" scheme="css">line-height:1.8rem</rendition><rendition xml:id="indent-1" scheme="css">text-indent:0.6rem</rendition></tagsDecl></encodingDesc></teiHeader>"##
    let xml = ##"<TEI>"## + header + ##"<text><body><pb n="1" facs="https://example.org/page/full/max/0/default.jpg"/><div style="font-size:0.8em"><p rendition="#size-1 #leading-1 #indent-1">Step<lb/></p></div><p rendition="#size-1">Top<lb/></p></body></text></TEI>"##
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    XCTAssertEqual(page.lines.map(\.rend), [
      "css:font-size=1.2em css:line-height=1.5em css:text-indent=0.5em", "css:font-size=1.2em",
    ])
    XCTAssertTrue(TEIRendition.header(page.renditions).contains(##"<rendition xml:id="leading-1" scheme="css">line-height:1.8rem;</rendition>"##))
  }

  /// The type size's bounds hold of the size the cascade computes, not
  /// only of each written value: 0.5em inside 0.7em is 0.35em of the page,
  /// below its 0.5em, and is no size (the paragraph keeps the division's).
  func testComputedFontSizeIsBounded() {
    // Up to six times the body: a title page's display type (Hamlet Q1's "HAMLET", 4.05).
    XCTAssertEqual(TEIRendition.fontSizes, 0.5...6)
    XCTAssertEqual(TEIRendition.cascade("css:font-size=0.7em", "css:font-size=0.5em"), "css:font-size=0.7em")
    XCTAssertEqual(TEIRendition.cascade("css:font-size=0.7em", "css:font-size=0.8em"), "css:font-size=0.56em")
    XCTAssertEqual(TEIRendition.cascade("css:font-size=3em", "css:font-size=250%"), "css:font-size=3em")
    XCTAssertEqual(TEIRendition.cascade("css:font-size=3em", "css:font-size=150%"), "css:font-size=4.5em")
    XCTAssertEqual(TEIRendition.cascade("css:font-size=10px", "css:font-size=0.8em"), "css:font-size=8px")
    XCTAssertEqual(TEIRendition.cascade("css:font-size=10px", "css:font-size=0.7em"), "css:font-size=10px")
    XCTAssertEqual(TEIRendition.fontSize(of: "css:font-size=12px"), 0.75)
    XCTAssertEqual(TEIRendition.fontSize(of: "css:font-size=9pt"), 0.75)
    XCTAssertEqual(TEIRendition.fontSize(of: "align(center)"), 1)
    let lines = TEIRenderer.lines(in: #"<div style="font-size:0.7em"><p style="font-size:0.5em">Small</p></div>"#)
    XCTAssertEqual(lines.first?.rend, "css:font-size=0.7em")
  }

  /// A division's margin before it is its first block's, its margin after
  /// it its last block's; a block between them takes neither.
  func testDivisionBlockMarginsAtItsEdges() {
    let lines = TEIRenderer.lines(
      in: #"<div style="margin-block-start:3em;margin-block-end:1em"><head>A</head><p>B</p><p style="margin-block-end:2em">C</p></div>"#)
    XCTAssertEqual(lines.map(\.rend), ["css:margin-block-start=3em", "", "css:margin-block-end=2em"])
    let collapsed = TEIRenderer.lines(in: #"<div style="margin-block-end:3em"><p>A</p><p style="margin-block-end:2em">B</p></div>"#)
    XCTAssertEqual(collapsed.last?.rend, "css:margin-block-end=3em")
  }

  func testPrintedRuleColumnsBoxAndPhraseStyle() throws {
    let rule = TEIRenderer.lines(in: #"<p>A</p><milestone unit="section" rend="rule align(center)" style="inline-size:12em"/><p>B</p>"#)
    guard case .rule = rule[1].kind else { return XCTFail("no rule") }
    XCTAssertEqual(rule[1].rend, "rule align(center) css:inline-size=12em")
    let note = TEIRenderer.lines(
      in: #"<note place="foot" rend="align(justify)" style="font-size:0.5em;column-gap:2em;margin-inline-start:1em"><cb/>One<lb/><cb/>Two</note>"#)
    XCTAssertEqual(note.map(\.column), [1, 2])
    XCTAssertEqual(TEIRendition.columnGap(of: note[0].columnRend), "1em")
    XCTAssertEqual(TEIRendition.columnMargins(of: note[0].columnRend), "padding-inline-start:0.5em;")
    XCTAssertEqual(TEIRendition.inColumns(note[0].rend, of: note[0].columnRend), "align(justify) css:font-size=0.5em css:column-gap=2em")
    let boxed = TEIRenderer.lines(
      in: #"<note type="binding" subtype="edition" style="border-style:solid;padding:1em;inline-size:20em;margin-inline-start:8em"><p rend="color(blue)" style="font-size:0.5em">Gift</p></note>"#)
    XCTAssertEqual(boxed[0].boxes, ["css:border-style=solid css:padding=1em css:inline-size=20em css:margin-inline-start=8em"])
    XCTAssertEqual(boxed[0].rend, "color(blue) css:font-size=0.5em")
    // A run of lines on a ground of its own (user, 2026-10-25: a shaded
    // box, gnorium-python `base_tei.fills`): its rendition's
    // `background-color` and its inset box its lines, drawn as encoded;
    // a color that is no "#rrggbb" is none, and the run after it is no
    // part of it.
    let filled = TEIRenderer.lines(
      in: ##"<TEI><teiHeader><encodingDesc><tagsDecl><rendition xml:id="fill-d7e4f3" scheme="css">background-color:#D7E4F3</rendition></tagsDecl></encodingDesc></teiHeader><text><body><ab rendition="#fill-d7e4f3" rend="color(red)" style="padding:1em"><lb/>Boxed<lb/>lines</ab><ab><lb/>After</ab><ab style="background-color:blue"><lb/>Plain</ab></body></text></TEI>"##)
    XCTAssertEqual(filled.map(\.text), ["Boxed", "lines", "After", "Plain"])
    XCTAssertEqual(filled[0].boxes, ["css:background-color=#d7e4f3 css:padding=1em"])
    XCTAssertEqual(filled[1].boxes, filled[0].boxes)
    XCTAssertEqual(filled[2].boxes, [])
    XCTAssertEqual(filled[3].boxes, [])
    // The page's own pair on its <pb> (its ground, its default ink's
    // class) is the theme's: no box and no color on any line.
    let cover = TEIRenderer.lines(
      in: ##"<TEI><teiHeader><encodingDesc><tagsDecl><rendition xml:id="ground-1c2230" scheme="css">background-color:#1c2230</rendition></tagsDecl></encodingDesc></teiHeader><text><body><pb n="Front cover" rendition="#ground-1c2230" rend="color(yellow)"/><lb/>HAMLET</body></text></TEI>"##)
    XCTAssertTrue(cover.allSatisfy { $0.boxes.isEmpty && !$0.rend.contains("color") })
    // An ink is its class (`color(NAME)`, user, 2026-10-29), never a
    // sampled shade: a rendition's `color` is no part of the grammar, and
    // a line it points to is drawn in the page's ink.
    let sampled = TEIRenderer.lines(
      in: ##"<TEI><teiHeader><encodingDesc><tagsDecl><rendition xml:id="ink-b03a2e" scheme="css">color:#b03a2e</rendition></tagsDecl></encodingDesc></teiHeader><text><body><p rendition="#ink-b03a2e">RUBRIC</p><p rend="color(red)">RUBRIC</p></body></text></TEI>"##)
    XCTAssertFalse(sampled[0].rend.contains("color"))
    XCTAssertEqual(sampled[1].rend, "color(red)")
    XCTAssertFalse(TEIRendition.valid(property: "color", value: "#b03a2e"))
    XCTAssertTrue(TEIRendition.drawsBox("css:background-color=#d7e4f3"))
    XCTAssertFalse(TEIRendition.valid(property: "background-color", value: "#d7e4f"))
    let leader = TEIRenderer.lines(in: #"<p style="letter-spacing:0.05em">Title <pc style="word-spacing:2.5em">. . .</pc></p>"#)
    XCTAssertEqual(leader[0].rend, "css:letter-spacing=0.05em")
    XCTAssertEqual(leader[0].runs.last?.rend, "css:word-spacing=2.5em")
  }

  /// A paragraph run on across a page break (`<p part="I|M|F">`): every
  /// line of it knows its part; a paragraph whole on its page has none.
  func testParagraphPartAcrossAPageBreak() {
    let lines = TEIRenderer.lines(in: #"<p>Whole<lb/>here.</p><p part="I">Runs<lb/>on</p>"#)
    XCTAssertEqual(lines.map(\.part), ["", "", "I", "I"])
  }

  /// The witness's renditions joined over a header's and its pages'
  /// (gnorium-python `type_scale.joined`, the reference): its
  /// `test_joined_is_the_header_xml_utilities_pins_for_the_skeat_pages`
  /// reads the same expected headers, written by Python from these pages.
  func testJoinedRenditionsMatchPythonForTheSkeatPages() throws {
    func fixture(_ name: String) throws -> String {
      let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "xml", subdirectory: "Fixtures/skeat"))
      return try String(contentsOf: url, encoding: .utf8)
    }
    let pages = try (1...10).map { try TEIRendition.renditions(of: fixture("canvas-\($0)")) }
    XCTAssertTrue(pages.allSatisfy { $0.contains(#"xml:id="gap-16""#) })
    XCTAssertEqual(TEIRendition.joined([""] + pages), try fixture("joined-blank"))
    let standing = try fixture("standing").trimmingCharacters(in: .whitespacesAndNewlines)
    let joined = TEIRendition.joined([standing] + pages)
    XCTAssertEqual(joined, try fixture("joined-standing"))
    // The standing type area and size-1 are kept; its size-7 and gap-5 stay
    // beside the pages' steps; what is no step goes.
    XCTAssertTrue(joined.hasPrefix(#"<rendition xml:id="text-block" scheme="css" selector="text">font-size:46.10px;"#))
    XCTAssertTrue(joined.contains("font-size:0.83rem") && joined.contains(#"xml:id="size-7""#) && joined.contains(#"xml:id="gap-5""#))
    XCTAssertFalse(joined.contains(#"xml:id="title""#) || joined.contains("gap-0"))
    // A page's header written again, formatted one element per line.
    let page = try fixture("canvas-5")
    let redeclared = TEIRendition.declaring(TEIRendition.renditions(of: page), in: page)
    XCTAssertEqual(TEIRendition.renditions(of: redeclared), pages[4])
    XCTAssertEqual(TEIRendition.declaring(pages[4], in: TEIRendition.declaring("", in: page)), redeclared)
    XCTAssertTrue(
      redeclared.hasPrefix(
        """
        <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader>
          <encodingDesc>
            <tagsDecl>
              <rendition xml:id="text-block"
        """))
  }

  /// A page's renditions joined into a document's header: added where it
  /// declares none, the document's kept where it does, and the document
  /// as it was when the page adds nothing.
  func testAPageRenditionsJoinTheDocumentHeader() {
    let typeArea = #"<rendition xml:id="text-block" scheme="css" selector="text">font-size:45.89px;inline-size:54.54em;block-size:75.62em;margin:3.99em</rendition>"#
    let size = #"<rendition xml:id="size-1" scheme="css">font-size:0.8251rem</rendition>"#
    let document = #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><fileDesc><titleStmt><title>T</title></titleStmt></fileDesc><encodingDesc><p>Joined.</p></encodingDesc></teiHeader><text><body><p>A</p></body></text></TEI>"#
    let joined = TEIRendition.joining(typeArea + size, into: document)
    XCTAssertEqual(TEIRendition.renditions(of: joined), typeArea + size)
    XCTAssertTrue(
      joined.contains(
        """
        <encodingDesc>
            <tagsDecl>
              \(typeArea)
              \(size)
            </tagsDecl><p>Joined.</p></encodingDesc>
        """))
    XCTAssertEqual(TEIRendition.joining(size, into: joined), joined)
    XCTAssertEqual(TEIRendition.joining("", into: document), document)
    let other = #"<rendition xml:id="size-1" scheme="css">font-size:0.9rem</rendition><rendition xml:id="gap-1" scheme="css">margin-block-start:0.7845rem</rendition>"#
    XCTAssertEqual(
      TEIRendition.renditions(of: TEIRendition.joining(other, into: joined)),
      typeArea + size + #"<rendition xml:id="gap-1" scheme="css">margin-block-start:0.7845rem</rendition>"#)
    // A document with no header is given one, formatted one element per line.
    XCTAssertEqual(
      TEIRendition.joining(size, into: "<TEI><text/></TEI>"),
      """
      <TEI><teiHeader>
        <encodingDesc>
          <tagsDecl>
            \(size)
          </tagsDecl>
        </encodingDesc>
      </teiHeader><text/></TEI>
      """)
    // Indented consistently with an explicated document's header, and
    // `TEIRendition.header(_:)` formatted one element per line.
    let explicated = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader>
          <fileDesc>
            <titleStmt>
              <title>T</title>
            </titleStmt>
          </fileDesc>
        </teiHeader>
        <text/>
      </TEI>
      """
    XCTAssertEqual(
      TEIRendition.declaring(typeArea + size, in: explicated),
      """
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader>
          <fileDesc>
            <titleStmt>
              <title>T</title>
            </titleStmt>
          </fileDesc>
          <encodingDesc>
            <tagsDecl>
              \(typeArea)
              \(size)
            </tagsDecl>
          </encodingDesc>
        </teiHeader>
        <text/>
      </TEI>
      """)
    XCTAssertEqual(
      TEIRendition.header(TEIRendition.declarations(of: "<tagsDecl>" + size + "</tagsDecl>")),
      """
      <teiHeader>
        <encodingDesc>
          <tagsDecl>
            <rendition xml:id="size-1" scheme="css">font-size:0.8251rem;</rendition>
          </tagsDecl>
        </encodingDesc>
      </teiHeader>
      """)
  }

  /// A page encoded under its own scale, laid into a document whose header
  /// numbers the witness's steps otherwise (a halftone's): each of its
  /// references names a rendition that declares what it was encoded with—
  /// the document's alike, else a new id—and its placement renditions
  /// (no step) join the header.
  func testAPageKeepsItsOwnSettingInADocumentNumberingOtherwise() {
    let document = #"<rendition xml:id="size-1" scheme="css">font-size:0.62rem</rendition><rendition xml:id="size-2" scheme="css">font-size:1rem</rendition><rendition xml:id="indent-1" scheme="css">text-indent:1.3373rem</rendition>"#
    let page = #"<rendition xml:id="size-2" scheme="css">font-size:0.62rem</rendition><rendition xml:id="size-3" scheme="css">font-size:1rem</rendition><rendition xml:id="indent-1" scheme="css">text-indent:1.5456rem</rendition><rendition xml:id="fw-header" scheme="css">text-align:center</rendition>"#
    let fragment = ##"<ab rendition="#size-3 #indent-1">A</ab><ab rendition="#size-2">B</ab><fw rendition="#fw-header" type="header">C</fw>"##
    let reconciled = TEIRendition.reconciled(page, fragment: fragment, with: document)
    // size-2 here is the document's size-1; size-3 the document's size-2
    // only by the same value (kept: the document lacks size-3); indent-1 a
    // new step.
    XCTAssertEqual(
      reconciled.fragment,
      ##"<ab rendition="#size-3 #indent-2">A</ab><ab rendition="#size-1">B</ab><fw rendition="#fw-header" type="header">C</fw>"##)
    XCTAssertTrue(reconciled.renditions.contains(#"<rendition xml:id="indent-2" scheme="css">text-indent:1.5456rem</rendition>"#))
    XCTAssertFalse(reconciled.renditions.contains(#"xml:id="size-2""#))
    let laid = TEIRendition.joining(
      reconciled.renditions, into: "<TEI><teiHeader><encodingDesc><tagsDecl>" + document + "</tagsDecl></encodingDesc></teiHeader><text/></TEI>")
    let declared = TEIRendition.declarations(of: laid)
    XCTAssertEqual(declared["fw-header"], "css:text-align=center")
    XCTAssertEqual(declared["indent-2"], "css:text-indent=1.5456rem")
    XCTAssertEqual(declared["size-2"], "css:font-size=1rem")
  }

  /// A document's head as the server reads it for a kept page (gnorium-server
  /// `ReaderPages.head`: its TEI up to its `<text>`'s opening tag, never
  /// closed) declares every rendition its header does: an arbitration of a
  /// kept page is checked in them (dev, 2026-11-10: Hamlet Q1 p. 5, handed its
  /// page's own renditions alone, read #track-roman as unresolved).
  func testADocumentsUnclosedHeadDeclaresItsRenditions() {
    let head = #"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><fileDesc><titleStmt><title>Hamlet</title></titleStmt></fileDesc><encodingDesc><tagsDecl><rendition xml:id="size-4" scheme="css">font-size:0.999rem</rendition><rendition xml:id="track-roman" scheme="css">letter-spacing:-0.0291em</rendition><rendition xml:id="align-center-2" scheme="css">margin-inline-start:4.4752em</rendition></tagsDecl></encodingDesc></teiHeader><text xml:lang="en">
      """#
    let declared = TEIRendition.declarations(of: head)
    XCTAssertEqual(declared["track-roman"], "css:letter-spacing=-0.0291em")
    XCTAssertEqual(declared["align-center-2"], "css:margin-inline-start=4.4752em")
    XCTAssertEqual(declared["size-4"], "css:font-size=0.999rem")
  }

  /// A scale step numbered `Int.max` cannot trap on `Int.max + 1` when
  /// reconciling a conflicting step id from an incoming page.
  func testReconcilingStepAtIntMaxDoesNotOverflow() {
    let maxID = "size-\(Int.max)"
    let document =
      #"<rendition xml:id="size-1" scheme="css">font-size:0.8rem</rendition>"#
      + #"<rendition xml:id="\#(maxID)" scheme="css">font-size:0.62rem</rendition>"#
    let page = #"<rendition xml:id="\#(maxID)" scheme="css">font-size:1.25rem</rendition>"#
    let fragment = ##"<ab rendition="#\##(maxID)">Title</ab>"##
    let reconciled = TEIRendition.reconciled(page, fragment: fragment, with: document)
    XCTAssertEqual(reconciled.fragment, ##"<ab rendition="#size-2">Title</ab>"##)
    XCTAssertTrue(
      reconciled.renditions.contains(#"<rendition xml:id="size-2" scheme="css">font-size:1.25rem</rendition>"#),
      reconciled.renditions)

    // When only `size-Int.max` is taken, allocation wraps cleanly to `size-1`.
    let onlyMaxDoc = #"<rendition xml:id="\#(maxID)" scheme="css">font-size:0.62rem</rendition>"#
    let wrapped = TEIRendition.reconciled(page, fragment: fragment, with: onlyMaxDoc)
    XCTAssertEqual(wrapped.fragment, ##"<ab rendition="#size-1">Title</ab>"##)
    XCTAssertTrue(
      wrapped.renditions.contains(#"<rendition xml:id="size-1" scheme="css">font-size:1.25rem</rendition>"#),
      wrapped.renditions)
  }

  /// Tabs, newlines, and runs of whitespace inside a type-area `margin:`
  /// shorthand must normalize cleanly to comma-separated lengths without
  /// truncating the four-sided margin token.
  func testTypeAreaMarginHandlesTabsNewlinesAndRepeatedSpaces() throws {
    let header = #"""
      <TEI><teiHeader><encodingDesc><tagsDecl>
        <rendition xml:id="text-block" scheme="css" selector="text">
          font-size:20px; inline-size:40em; block-size:60em;
          margin: 1.5em	2.5em
          3.5em   4.5em
        </rendition>
      </tagsDecl></encodingDesc></teiHeader><text><body/></text></TEI>
      """#
    let declarations = TEIRendition.declarations(of: header)
    let area = try XCTUnwrap(TEIRendition.typeArea(in: declarations))
    XCTAssertEqual(area.head, 1.5, accuracy: 1e-9)
    XCTAssertEqual(area.outer, 2.5, accuracy: 1e-9)
    XCTAssertEqual(area.foot, 3.5, accuracy: 1e-9)
    XCTAssertEqual(area.inner, 4.5, accuracy: 1e-9)
  }

  /// Logical per-side border styles and named `border-color` (strictly the 13
  /// canonical ISCC–NBS ink names) validate, draw boxes, stay on the box
  /// without leaking to inner lines, and round-trip through `serializeHeader`.
  func testLogicalPerSideBorderStylesAndNamedBorderColor() throws {
    let expectedStyles: Set<String> = [
      "border-style",
      "border-inline-style",
      "border-block-style",
      "border-inline-start-style",
      "border-inline-end-style",
      "border-block-start-style",
      "border-block-end-style",
    ]
    XCTAssertEqual(TEIRendition.borderStyleProperties, expectedStyles)
    for property in expectedStyles.union(["border-color"]) {
      XCTAssertTrue(TEIRendition.properties.contains(property), "Missing \(property) in TEIRendition.properties")
      XCTAssertTrue(TEIRendition.boxProperties.contains(property), "Missing \(property) in TEIRendition.boxProperties")
    }

    for property in expectedStyles {
      for allowed in ["none", "solid", "double", "dotted", "dashed"] {
        XCTAssertTrue(TEIRendition.valid(property: property, value: allowed), "\(property):\(allowed)")
      }
      for rejected in ["groove", "ridge", "inset", "2px", ""] {
        XCTAssertFalse(TEIRendition.valid(property: property, value: rejected), "\(property):\(rejected)")
      }
      XCTAssertTrue(TEIRendition.drawsBox("css:\(property)=solid"), property)
      XCTAssertTrue(TEIRendition.drawsBox("css:\(property)=double"), property)
      XCTAssertFalse(TEIRendition.drawsBox("css:\(property)=none"), property)
    }

    // Named `border-color` accepts every canonical ink name and rejects hex or arbitrary keywords.
    XCTAssertEqual(TEIRenderer.inks.count, 13)
    for ink in TEIRenderer.inks {
      XCTAssertTrue(TEIRendition.valid(property: "border-color", value: ink), "border-color:\(ink)")
    }
    for rejected in ["#ff0000", "#d7e4f3", "crimson", "darkred", "grey", "currentcolor", "transparent", "rgb(255,0,0)", "RED", ""] {
      XCTAssertFalse(TEIRendition.valid(property: "border-color", value: rejected), "border-color:\(rejected)")
    }

    // `border-color` alone draws no box; a non-none per-side border style overrides `border-style:none`.
    XCTAssertFalse(TEIRendition.drawsBox("css:border-color=red"))
    XCTAssertFalse(TEIRendition.drawsBox("css:border-inline-start-style=none css:border-inline-end-style=none"))
    XCTAssertTrue(TEIRendition.drawsBox("css:border-style=none css:border-inline-start-style=double"))

    let frameTokens = TEIRendition.tokens(
      "border-inline-start-style:double;border-inline-end-style:double;border-color:Red;padding-inline:0.4em;border-color:#ff0000;font-size:1.2em")
    XCTAssertEqual(
      frameTokens,
      "css:border-inline-start-style=double css:border-inline-end-style=double css:border-color=red css:padding-inline=0.4em css:font-size=1.2em")

    let boxOnly = TEIRendition.box(of: frameTokens)
    let boxTokens = Set(boxOnly.split(whereSeparator: \.isWhitespace).map(String.init))
    XCTAssertTrue(boxTokens.contains("css:border-inline-start-style=double"))
    XCTAssertTrue(boxTokens.contains("css:border-inline-end-style=double"))
    XCTAssertTrue(boxTokens.contains("css:border-color=red"))
    XCTAssertTrue(boxTokens.contains("css:padding-inline=0.48em"))
    XCTAssertFalse(boxOnly.contains("font-size"))

    let insideOnly = TEIRendition.inside(box: frameTokens)
    XCTAssertEqual(insideOnly, "css:font-size=1.2em")

    let declaration = TEIRendition.tokens(
      "border-inline-start-style:double;border-inline-end-style:double;border-color:red;padding-inline:0.4em")
    let header = TEIRendition.serializeHeader(["frame-red": declaration])
    XCTAssertTrue(
      header.contains(
        #"<rendition xml:id="frame-red" scheme="css">border-inline-start-style:double;border-inline-end-style:double;border-color:red;padding-inline:0.4em;</rendition>"#),
      header)
    XCTAssertEqual(TEIRendition.declarations(of: header)["frame-red"], declaration)
  }

  /// A framed `<ab>` with red per-side double borders keeps `border-color` on
  /// its box without coloring inner black lines, while inline `<hi rend="color(red)">`
  /// wrapping `<w facs>` or `<pc facs>` colors only those runs and preserves zone links.
  func testFramedBlockBorderColorDoesNotBleedAndInlineColoredTokensKeepZones() throws {
    let xml = ##"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="frame-red" scheme="css">border-inline-start-style:double;border-inline-end-style:double;border-color:red;padding-inline:0.4em</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <facsimile>
          <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
            <graphic url="https://example.org/iiif/1/full/max/0/default.jpg"/>
            <zone xml:id="z1" ulx="200" uly="100" lrx="230" lry="130"/>
            <zone xml:id="z2" ulx="240" uly="100" lrx="270" lry="130"/>
          </surface>
        </facsimile>
        <text><body>
          <pb n="1" facs="https://example.org/iiif/1/full/max/0/default.jpg"/>
          <ab rendition="#frame-red"><lb/>Black text <hi rend="color(red)"><w facs="#z1">॥</w></hi> <hi rend="color(red)"><pc facs="#z2">॥</pc></hi> tail</ab>
        </body></text>
      </TEI>
      """##
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml, marksWords: true).first)
    let line = try XCTUnwrap(page.lines.first)
    let boxString = try XCTUnwrap(line.boxes.first)
    XCTAssertEqual(line.boxes.count, 1)
    let boxTokens = Set(boxString.split(whereSeparator: \.isWhitespace).map(String.init))
    XCTAssertTrue(boxTokens.contains("css:border-inline-start-style=double"))
    XCTAssertTrue(boxTokens.contains("css:border-inline-end-style=double"))
    XCTAssertTrue(boxTokens.contains("css:border-color=red"))
    XCTAssertTrue(boxTokens.contains("css:padding-inline=0.4em"))
    XCTAssertFalse(boxString.contains("color("))
    XCTAssertEqual(line.rend, "")

    let nonSpaceRuns = line.runs.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    let blackRuns = nonSpaceRuns.filter { $0.text != "॥" }
    XCTAssertEqual(blackRuns.map(\.text), ["Black", "text", "tail"])
    XCTAssertTrue(blackRuns.allSatisfy { $0.rend.isEmpty })

    let redRuns = nonSpaceRuns.filter { $0.text == "॥" }
    XCTAssertEqual(redRuns.count, 2)
    XCTAssertTrue(redRuns.allSatisfy { $0.rend == "color(red)" && $0.word != nil })

    let words = TEIRenderer.words(of: page)
    let dandas = words.filter { $0.surface == "॥" }
    XCTAssertEqual(dandas.count, 2)
    XCTAssertEqual(dandas.map(\.zones), [["z1"], ["z2"]])
  }

  /// Logical axis and per-side `border-*-color` properties validate strictly
  /// against the 13 canonical inks, stay on the block's box without bleeding to
  /// descendants, and round-trip through `<rendition>` headers for pothi frames.
  func testLogicalBorderColorPropertiesValidateBoxAndRenderPothiFrame() throws {
    let logicalBorderColors = [
      "border-inline-color", "border-block-color",
      "border-inline-start-color", "border-inline-end-color",
      "border-block-start-color", "border-block-end-color",
    ]
    XCTAssertTrue(TEIRendition.borderColorProperties.contains("border-color"))
    for property in logicalBorderColors {
      XCTAssertTrue(TEIRendition.properties.contains(property), "missing from properties: \(property)")
      XCTAssertTrue(TEIRendition.borderColorProperties.contains(property), "missing from borderColorProperties: \(property)")
      XCTAssertTrue(TEIRendition.boxProperties.contains(property), "missing from boxProperties: \(property)")
      for ink in TEIRenderer.inks {
        XCTAssertTrue(TEIRendition.valid(property: property, value: ink), "\(property):\(ink)")
      }
      for rejected in ["#ff0000", "crimson", "currentcolor", "transparent", "RED", ""] {
        XCTAssertFalse(TEIRendition.valid(property: property, value: rejected), "\(property):\(rejected)")
      }
      XCTAssertFalse(TEIRendition.drawsBox("css:\(property)=red"), "color alone draws no box: \(property)")
    }

    let pothiCSS = "border-inline-style:double;border-inline-color:red;border-block-start-style:solid;border-block-start-color:blue;padding-inline:0.4em;border-inline-end-color:#cc0000;font-size:1.1em"
    let tokens = TEIRendition.tokens(pothiCSS)
    let tokenSet = Set(tokens.split(whereSeparator: \.isWhitespace).map(String.init))
    XCTAssertTrue(tokenSet.contains("css:border-inline-style=double"))
    XCTAssertTrue(tokenSet.contains("css:border-inline-color=red"))
    XCTAssertTrue(tokenSet.contains("css:border-block-start-style=solid"))
    XCTAssertTrue(tokenSet.contains("css:border-block-start-color=blue"))
    XCTAssertTrue(tokenSet.contains("css:padding-inline=0.4em"))
    XCTAssertTrue(tokenSet.contains("css:font-size=1.1em"))
    XCTAssertFalse(tokens.contains("border-inline-end-color"))

    let boxTokens = Set(TEIRendition.box(of: tokens).split(whereSeparator: \.isWhitespace).map(String.init))
    XCTAssertTrue(boxTokens.contains("css:border-inline-style=double"))
    XCTAssertTrue(boxTokens.contains("css:border-inline-color=red"))
    XCTAssertTrue(boxTokens.contains("css:border-block-start-style=solid"))
    XCTAssertTrue(boxTokens.contains("css:border-block-start-color=blue"))
    XCTAssertFalse(boxTokens.contains("css:font-size=1.1em"))
    XCTAssertEqual(TEIRendition.inside(box: tokens), "css:font-size=1.1em")

    // Block cascade never leaks logical border colors onto child blocks.
    let childCascaded = TEIRendition.cascade(tokens, "", .block(first: true))
    XCTAssertEqual(childCascaded, "css:font-size=1.1em")

    // Round-trip via `<rendition>` header serialization.
    let pothiDecl = TEIRendition.tokens(
      "border-inline-start-style:double;border-inline-end-style:double;border-inline-start-color:red;border-inline-end-color:red;padding-inline:0.4em")
    let header = TEIRendition.serializeHeader(["pothi-frame": pothiDecl])
    XCTAssertEqual(TEIRendition.declarations(of: header)["pothi-frame"], pothiDecl)

    // End-to-end rendering of a pothi page framed by red vertical margin rules.
    let xml = ##"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="pothi-frame" scheme="css">border-inline-style:double;border-inline-color:red;padding-inline:0.4em</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <text><body>
          <pb n="1r" facs="https://example.org/iiif/1/full/max/0/default.jpg"/>
          <div rendition="#pothi-frame"><ab><lb/>श्रीगणेशाय नमः</ab></div>
          <fw type="pageNum">१</fw>
        </body></text>
      </TEI>
      """##
    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    XCTAssertEqual(page.lines.count, 2)
    let framedBox = Set(try XCTUnwrap(page.lines[0].boxes.first).split(whereSeparator: \.isWhitespace).map(String.init))
    XCTAssertTrue(framedBox.contains("css:border-inline-style=double"))
    XCTAssertTrue(framedBox.contains("css:border-inline-color=red"))
    XCTAssertTrue(framedBox.contains("css:padding-inline=0.4em"))
    XCTAssertEqual(page.lines[0].rend, "")
    XCTAssertTrue(page.lines[1].boxes.isEmpty)
  }

  /// CSS `direction` (`ltr`, `rtl`) validates alongside `writing-mode`, so
  /// calibration's RTL `<rendition xml:id="writing-direction" selector="text">direction:rtl</rendition>`
  /// and mixed-script block renditions parse, cascade, and serialize cleanly.
  func testDirectionPropertyValidatesCascadesAndRoundTrips() throws {
    XCTAssertTrue(TEIRendition.properties.contains("direction"))
    XCTAssertTrue(TEIRendition.valid(property: "direction", value: "ltr"))
    XCTAssertTrue(TEIRendition.valid(property: "direction", value: "rtl"))
    for rejected in ["auto", "ttb", "RTL", "LTR", "initial", ""] {
      XCTAssertFalse(TEIRendition.valid(property: "direction", value: rejected), "direction:\(rejected)")
    }

    XCTAssertEqual(
      TEIRendition.tokens("direction:RTL;writing-mode:horizontal-tb;direction:auto"),
      "css:direction=rtl css:writing-mode=horizontal-tb")
    XCTAssertEqual(
      TEIRendition.css(from: TEIRendition.tokens("direction:rtl")),
      "direction:rtl;")

    // Block cascade inherits `direction` onto child blocks and allows inner overrides.
    XCTAssertEqual(TEIRendition.cascade("css:direction=rtl", "", .block(first: true)), "css:direction=rtl")
    XCTAssertEqual(TEIRendition.cascade("css:direction=rtl", "css:direction=ltr", .block(first: false)), "css:direction=ltr")
    XCTAssertEqual(TEIRendition.cascade("css:direction=rtl", "italic", .inline), "css:direction=rtl italic")

    // Calibration RTL `<rendition xml:id="writing-direction" selector="text">direction:rtl</rendition>`
    // parses cleanly, passes through `kept(...)`, and supports mixed-script block overrides.
    let xml = ##"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc><tagsDecl>
          <rendition xml:id="writing-direction" scheme="css" selector="text">direction:rtl</rendition>
          <rendition xml:id="latin-block" scheme="css">direction:ltr</rendition>
        </tagsDecl></encodingDesc></teiHeader>
        <text><body>
          <pb n="1" facs="https://example.org/iiif/1/full/max/0/default.jpg"/>
          <div rendition="#writing-direction">
            <p><lb/>سلام</p>
            <p rendition="#latin-block"><lb/>Salve</p>
          </div>
        </body></text>
      </TEI>
      """##
    let declared = TEIRendition.declarations(of: xml)
    XCTAssertEqual(declared["writing-direction"], "css:direction=rtl")
    XCTAssertEqual(declared["latin-block"], "css:direction=ltr")

    let kept = TEIRendition.kept([TEIRendition.renditions(of: xml)])
    XCTAssertTrue(kept.contains(#"xml:id="writing-direction""#), kept)
    XCTAssertTrue(kept.contains("direction:rtl"), kept)

    let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
    XCTAssertEqual(page.lines.count, 2)
    XCTAssertEqual(page.lines[0].rend, "css:direction=rtl")
    XCTAssertEqual(page.lines[1].rend, "css:direction=ltr")
    XCTAssertEqual(TEIRendition.css(from: page.lines[0].rend), "direction:rtl;")
    XCTAssertEqual(TEIRendition.css(from: page.lines[1].rend), "direction:ltr;")

    let serialized = TEIRendition.serializeHeader(["writing-direction": "css:direction=rtl"])
    XCTAssertTrue(
      serialized.contains(#"<rendition xml:id="writing-direction" scheme="css">direction:rtl;</rendition>"#),
      serialized)
    XCTAssertEqual(TEIRendition.declarations(of: serialized)["writing-direction"], "css:direction=rtl")
  }

  func testMultipleTagsDeclContainersAreCollectedAndMergedWithoutDataLoss() {
    let xml = ##"""
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><encodingDesc>
          <tagsDecl xml:id="td-first">
            <namespace name="http://www.tei-c.org/ns/1.0"><tagUsage gi="p" occurs="1"/></namespace>
            <rendition xml:id="size-1" scheme="css">font-size:1.25rem</rendition>
          </tagsDecl>
          <tagsDecl xml:id="td-second">
            <rendition xml:id="note-style" scheme="css">letter-spacing:0.1em</rendition>
          </tagsDecl>
        </encodingDesc></teiHeader>
        <text><body>
          <pb facs="https://example.org/iiif/td/full/max/0/default.jpg"/>
          <p rendition="#size-1 #note-style">Body</p>
        </body></text>
      </TEI>
      """##
    let initial = TEIRendition.declarations(of: xml)
    XCTAssertEqual(initial["size-1"], "css:font-size=1.25rem")
    XCTAssertEqual(initial["note-style"], "css:letter-spacing=0.1em")

    let extra = #"<rendition xml:id="extra-style" scheme="css">text-indent:2em</rendition>"#
    let merged = TEIRendition.joining(extra, into: xml)
    let after = TEIRendition.declarations(of: merged)
    XCTAssertEqual(after["size-1"], "css:font-size=1.25rem")
    XCTAssertEqual(after["note-style"], "css:letter-spacing=0.1em")
    XCTAssertEqual(after["extra-style"], "css:text-indent=2em")
    XCTAssertTrue(merged.contains(#"<tagsDecl xml:id="td-first">"#), merged)
    XCTAssertTrue(merged.contains(#"<tagUsage gi="p" occurs="1"/>"#), merged)
    XCTAssertTrue(TEIRendition.unresolvedReferences(in: merged, declared: TEIRendition.renditions(of: merged)).isEmpty)
  }

  func testCSSDirectionAndTextAlignControlReflowMeasurementParity() throws {
    func reflowFlags(abAttributes: String, text1: String, text2: String, x1: Int, lrx1: Int) throws -> [Bool] {
      let xml = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <facsimile>
            <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="https://example.org/iiif/rf/full/max/0/default.jpg" width="1000px" height="1000px"/>
              <zone xml:id="tb" type="textblock" points="100,100 900,100 900,900 100,900"/>
              <zone xml:id="l1" type="line" ulx="\(x1)" uly="120" lrx="\(lrx1)" lry="160"/>
              <zone xml:id="l2" type="line" ulx="100" uly="180" lrx="500" lry="220"/>
            </surface>
          </facsimile>
          <text><body>
            <pb facs="https://example.org/iiif/rf/full/max/0/default.jpg"/>
            <ab \(abAttributes)><lb facs="#l1"/>\(text1)<lb facs="#l2"/>\(text2)</ab>
          </body></text>
        </TEI>
        """
      let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
      return page.lines.map(\.breaksReflow)
    }

    // Short right-aligned line on LTR leaves wide space on the left -> line 2 breaks in Reflow.
    XCTAssertEqual(
      try reflowFlags(abAttributes: #"style="text-align:right""#, text1: "short", text2: "next", x1: 650, lrx1: 900),
      try reflowFlags(abAttributes: #"rend="align(right)""#, text1: "short", text2: "next", x1: 650, lrx1: 900))
    XCTAssertEqual(
      try reflowFlags(abAttributes: #"style="text-align:right""#, text1: "short", text2: "next", x1: 650, lrx1: 900),
      [false, true])

    // CSS `direction:rtl` measures trailing room on the left even for Latin text.
    XCTAssertEqual(
      try reflowFlags(abAttributes: #"style="direction:rtl""#, text1: "short", text2: "next", x1: 650, lrx1: 900),
      [false, true])
    // Explicit `text-align:left` on RTL measures trailing room on the right (matching `align(left)`).
    XCTAssertEqual(
      try reflowFlags(
        abAttributes: #"style="direction:rtl;text-align:left""#, text1: "שלום", text2: "עולם", x1: 100, lrx1: 350),
      try reflowFlags(
        abAttributes: #"rend="align(left)" style="direction:rtl""#, text1: "שלום", text2: "עולם", x1: 100, lrx1: 350))
    XCTAssertEqual(
      try reflowFlags(
        abAttributes: #"style="direction:rtl;text-align:left""#, text1: "שלום", text2: "עולם", x1: 100, lrx1: 350),
      [false, true])
    // Full-width RTL line starting near left edge wraps into line 2 (no reflow break).
    XCTAssertEqual(
      try reflowFlags(abAttributes: #"style="direction:rtl""#, text1: "abcdef", text2: "longword", x1: 120, lrx1: 900),
      [false, false])
  }

  func testRejectedOutOfBoundsChildFontSizeDoesNotSkewRelativeRemLengths() {
    // Lower-bound rejection: 0.6em * 0.5em = 0.3em (< 0.5em floor); parent 0.6em stays active.
    let smallParent = TEIRendition.tokens("font-size:0.6em")
    let smallChild = TEIRendition.tokens(
      "font-size:0.5em;text-indent:0.6rem;letter-spacing:0.3rem;margin-inline-start:1.2rem")
    let smallCascaded = TEIRendition.cascade(smallParent, smallChild, .block(first: true))
    let smallSetting = TEIRendition.Setting(smallCascaded)
    XCTAssertEqual(smallSetting.length("font-size")?.value ?? -1, 0.6, accuracy: 1e-4)
    XCTAssertEqual(smallSetting.length("text-indent")?.value ?? -1, 1.0, accuracy: 1e-4)
    XCTAssertEqual(smallSetting.length("letter-spacing")?.value ?? -1, 0.5, accuracy: 1e-4)
    XCTAssertEqual(smallSetting.length("margin-inline-start")?.value ?? -1, 2.0, accuracy: 1e-4)

    // Upper-bound rejection: 2em * 4em = 8em (> 6em ceiling); parent 2em stays active.
    let largeParent = TEIRendition.tokens("font-size:2em")
    let largeChild = TEIRendition.tokens(
      "font-size:4em;text-indent:2rem;letter-spacing:0.2rem;margin-inline-start:4rem")
    let largeCascaded = TEIRendition.cascade(largeParent, largeChild, .block(first: true))
    let largeSetting = TEIRendition.Setting(largeCascaded)
    XCTAssertEqual(largeSetting.length("font-size")?.value ?? -1, 2.0, accuracy: 1e-4)
    XCTAssertEqual(largeSetting.length("text-indent")?.value ?? -1, 1.0, accuracy: 1e-4)
    XCTAssertEqual(largeSetting.length("letter-spacing")?.value ?? -1, 0.1, accuracy: 1e-4)
    XCTAssertEqual(largeSetting.length("margin-inline-start")?.value ?? -1, 2.0, accuracy: 1e-4)
  }

  func testPrefixedTEIDocumentWithForeignDefaultNamespaceDeclaresValidTEIRenditions() {
    let incoming = #"<rendition xml:id="r1" scheme="css">text-indent:2em</rendition>"#
    let withTagsDecl = ##"""
      <t:TEI xmlns="urn:other" xmlns:t="http://www.tei-c.org/ns/1.0">
        <t:teiHeader><t:encodingDesc><t:tagsDecl/></t:encodingDesc></t:teiHeader>
        <t:text><t:body><t:p rendition="#r1">Hello</t:p></t:body></t:text>
      </t:TEI>
      """##
    let declared1 = TEIRendition.joining(incoming, into: withTagsDecl)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(declared1), [], declared1)
    XCTAssertEqual(TEIRendition.declarations(of: declared1)["r1"], "css:text-indent=2em")
    XCTAssertTrue(TEIRendition.unresolvedReferences(in: declared1, declared: TEIRendition.renditions(of: declared1)).isEmpty)

    // Without an existing teiHeader, synthesized wrappers must also be in the TEI namespace.
    let withoutHeader = ##"""
      <t:TEI xmlns="urn:other" xmlns:t="http://www.tei-c.org/ns/1.0">
        <t:text><t:body><t:p rendition="#r1">Hello</t:p></t:body></t:text>
      </t:TEI>
      """##
    let declared2 = TEIRendition.declaring(incoming, in: withoutHeader)
    XCTAssertEqual(TEIParallel.validateWellFormedXML(declared2), [], declared2)
    XCTAssertEqual(TEIRendition.declarations(of: declared2)["r1"], "css:text-indent=2em")
    XCTAssertTrue(TEIRendition.unresolvedReferences(in: declared2, declared: TEIRendition.renditions(of: declared2)).isEmpty)
  }

  func testGridTemplateColumnsValidatesEncodesScalesAndDoesNotLeakToColumnChildren() {
    XCTAssertTrue(TEIRendition.valid(property: "grid-template-columns", value: "16.4em 18.2em"))
    XCTAssertFalse(TEIRendition.valid(property: "grid-template-columns", value: "16.4em,18.2em"))
    XCTAssertFalse(TEIRendition.valid(property: "grid-template-columns", value: "1fr 1fr"))
    XCTAssertFalse(TEIRendition.valid(property: "grid-template-columns", value: "0em 10em"))
    XCTAssertFalse(TEIRendition.valid(property: "grid-template-columns", value: "129em 10em"))
    XCTAssertFalse(TEIRendition.valid(property: "grid-template-columns", value: "repeat(2, 10em)"))

    let tokens = TEIRendition.tokens("column-gap:1.8em;grid-template-columns:16.4em 18.2em")
    XCTAssertEqual(tokens, "css:column-gap=1.8em css:grid-template-columns=16.4em,18.2em")
    XCTAssertEqual(TEIRendition.columnTracks(of: tokens), "16.4em 18.2em")
    XCTAssertEqual(
      TEIRendition.css(from: tokens),
      "column-gap:1.8em;grid-template-columns:16.4em 18.2em;"
    )

    let scaled = TEIRendition.tokens("font-size:0.5em;grid-template-columns:20em 16em")
    XCTAssertEqual(TEIRendition.columnTracks(of: scaled), "10em 8em")

    // Container tracks must not leak into child blocks or inline runs.
    let childBlock = TEIRendition.cascade(tokens, TEIRendition.tokens("text-indent:1em"), .block(first: true))
    XCTAssertNil(TEIRendition.columnTracks(of: childBlock))
    XCTAssertNil(TEIRendition.columnTracks(of: TEIRendition.asInline(tokens)))
  }
}
