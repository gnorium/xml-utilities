import XCTest

@testable import XMLUtilities

/// `XMLFormatter.prettified`: text stays on its line as written, elements
/// holding only elements open one child per line, and nothing a reader
/// reads changes.
final class XMLFormatterTests: XCTestCase {
  /// Each line a reading sets, its kind and exact rendered text. The
  /// renderer already collapses ordinary XML whitespace.
  private func reading(_ markup: String) -> [String] {
    func described(_ lines: [TEILine]) -> [String] {
      lines.flatMap { line -> [String] in
        let kind: String
        switch line.kind {
        case .table(let table):
          var out: [String] = ["table"] + described(table.caption)
          for row in table.rows {
            out.append("row")
            for cell in row.cells { out += described(cell.lines) }
          }
          return out
        case .text: kind = "text"
        default: kind = "\(line.kind)"
        }
        let flags = "\(line.rend)|\(line.opensBlock)|\(line.joinsPrevious)|"
        return [kind + "|" + flags + line.text]
      }
    }
    return described(TEIRenderer.lines(in: markup))
  }

  /// Each word an anchor can name (`TEIProjection.units`): its line, its
  /// number there, its surface.
  private func anchors(_ markup: String) -> [String] {
    TEIProjection.of(markup: markup).units.map { "\($0.line).\($0.number)=\($0.surface)" }
  }

  private func assertSameReading(_ markup: String, file: StaticString = #filePath, line: UInt = #line) {
    let pretty = XMLFormatter.prettified(markup)
    XCTAssertEqual(reading(pretty), reading(markup), "The reading changed:\n\(pretty)", file: file, line: line)
    for marksWords in [false, true] {
      XCTAssertEqual(
        TEIRenderer.lines(in: pretty, marksWords: marksWords).map { String(reflecting: $0) },
        TEIRenderer.lines(in: markup, marksWords: marksWords).map { String(reflecting: $0) },
        "Rendered lines or runs changed:\n\(pretty)", file: file, line: line)
    }
    func units(_ source: String) -> [TEIProjection.Unit] {
      TEIProjection.of(markup: source).units.map {
        var unit = $0
        // Indentation moves source offsets, never a unit's semantic identity.
        unit.ranges = []
        return unit
      }
    }
    XCTAssertEqual(units(pretty), units(markup), file: file, line: line)
    XCTAssertEqual(anchors(pretty), anchors(markup), "An anchor moved:\n\(pretty)", file: file, line: line)
    XCTAssertEqual(XMLFormatter.prettified(pretty), pretty, "Not idempotent", file: file, line: line)
  }

  static let titlePage =
    ##"<titlePage><docTitle rend="align(center)"><titlePart type="main"><s ana="#autonomy-0">"##
    + ##"<w lemma="an" class="article" msd="Definite=Ind|PronType=Art">AN</w> "##
    + ##"<w lemma="etymological" class="adjective" msd="Degree=Pos">ETYMOLOGICAL</w><lb/>"##
    + ##"<w lemma="dictionary" class="noun">DICTIONARY</w><lb/></s></titlePart></docTitle>"##
    + ##"<docImprint><s><w lemma="Frowde">FROWDE</w><pc>,</pc> <persName><w>Henry</w></persName><pc>.</pc></s></docImprint>"##
    + ##"</titlePage>"##

  /// A title page as recognition writes it: its element-only structure
  /// (`titlePage`, `docTitle`) one child per line, its mixed content
  /// (`titlePart`, `docImprint`) one printed line a row (user, 2026-10-12).
  func testATitlePageOpensOneChildPerLine() {
    XCTAssertEqual(
      XMLFormatter.prettified(Self.titlePage),
      """
      <titlePage>
        <docTitle rend="align(center)">
          <titlePart type="main"><s ana="#autonomy-0"><w lemma="an" class="article" msd="Definite=Ind|PronType=Art">AN</w> <w lemma="etymological" class="adjective" msd="Degree=Pos">ETYMOLOGICAL</w><lb/>
      <w lemma="dictionary" class="noun">DICTIONARY</w><lb/></s></titlePart>
        </docTitle>
        <docImprint><s><w lemma="Frowde">FROWDE</w><pc>,</pc> <persName><w>Henry</w></persName><pc>.</pc></s></docImprint>
      </titlePage>
      """)
    assertSameReading(Self.titlePage)
  }

