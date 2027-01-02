#if SERVER
  import XCTest
  @testable import XMLUtilities

  /// Unit tests covering cross-page inherited ancestor styling, direction- and
  /// writing-mode-aware page layout geometry (RTL, vertical-lr, vertical-rl),
  /// and mixed-content whitespace preservation across unclosed inherited
  /// ancestors in `XMLFormatter`.
  final class TEICrossPageStylingAndDirectionLayoutTests: XCTestCase {
    private static let serviceA = "https://example.org/iiif/p1"
    private static let serviceB = "https://example.org/iiif/p2"
    private static let serviceC = "https://example.org/iiif/p3"

    private func cssValue(_ rend: String, _ property: String) throws -> Double {
      let setting = TEIRendition.Setting(rend)
      let length = try XCTUnwrap(
        setting.length(property),
        "Expected \(property) in rend: \(rend)")
      return length.value
    }

    // MARK: - Cross-page inherited inline styling, block cascades, boxes, and corresp

    func testCrossPageInlineStylingPropagatesAndTerminatesAtClosingTags() throws {
      let xml = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><encodingDesc><tagsDecl>
            <rendition xml:id="track-ital" scheme="css">letter-spacing:0.05em</rendition>
          </tagsDecl></encodingDesc></teiHeader>
          <text><body>
            <pb n="1" facs="https://example.org/iiif/p1"/>
            <p><hi rend="italic" rendition="#track-ital">first
            <pb n="2" facs="https://example.org/iiif/p2"/>
            second</hi> plain</p>
            <p><del>struck1<pb n="3" facs="https://example.org/iiif/p3"/>struck2</del> normal</p>
          </body></text>
        </TEI>
        """##
      let pages = TEIRenderer.pages(in: xml)
      XCTAssertEqual(pages.count, 3)

      let page2Line = try XCTUnwrap(pages[1].lines.first)
      XCTAssertEqual(page2Line.text, "second plain")
      let secondRun = try XCTUnwrap(page2Line.runs.first { $0.text == "second" })
      let plainRun = try XCTUnwrap(page2Line.runs.first { $0.text.contains("plain") })
      XCTAssertTrue(secondRun.rend.contains("italic"), secondRun.rend)
      XCTAssertTrue(secondRun.rend.contains("css:letter-spacing=0.05em"), secondRun.rend)
      XCTAssertEqual(plainRun.rend, "")

      let page3Line = try XCTUnwrap(pages[2].lines.first)
      XCTAssertEqual(page3Line.text, "struck2 normal")
      let struckRun = try XCTUnwrap(page3Line.runs.first { $0.text == "struck2" })
      let normalRun = try XCTUnwrap(page3Line.runs.first { $0.text.contains("normal") })
      XCTAssertTrue(struckRun.rend.contains("del"), struckRun.rend)
      XCTAssertEqual(normalRun.rend, "")
    }

    func testCrossPageAddSuppliedUnclearPcSegAndLigatureInheritInlineRend() throws {
      let xml = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <text><body>
            <pb n="1" facs="https://example.org/iiif/a1"/>
            <p><add>ins1<pb n="2" facs="https://example.org/iiif/a2"/>ins2</add></p>
            <p><supplied>sup1<pb n="3" facs="https://example.org/iiif/a3"/>sup2</supplied> after</p>
            <p><unclear rend="italic">unc1<pb n="4" facs="https://example.org/iiif/a4"/>unc2</unclear></p>
            <p><pc style="word-spacing:2em">.<pb n="5" facs="https://example.org/iiif/a5"/>.</pc></p>
            <p><seg rend="smallcaps">seg1<pb n="6" facs="https://example.org/iiif/a6"/>seg2</seg></p>
            <p><g ref="#fi">f<pb n="7" facs="https://example.org/iiif/a7"/>i</g></p>
          </body></text>
        </TEI>
        """##
      let pages = TEIRenderer.pages(in: xml)
      XCTAssertEqual(pages.count, 7)

      let addRun = try XCTUnwrap(pages[1].lines.first?.runs.first { $0.text == "ins2" })
      XCTAssertTrue(addRun.rend.contains("add"), addRun.rend)

      let supLine = try XCTUnwrap(pages[2].lines.first)
      let supRun = try XCTUnwrap(supLine.runs.first { $0.text == "sup2" })
      let afterSup = try XCTUnwrap(supLine.runs.first { $0.text.contains("after") })
      XCTAssertTrue(supRun.rend.contains("supplied"), supRun.rend)
      XCTAssertEqual(afterSup.rend, "")

      let uncRun = try XCTUnwrap(pages[3].lines.first?.runs.first { $0.text == "unc2" })
      XCTAssertTrue(uncRun.rend.contains("italic"), uncRun.rend)

      let pcRun = try XCTUnwrap(pages[4].lines.first?.runs.first { $0.text == "." })
      XCTAssertTrue(pcRun.rend.contains("css:word-spacing=2em"), pcRun.rend)

      let segRun = try XCTUnwrap(pages[5].lines.first?.runs.first { $0.text == "seg2" })
      XCTAssertTrue(segRun.rend.contains("smallcaps"), segRun.rend)

      let ligRun = try XCTUnwrap(pages[6].lines.first?.runs.first { $0.text == "i" })
      XCTAssertTrue(ligRun.rend.contains(TEIRenderer.ligature), ligRun.rend)
    }

    func testCrossPageBlockCascadeUsesLaterLineAndPreservesCorrespAndBoxes() throws {
      let xml = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <text><body>
            <pb n="1" facs="https://example.org/iiif/p1"/>
            <div style="font-size:0.8em;margin-block-start:2em;margin-inline-start:1em;border-style:solid;padding:0.5em">
              <p corresp="#seg-1" style="margin-block-start:3em;text-indent:2em;line-height:1.4em">First page
              <pb n="2" facs="https://example.org/iiif/p2"/>
              Middle page
              <pb n="3" facs="https://example.org/iiif/p3"/>
              Closing page</p>
            </div>
            <p corresp="#seg-2">Outside box</p>
          </body></text>
        </TEI>
        """##
      let pages = TEIRenderer.pages(in: xml)
      XCTAssertEqual(pages.count, 3)

      // Page 2: block and box stay open across the entire page.
      let p2Line = try XCTUnwrap(pages[1].lines.first)
      XCTAssertEqual(p2Line.text, "Middle page")
      XCTAssertTrue(p2Line.rend.contains("css:font-size=0.8em"), p2Line.rend)
      XCTAssertTrue(p2Line.rend.contains("css:line-height=1.4em"), p2Line.rend)
      XCTAssertFalse(p2Line.rend.contains("margin-block-start"), "Continuation page must not re-apply margin-block-start: \(p2Line.rend)")
      XCTAssertFalse(p2Line.rend.contains("text-indent"), "Continuation page must not re-apply text-indent: \(p2Line.rend)")
      XCTAssertEqual(p2Line.boxes.count, 1)
      XCTAssertTrue(p2Line.boxes[0].contains("css:border-style=solid"), p2Line.boxes[0])
      XCTAssertFalse(p2Line.boxes[0].contains("margin-block-start"), p2Line.boxes[0])
      XCTAssertEqual(p2Line.runs.first?.segment, "#seg-1")

      // Page 3: continuation line keeps box and #seg-1; closing </div> pops box before sibling <p corresp="#seg-2">.
      XCTAssertEqual(pages[2].lines.count, 2)
      let p3Cont = pages[2].lines[0]
      let p3After = pages[2].lines[1]
      XCTAssertEqual(p3Cont.text, "Closing page")
      XCTAssertEqual(p3Cont.boxes.count, 1)
      XCTAssertEqual(p3Cont.runs.first?.segment, "#seg-1")
      XCTAssertFalse(p3Cont.rend.contains("margin-block-start"), p3Cont.rend)
      XCTAssertFalse(p3Cont.rend.contains("text-indent"), p3Cont.rend)

      XCTAssertEqual(p3After.text, "Outside box")
      XCTAssertTrue(p3After.boxes.isEmpty, "Box must pop when closed in fragment: \(p3After.boxes)")
      XCTAssertEqual(p3After.runs.first?.segment, "#seg-2")

      // Unboxed nested cascade across a page break keeps margin-inline-start and <p part="M">
      // while suppressing margin-block-start and text-indent on continuation pages.
      let unboxedXML = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>
          <pb n="1" facs="https://example.org/iiif/u1"/>
          <div style="font-size:0.8em;margin-inline-start:1em">
            <p part="M" style="margin-inline-start:1em;margin-block-start:3em;text-indent:2em">Page one
            <pb n="2" facs="https://example.org/iiif/u2"/>
            Page two
            <pb n="3" facs="https://example.org/iiif/u3"/>
            Page three</p>
          </div>
        </body></text></TEI>
        """##
      let unboxedPages = TEIRenderer.pages(in: unboxedXML)
      let u2Line = try XCTUnwrap(unboxedPages[1].lines.first)
      XCTAssertEqual(u2Line.text, "Page two")
      XCTAssertEqual(u2Line.part, "M")
      XCTAssertEqual(try cssValue(u2Line.rend, "font-size"), 0.8, accuracy: 0.001)
      XCTAssertEqual(try cssValue(u2Line.rend, "margin-inline-start"), 2.0, accuracy: 0.001)
      XCTAssertFalse(u2Line.rend.contains("margin-block-start"), u2Line.rend)
      XCTAssertFalse(u2Line.rend.contains("text-indent"), u2Line.rend)
    }

    func testSnapshotTokenInvalidatesWhenPreservedAncestorAttributesChange() throws {
      func pageToken(openTag: String) -> String {
        let xml = """
          <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
          <pb n="1" facs="\(Self.serviceA)"/>\(openTag)First\
          <pb n="2" facs="\(Self.serviceB)"/>Second</hi></body></text></TEI>
          """
        return TEIPageSnapshot.token(of: TEIRenderer.pages(in: xml)[1])
      }
      let base = pageToken(openTag: #"<hi rend="italic">"#)
      XCTAssertEqual(pageToken(openTag: #"<hi rend="italic">"#), base)
      XCTAssertNotEqual(pageToken(openTag: #"<hi rend="bold">"#), base)
      XCTAssertNotEqual(pageToken(openTag: #"<hi rend="italic" style="letter-spacing:0.1em">"#), base)
      XCTAssertNotEqual(pageToken(openTag: ##"<hi rend="italic" corresp="#s1">"##), base)
      XCTAssertNotEqual(pageToken(openTag: ##"<hi rend="italic" rendition="#r1">"##), base)
    }

    // MARK: - RTL, vertical-lr, and vertical-rl placedByZone geometry

    func testPlacedByZoneMapsHorizontalRTLLogicalInlineStartFromRightEdge() throws {
      let image = "https://example.org/rtl-cover/full/max/0/default.jpg"
      // Leaf 0..1000 x 0..1000 at 10px/em -> scale = 0.1 em/px; type area x=[200,800] y=[100,800].
      // Zone 1 at x=[600,800] y=[100,120] sits flush at the right edge of the type area (margin-inline-start = 0em).
      // Zone 2 at x=[200,400] y=[150,170] sits 40em left of the right edge (margin-inline-start = 40em, margin-block-start = 3em).
      let xml = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><encodingDesc><tagsDecl>
            <rendition xml:id="text-block" scheme="css" selector="text">font-size:10px;inline-size:60em;block-size:70em;margin:10em 20em 20em 20em;max-inline-size:100em</rendition>
          </tagsDecl></encodingDesc></teiHeader>
          <facsimile>
            <surface n="Cover" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\##(image)" width="1000px" height="1000px"/>
              <zone type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
              <zone type="textblock" points="200,100 800,100 800,800 200,800" style="font-size:10px"/>
              <zone xml:id="z-L1" ulx="600" uly="100" lrx="800" lry="120"/>
              <zone xml:id="z-L2" ulx="200" uly="150" lrx="400" lry="170"/>
            </surface>
          </facsimile>
          <text xml:lang="ar"><body>
            <pb n="Cover" facs="\##(image)"/>
            <lb facs="#z-L1"/><note type="binding" subtype="copy">العنوان</note>
            <lb facs="#z-L2"/><note type="binding" subtype="copy">الكتاب</note>
          </body></text>
        </TEI>
        """##
      let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
      XCTAssertEqual(page.lines.count, 2)
      // Cover has no main text, so leafTypeArea sets measure=38, head=0, left=0, right=0, scale = 38 / 1000 = 0.038.
      let scale = TEIPage.leafMeasure / 1000.0
      let line1 = page.lines[0]
      let line2 = page.lines[1]
      XCTAssertEqual(try cssValue(line1.rend, "inline-size"), 200 * scale, accuracy: 0.001)
      XCTAssertEqual(try cssValue(line1.rend, "block-size"), 20 * scale, accuracy: 0.001)
      XCTAssertEqual(try cssValue(line1.rend, "margin-inline-start"), (1000 - 800) * scale, accuracy: 0.001)
      XCTAssertEqual(try cssValue(line1.rend, "margin-block-start"), 100 * scale, accuracy: 0.001)

      XCTAssertEqual(try cssValue(line2.rend, "inline-size"), 200 * scale, accuracy: 0.001)
      XCTAssertEqual(try cssValue(line2.rend, "block-size"), 20 * scale, accuracy: 0.001)
      XCTAssertEqual(try cssValue(line2.rend, "margin-inline-start"), (1000 - 400) * scale, accuracy: 0.001)
      XCTAssertEqual(try cssValue(line2.rend, "margin-block-start"), (150 - 120) * scale, accuracy: 0.001)
      // Uncased Arabic script must not receive Latin capHeight font-size inflation.
      XCTAssertNil(TEIRendition.Setting(line1.rend).length("font-size"))

      // Main-text RTL page with asymmetric margins (left=15em, right=20em, measure=65em, scale=0.1):
      // figure x=[500,750] y=[200,350] maps margin-inline-start = (1000 - 750) * 0.1 - 20 = 5em.
      let bodyImage = "https://example.org/rtl-body/full/max/0/default.jpg"
      let bodyXML = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><encodingDesc><tagsDecl>
            <rendition xml:id="text-block" scheme="css" selector="text">font-size:10px;inline-size:65em;block-size:70em;margin:10em 20em 20em 15em;max-inline-size:100em</rendition>
          </tagsDecl></encodingDesc></teiHeader>
          <facsimile>
            <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\##(bodyImage)" width="1000px" height="1000px"/>
              <zone type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
              <zone type="textblock" points="150,100 800,100 800,800 150,800" style="font-size:10px"/>
              <zone xml:id="z-fig" ulx="500" uly="200" lrx="750" lry="350"/>
            </surface>
          </facsimile>
          <text xml:lang="ar"><body>
            <pb n="1r" facs="\##(bodyImage)"/>
            <p>متن رئيسي</p>
            <figure facs="#z-fig"/>
          </body></text>
        </TEI>
        """##
      let bodyPage = try XCTUnwrap(TEIRenderer.pages(in: bodyXML).first)
      let fig = try XCTUnwrap(bodyPage.lines.first { if case .figure = $0.kind { return true } else { return false } })
      XCTAssertEqual(try cssValue(fig.rend, "inline-size"), 25.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(fig.rend, "block-size"), 15.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(fig.rend, "margin-inline-start"), 5.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(fig.rend, "margin-block-start"), 10.0, accuracy: 0.001)
    }

    func testPlacedByZoneMapsVerticalLRAndVerticalRLOntoLogicalAxes() throws {
      func buildVerticalDocument(
        image: String, lang: String, extraRendition: String, figuresXML: String
      ) -> String {
        ##"""
          <TEI xmlns="http://www.tei-c.org/ns/1.0">
            <teiHeader><encodingDesc><tagsDecl>
              <rendition xml:id="text-block" scheme="css" selector="text">font-size:10px;inline-size:60em;block-size:70em;margin:10em 20em 20em 20em;max-inline-size:100em</rendition>
              \##(extraRendition)
            </tagsDecl></encodingDesc></teiHeader>
            <facsimile>
              <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
                <graphic url="\##(image)" width="1000px" height="1000px"/>
                <zone type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
                <zone type="textblock" points="200,100 800,100 800,800 200,800" style="font-size:10px"/>
                <zone xml:id="z-col-left" ulx="200" uly="150" lrx="230" lry="550"/>
                <zone xml:id="z-col-mid" ulx="260" uly="100" lrx="290" lry="600"/>
                <zone xml:id="z-col-right" ulx="770" uly="120" lrx="800" lry="520"/>
                <zone xml:id="z-col-next" ulx="710" uly="100" lrx="740" lry="600"/>
              </surface>
            </facsimile>
            <text xml:lang="\##(lang)"><body>
              <pb n="1r" facs="\##(image)"/>
              <p>Main</p>
              \##(figuresXML)
            </body></text>
          </TEI>
          """##
      }

      // vertical-lr (Manchu): inline-size = height*scale, block-size = width*scale,
      // margin-inline-start from leaf.top - typeArea.head, margin-block-start progresses L->R.
      let vlrXML = buildVerticalDocument(
        image: "https://example.org/mnc/full/max/0/default.jpg", lang: "mnc", extraRendition: "",
        figuresXML: ##"<figure facs="#z-col-left"/><figure facs="#z-col-mid"/>"##)
      let vlrPage = try XCTUnwrap(TEIRenderer.pages(in: vlrXML).first)
      let vlrFigures = vlrPage.lines.filter { if case .figure = $0.kind { return true } else { return false } }
      XCTAssertEqual(vlrFigures.count, 2)
      // scale = (20 + 60 + 20) / 1000 = 0.1 em/px; typeArea.head = 10, left = 20, right = 20.
      // Fig 0 (x=200..230, y=150..550): inline=40, block=3, inlineStart=5, blockStart=0.
      XCTAssertEqual(try cssValue(vlrFigures[0].rend, "inline-size"), 40.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vlrFigures[0].rend, "block-size"), 3.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vlrFigures[0].rend, "margin-inline-start"), 5.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vlrFigures[0].rend, "margin-block-start"), 0.0, accuracy: 0.001)
      // Fig 1 (x=260..290, y=100..600): inline=50, block=3, inlineStart=0, blockStart=(260-230)*0.1=3.
      XCTAssertEqual(try cssValue(vlrFigures[1].rend, "inline-size"), 50.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vlrFigures[1].rend, "block-size"), 3.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vlrFigures[1].rend, "margin-inline-start"), 0.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vlrFigures[1].rend, "margin-block-start"), 3.0, accuracy: 0.001)

      // vertical-rl (Classical Chinese with CSS writing-mode): block progression R->L from leaf.right - typeArea.right.
      let vrlXML = buildVerticalDocument(
        image: "https://example.org/cjk/full/max/0/default.jpg", lang: "zh-Hant",
        extraRendition: #"<rendition xml:id="r-body" scheme="css">writing-mode:vertical-rl</rendition>"#,
        figuresXML: ##"<figure facs="#z-col-right"/><figure facs="#z-col-next"/>"##)
      let vrlPage = try XCTUnwrap(TEIRenderer.pages(in: vrlXML).first)
      let vrlFigures = vrlPage.lines.filter { if case .figure = $0.kind { return true } else { return false } }
      XCTAssertEqual(vrlFigures.count, 2)
      // Fig 0 (x=770..800, y=120..520): inline=40, block=3, inlineStart=2, blockStart=(1000-800)*0.1-20=0.
      XCTAssertEqual(try cssValue(vrlFigures[0].rend, "inline-size"), 40.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vrlFigures[0].rend, "block-size"), 3.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vrlFigures[0].rend, "margin-inline-start"), 2.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vrlFigures[0].rend, "margin-block-start"), 0.0, accuracy: 0.001)
      // Fig 1 (x=710..740, y=100..600): inline=50, block=3, inlineStart=0, blockStart=(770-740)*0.1=3.
      XCTAssertEqual(try cssValue(vrlFigures[1].rend, "inline-size"), 50.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vrlFigures[1].rend, "block-size"), 3.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vrlFigures[1].rend, "margin-inline-start"), 0.0, accuracy: 0.001)
      XCTAssertEqual(try cssValue(vrlFigures[1].rend, "margin-block-start"), 3.0, accuracy: 0.001)
    }

    // MARK: - Hanging margins under vertical writing modes

    func testVerticalHangingMarginsSkipLogicalInlineStartAndKeepPhysicalMarginLeft() throws {
      let image = "https://example.org/v-hang/full/max/0/default.jpg"
      func makeDoc(lang: String, extraRendition: String, marginalStyle: String) -> String {
        ##"""
          <TEI xmlns="http://www.tei-c.org/ns/1.0">
            <teiHeader><encodingDesc><tagsDecl>
              <rendition xml:id="text-block" scheme="css" selector="text">font-size:10px;inline-size:50em;block-size:70em;margin:10em 5em 10em 5em;max-inline-size:100em</rendition>
              \##(extraRendition)
            </tagsDecl></encodingDesc></teiHeader>
            <facsimile>
              <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
                <graphic url="\##(image)" width="1000px" height="1000px"/>
                <zone type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
                <zone type="textblock" points="200,100 800,100 800,800 200,800" style="font-size:10px"/>
                <zone xml:id="z-L1" ulx="750" uly="100" lrx="780" lry="700"/>
              </surface>
            </facsimile>
            <text xml:lang="\##(lang)"><body>
              <pb n="1r" facs="\##(image)"/>
              <ab>
                <lb facs="#z-L1"/>天地玄黃
                <fw type="pageNum" style="\##(marginalStyle)">一</fw>
              </ab>
            </body></text>
          </TEI>
          """##
      }

      // Control checks in horizontal writing modes: negative/overflowing margin-inline-start DOES widen margins.
      let ltrNegative = try XCTUnwrap(
        TEIRenderer.pages(in: makeDoc(lang: "en", extraRendition: "", marginalStyle: "margin-inline-start:-8rem"))
          .first?.typeArea)
      XCTAssertEqual(ltrNegative.left, 8.5, accuracy: 1e-9)
      XCTAssertEqual(ltrNegative.right, 5.0, accuracy: 1e-9)

      let rtlNegative = try XCTUnwrap(
        TEIRenderer.pages(in: makeDoc(lang: "ar", extraRendition: "", marginalStyle: "margin-inline-start:-8rem"))
          .first?.typeArea)
      XCTAssertEqual(rtlNegative.left, 5.0, accuracy: 1e-9)
      XCTAssertEqual(rtlNegative.right, 8.5, accuracy: 1e-9)

      let ltrOverflow = try XCTUnwrap(
        TEIRenderer.pages(in: makeDoc(lang: "en", extraRendition: "", marginalStyle: "margin-inline-start:56rem"))
          .first?.typeArea)
      XCTAssertEqual(ltrOverflow.left, 5.0, accuracy: 1e-9)
      XCTAssertEqual(ltrOverflow.right, 7.5, accuracy: 1e-9)

      // Vertical-rl: logical margin-inline-start must NOT widen horizontal left/right margins.
      let vrlLogical = try XCTUnwrap(
        TEIRenderer.pages(in: makeDoc(
          lang: "zh-Hant",
          extraRendition: #"<rendition xml:id="wm" scheme="css">writing-mode:vertical-rl</rendition>"#,
          marginalStyle: "margin-inline-start:-8rem")).first?.typeArea)
      XCTAssertEqual(vrlLogical.left, 5.0, accuracy: 1e-9)
      XCTAssertEqual(vrlLogical.right, 5.0, accuracy: 1e-9)

      // Vertical-lr (Manchu): logical margin-inline-start >= measure (56rem <= 64rem bound) must NOT widen margins.
      let vlrLogical = try XCTUnwrap(
        TEIRenderer.pages(in: makeDoc(
          lang: "mnc", extraRendition: "", marginalStyle: "margin-inline-start:56rem")).first?.typeArea)
      XCTAssertEqual(vlrLogical.left, 5.0, accuracy: 1e-9)
      XCTAssertEqual(vlrLogical.right, 5.0, accuracy: 1e-9)

      // Physical margin-left still widens physical left margin even under vertical writing mode.
      let vrlPhysical = try XCTUnwrap(
        TEIRenderer.pages(in: makeDoc(
          lang: "zh-Hant",
          extraRendition: #"<rendition xml:id="wm" scheme="css">writing-mode:vertical-rl</rendition>"#,
          marginalStyle: "margin-left:-8rem")).first?.typeArea)
      XCTAssertEqual(vrlPhysical.left, 8.5, accuracy: 1e-9)
      XCTAssertEqual(vrlPhysical.right, 5.0, accuracy: 1e-9)
    }

    // MARK: - Vertical markReflowBreaks measurement

    func testVerticalMarkReflowBreaksMeasuresColumnHeightAgainstTopBottomEdges() throws {
      let image = "https://example.org/cjk-reflow/full/max/0/default.jpg"
      // Text block spans y=[100, 900] (height 0.80).
      // Col 1 (short vertical column y=[100, 350], 5 chars): huge bottom room (0.55) -> Col 2 breaksReflow = true.
      // Col 2 (full-height column y=[100, 890], 10 chars): tiny bottom room (0.01) -> Col 3 breaksReflow = false.
      // Col 3 (short vertical column y=[100, 400], 5 chars): large bottom room (0.50) -> Col 4 breaksReflow = true.
      let xml = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><encodingDesc><tagsDecl>
            <rendition xml:id="wm" scheme="css">writing-mode:vertical-rl</rendition>
            <rendition xml:id="size-1" scheme="css">font-size:1rem</rendition>
            <rendition xml:id="leading-1" scheme="css">line-height:1.4rem</rendition>
          </tagsDecl></encodingDesc></teiHeader>
          <facsimile>
            <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\##(image)" width="2000px" height="3000px"/>
              <zone xml:id="tb" type="textblock" points="100,100 900,100 900,900 100,900" style="font-size:40px"/>
              <zone xml:id="z-C1" ulx="800" uly="100" lrx="850" lry="350"/>
              <zone xml:id="z-C2" ulx="700" uly="100" lrx="750" lry="890"/>
              <zone xml:id="z-C3" ulx="600" uly="100" lrx="650" lry="400"/>
              <zone xml:id="z-C4" ulx="500" uly="100" lrx="550" lry="450"/>
            </surface>
          </facsimile>
          <text xml:lang="zh-Hant"><body>
            <pb n="1r" facs="\##(image)"/>
            <ab rendition="#size-1 #leading-1">
              <lb facs="#z-C1"/>天地玄黃宇
              <lb facs="#z-C2"/>宙洪荒日月盈昃辰宿列張
              <lb facs="#z-C3"/>寒來暑往秋
              <lb facs="#z-C4"/>收冬藏閏餘
            </ab>
          </body></text>
        </TEI>
        """##
      let lines = try XCTUnwrap(TEIRenderer.pages(in: xml).first).lines
      XCTAssertEqual(lines.count, 4)
      XCTAssertFalse(lines[0].breaksReflow)
      XCTAssertTrue(lines[1].breaksReflow, "Short vertical column 1 leaves ample bottom space -> column 2 breaks in Reflow")
      XCTAssertFalse(lines[2].breaksReflow, "Full-height vertical column 2 wraps to bottom edge -> column 3 flows in Reflow")
      XCTAssertTrue(lines[3].breaksReflow, "Short vertical column 3 leaves ample bottom space -> column 4 breaks in Reflow")

      // Shared helper also aligns TEIFacsimile.wordZones vertical axis grouping.
      XCTAssertEqual(
        TEIRenderer.pageLayoutDirection(
          documentLanguage: "mnc", renditions: [:]).writingMode,
        .verticalLR)
      XCTAssertEqual(
        TEIRenderer.pageLayoutDirection(
          documentLanguage: "zh-Hant", renditions: ["wm": "css:writing-mode=vertical-rl"]).writingMode,
        .verticalRL)
      XCTAssertTrue(
        TEIRenderer.pageLayoutDirection(documentLanguage: "ar", renditions: [:]).isRTL)
    }

    // MARK: - XMLFormatter mixed-content whitespace preservation under unclosed inherited ancestors

    func testFormatterPreservesInterWordSpacesInsideUnclosedMixedContentAncestors() {
      let openParagraph = [
        TEIMarkup.Ancestor(name: "TEI"),
        TEIMarkup.Ancestor(name: "text"),
        TEIMarkup.Ancestor(name: "body"),
        TEIMarkup.Ancestor(name: "div"),
        TEIMarkup.Ancestor(name: "p"),
      ]
      let fragment = "<w>foo</w> <w>bar</w>"
      XCTAssertEqual(
        XMLFormatter.formatted(fragment, ancestors: openParagraph),
        fragment,
        "Unclosed inherited <p> must preserve inter-word spaces verbatim")

      // Closing an inner inline </hi> while outer <p> stays unclosed still preserves whitespace.
      let openParagraphAndHi = openParagraph + [TEIMarkup.Ancestor(name: "hi")]
      let partialClose = "<w>foo</w></hi> <w>bar</w>"
      XCTAssertEqual(
        XMLFormatter.formatted(partialClose, ancestors: openParagraphAndHi),
        partialClose)

      // Unclosed inherited <w> (in PrettyNode.whole) preserves whitespace verbatim.
      let openWord = openParagraph + [TEIMarkup.Ancestor(name: "w")]
      let wordContinuation = "<hi>a</hi> <hi>b</hi>"
      XCTAssertEqual(
        XMLFormatter.formatted(wordContinuation, ancestors: openWord),
        wordContinuation)

      // Unclosed inherited non-TEI ancestor preserves whitespace verbatim.
      let foreignAncestors = [
        TEIMarkup.Ancestor(name: "TEI"),
        TEIMarkup.Ancestor(
          name: "custom", rawName: "x:custom", namespaceURI: "https://example.org/x", isTEI: false),
      ]
      XCTAssertEqual(
        XMLFormatter.formatted("<w>one</w> <w>two</w>", ancestors: foreignAncestors),
        "<w>one</w> <w>two</w>")

      // Once inherited <p> closes via unmatched </p>, remaining ancestors are element-only (div),
      // so the cut <p> stays verbatim while the following sibling <p> formats onto its own line.
      let closedThenSibling = "<w>foo</w> <w>bar</w></p> <p><w>baz</w> <w>qux</w></p>"
      XCTAssertEqual(
        XMLFormatter.formatted(closedThenSibling, ancestors: openParagraph),
        "<w>foo</w> <w>bar</w></p>\n<p><w>baz</w> <w>qux</w></p>")

      // Full-document formattingPages preserves inter-word spaces on a middle page inside an unclosed <p>.
      let multiPageDoc = """
        <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body><div>\
        <pb n="1" facs="\(Self.serviceA)"/><p><w>start</w> \
        <pb n="2" facs="\(Self.serviceB)"/><w>middle</w> <w>words</w>\
        <pb n="3" facs="\(Self.serviceC)"/><w>end</w></p></div></body></text></TEI>
        """
      let formattedDoc = TEIRenderer.formattingPages(in: multiPageDoc)
      let pages = TEIRenderer.pages(in: formattedDoc)
      XCTAssertEqual(pages[1].markup, "<w>middle</w> <w>words</w>")
    }

    func testWritingModeOnTextBlockAndLastOverrideControlsFigurePlacementAndReflow() throws {
      func buildFigurePage(textBlockCSS: String, extraRenditions: String = "", abAttr: String = "") -> String {
        """
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><encodingDesc><tagsDecl>
            <rendition xml:id="text-block" scheme="css" selector="text">\(textBlockCSS)</rendition>
            \(extraRenditions)
          </tagsDecl></encodingDesc></teiHeader>
          <facsimile>
            <surface n="1" ulx="0" uly="0" lrx="1000" lry="1000">
              <graphic url="\(Self.serviceA)/full/max/0/default.jpg" width="1000px" height="1000px"/>
              <zone xml:id="leaf" type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
              <zone xml:id="tb" type="textblock" points="100,100 900,100 900,900 100,900"/>
              <zone xml:id="fig1" type="figure" ulx="200" uly="150" lrx="500" lry="750"/>
              <zone xml:id="l1" type="line" ulx="750" uly="100" lrx="820" lry="400"/>
              <zone xml:id="l2" type="line" ulx="650" uly="100" lrx="720" lry="880"/>
            </surface>
          </facsimile>
          <text><body>
            <pb n="1" facs="\(Self.serviceA)/full/max/0/default.jpg"/>
            <figure facs="#fig1"/>
            <ab \(abAttr)><lb facs="#l1"/>一二三<lb facs="#l2"/>四五六</ab>
          </body></text>
        </TEI>
        """
      }

      // 1. writing-mode exclusively on `text-block` (`vertical-rl`) swaps figure axes and measures vertical reflow.
      let vrlDoc = buildFigurePage(
        textBlockCSS: "font-size:16.00px;inline-size:32.00em;block-size:32.00em;margin:4.00em;writing-mode:vertical-rl")
      let vrlPage = try XCTUnwrap(TEIRenderer.pages(in: vrlDoc).first)
      let vrlFig = try XCTUnwrap(vrlPage.lines.first { if case .figure = $0.kind { return true }; return false })
      // Height (600px) becomes inline-size and width (300px) becomes block-size -> inline-size == 2 * block-size.
      XCTAssertGreaterThan(try cssValue(vrlFig.rend, "inline-size"), try cssValue(vrlFig.rend, "block-size"))
      let vrlTextLines = vrlPage.lines.filter { $0.kind == .text }
      XCTAssertEqual(vrlTextLines.map(\.breaksReflow), [false, true])

      // 2. Last writing-mode declaration on `text-block` wins (`vertical-rl` overridden by `horizontal-tb`).
      let htbOverrideDoc = buildFigurePage(
        textBlockCSS: "font-size:16.00px;inline-size:32.00em;block-size:32.00em;margin:4.00em;writing-mode:vertical-rl;writing-mode:horizontal-tb")
      let htbPage = try XCTUnwrap(TEIRenderer.pages(in: htbOverrideDoc).first)
      let htbFig = try XCTUnwrap(htbPage.lines.first { if case .figure = $0.kind { return true }; return false })
      // Horizontal: width (300px) is inline-size, height (600px) is block-size -> inline-size < block-size.
      XCTAssertLessThan(try cssValue(htbFig.rend, "inline-size"), try cssValue(htbFig.rend, "block-size"))

      // 3. `vertical-lr` on `text-block` resolves `.verticalLR`, while explicit `horizontal-tb` overrides it.
      XCTAssertEqual(
        TEIRenderer.pageLayoutDirection(
          documentLanguage: "ja",
          renditions: ["text-block": "css:writing-mode=vertical-rl css:writing-mode=vertical-lr"]).writingMode,
        .verticalLR)
      XCTAssertEqual(
        TEIRenderer.pageLayoutDirection(
          documentLanguage: "ja",
          renditions: ["text-block": "css:writing-mode=vertical-rl css:writing-mode=horizontal-tb"]).writingMode,
        .horizontalTB)
    }

    func testHangingMarginsHonorDeclarationOrderAndSimultaneousRTLOverhangs() throws {
      func areaFor(lang: String, linesXML: String) throws -> TEIPageTypeArea {
        let xml = """
          <TEI xmlns="http://www.tei-c.org/ns/1.0">
            <teiHeader><encodingDesc><tagsDecl>
              <rendition xml:id="text-block" scheme="css" selector="text">font-size:16.00px;inline-size:20.00em;block-size:30.00em;margin:4.00em 2.00em 4.00em 2.00em</rendition>
            </tagsDecl></encodingDesc></teiHeader>
            <facsimile>
              <surface n="1r" ulx="0" uly="0" lrx="1000" lry="1000">
                <graphic url="\(Self.serviceA)/full/max/0/default.jpg" width="1000px" height="1000px"/>
                <zone xml:id="leaf" type="leaf" points="0,0 1000,0 1000,1000 0,1000"/>
                <zone xml:id="tb" type="textblock" points="250,100 750,100 750,900 250,900" style="font-size:16px"/>
              </surface>
            </facsimile>
            <text xml:lang="\(lang)"><body>
              <pb n="1r" facs="\(Self.serviceA)/full/max/0/default.jpg"/>
              \(linesXML)
            </body></text>
          </TEI>
          """
        let page = try XCTUnwrap(TEIRenderer.pages(in: xml).first)
        return try XCTUnwrap(page.typeArea)
      }

      // LTR: later `margin-left:0em` cancels earlier `margin-inline-start:-8rem` -> left margin stays 2em.
      let cancelledLTR = try areaFor(
        lang: "en", linesXML: #"<p style="margin-inline-start:-8rem;margin-left:0em">Alpha</p>"#)
      XCTAssertEqual(cancelledLTR.left, 2.0, accuracy: 1e-4)

      // LTR reversed order: later `margin-inline-start:-8rem` overrides earlier `margin-left:0em` -> widens left.
      let overhangingLTR = try areaFor(
        lang: "en", linesXML: #"<p style="margin-left:0em;margin-inline-start:-8rem">Alpha</p>"#)
      XCTAssertGreaterThan(overhangingLTR.left, 8.0)

      // RTL simultaneous physical-left and logical-right overhangs widen BOTH edges independently.
      let bothRTL = try areaFor(
        lang: "ar",
        linesXML: #"<p style="margin-left:-3rem;margin-inline-start:-4rem">سلام</p>"#)
      XCTAssertEqual(bothRTL.left, 3.5, accuracy: 1e-4)
      XCTAssertEqual(bothRTL.right, 4.5, accuracy: 1e-4)

      // RTL: later `margin-right:0em` cancels earlier `margin-inline-start:-5rem` -> right margin stays 2em.
      let cancelledRTL = try areaFor(
        lang: "ar",
        linesXML: #"<p style="margin-inline-start:-5rem;margin-right:0em">سلام</p>"#)
      XCTAssertEqual(cancelledRTL.right, 2.0, accuracy: 1e-4)
    }
  }
#endif
