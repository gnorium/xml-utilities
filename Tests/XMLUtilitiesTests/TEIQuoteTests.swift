import XCTest
import XMLUtilities

/// A quote read in its testament: its sentence (joined across a page
/// break) and its word set apart in the reading, counted as the quotes service
/// counts a page. The offsets below are gnorium-python's `diplomatic_text`
/// of the same pages.
final class TEIQuoteTests: XCTestCase {
  func testNamedMorphemesKeepTheirPrintedLettersAndTheParentsWordNumber() throws {
    let xml = """
      <TEI><text><body><pb n="p. 5" facs="a/full/max/0/default.jpg"/><p><s>\
      <w xml:id="word" facs="#z"><choice><orig><m xml:id="stem">herald</m><m xml:id="suffix">rie</m></orig>\
      <reg><m xml:id="normal">heraldry</m></reg></choice></w> <w xml:id="after">after</w>.</s></p></body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let page = try XCTUnwrap(pages.first)
    let words = TEIRenderer.words(of: page)
    XCTAssertEqual(words.prefix(2).map(\.surface), ["heraldrie", "after"])
    XCTAssertEqual(words.first?.zones, ["z"])
    XCTAssertEqual(words[1].place.word, 2)
    let spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["stem", "suffix", "word"], on: page))
    XCTAssertEqual(spans.map(\.start.word), [1, 1, 1])
    XCTAssertEqual(spans.map(\.start.morphemeID), ["stem", "suffix", nil])
    for (span, range) in zip(spans, [0..<6, 6..<9, 0..<9]) {
      let marks = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: "a", start: span.start, end: span.end)?["a"])
      XCTAssertEqual(marks.filter { $0.kind == .title }.map(\.range), [range])
      XCTAssertEqual(marks.filter { $0.kind == .sentence }.map(\.range), [0..<16])
    }
    XCTAssertNil(TEIRenderer.quoteSpans(of: ["normal"], on: page))
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "a", start: spans[0].start, end: spans[1].end))
    let wrong = TEIWordPosition(line: 1, word: 2, surface: "after", morphemeID: "suffix")
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "a", start: wrong, end: wrong))
  }

  func testSeveralFormsShareOneContinuedSentenceAndOneStaleFormRejectsTheGroup() throws {
    let xml = """
      <TEI><text><body><pb facs="a/full/max/0/default.jpg"/><p><s part="I">They \
      <w xml:id="w1"><m xml:id="m1">re</m>turn</w> and <w xml:id="w2">stay</w></s>\
      <pb facs="b/full/max/0/default.jpg"/><s part="F">there.</s></p></body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    var spans = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["m1", "w2", "m1"], on: pages[0]))
    let marks = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: "a", spans: spans))
    XCTAssertEqual(marks["a"]?.filter { $0.kind == .title }.map(\.range), [5..<7, 16..<20])
    XCTAssertEqual(marks["a"]?.filter { $0.kind == .sentence }.count, 1)
    XCTAssertEqual(marks["b"]?.filter { $0.kind == .sentence }.count, 1)
    let stale = TEIWordPosition(line: 1, word: 1, surface: "Something else")
    spans.append((stale, stale))
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "a", spans: spans))
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "a", spans: []))
  }

  func testNamedPartsUseScalarOffsetsAndRejectAmbiguousIDs() throws {
    let xml = """
      <TEI><text><body><pb facs="a/full/max/0/default.jpg"/><p><s><w xml:id="word">\
      <m xml:id="x">e\u{301}</m><m xml:id="y">e\u{301}</m></w></s></p></body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["y"], on: pages[0])?.first)
    let marks = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: "a", start: span.start, end: span.end)?["a"])
    XCTAssertEqual(marks.first { $0.kind == .title }?.range, 2..<4)
    let duplicate = xml.replacingOccurrences(of: "xml:id=\"y\"", with: "xml:id=\"x\"")
    XCTAssertNil(TEIRenderer.quoteSpans(of: ["x"], on: TEIRenderer.pages(in: duplicate)[0]))
  }

  let document = """
    <TEI><text><body>\
    <pb n="1" facs="https://example.org/iiif/p0/full/1300,/0/default.jpg"/><p><s>Before.</s></p>\
    <pb n="2" facs="https://example.org/iiif/p1/full/1300,/0/default.jpg"/>\
    <p><s>First <supplied>very</supplied> sentence<lb/>here.</s> <s part="I">A split <w lemma="word">word</w></s></p>\
    <pb n="3" facs="https://example.org/iiif/p2/full/1300,/0/default.jpg"/>\
    <p><s part="F">goes on here.</s> <s>Last <choice><abbr>yͤ</abbr><expan>the</expan></choice> one.</s></p>\
    <pb n="4" facs="https://example.org/iiif/p3/full/1300,/0/default.jpg"/><p><s>After.</s></p>\
    </body></text></TEI>
    """

  func testSurroundingSentenceExcludesTheAnchorAndReadsOnlyHeldContinuation() throws {
    let pages = TEIRenderer.pages(in: document)
    let word = TEIWordPosition(line: 2, word: 5, surface: "word")
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(
        in: pages, frameID: "https://example.org/iiif/p1",
        start: word, end: word), "A split goes on here.")
    let wrong = TEIWordPosition(line: 2, word: 5, surface: "other")
    XCTAssertNil(
      TEIRenderer.surroundingSentence(
        in: pages, frameID: "https://example.org/iiif/p1",
        start: wrong, end: wrong))
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(
        in: Array(pages.prefix(2)), frameID: "https://example.org/iiif/p1",
        start: word, end: word), "A split")
    let broken =
      "<TEI><text><body><pb facs=\"a/full/100,/0/default.jpg\"/><p><s part=\"I\">Before <w part=\"I\">com</w></s></p>"
      + "<pb facs=\"b/full/100,/0/default.jpg\"/><p><s part=\"F\"><w part=\"F\">puter</w> after.</s></p></body></text></TEI>"
    let full = TEIWordPosition(line: 1, word: 2, surface: "computer")
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(
        in: TEIRenderer.pages(in: broken), frameID: "a",
        start: full, end: full), "Before after.")
  }

  func testAnExcerptKeepsThePagesAroundOneAsTheDocumentHasThem() throws {
    let excerpt = try XCTUnwrap(TEIRenderer.excerpt(of: document, around: "https://example.org/iiif/p1"))
    let pages = TEIRenderer.pages(in: excerpt)
    XCTAssertEqual(pages.map(\.label), ["1", "2", "3"])
    let original = Array(TEIRenderer.pages(in: document).prefix(3))
    // Ancestors close at the excerpt boundary; the reading and anchors do not change.
    XCTAssertEqual(pages.map { $0.lines.map { $0.runs.map(\.text) } }, original.map { $0.lines.map { $0.runs.map(\.text) } })
    XCTAssertEqual(pages.map { TEIRenderer.words(of: $0) }, original.map { TEIRenderer.words(of: $0) })
    // At an edge, fewer.
    let last = try XCTUnwrap(TEIRenderer.excerpt(of: document, around: "https://example.org/iiif/p3"))
    XCTAssertEqual(TEIRenderer.pages(in: last).map(\.label), ["3", "4"])
    XCTAssertNil(TEIRenderer.excerpt(of: document, around: "https://example.org/iiif/nowhere"))
  }

  /// Negative or extreme `radius` values clamp safely instead of indexing
  /// past page bounds or overflowing arithmetic.
  func testExcerptGuardsNegativeAndExtremeRadius() throws {
    for (frame, expectedLabel) in [
      ("https://example.org/iiif/p0", "1"),
      ("https://example.org/iiif/p1", "2"),
      ("https://example.org/iiif/p3", "4"),
    ] {
      let neg = try XCTUnwrap(TEIRenderer.excerpt(of: document, around: frame, radius: -1))
      XCTAssertEqual(TEIRenderer.pages(in: neg).map(\.label), [expectedLabel])
      let minVal = try XCTUnwrap(TEIRenderer.excerpt(of: document, around: frame, radius: Int.min))
      XCTAssertEqual(TEIRenderer.pages(in: minVal).map(\.label), [expectedLabel])
    }
    let all = try XCTUnwrap(TEIRenderer.excerpt(of: document, around: "https://example.org/iiif/p1", radius: Int.max))
    XCTAssertEqual(TEIRenderer.pages(in: all).map(\.label), ["1", "2", "3", "4"])
  }

  /// A page's words as an anchor counts them: by line and place in the
  /// line, the supplied word left out, the word broken over the page break
  /// its part here and none of the next page's.
  func testAPagesWordsAreCountedAsAnAnchorCountsThem() {
    let pages = TEIRenderer.pages(in: document)
    let second = TEIRenderer.words(of: pages[1])
    XCTAssertEqual(second.map(\.surface), ["First", "sentence", "here", ".", "A", "split", "word"])
    XCTAssertEqual(second.map(\.place.line), [1, 1, 2, 2, 2, 2, 2])
    XCTAssertEqual(second.map(\.place.word), [1, 2, 1, 2, 3, 4, 5])
    XCTAssertEqual(TEIRenderer.words(of: pages[2]).first?.surface, "goes")
    // What its <w> says of it; nothing of a token no <w> covers.
    XCTAssertEqual(second.last?.lemma, "word")
    XCTAssertEqual(second.first?.lemma, "")
  }

  /// A `<space>` within a line parts the words on either side of it, a
  /// vertical one nothing (Hamlet Q1's title page; gnorium-python
  /// `test_a_space_within_a_line_parts_its_words_and_a_vertical_one_adds_nothing`).
  func testASpaceWithinALinePartsItsWords() {
    let page =
      #"<TEI><text><body><pb n="1" facs="https://example.org/iiif/h0/full/1300,/0/default.jpg"/>"#
      + ##"<ab>Tragicall<space quantity="1" unit="chars"/>Hi<g ref="#slong">ſ</g>torie"##
      + #"<space quantity="1" unit="chars"/>of<space dim="vertical" quantity="0.05" unit="em"/>"#
      + #"<lb/>HAMLET<space quantity="2" unit="lines"/></ab></body></text></TEI>"#
    let words = TEIRenderer.words(of: TEIRenderer.pages(in: page)[0])
    XCTAssertEqual(
      words.map { "\($0.place.line).\($0.place.word) \($0.surface)" },
      ["1.1 Tragicall", "1.2 Hiſtorie", "1.3 of", "2.1 HAMLET"])
  }

  /// Read word by word, each run says which word it is of, as an anchor
  /// counts the page: a word broken over a line is one word on both lines,
  /// what an editor supplies inside a word is of that word, and the space
  /// and punctuation between words are of none.
  func testARunSaysWhichWordItIsOf() {
    let markup = """
      <p><w lemma="the" class="article" msd="Definite=Def|PronType=Art">The</w> \
      <w lemma="computer" class="noun" msd="Number=Plur">Compu-<lb break="no"/>tors</w><pc facs="#wz3">,</pc> \
      <w lemma="very" class="adverb">v<supplied>e</supplied>ry</w></p>
      """
    let lines = TEIRenderer.lines(in: markup, marksWords: true)
    let runs = lines.flatMap(\.runs)
    func place(of text: String) -> TEIWordPlace? { runs.first { $0.text == text }?.word }
    XCTAssertEqual(place(of: "The"), .init(line: 1, word: 1))
    XCTAssertEqual(place(of: "Compu-"), .init(line: 1, word: 2))
    XCTAssertEqual(place(of: "tors"), .init(line: 1, word: 2))
    // A divided word keeps its starting place. Following tokens are on
    // the next physical line, even across break="no" (tei-line-word-v6).
    XCTAssertEqual(place(of: ","), .init(line: 2, word: 1))
    XCTAssertEqual(place(of: "e"), .init(line: 2, word: 2))
    XCTAssertEqual(place(of: "ry"), .init(line: 2, word: 2))
    XCTAssertNil(place(of: " "))
    let words = TEIRenderer.words(of: .init(label: "", facsimileURL: "", lines: [], markup: markup))
    XCTAssertEqual(words.map(\.surface), ["The", "Compu-tors", ",", "vry"])
    XCTAssertEqual(words.map(\.place), ["The", "tors", ",", "ry"].compactMap(place))
    XCTAssertEqual(words[1].wordClass, "noun")
    XCTAssertEqual(words[1].element, "w")
    XCTAssertEqual(words[2].element, "pc")
    XCTAssertEqual(words[2].zones, ["wz3"])
    XCTAssertEqual(words[1].morphology, "Number=Plur")
    XCTAssertEqual(words.map(\.language), ["", "", "", ""])
    XCTAssertFalse(words[1].isFragment)
    let mentioned = TEIRenderer.words(
      of: .init(
        label: "", facsimileURL: "", lines: [],
        markup: #"<p xml:lang="eng">from <mentioned xml:lang="grc"><m class="prefix" lemma="μετα-">με-</m></mentioned> <w lemma="measure" class="noun"><m class="root" lemma="meas">meas</m>ure</w></p>"#))
    XCTAssertEqual(mentioned.map(\.surface), ["from", "με-", "measure"], "an <m> in a <w> is part of it")
    XCTAssertEqual(mentioned.map(\.language), ["", "grc", "eng"], "a token no <w> covers says nothing")
    XCTAssertEqual(mentioned.map(\.element), ["", "m", "w"])
    XCTAssertEqual(mentioned.map(\.isFragment), [false, true, false])
    XCTAssertEqual(mentioned.map(\.wordClass), ["", "prefix", "noun"])
    // Read whole, no run is of a word.
    XCTAssertTrue(TEIRenderer.lines(in: markup).flatMap(\.runs).allSatisfy { $0.word == nil })
  }

  func testASplitSentenceIsHighlightedOnBothPagesAndItsWordMoreStrongly() throws {
    let pages = TEIRenderer.pages(in: document)
    // "word": line 2 (after the <lb/>), after "here", ".", "A" and "split".
    let word = TEIWordPosition(line: 2, word: 5, surface: "word")
    let highlights = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/p1", start: word, end: word))
    XCTAssertEqual(highlights["https://example.org/iiif/p1"], [.init(22..<34, kind: .sentence), .init(30..<34, kind: .title)])
    XCTAssertEqual(highlights["https://example.org/iiif/p2"], [.init(0..<13, kind: .sentence)])
    XCTAssertNil(highlights["https://example.org/iiif/p0"])
    let words = TEIRenderer.quoteWords(in: pages, frameID: "https://example.org/iiif/p1", start: word, end: word)
    XCTAssertEqual(words.filter(\.isTitle).map(\.word.surface), ["word"])
    XCTAssertTrue(words.contains { $0.word.surface == "goes" && !$0.isTitle })

    let read = TEIRenderer.pages(in: document, highlights: highlights)
    func marked(_ page: TEIPage) -> [String] {
      page.lines.flatMap(\.runs).map { run in
        switch run.highlight {
        case .title?: return "<<\(run.text)>>"
        case .sentence?: return "<\(run.text)>"
        case nil: return run.text
        }
      }
    }
    XCTAssertEqual(marked(read[1]), ["First ", "[", "very", "]", " sentence", "here.", " ", "<A split >", "<<word>>"])
    XCTAssertEqual(marked(read[2]), ["<goes on here.>", " ", "Last ", "yͤ", " one."])
    XCTAssertEqual(marked(read[0]), ["Before."])
  }

  func testAWordInNoSentenceHighlightsItsLines() throws {
    let document = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/q0/full/1300,/0/default.jpg"/><p>No sentence<lb/>here at all</p>\
      </body></text></TEI>
      """
    let here = TEIWordPosition(line: 2, word: 1, surface: "here")
    let highlights = try XCTUnwrap(
      TEIRenderer.quote(
        in: TEIRenderer.pages(in: document), frameID: "https://example.org/iiif/q0", start: here, end: here))
    XCTAssertEqual(highlights["https://example.org/iiif/q0"], [.init(11..<24, kind: .sentence), .init(12..<16, kind: .title)])
  }

  /// A page whose markup opens on a new line (Hamlet Q1's title page) is
  /// drawn with its quote's word marked whole, never a character off.
  /// A quote is its words and the space between them (user, 2026-10-31):
  /// a `<space>` inside it is marked as its words are.
  func testASpaceInsideAQuoteIsMarked() throws {
    let doc = "<TEI><text><body><pb facs=\"a/full/max/0/default.jpg\"/><p><lb/><s><w>Tragicall</w><space quantity=\"1\" unit=\"chars\"/><w>Hiſtorie</w><space quantity=\"1\" unit=\"chars\"/><w>of</w></s></p></body></text></TEI>"
    let pages = TEIRenderer.pages(in: doc)
    let of = try XCTUnwrap(TEIRenderer.words(of: pages[0]).first { $0.surface == "of" })
    let at = TEIWordPosition(line: of.place.line, word: of.place.word, surface: "of")
    let marks = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: "a", start: at, end: at))
    let runs = TEIRenderer.pages(in: doc, highlights: marks, marksWords: true)[0].lines.flatMap(\.runs)
    XCTAssertEqual(runs.filter { $0.text == " " }.map(\.highlight), [.sentence, .sentence])
  }

  func testAQuoteIsMarkedWhereItsPageCountsIt() throws {
    let doc = "<TEI><text><body><pb facs=\"a/full/max/0/default.jpg\"/>\n\n<p><lb/>THE</p>\n<p><lb/><w>Prince</w> <w>of</w> <w>Denmarke</w></p></body></text></TEI>"
    let pages = TEIRenderer.pages(in: doc)
    let of = try XCTUnwrap(TEIRenderer.words(of: pages[0]).first { $0.surface == "of" })
    let at = TEIWordPosition(line: of.place.line, word: of.place.word, surface: "of")
    let marks = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: "a", start: at, end: at))
    let drawn = TEIRenderer.pages(in: doc, highlights: marks, marksWords: true)
    XCTAssertEqual(drawn[0].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text).joined(), "of")
  }

  func testTheWholeSentenceOfAnUnsplitWord() throws {
    let pages = TEIRenderer.pages(in: document)
    // "sentence" in "First  sentence\nhere.": the supplied word is not counted.
    let sentence = TEIWordPosition(line: 1, word: 2, surface: "sentence")
    let highlights = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/p1", start: sentence, end: sentence))
    XCTAssertEqual(highlights["https://example.org/iiif/p1"], [.init(0..<21, kind: .sentence), .init(7..<15, kind: .title)])
    let read = TEIRenderer.pages(in: document, highlights: highlights)
    let runs = read[1].lines.flatMap(\.runs)
    XCTAssertEqual(runs.filter { $0.highlight == .title }.map(\.text), ["sentence"])
    // The supplied word stands inside the sentence, so it is the sentence's.
    XCTAssertEqual(runs.first { $0.text == "very" }?.highlight, .sentence)
  }

  func testSeveralWordsAreHighlightedFromTheFirstToTheLast() throws {
    let pages = TEIRenderer.pages(in: document)
    let highlights = try XCTUnwrap(
      TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/p1",
        start: .init(line: 2, word: 3, surface: "A"), end: .init(line: 2, word: 5, surface: "word")))
    XCTAssertEqual(highlights["https://example.org/iiif/p1"]?.last, .init(22..<34, kind: .title))
  }

  /// A sentence that runs onto the next image is one quote over both
  /// (user, 2026-11-01): its words from the first to the first page's end,
  /// then from the next page's start to the last, highlighted on each; not
  /// on a page that is not the next, nor where a word reads otherwise.
  func testAQuoteOverTwoFramesIsHighlightedOnBoth() throws {
    let pages = TEIRenderer.pages(in: document)
    let first = TEIWordPosition(line: 2, word: 3, surface: "A")
    let last = TEIWordPosition(line: 1, word: 2, surface: "on")
    let highlights = try XCTUnwrap(
      TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/p1", start: first, end: last,
        endFrameID: "https://example.org/iiif/p2"))
    let read = TEIRenderer.pages(in: document, highlights: highlights)
    func titled(_ page: Int) -> String {
      read[page].lines.flatMap(\.runs).filter { $0.highlight == .title }.map(\.text).joined()
    }
    XCTAssertEqual(titled(1).trimmingCharacters(in: .whitespacesAndNewlines), "A split word")
    XCTAssertEqual(titled(2).trimmingCharacters(in: .whitespacesAndNewlines), "goes on")
    XCTAssertEqual(titled(3), "")
    XCTAssertNil(
      TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/p1", start: first, end: last,
        endFrameID: "https://example.org/iiif/p3"))
    XCTAssertNil(
      TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/p1", start: first,
        end: .init(line: 1, word: 2, surface: "off"), endFrameID: "https://example.org/iiif/p2"))
  }

  func testAWordThatReadsOtherwiseIsNotHighlighted() {
    let pages = TEIRenderer.pages(in: document)
    let moved = TEIWordPosition(line: 2, word: 3, surface: "word")
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/p1", start: moved, end: moved))
    let absent = TEIWordPosition(line: 9, word: 1, surface: "word")
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/p1", start: absent, end: absent))
    let word = TEIWordPosition(line: 2, word: 4, surface: "word")
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/nowhere", start: word, end: word))
  }

  /// The same pages as gnorium-python's `units` counts them
  /// (tests/test_quotes.py `TAGGED`, test_anchor_alignment.py).
  func testWordsAreCountedAsTheQuotesCountsThem() throws {
    let tagged = """
      <TEI><text><body><pb n="1" facs="https://example.org/iiif/t0/full/1300,/0/default.jpg"/><p>\
      <w lemma="the" pos="DET">The</w> <w lemma="computer" pos="NOUN">Computors</w> \
      <w lemma="compute" pos="VERB">computed</w>; <w lemma="computer" pos="NOUN">compu-<lb/>ter</w> \
      <hi rend="italic"><w lemma="computer" pos="NOUN">computor</w></hi> \
      <w lemma="computer" pos="VERB">computer</w>.</p>\
      <pb n="2" facs="https://example.org/iiif/t1/full/1300,/0/default.jpg"/><p>\
      <w>The</w> <w part="I">compu-</w></p>\
      <pb n="3" facs="https://example.org/iiif/t2/full/1300,/0/default.jpg"/><p>\
      <w part="F">ter</w> <w>won</w> Roſæ</p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: tagged)
    let computor = TEIWordPosition(line: 2, word: 1, surface: "computor")
    XCTAssertEqual(
      TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/t0", start: computor, end: computor)?[
        "https://example.org/iiif/t0"]?.last?.kind, .title)
    // A word broken over a page is counted where it starts, its surface both parts.
    let broken = TEIWordPosition(line: 1, word: 2, surface: "compu-ter")
    XCTAssertNotNil(TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/t1", start: broken, end: broken))
    // The next page counts from its own first word; untagged text is counted by its tokens.
    let won = TEIWordPosition(line: 1, word: 1, surface: "won")
    let rosae = TEIWordPosition(line: 1, word: 2, surface: "rosæ")
    XCTAssertNotNil(TEIRenderer.quote(in: pages, frameID: "https://example.org/iiif/t2", start: won, end: rosae))
  }
  /// A figure's `<figDesc>` and an incident's `<desc>` are the encoder's
  /// words about the page, never a word of it: the same page as
  /// gnorium-python `test_the_encoders_descriptions_are_not_words`.
  func testTheEncodersDescriptionsAreNotWords() {
    let page = """
      <TEI><text><body><pb n="1" facs="https://example.org/iiif/f0/full/1300,/0/default.jpg"/>\
      <p>A woodcut <figure bbox="1 2 3 4"><head>Fig. 1</head>\
      <figDesc>Bones of a right hand</figDesc></figure> of the hand<lb/>\
      and <incident><desc>a cough</desc></incident>more</p>\
      </body></text></TEI>
      """
    let words = TEIRenderer.words(of: TEIRenderer.pages(in: page)[0])
    XCTAssertEqual(words.map(\.surface), ["A", "woodcut", "Fig", ".", "1", "of", "the", "hand", "and", "more"])
    XCTAssertEqual(words.map(\.place.line), [1, 1, 2, 2, 2, 3, 3, 3, 4, 4])
    XCTAssertEqual(words.map(\.place.word), [1, 2, 1, 2, 3, 1, 2, 3, 1, 2])
  }

  /// A `<figure>` starts a new line and so does what follows it: its caption
  /// keeps its own line(s), and the text after the whole figure, caption
  /// included, starts a new line; the same pages as gnorium-python
  /// `test_a_figure_is_set_apart_on_its_own_lines`.
  func testAFigureIsSetApartOnItsOwnLines() {
    func places(_ body: String) -> [String] {
      let page = #"<TEI><text><body><pb n="1" facs="https://example.org/iiif/g0/full/1300,/0/default.jpg"/>"#
        + body + "</body></text></TEI>"
      return TEIRenderer.words(of: TEIRenderer.pages(in: page)[0]).map {
        "\($0.place.line).\($0.place.word) \($0.surface)"
      }
    }
    XCTAssertEqual(
      places("<p>see<figure><figDesc>A device</figDesc></figure>it</p>"), ["1.1 see", "2.1 it"])
    XCTAssertEqual(
      places("<p>A cut<lb/><figure><head>Fig. 2<lb/>The hand</head></figure>below</p>"),
      ["1.1 A", "1.2 cut", "2.1 Fig", "2.2 .", "2.3 2", "3.1 The", "3.2 hand", "4.1 below"])
  }

  /// A formula's words are the symbols it prints: each MathML token (mi, mn,
  /// mo) one word, an mtext's runs between white space, an operator printing
  /// nothing (U+2061) none; its TeX annotation, the white space between
  /// MathML's elements and a formula without MathML are never read. The same
  /// page as gnorium-python `test_a_formulas_words_are_the_symbols_it_prints`.
  func testAFormulasWordsAreTheSymbolsItPrints() {
    let math = #"<math xmlns="http://www.w3.org/1998/Math/MathML" display="inline">"#
    let page =
      #"<TEI><text><body><pb n="1" facs="https://example.org/iiif/f0/full/1300,/0/default.jpg"/>"#
      + #"<p><s><w lemma="let" class="verb">Let</w> <formula notation="mathml">"# + math
      + "<semantics><mrow><mi>sin</mi><mo>\u{2061}</mo><mi>x</mi><mo>=</mo>"
      + "<mfrac><mrow><mi>a</mi><mo>+</mo><mi>b</mi></mrow><mrow><mi>c</mi></mrow></mfrac></mrow>"
      + #"<annotation encoding="application/x-tex">\sin x=\frac{a+b}{c}</annotation></semantics></math></formula> "#
      + #"<w lemma="hold" class="verb">hold</w><pc>.</pc></s><lb/>and <formula notation="mathml">"# + math
      + "<semantics>\n  <mrow>\n    <mn>2</mn><mo>×</mo><mi>log</mi><mi>y</mi>\n    <mtext>for all</mtext>\n  </mrow>\n"
      + #"  <annotation encoding="application/x-tex">2\times\log y\text{for all}</annotation>\#n</semantics></math>"#
      + #"</formula> <formula notation="tex">\log z</formula> so</p></body></text></TEI>"#
    let words = TEIRenderer.words(of: TEIRenderer.pages(in: page)[0])
    XCTAssertEqual(
      words.map { "\($0.place.line).\($0.place.word) \($0.surface)" },
      [
        "1.1 Let", "1.2 sin", "1.3 x", "1.4 =", "1.5 a", "1.6 +", "1.7 b", "1.8 c", "1.9 hold", "1.10 .",
        "2.1 and", "2.2 2", "2.3 ×", "2.4 log", "2.5 y", "2.6 for", "2.7 all", "2.8 so",
      ])
    XCTAssertEqual(
      words.map(\.element),
      ["w", "mi", "mi", "mo", "mi", "mo", "mi", "mi", "w", "pc", "", "mn", "mo", "mi", "mi", "mtext", "mtext", ""])
    // The text sets a space between two symbols (diplomatic-codepoints-v7):
    // "Let sin\u{2061} x = a + b c hold.", so x is at 9 and = at 11.
    let pages = TEIRenderer.pages(in: page)
    for (word, surface, offset) in [(3, "x", 9), (4, "=", 11), (8, "c", 19), (9, "hold", 21)] {
      let at = TEIWordPosition(line: 1, word: word, surface: surface)
      let title = TEIRenderer.quote(
        in: pages, frameID: "https://example.org/iiif/f0", start: at, end: at)?["https://example.org/iiif/f0"]?
        .first { $0.kind == .title }
      XCTAssertEqual(title?.range, offset..<(offset + surface.unicodeScalars.count), surface)
    }
  }

  /// A formula's mark that could not be read is TEI's gap in MathML's
  /// semantics: one U+FFFC set apart as a symbol is, never a word. The same
  /// page as gnorium-python `test_an_unreadable_mark_in_a_formula_is_a_gap_not_a_word`.
  func testAnUnreadableMarkInAFormulaIsAGapNotAWord() {
    let page =
      #"<TEI><text><body><pb n="1" facs="https://example.org/iiif/g0/full/1300,/0/default.jpg"/>"#
      + #"<p><formula notation="mathml"><math xmlns="http://www.w3.org/1998/Math/MathML" display="inline">"#
      + #"<semantics><mrow><mi>a</mi><mo>+</mo><semantics><mrow/><annotation-xml encoding="application/tei+xml">"#
      + #"<gap xmlns="http://www.tei-c.org/ns/1.0" reason="illegible"/></annotation-xml></semantics><mi>b</mi></mrow>"#
      + #"<annotation encoding="application/x-tex">a+\text{[?]}b</annotation></semantics></math></formula> end</p>"#
      + "</body></text></TEI>"
    let pages = TEIRenderer.pages(in: page)
    XCTAssertEqual(
      TEIRenderer.words(of: pages[0]).map { "\($0.place.line).\($0.place.word) \($0.surface)" },
      ["1.1 a", "1.2 +", "1.3 b", "1.4 end"])
    // "a + \u{FFFC} b end": b at 6.
    let at = TEIWordPosition(line: 1, word: 3, surface: "b")
    let title = TEIRenderer.quote(
      in: pages, frameID: "https://example.org/iiif/g0", start: at, end: at)?["https://example.org/iiif/g0"]?
      .first { $0.kind == .title }
    XCTAssertEqual(title?.range, 6..<7)
  }

  /// A line starts after each `<lb/>` and at each verse line, block and a
  /// speech's first child, once text was read since the last start; the same
  /// page as gnorium-python `test_verse_lines_and_blocks_start_lines_without_line_breaks`.
  func testVerseAndBlocksStartLinesWithoutLineBreaks() throws {
    let verse = """
      <TEI><text><body><pb n="1" facs="https://example.org/iiif/v0/full/1300,/0/default.jpg"/>\
      <fw type="header"><w lemma="the">The</w> <w lemma="tragedy">Tragedy</w></fw>\
      <sp><speaker><w lemma="king">King.</w></speaker>\
      <l><w lemma="take">Take</w> <w lemma="thy">thy</w></l>\
      <l><w lemma="and">And</w> <w lemma="king">king</w><lb/></l>\
      <l><lb/><w lemma="but">But</w></l></sp>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: verse)
    let page = "https://example.org/iiif/v0"
    for (line, word, surface) in [(1, 2, "Tragedy"), (2, 1, "King."), (3, 2, "thy"), (4, 2, "king"), (5, 1, "But")] {
      let at = TEIWordPosition(line: line, word: word, surface: surface)
      XCTAssertNotNil(
        TEIRenderer.quote(in: pages, frameID: page, start: at, end: at), "\(surface) is not line \(line), word \(word)")
    }
    // The <lb/> ending line 4 and the one opening the next verse line are one line.
    let none = TEIWordPosition(line: 6, word: 1, surface: "But")
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: page, start: none, end: none))
  }

  /// `tei-line-word-v7` parity with gnorium-python `quotes/text.py`:
  /// leading `<fw>` furniture before `<w part="F">` does not stop the
  /// continuation from being skipped, and an intervening `<note>` does not
  /// sever an intra-page `<w part="I">…<w part="F">` broken word.
  func testBrokenWordsTrackFurnitureAndNotesSeparately() throws {
    let doc = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/b0/full/1300,/0/default.jpg"/>\
      <p><w part="I">ser</w><note><w>gloss</w></note><lb break="no"/><w part="F">uants</w> <w part="I">king</w></p>\
      <pb n="2" facs="https://example.org/iiif/b1/full/1300,/0/default.jpg"/>\
      <fw type="header"><w>HAMLET</w></fw>\
      <p><w part="F">dom</w> <w>here</w></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: doc)
    XCTAssertEqual(TEIRenderer.words(of: pages[0]).map(\.surface), ["seruants", "gloss", "king"])
    XCTAssertEqual(TEIRenderer.words(of: pages[1]).map(\.surface), ["HAMLET", "here"])
  }

  func testMorphemeQuoteEndpointsCompareIDsByExactUTF8Bytes() throws {
    let nfc = "\u{00E9}"
    let nfd = "e\u{0301}"
    let frame = "https://example.org/iiif/morph"
    let xml = """
      <TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>\
      <pb n="1" facs="\(frame)/full/max/0/default.jpg"/>\
      <p><w><m xml:id="\(nfc)">a</m><m xml:id="e&#x301;">b</m></w></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml, marksWords: true)
    let posNFC = TEIWordPosition(line: 1, word: 1, surface: "ab", morphemeID: nfc)
    let posNFD = TEIWordPosition(line: 1, word: 1, surface: "ab", morphemeID: nfd)
    XCTAssertNotEqual(posNFC, posNFD)

    let marksNFC = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: frame, start: posNFC, end: posNFC))
    let marksNFD = try XCTUnwrap(TEIRenderer.quote(in: pages, frameID: frame, start: posNFD, end: posNFD))
    XCTAssertEqual(marksNFC[frame]?.filter { $0.kind == .title }.map(\.range), [0..<1])
    XCTAssertEqual(marksNFD[frame]?.filter { $0.kind == .title }.map(\.range), [1..<2])
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: frame, start: posNFC, end: posNFD))
    XCTAssertNil(TEIRenderer.quote(in: pages, frameID: frame, start: posNFD, end: posNFC))
  }
}