  /// No white space is put where there was none between two things a
  /// reader reads together: a word and its punctuation, a name and its.
  func testPunctuationStaysWithItsWord() {
    let markup = ##"<p><s><w>FROWDE</w><pc>,</pc> <persName><w>Iohn</w></persName><pc>;</pc> <w>end</w><pc>.</pc></s></p>"##
    let pretty = XMLFormatter.prettified(markup)
    XCTAssertTrue(pretty.contains("<w>FROWDE</w><pc>,</pc>"), pretty)
    XCTAssertTrue(pretty.contains("</persName><pc>;</pc>"), pretty)
    XCTAssertTrue(pretty.contains("<w>end</w><pc>.</pc>"), pretty)
    XCTAssertEqual(reading(pretty), ["text||true|false|FROWDE, Iohn; end."])
    assertSameReading(markup)
  }

  func testMixedContentStaysOnOneLineAsWritten() {
    let markup = "<div><p>text <hi rend=\"italic\">x  y</hi> more</p><p>a\n  b</p></div>"
    XCTAssertEqual(
      XMLFormatter.prettified(markup),
      "<div>\n  <p>text <hi rend=\"italic\">x  y</hi> more</p>\n  <p>a b</p>\n</div>")
    XCTAssertEqual(XMLFormatter.prettified(##"<hi rend="italic">This book is a gift to</hi>"##), ##"<hi rend="italic">This book is a gift to</hi>"##)
    assertSameReading(markup)
  }

  /// A model's soft wraps inside mixed content are joined: each run of
  /// white space that breaks a line within a printed line one space (user,
  /// 2026-10-12); at a block's edges a row starts at the margin and the
  /// closing tag stands at the block's depth; a word's, a formula's and
  /// preserved white space are kept.
  func testMixedContentIsJoinedOntoOneLine() {
    let markup = "<div>\n<p>\n    <s><w>a</w>\n      <w>b</w>  <hi>c\n d</hi></s>\n</p><p xml:space=\"preserve\">x\n  y</p><p><w>e\n f</w></p></div>"
    XCTAssertEqual(
      XMLFormatter.prettified(markup),
      "<div>\n  <p>\n<s><w>a</w> <w>b</w>  <hi>c d</hi></s>\n  </p>\n  <p xml:space=\"preserve\">x\n  y</p>\n  <p><w>e\n f</w></p>\n</div>")
    assertSameReading(markup)
    XCTAssertEqual(XMLFormatter.prettified(XMLFormatter.prettified(markup)), XMLFormatter.prettified(markup))
  }

  /// A paragraph is mixed content, even holding only elements: a printed
  /// line a row, never laid out as structure.
  func testMixedContentHoldingOnlyElementsIsKept() {
    let markup = ##"<p><s><lb/><hi rend="italic"><w>This</w> <w>book</w> <w>is</w></hi> <w>a</w> <w>gift</w><pc>.</pc></s></p>"##
    let laid = markup.replacingOccurrences(of: "<lb/>", with: "<lb/>\n")
    XCTAssertEqual(XMLFormatter.prettified(markup), laid)
    XCTAssertEqual(
      XMLFormatter.prettified("<body><div><lg><l>one</l><l>two</l></lg>" + markup + "</div></body>"),
      "<body>\n  <div>\n    <lg>\n      <l>one</l>\n      <l>two</l>\n    </lg>\n    " + laid + "\n  </div>\n</body>")
    assertSameReading(markup)
  }

  /// A paragraph of several printed lines stays a printed line a row, each
  /// ending at its `<lb/>`; a soft wrap within a printed line is joined
  /// (user, 2026-10-12).
  func testEachPrintedLineIsARow() {
    let markup =
      "<div><p><s><w>One</w>\n    <w>line</w><lb/><w>two</w> <w>lines</w><lb/>\n   <w>three</w><pc>.</pc></s>"
      + "<s>Plain text\n  wrapped<lb/>and more</s><pb n=\"2\"/><s>after\n<lb/>end</s></p></div>"
    XCTAssertEqual(
      XMLFormatter.prettified(markup),
      """
      <div>
        <p><s><w>One</w> <w>line</w><lb/>
      <w>two</w> <w>lines</w><lb/>
      <w>three</w><pc>.</pc></s><s>Plain text wrapped<lb/>
      and more</s><pb n="2"/>
      <s>after <lb/>
      end</s></p>
      </div>
      """)
    assertSameReading(markup)
  }

  /// A line break after the break that closes a sentence stands after the
  /// tags that close there, not inside them.
  func testTheRowEndsAfterWhatClosesAtTheBreak() {
    let markup = "<p><s><w>a</w><lb/></s><s><w>b</w></s><lb/></p>"
    XCTAssertEqual(XMLFormatter.prettified(markup), "<p><s><w>a</w><lb/></s>\n<s><w>b</w></s><lb/></p>")
    assertSameReading(markup)
  }

  /// A word broken over a line (`<lb break="no"/>`) stays one word: no
  /// line break is put after its break, where the projection would read
  /// one inside the word; a line break the model wrote there is kept,
  /// which the reading, as TEI reads white space beside a break, ignores.
  func testAWordBrokenOverALineStaysOneWord() {
    let joined = ##"<p>A con<lb break="no"/>tinued word<lb/>next</p>"##
    XCTAssertEqual(XMLFormatter.prettified(joined), ##"<p>A con<lb break="no"/>tinued word<lb/>"## + "\nnext</p>")
    let wrapped = ##"<p>A con<lb break="no"/>"## + "\n     tinued word</p>"
    XCTAssertEqual(XMLFormatter.prettified(wrapped), ##"<p>A con<lb break="no"/>"## + "\ntinued word</p>")
    let word = ##"<p><w>con<lb break="no"/>tinued</w> <w>word</w></p>"##
    XCTAssertEqual(XMLFormatter.prettified(word), word)
    for markup in [joined, wrapped, word] {
      XCTAssertTrue(reflowed(XMLFormatter.prettified(markup)).contains("continued word"), reflowed(markup))
      assertSameReading(markup)
    }
    XCTAssertEqual(reflowed(joined), "A continued word next")
  }

  /// The page design-notes/canvas-5-markup.xml lays out (a title page):
  /// formatted, it reads the same, each printed line on a row of its own.
  func testCanvasFiveReadsTheSameAPrintedLineARow() throws {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "canvas-5-markup", withExtension: "xml", subdirectory: "Fixtures"))
    let markup = try String(contentsOf: url, encoding: .utf8)
    let pretty = XMLFormatter.prettified(markup)
    for row in pretty.split(separator: "\n") {
      XCTAssertLessThanOrEqual(row.components(separatedBy: "<lb/>").count, 2, String(row))
      if let range = row.range(of: "<lb/>") {
        // Only what closes at the break follows it on its row.
        XCTAssertNotNil(
          row[range.upperBound...].range(of: "^(</[^>]+>)*$", options: .regularExpression), String(row))
      }
    }
    XCTAssertEqual(reflowed(pretty), reflowed(markup))
    assertSameReading(markup)
  }

  /// The page read as running text, as TEIView's Reflow sets it: lines
  /// joined by a space, or by nothing across a word's line break.
  private func reflowed(_ markup: String) -> String {
    TEIRenderer.lines(in: markup).enumerated().map { index, line in
      (index > 0 && !line.joinsPrevious ? " " : "") + line.text
    }.joined()
  }

  func testCommentsInstructionsCDATAAndEntitiesAreKept() {
    let markup = "<?xml version=\"1.0\"?><div><!-- a <note> --><p>Fish &amp; chips<![CDATA[ <raw> ]]></p><ab><![CDATA[x]]></ab></div>"
    let pretty = XMLFormatter.prettified(markup)
    XCTAssertEqual(
      pretty,
      "<?xml version=\"1.0\"?>\n<div>\n  <!-- a <note> -->\n  <p>Fish &amp; chips<![CDATA[ <raw> ]]></p>\n  <ab><![CDATA[x]]></ab>\n</div>")
    XCTAssertEqual(XMLFormatter.prettified(pretty), pretty)
  }

  /// A page cut out of a document: a closing tag of what opened before it,
  /// an element still open at its end.
  func testAFragmentKeepsItsStrayTags() {
    let markup = ##"<s part="F"><w>ended</w><pc>.</pc></s></p><p><s><w>Next</w> <w>one</w>"##
    let pretty = XMLFormatter.prettified(markup)
    XCTAssertEqual(pretty, ##"<s part="F"><w>ended</w><pc>.</pc></s></p>"## + "\n" + ##"<p><s><w>Next</w> <w>one</w>"##)
    assertSameReading(markup)
  }

  func testIdempotence() {
    for markup in [Self.titlePage] + Self.markups + Self.edges {
      let once = XMLFormatter.prettified(markup)
      XCTAssertEqual(XMLFormatter.prettified(once), once)
    }
  }

  /// Markups as recognition writes them: one line, words spaced, notes,
  /// footnotes, verse, furniture, choices, figures, tables.
  static let markups = [
    ##"<fw type="header" place="top"><w>THE</w> <w>PREFACE</w><pc>.</pc></fw><fw type="pageNum" place="top-right">vii</fw><div type="preface"><head><w>PREFACE</w></head><p><s><w lemma="the" pos="DET"><choice><abbr>yͤ</abbr><expan>the</expan></choice></w> <w lemma="virtue" pos="NOUN"><choice><orig>vertue</orig><reg>virtue</reg></choice></w> <w lemma="of" pos="ADP">of</w> <persName><w lemma="John" pos="PROPN">Iohn</w></persName> <w lemma="show" pos="VERB"><g ref="#slong">ſ</g>hewed</w> <w lemma="bank" pos="NOUN">ba<supplied reason="damage">nk</supplied></w><pc>,</pc> <del rend="strikethrough">not</del> <date when="1603"><num value="1603">1603</num></date><pc>.</pc><note place="foot" n="1"><s><w>See</w> <w>below</w><pc>.</pc></s></note></s><note place="margin"><s><w lemma="mark" pos="VERB">Marke</w></s></note></p><list><item>First</item><item>Second</item></list><handShift new="#h2"/></div><fw type="catch" place="bottom">THE</fw>"##,
    ##"<pb n="7"/><p><s><w lemma="be" pos="VERB">Been</w> <w lemma="thus" pos="ADV">thus</w><pc>,</pc><lb/><w lemma="encounter" pos="VERB">encountred</w><pc>:</pc></s></p>"##,
    ##"<lg><l rend="indent(1)"><s><w lemma="the" pos="DET">The</w> <w lemma="computer" pos="NOUN">compu-<lb break="no"/>ter</w> <w lemma="stand" pos="VERB">stands</w><lb/><w lemma="here" pos="ADV">here</w></s></l><l><s><w>And</w> <w>there</w><pc>.</pc></s></l></lg><sp><speaker><w>HAM</w><pc>.</pc></speaker><p><s><w>To</w> <w>be</w></s><s><w>or</w> <w>not</w><pc>.</pc></s></p></sp><stage><w>Exit</w><pc>.</pc></stage>"##,
    ##"<div><p><s part="F">was flooded.</s></p><note place="foot"><s>After.</s></note><figure><head><w>Plate</w> <w>I</w></head><figDesc>A map</figDesc></figure><table><row role="label"><cell><w>Year</w></cell><cell><w>Sum</w></cell></row><row><cell><num>1603</num></cell><cell><num>12</num></cell></row></table><p><gap reason="illegible"/><w>torn</w></p></div>"##,
    ##"<p><s><w>Let</w> <formula notation="mathml"><math xmlns="http://www.w3.org/1998/Math/MathML" display="inline"><semantics><mrow><mi>x</mi><mo>=</mo><mi>a</mi></mrow><annotation encoding="application/x-tex">x=a</annotation></semantics></math></formula> <w>hold</w><pc>.</pc></s></p>"##,
  ]

  /// Pages whose letters abut across tags, as only their projection
  /// counts them: a page without `<w>`s, a word broken over a line inside
  /// it, a note against the text before it, a gap, a title page's parts.
  static let edges = [
    #"<div><p><hi>Fir</hi><hi>st</hi><lb/><hi>line</hi></p><p><hi>Second</hi></p></div>"#,
    #"<p><s><w part="I"><hi>con</hi><lb break="no"/><hi>tin</hi></w><w><hi>ue</hi> <hi>d</hi></w></s></p>"#,
    #"<p><s><hi>word</hi><note place="foot"><hi>n</hi></note><hi>after</hi></s></p>"#,
    #"<p><s><hi>be</hi><gap reason="illegible"/><hi>fore</hi></s></p>"#,
    #"<titlePage><docTitle><titlePart><s><w>DICTIONARY</w></s></titlePart></docTitle><docImprint><s><w>FROWDE</w></s></docImprint><byline><hi>by</hi><docAuthor><hi>Skeat</hi></docAuthor></byline></titlePage>"#,
    #"<sp><speaker><w>HAM</w></speaker><p><hi>To</hi></p></sp><figure><head><hi>Plate</hi></head></figure><hi>after</hi>"#,
  ]

  func testNoAnchorMovesWhereLettersAbut() {
    for markup in Self.edges { assertSameReading(markup) }
  }

  func testMarkupsReadTheSameFormatted() {
    for markup in Self.markups { assertSameReading(markup) }
  }

  /// A reading that marks words counts the same words formatted.
  func testWordsAreTheSameFormatted() {
    for markup in Self.markups {
      // Each word's place and its text, white space collapsed.
      let words = { (text: String) -> [String] in
        var out: [String: String] = [:]
        for run in TEIRenderer.lines(in: text, marksWords: true).flatMap(\.runs) {
          guard let word = run.word else { continue }
          out["\(word)", default: ""] += run.text
        }
        return out.map { "\($0.key)=\($0.value.split(whereSeparator: \.isWhitespace).joined(separator: " "))" }.sorted()
      }
      XCTAssertEqual(words(XMLFormatter.prettified(markup)), words(markup))
    }
  }

  func testFormattingKeepsWhitespaceInItsInlineScope() {
    for markup in [
      #"<p><hi rend="italic"><w>a</w> <w>b</w></hi> <w>c</w></p>"#,
      #"<p><hi rend="italic"><w>a</w> <w>b</w> </hi><w>c</w></p>"#,
      #"<p><w>a</w> <hi rend="italic"><w>b</w> <w>c</w></hi></p>"#,
      #"<div xml:space="preserve"><p><w>a</w>  <hi rend="italic">b</hi> </p></div>"#,
    ] { assertSameReading(markup) }
  }

  func testPreservationAttributesAcceptBothQuotesAndWhitespaceAroundEquals() {
    for attribute in ["xml:space='preserve'", "xml:space = \"preserve\"", "xml:space \t=\n 'preserve'"] {
      let markup = "<p \(attribute)><w>a</w>  <w>b</w>\n </p>"
      XCTAssertEqual(XMLFormatter.prettified(markup), markup)
      XCTAssertEqual(TEIRenderer.lines(in: markup).map(\.text), ["a  b\n "])
      assertSameReading(markup)
    }
  }

  func testAttributeNamesAndQuotedValuesAreParsedAsWholeAttributes() {
    let tag = #"<p not-xml:space="preserve" note="xml:space='default'" xml:space = 'preserve' n = 'a &amp; b'>"#
    XCTAssertEqual(XMLFormatter.attribute("xml:space", in: tag), "preserve")
    XCTAssertEqual(XMLFormatter.attribute("space", in: tag), "")
    XCTAssertEqual(XMLFormatter.attribute("n", in: tag), "a & b")
  }

  func testNonbreakingSpacesAreNotReplacedByIndentation() {
    let markup = "<p><w>a</w>\u{00A0}<w>b</w></p>"
    XCTAssertEqual(XMLFormatter.prettified(markup), markup)
    XCTAssertEqual(TEIRenderer.lines(in: XMLFormatter.prettified(markup)).map(\.text), ["a\u{00A0}b"])
    assertSameReading(markup)
  }

  func testUnselectedChoiceBreakCannotSplitTheSelectedWord() {
    let markup = "<p><choice><orig>be</orig><reg><lb/></reg></choice><hi>fore</hi></p>"
    XCTAssertEqual(TEIRenderer.lines(in: XMLFormatter.prettified(markup)).map(\.text), ["before"])
    assertSameReading(markup)
  }

  func testNoBreakAttributesAcceptBothQuotesAndWhitespaceAroundEquals() {
    for attribute in ["break='no'", "break = \"no\""] {
      assertSameReading("<p><hi>be</hi><lb \(attribute)/><hi>fore</hi></p>")
    }
  }

  /// Entity scanning operates on UTF-8 bytes so a combining mark immediately
  /// following `;` (e.g. `&#101;\u{0301}`) cannot fuse with the semicolon into
  /// a single `Character`, and arbitrarily zero-padded numeric references
  /// decode without a fixed-length cutoff while rejecting overflowing codes.
  func testDecodingEntitiesWithCombiningMarksAndZeroPaddedNumericRefs() {
    let combiningDecimal = XMLFormatter.decodingEntities("&#101;\u{0301}")
    XCTAssertEqual(Array(combiningDecimal.utf8), Array("e\u{0301}".utf8))

    let combiningHex = XMLFormatter.decodingEntities("&#x65;\u{0301}")
    XCTAssertEqual(Array(combiningHex.utf8), Array("e\u{0301}".utf8))

    let combiningNamed = XMLFormatter.decodingEntities("&lt;\u{0301}")
    XCTAssertEqual(Array(combiningNamed.utf8), Array("<\u{0301}".utf8))

    XCTAssertEqual(XMLFormatter.decodingEntities("&#0000000000101;"), "e")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#x00000000000065;"), "e")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#99999999999999999999999999;"), "&#99999999999999999999999999;")
    XCTAssertEqual(XMLFormatter.decodingEntities("&amp;lt;"), "&lt;")

    let parsed = TEIMarkup.document(#"<p lemma="&#101;&#x301;" raw="&#101;"# + "\u{0301}" + #"">&#101;"# + "\u{0301}" + " &#0000000000101;</p>")
    let p = parsed.elements.first
    XCTAssertEqual(Array((p?.textContent ?? "").utf8), Array("e\u{0301} e".utf8))
    XCTAssertEqual(Array((p?.attribute("lemma") ?? "").utf8), Array("e\u{0301}".utf8))
    XCTAssertEqual(Array((p?.attribute("raw") ?? "").utf8), Array("e\u{0301}".utf8))
  }

  func testPrettyFormatterPreservesTagQuoteAndCommentBoundariesBeforeCombiningMarksAndMatras() {
    // Combining acute (U+0301) and Devanagari spacing vowel sign aa (U+093E) immediately after `>`.
    let combiningAfterTag = "<div><p>\u{0301}a</p><p>\u{093E}ब</p></div>"
    let formattedTags = XMLFormatter.formatted(combiningAfterTag)
    XCTAssertEqual(formattedTags, "<div>\n  <p>\u{0301}a</p>\n  <p>\u{093E}ब</p>\n</div>")
    XCTAssertEqual(XMLFormatter.prettified(combiningAfterTag), formattedTags)

    // Combining marks immediately after `-->`, `]]>`, `?>`, and attribute quotes.
    let commentAndPI = "<div><!--note-->\u{0301}<?pi x?>\u{093E}<p><![CDATA[c]]>\u{0301}</p></div>"
    let formattedMisc = XMLFormatter.formatted(commentAndPI)
    // Compare UTF-8 slices directly: Swift `String.contains` matches grapheme clusters
    // and fuses `>` with a following combining mark (`\u{0301}`, `\u{093E}`).
    func hasUTF8(_ haystack: String, _ needle: String) -> Bool {
      let h = Array(haystack.utf8)
      let n = Array(needle.utf8)
      guard !n.isEmpty, h.count >= n.count else { return false }
      for i in 0...(h.count - n.count) where Array(h[i..<(i + n.count)]) == n {
        return true
      }
      return false
    }
    XCTAssertTrue(hasUTF8(formattedMisc, "<!--note-->"), formattedMisc)
    XCTAssertTrue(hasUTF8(formattedMisc, "<?pi x?>"), formattedMisc)
    XCTAssertTrue(hasUTF8(formattedMisc, "<![CDATA[c]]>"), formattedMisc)
    XCTAssertTrue(hasUTF8(formattedMisc, "</p>"), formattedMisc)

    let quotedAttrCombining = "<div><p rend=\"a\"\u{0301} n='1'\u{093E}>ok</p></div>"
    let formattedAttr = XMLFormatter.formatted(quotedAttrCombining)
    XCTAssertEqual(formattedAttr, "<div>\n  <p rend=\"a\"\u{0301} n='1'\u{093E}>ok</p>\n</div>")
  }

  func testEntityDecoderRequiresLowercaseHexIntroducer() {
    XCTAssertEqual(XMLFormatter.decodingEntities("&#X41;"), "&#X41;")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#X1F600;"), "&#X1F600;")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#x41;"), "A")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#x1F600;"), "\u{1F600}")
    XCTAssertEqual(XMLFormatter.decodingEntities("&#x1f600;"), "\u{1F600}")
    XCTAssertEqual(XMLFormatter.attribute("n", in: #"<p n="&#X41; &#x41; &#x1F600;"/>"#), "&#X41; A \u{1F600}")
  }

  func testPairedEmptyMilestonesWithCommentsStayAtomicWhenFormatted() {
    let pageBreakWithComment = #"<div><pb facs="a"><!--scan--></pb><p>Old</p></div>"#
    let expectedPageBreak = "<div>\n  <pb facs=\"a\"><!--scan--></pb>\n  <p>Old</p>\n</div>"
    XCTAssertEqual(XMLFormatter.formatted(pageBreakWithComment), expectedPageBreak)
    XCTAssertEqual(XMLFormatter.prettified(pageBreakWithComment), expectedPageBreak)
    XCTAssertEqual(XMLFormatter.formatted(expectedPageBreak), expectedPageBreak)

    let qualifiedWithComments =
      #"<tei:div xmlns:tei="http://www.tei-c.org/ns/1.0"><tei:pb facs="a"> <!--c1--> <!--c2--> </tei:pb><tei:p>Text</tei:p></tei:div>"#
    let expectedQualified =
      "<tei:div xmlns:tei=\"http://www.tei-c.org/ns/1.0\">\n  <tei:pb facs=\"a\"> <!--c1--> <!--c2--> </tei:pb>\n  <tei:p>Text</tei:p>\n</tei:div>"
    XCTAssertEqual(XMLFormatter.formatted(qualifiedWithComments), expectedQualified)
    XCTAssertEqual(XMLFormatter.prettified(qualifiedWithComments), expectedQualified)

    // Comment content inside a paired line break must not masquerade as attributes on the opening tag.
    let fakeBreakAttr = #"<p>one<lb><!-- break="no" --></lb>two<lb break="no"><!--keep--></lb>three</p>"#
    XCTAssertEqual(
      XMLFormatter.prettified(fakeBreakAttr),
      "<p>one<lb><!-- break=\"no\" --></lb>\ntwo<lb break=\"no\"><!--keep--></lb>three</p>")
  }
}
