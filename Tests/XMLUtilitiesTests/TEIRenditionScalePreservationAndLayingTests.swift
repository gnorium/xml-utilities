#if SERVER
  import XCTest
  @testable import XMLUtilities

  /// Unit tests covering pure scale-step / type-area classification without
  /// silent dropping or property stripping, O(L) byte-level step validation,
  /// single-pass O(M) rendition pointer renaming, and incremental multi-page
  /// rendition reconciliation in `TEIFacsimile.laying`.
  final class TEIRenditionScalePreservationAndLayingTests: XCTestCase {

    // MARK: - Pure scale step and text-block classification

    func testNonRemAndMultiPropertyStepDeclarationsPassThroughKeptVerbatim() {
      let pureRem = #"<rendition xml:id="size-1" scheme="css">font-size:1.2rem</rendition>"#
      let emStep = #"<rendition xml:id="size-2" scheme="css">font-size:1.5em</rendition>"#
      let multiPropStep = #"<rendition xml:id="size-3" scheme="css">font-size:1.1rem;letter-spacing:0.05em</rendition>"#
      let percentLeading = #"<rendition xml:id="leading-1" scheme="css">line-height:140%</rendition>"#
      let wrongProperty = #"<rendition xml:id="gap-1" scheme="css">text-indent:1rem</rendition>"#
      let scopedStep = #"<rendition xml:id="size-4" scheme="css" selector="p">font-size:1.3rem</rendition>"#
      let freeSchemeStep = #"<rendition xml:id="size-5" scheme="free">font-size:1.4rem</rendition>"#
      let incompleteTypeArea = #"<rendition xml:id="text-block" scheme="css" selector="text">font-size:40px;inline-size:50em</rendition>"#
      let combined =
        incompleteTypeArea + pureRem + emStep + multiPropStep + percentLeading + wrongProperty
        + scopedStep + freeSchemeStep

      let parsed = TEIRendition.scale(of: combined)
      XCTAssertNil(parsed.typeArea)
      XCTAssertEqual(parsed.steps.map(\.id), ["size-1"])

      let joined = TEIRendition.joined([combined])
      XCTAssertEqual(joined, pureRem)

      let kept = TEIRendition.kept([combined])
      XCTAssertTrue(kept.contains(incompleteTypeArea), kept)
      XCTAssertTrue(kept.contains(emStep), kept)
      XCTAssertTrue(kept.contains(multiPropStep), kept)
      XCTAssertTrue(kept.contains(percentLeading), kept)
      XCTAssertTrue(kept.contains(wrongProperty), kept)
      XCTAssertTrue(kept.contains(scopedStep), kept)
      XCTAssertTrue(kept.contains(freeSchemeStep), kept)
      XCTAssertFalse(kept.contains(#"xml:id="size-1""#), kept)

      // Merging and headedPage retain every single declaration without stripping properties.
      let merged = TEIRendition.merging(combined, into: "")
      XCTAssertEqual(
        merged,
        pureRem + incompleteTypeArea + emStep + multiPropStep + percentLeading + wrongProperty
          + scopedStep + freeSchemeStep)
      let headed = TEIRendition.headedPage("<p>Body</p>", renditions: combined)
      XCTAssertTrue(headed.contains(multiPropStep), headed)
      XCTAssertTrue(headed.contains(emStep), headed)
      XCTAssertTrue(headed.contains(scopedStep), headed)
      XCTAssertTrue(headed.contains(freeSchemeStep), headed)
      XCTAssertTrue(headed.contains(incompleteTypeArea), headed)
    }

    func testMultiPropertyTextBlockPreservesExtraPropertyInKept() {
      let multiTypeArea =
        #"<rendition xml:id="text-block" scheme="css" selector="text">font-size:40px;inline-size:50em;block-size:60em;margin:4em;writing-mode:vertical-rl</rendition>"#
      let parsed = TEIRendition.scale(of: multiTypeArea)
      XCTAssertNil(parsed.typeArea)
      XCTAssertEqual(TEIRendition.joined([multiTypeArea]), "")
      XCTAssertEqual(TEIRendition.kept([multiTypeArea]), multiTypeArea)
    }

    func testFirstDeclarationWinsAcrossPureStepAndNonRemDeclarationsWithSameID() {
      let emFirst = #"<rendition xml:id="size-1" scheme="css">font-size:1.2em</rendition>"#
      let remSecond = #"<rendition xml:id="size-1" scheme="css">font-size:0.9rem</rendition>"#

      let mergedEmFirst = TEIRendition.joined([emFirst, remSecond]) + TEIRendition.kept([emFirst, remSecond])
      XCTAssertEqual(mergedEmFirst, emFirst)
      XCTAssertEqual(mergedEmFirst.components(separatedBy: #"xml:id="size-1""#).count - 1, 1)

      let mergedRemFirst = TEIRendition.joined([remSecond, emFirst]) + TEIRendition.kept([remSecond, emFirst])
      XCTAssertEqual(mergedRemFirst, remSecond)
      XCTAssertEqual(mergedRemFirst.components(separatedBy: #"xml:id="size-1""#).count - 1, 1)
    }

    // MARK: - Byte-level step parsing and linear rendition pointer renaming

    func testByteLevelStepParsingMatchesScaleGrammarExactly() {
      XCTAssertTrue(TEIRendition.isStep("size-1"))
      XCTAssertTrue(TEIRendition.isStep("leading-12"))
      XCTAssertTrue(TEIRendition.isStep("indent-9"))
      XCTAssertTrue(TEIRendition.isStep("gap-16"))
      XCTAssertTrue(TEIRendition.isStep("size-\(Int.max)"))
      XCTAssertTrue(TEIRendition.isStep("size-99999999999999999999999999"))
      XCTAssertEqual(TEIRendition.parseStep("leading-42")?.kind, "leading")
      XCTAssertEqual(TEIRendition.parseStep("leading-42")?.number, 42)
      XCTAssertEqual(TEIRendition.parseStep("size-99999999999999999999999999")?.kind, "size")
      XCTAssertNil(TEIRendition.parseStep("size-99999999999999999999999999")?.number)

      for invalid in ["", "size-", "size-0", "size-01", "gap-0", "size-1a", "size--1", "align-center-1", "text-block", "Size-1"] {
        XCTAssertFalse(TEIRendition.isStep(invalid), "Expected isStep(\(invalid)) == false")
      }
    }

    func testLinearRenamingRenditionPointersHandlesManyTagsEntitiesAndComments() {
      var markup = "<!-- <ab rendition=\"#size-1\">comment</ab> -->"
      markup.reserveCapacity(40_000)
      for i in 0..<400 {
        markup += ##"<ab rendition="#size-1 #keep #r&amp;1">Line \##(i)</ab>"##
      }
      markup += "<![CDATA[<ab rendition=\"#size-1\"/>]]>"

      let renamed = TEIRendition.renamingRenditionPointers(
        in: markup, ["size-1": "size-99", "r&1": "r&2"])
      XCTAssertTrue(renamed.hasPrefix("<!-- <ab rendition=\"#size-1\">comment</ab> -->"))
      XCTAssertTrue(renamed.hasSuffix("<![CDATA[<ab rendition=\"#size-1\"/>]]>"))
      XCTAssertEqual(
        renamed.components(separatedBy: ##"rendition="#size-99 #keep #r&amp;2""##).count - 1,
        400)
    }

    // MARK: - Multi-page incremental reconciliation in TEIFacsimile.laying

    func testMultiPageLayingReconcilesStepsSurfacesAndNonRemRenditionsIncrementally() throws {
      let pageCount = 60
      let baseDocHeader =
        #"<teiHeader><encodingDesc><tagsDecl>"#
        + #"<rendition xml:id="size-1" scheme="css">font-size:1rem</rendition>"#
        + #"<rendition xml:id="size-2" scheme="css">font-size:1.5em</rendition>"#
        + #"</tagsDecl></encodingDesc></teiHeader>"#
      var body = ""
      for i in 1...pageCount {
        body += #"<pb n="\#(i)" facs="https://example.org/iiif/p\#(i)/full/max/0/default.jpg"/>"#
      }
      let document = #"<TEI xmlns="http://www.tei-c.org/ns/1.0">\#(baseDocHeader)<text><body>\#(body)</body></text></TEI>"#
      let oldPages = TEIRenderer.pages(in: document)
      XCTAssertEqual(oldPages.count, pageCount)

      var batch: [TEIFacsimile.Laying] = []
      batch.reserveCapacity(pageCount)
      for i in 1...pageCount {
        let remValue = String(format: "%.4f", 1.0 + Double(i) * 0.01)
        let groundHex = String(format: "%06x", 0x101010 + i)
        let pageRenditions =
          #"<rendition xml:id="size-1" scheme="css">font-size:\#(remValue)rem</rendition>"#
          + #"<rendition xml:id="size-2" scheme="css">font-size:\#(remValue)rem;letter-spacing:0.04em</rendition>"#
          + #"<rendition xml:id="ground-1" scheme="css">background-color:#\#(groundHex)</rendition>"#
        let pageXML =
          #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><encodingDesc><tagsDecl>\#(pageRenditions)</tagsDecl></encodingDesc></teiHeader>"#
          + ##"<facsimile><surface n="\##(i)" ulx="0" uly="0" lrx="1000" lry="1000" rendition="#ground-1">"##
          + #"<graphic url="https://example.org/iiif/p\#(i)/full/max/0/default.jpg" width="1000px" height="1000px"/>"#
          + #"<zone xml:id="z1" type="figure" ulx="10" uly="10" lrx="100" lry="100"/></surface></facsimile>"#
          + #"<text><body><pb n="\#(i)"/></body></text></TEI>"#
        let fragment = ##"<ab rendition="#size-1 #size-2">Page \##(i)</ab><figure facs="#z1"/>"##
        batch.append(TEIFacsimile.Laying(page: pageXML, fragment: fragment, over: oldPages[i - 1], position: i))
      }

      let result = TEIFacsimile.laying(batch, in: document, declaresTypeArea: false)
      XCTAssertEqual(result.laid.count, pageCount)

      let declarations = TEIRendition.declarations(of: result.document)
      // Standing size-1 (1rem) and non-rem size-2 (1.5em) both survive untouched.
      XCTAssertEqual(declarations["size-1"], "css:font-size=1rem")
      XCTAssertEqual(declarations["size-2"], "css:font-size=1.5em")

      // Every page's conflicting rem step, multi-property step, and surface ground rendition
      // were renamed to distinct IDs and remain resolvable with zero dangling pointers.
      let rawRenditions = TEIRendition.renditions(of: result.document)
      XCTAssertEqual(TEIRendition.unresolvedReferences(in: result.document, declared: rawRenditions), [])
      // 2 original + 60 rem size steps + 60 multi-property size steps + 60 ground renditions = 182 unique IDs.
      let ordered = TEIRendition.orderedDeclarations(of: rawRenditions)
      XCTAssertEqual(ordered.count, 2 + pageCount * 3)
      XCTAssertEqual(Set(ordered.map(\.id)).count, 2 + pageCount * 3)
      XCTAssertTrue(result.document.contains(##"rendition="#ground-1""##))
      XCTAssertTrue(result.document.contains(##"rendition="#ground-1-59""##))

      // Multi-property renditions kept their letter-spacing property verbatim.
      let multiPropCount = ordered.filter { $0.raw.contains("letter-spacing:0.04em") }.count
      XCTAssertEqual(multiPropCount, pageCount)

      // Alike reuse across pages: laying two pages with the same conflicting step value
      // mints one new step ID and reuses it on the second page.
      let twoPageDoc =
        #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><encodingDesc><tagsDecl>"#
        + #"<rendition xml:id="size-1" scheme="css">font-size:1rem</rendition>"#
        + #"</tagsDecl></encodingDesc></teiHeader><text><body>"#
        + #"<pb n="1" facs="https://example.org/iiif/r1/full/max/0/default.jpg"/>"#
        + #"<pb n="2" facs="https://example.org/iiif/r2/full/max/0/default.jpg"/>"#
        + #"</body></text></TEI>"#
      let twoOld = TEIRenderer.pages(in: twoPageDoc)
      let alikePage = { (n: Int) in
        #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><teiHeader><encodingDesc><tagsDecl>"#
          + #"<rendition xml:id="size-1" scheme="css">font-size:1.25rem</rendition>"#
          + #"</tagsDecl></encodingDesc></teiHeader><facsimile><surface n="\#(n)" ulx="0" uly="0" lrx="100" lry="100">"#
          + #"<graphic url="https://example.org/iiif/r\#(n)/full/max/0/default.jpg" width="100px" height="100px"/>"#
          + #"</surface></facsimile><text><body><pb n="\#(n)"/></body></text></TEI>"#
      }
      let alikeResult = TEIFacsimile.laying(
        [
          TEIFacsimile.Laying(
            page: alikePage(1), fragment: ##"<ab rendition="#size-1">A</ab>"##, over: twoOld[0], position: 1),
          TEIFacsimile.Laying(
            page: alikePage(2), fragment: ##"<ab rendition="#size-1">B</ab>"##, over: twoOld[1], position: 2),
        ],
        in: twoPageDoc, declaresTypeArea: false)
      let alikeOrdered = TEIRendition.orderedDeclarations(of: TEIRendition.renditions(of: alikeResult.document))
      XCTAssertEqual(alikeOrdered.map(\.id), ["size-1", "size-2"])
      XCTAssertEqual(
        alikeResult.document.components(separatedBy: ##"rendition="#size-2""##).count - 1,
        2)
    }

    func testTypeAreaPreservesWritingModeAndDirectionThroughDeclarationsAndHeaderSerialization() throws {
      let xml = ##"""
        <TEI xmlns="http://www.tei-c.org/ns/1.0">
          <teiHeader><encodingDesc><tagsDecl>
            <rendition xml:id="text-block" scheme="css" selector="text">font-size:16.00px;inline-size:30.00em;block-size:45.00em;margin:4.00em 3.00em 5.00em 3.00em;writing-mode:vertical-rl;direction:rtl</rendition>
          </tagsDecl></encodingDesc></teiHeader>
          <text><body><pb facs="https://example.org/iiif/tb1/full/max/0/default.jpg"/><p>Text</p></body></text>
        </TEI>
        """##
      let declarations = TEIRendition.declarations(of: xml)
      let tokens = try XCTUnwrap(declarations["text-block"])
      XCTAssertTrue(tokens.contains("css:writing-mode=vertical-rl"), tokens)
      XCTAssertTrue(tokens.contains("css:direction=rtl"), tokens)
      let area = try XCTUnwrap(TEIRendition.typeArea(in: declarations))
      XCTAssertEqual(area.measure, 30, accuracy: 1e-4)

      let kept = TEIRendition.kept([TEIRendition.renditions(of: xml)])
      XCTAssertTrue(kept.contains("writing-mode:vertical-rl"), kept)
      XCTAssertTrue(kept.contains("direction:rtl"), kept)

      let serialized = TEIRendition.serializeHeader(declarations)
      XCTAssertTrue(serialized.contains("writing-mode:vertical-rl"), serialized)
      XCTAssertTrue(serialized.contains("direction:rtl"), serialized)
      let roundTripped = TEIRendition.declarations(of: serialized)
      XCTAssertTrue(roundTripped["text-block"]?.contains("css:writing-mode=vertical-rl") == true)
      XCTAssertTrue(roundTripped["text-block"]?.contains("css:direction=rtl") == true)
    }
  }
#endif
