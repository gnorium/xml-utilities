import XCTest
import XMLUtilities

/// Regression tests for TEI projection streams and cross-page gloss resolution:
/// stream-aware sentence projection, stream-local sentence chaining and
/// adjacency checks across intervening notes/furniture, and cross-page
/// broken-word surface resolution in `TEIRenderer.quoteWords`.
final class TEIProjectionStreamsAndGlossTests: XCTestCase {

  // MARK: - Intra-page sentence stream isolation

  func testIntraPageSplitBodySentenceAroundNoteKeepsOneNumberAndExcludesNote() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1">we</w></s>\
      <note xml:id="n1"><s><w xml:id="wn">aside</w></s></note>\
      <s part="F"><w xml:id="w2">go</w></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let page = try XCTUnwrap(pages.first)
    let frameID = "https://example.org/iiif/p1"

    let words = TEIRenderer.words(of: page)
    let w1 = try XCTUnwrap(words.first { $0.id == "w1" })
    let wn = try XCTUnwrap(words.first { $0.id == "wn" })
    let w2 = try XCTUnwrap(words.first { $0.id == "w2" })

    // Body parts share sentence 0; intervening note gets its own independent sentence 1.
    let sentenceMap = TEIRenderer.sentences(of: page)
    XCTAssertEqual(sentenceMap[w1.place], 0)
    XCTAssertEqual(sentenceMap[wn.place], 1)
    XCTAssertEqual(sentenceMap[w2.place], 0)

    // Quoting "we" chains to "go", excludes "aside", and does not truncate at the note.
    let w1Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: page)?.first)
    let marksFromStart = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: frameID, start: w1Span.start, end: w1Span.end))
    let renderedStart = TEIRenderer.pages(in: xml, highlights: marksFromStart)[0].lines.flatMap(\.runs)
    let highlightedStart = renderedStart.filter { $0.highlight != nil }.map(\.text).joined(separator: " ")
    XCTAssertEqual(highlightedStart, "we go")
    XCTAssertFalse(renderedStart.contains { $0.text.contains("aside") && $0.highlight != nil })
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(in: pages, frameID: frameID, start: w1Span.start, end: w1Span.end),
      "go")
    let wordsFromStart = TEIRenderer.quoteWords(in: pages, frameID: frameID, start: w1Span.start, end: w1Span.end)
    XCTAssertEqual(wordsFromStart.map(\.word.surface), ["we", "go"])
    XCTAssertEqual(wordsFromStart.filter(\.isTitle).map(\.word.surface), ["we"])

    // Quoting "go" walks backward across the note to "we", still excluding "aside".
    let w2Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w2"], on: page)?.first)
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(in: pages, frameID: frameID, start: w2Span.start, end: w2Span.end),
      "we")
    let wordsFromEnd = TEIRenderer.quoteWords(in: pages, frameID: frameID, start: w2Span.start, end: w2Span.end)
    XCTAssertEqual(wordsFromEnd.map(\.word.surface), ["we", "go"])
    XCTAssertEqual(wordsFromEnd.filter(\.isTitle).map(\.word.surface), ["go"])

    // Multi-word span from "we" through "go" also excludes "aside".
    let wordsAcrossNote = TEIRenderer.quoteWords(in: pages, frameID: frameID, start: w1Span.start, end: w2Span.end)
    XCTAssertEqual(wordsAcrossNote.map(\.word.surface), ["we", "go"])
    XCTAssertEqual(wordsAcrossNote.filter(\.isTitle).map(\.word.surface), ["we", "go"])

    // Quoting "aside" stays inside the note sentence alone.
    let wnSpan = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["wn"], on: page)?.first)
    let noteWords = TEIRenderer.quoteWords(in: pages, frameID: frameID, start: wnSpan.start, end: wnSpan.end)
    XCTAssertEqual(noteWords.map(\.word.surface), ["aside"])
    XCTAssertEqual(noteWords.filter(\.isTitle).map(\.word.surface), ["aside"])
  }

  func testInterveningNoteWithSplitOrOrphanPartDoesNotStealBodySentence() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1">we</w></s>\
      <note xml:id="n1"><s part="I"><w xml:id="na">noteA</w></s><s part="F"><w xml:id="nb">noteB</w></s></note>\
      <s part="M"><w xml:id="w2">still</w></s>\
      <note xml:id="n2"><s part="F"><w xml:id="nc">orphan</w></s></note>\
      <s part="F"><w xml:id="w3">go</w></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let page = try XCTUnwrap(pages.first)
    let frameID = "https://example.org/iiif/p1"
    let words = TEIRenderer.words(of: page)
    func place(_ id: String) throws -> TEIWordPlace {
      try XCTUnwrap(words.first { $0.id == id }).place
    }

    let sentenceMap = TEIRenderer.sentences(of: page)
    XCTAssertEqual(sentenceMap[try place("w1")], 0)
    XCTAssertEqual(sentenceMap[try place("w2")], 0)
    XCTAssertEqual(sentenceMap[try place("w3")], 0)
    XCTAssertEqual(sentenceMap[try place("na")], 1)
    XCTAssertEqual(sentenceMap[try place("nb")], 1)
    XCTAssertEqual(sentenceMap[try place("nc")], 2)

    let w2Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w2"], on: page)?.first)
    XCTAssertEqual(
      TEIRenderer.quoteWords(in: pages, frameID: frameID, start: w2Span.start, end: w2Span.end).map(\.word.surface),
      ["we", "still", "go"])
    let naSpan = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["na"], on: page)?.first)
    XCTAssertEqual(
      TEIRenderer.quoteWords(in: pages, frameID: frameID, start: naSpan.start, end: naSpan.end).map(\.word.surface),
      ["noteA", "noteB"])
    let ncSpan = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["nc"], on: page)?.first)
    XCTAssertEqual(
      TEIRenderer.quoteWords(in: pages, frameID: frameID, start: ncSpan.start, end: ncSpan.end).map(\.word.surface),
      ["orphan"])
  }

  // MARK: - Cross-page sentence continuation across notes

  func testCrossPageSplitBodySentenceChainsAcrossIndependentNoteOnNextPage() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1">we</w></s></p>\
      <note xml:id="n0"><s><w xml:id="w0">foot</w></s></note>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/>\
      <note xml:id="n1"><s><w xml:id="wn">aside</w></s></note>\
      <p><s part="F"><w xml:id="w2">go</w><pc>.</pc></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/p1"
    let f2 = "https://example.org/iiif/p2"

    // Forward walk from page 1 skips both page 1's trailing note and page 2's leading note.
    let w1Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first)
    let marksForward = try XCTUnwrap(
      TEIRenderer.quote(in: pages, frameID: f1, start: w1Span.start, end: w1Span.end))
    XCTAssertEqual(marksForward[f1]?.filter { $0.kind == .sentence }.count, 1)
    XCTAssertEqual(marksForward[f2]?.filter { $0.kind == .sentence }.count, 1)
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(in: pages, frameID: f1, start: w1Span.start, end: w1Span.end),
      "go.")
    let wordsForward = TEIRenderer.quoteWords(in: pages, frameID: f1, start: w1Span.start, end: w1Span.end)
    XCTAssertEqual(wordsForward.map(\.word.surface), ["we", "go", "."])
    XCTAssertEqual(wordsForward.map(\.frameID), [f1, f2, f2])

    // Backward walk from page 2 chains cleanly back to page 1, excluding both notes.
    let w2Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w2"], on: pages[1])?.first)
    let wordsBackward = TEIRenderer.quoteWords(in: pages, frameID: f2, start: w2Span.start, end: w2Span.end)
    XCTAssertEqual(wordsBackward.map(\.word.surface), ["we", "go", "."])
    XCTAssertEqual(wordsBackward.filter(\.isTitle).map(\.word.surface), ["go"])
    XCTAssertEqual(
      TEIRenderer.surroundingSentence(in: pages, frameID: f2, start: w2Span.start, end: w2Span.end),
      "we .")
  }

  func testClosedNotesDoNotChainAcrossPagesWhilePageSpanningNoteDoes() throws {
    let separateNotes = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/a/full/100,/0/default.jpg"/>\
      <note xml:id="n1"><s part="I"><w xml:id="w1">alpha</w></s></note>\
      <pb n="2" facs="https://example.org/iiif/b/full/100,/0/default.jpg"/>\
      <note xml:id="n2"><s part="F"><w xml:id="w2">beta</w></s></note>\
      </body></text></TEI>
      """
    let separatePages = TEIRenderer.pages(in: separateNotes)
    let w1Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: separatePages[0])?.first)
    let separateMarks = try XCTUnwrap(
      TEIRenderer.quote(in: separatePages, frameID: "https://example.org/iiif/a", start: w1Span.start, end: w1Span.end))
    XCTAssertNil(separateMarks["https://example.org/iiif/b"])

    let spanningNote = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/a/full/100,/0/default.jpg"/>\
      <note xml:id="n1"><p><s part="I"><w xml:id="w1">alpha</w></s></p>\
      <pb n="2" facs="https://example.org/iiif/b/full/100,/0/default.jpg"/>\
      <p><s part="F"><w xml:id="w2">beta</w></s></p></note>\
      </body></text></TEI>
      """
    let spanningPages = TEIRenderer.pages(in: spanningNote)
    let spanW1 = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: spanningPages[0])?.first)
    let spanningWords = TEIRenderer.quoteWords(
      in: spanningPages, frameID: "https://example.org/iiif/a", start: spanW1.start, end: spanW1.end)
    XCTAssertEqual(spanningWords.map(\.word.surface), ["alpha", "beta"])
  }

  // MARK: - Stream-local consecutive-sentence helper

  func testStreamLocalConsecutiveSentenceHelperTreatsNoteSeparatedBodySentencesAsConsecutive() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s><w xml:id="b1">One</w><pc>.</pc></s>\
      <note xml:id="n1"><s><w xml:id="na">Aside</w><pc>.</pc></s><s><w xml:id="nb">More</w><pc>.</pc></s></note>\
      <s part="I"><w xml:id="b2a">Two</w></s>\
      <note xml:id="n2"><s><w xml:id="nc">Other</w><pc>.</pc></s></note>\
      <s part="F"><w xml:id="b2b">ends</w><pc>.</pc></s>\
      <s><w xml:id="b3">Three</w><pc>.</pc></s></p>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/>\
      <fw type="header"><s><w xml:id="fw2">HEAD</w></s></fw>\
      <note xml:id="n3"><s><w xml:id="nd">Plate</w><pc>.</pc></s></note>\
      <pb n="3" facs="https://example.org/iiif/p3/full/100,/0/default.jpg"/>\
      <fw type="header"><s><w xml:id="fw3">HEAD</w></s></fw>\
      <note xml:id="n4"><s><w xml:id="ne">Gloss</w><pc>.</pc></s></note>\
      <p><s><w xml:id="b4">Four</w><pc>.</pc></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/p1"
    let f2 = "https://example.org/iiif/p2"
    let f3 = "https://example.org/iiif/p3"

    func place(_ id: String, on pageIndex: Int) throws -> TEIWordPlace {
      try XCTUnwrap(TEIRenderer.words(of: pages[pageIndex]).first { $0.id == id }).place
    }

    let b1 = try place("b1", on: 0)
    let na = try place("na", on: 0)
    let nb = try place("nb", on: 0)
    let b2a = try place("b2a", on: 0)
    let nc = try place("nc", on: 0)
    let b2b = try place("b2b", on: 0)
    let b3 = try place("b3", on: 0)
    let fw2 = try place("fw2", on: 1)
    let nd = try place("nd", on: 1)
    let fw3 = try place("fw3", on: 2)
    let ne = try place("ne", on: 2)
    let b4 = try place("b4", on: 2)

    let ordinals = TEIRenderer.sentenceStreamOrdinals(in: pages)
    XCTAssertEqual(ordinals[0][b1], TEISentenceOrdinal(stream: .body, ordinal: 0))
    XCTAssertEqual(ordinals[0][b2a], TEISentenceOrdinal(stream: .body, ordinal: 1))
    XCTAssertEqual(ordinals[0][b2b], TEISentenceOrdinal(stream: .body, ordinal: 1))
    XCTAssertEqual(ordinals[0][b3], TEISentenceOrdinal(stream: .body, ordinal: 2))
    XCTAssertEqual(ordinals[2][b4], TEISentenceOrdinal(stream: .body, ordinal: 3))
    XCTAssertEqual(ordinals[0][na]?.stream, ordinals[0][nb]?.stream)
    XCTAssertEqual(ordinals[0][na]?.ordinal, 0)
    XCTAssertEqual(ordinals[0][nb]?.ordinal, 1)
    XCTAssertNotEqual(ordinals[0][na]?.stream, ordinals[0][nc]?.stream)

    // Body sentences separated by notes (and by a note/furniture-only page) are consecutive.
    XCTAssertTrue(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f1, start: b1, endFrameID: nil, end: b1),
          (startFrameID: f1, start: b2a, endFrameID: nil, end: b2b),
          (startFrameID: f1, start: b3, endFrameID: nil, end: b3),
          (startFrameID: f3, start: b4, endFrameID: nil, end: b4),
        ],
        in: pages))

    // Skipping a body sentence is rejected.
    XCTAssertFalse(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f1, start: b1, endFrameID: nil, end: b1),
          (startFrameID: f1, start: b3, endFrameID: nil, end: b3),
        ],
        in: pages))

    // Two parts of the same split sentence are one sentence, not consecutive distinct sentences.
    XCTAssertFalse(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f1, start: b2a, endFrameID: nil, end: b2a),
          (startFrameID: f1, start: b2b, endFrameID: nil, end: b2b),
        ],
        in: pages))

    // Crossing from body into a note or between distinct notes is rejected.
    XCTAssertFalse(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f1, start: b1, endFrameID: nil, end: b1),
          (startFrameID: f1, start: na, endFrameID: nil, end: na),
        ],
        in: pages))
    XCTAssertFalse(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f1, start: nb, endFrameID: nil, end: nb),
          (startFrameID: f1, start: nc, endFrameID: nil, end: nc),
        ],
        in: pages))
    XCTAssertFalse(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f2, start: nd, endFrameID: nil, end: nd),
          (startFrameID: f3, start: ne, endFrameID: nil, end: ne),
        ],
        in: pages))

    // Two sentences inside the same note are consecutive.
    XCTAssertTrue(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f1, start: na, endFrameID: nil, end: na),
          (startFrameID: f1, start: nb, endFrameID: nil, end: nb),
        ],
        in: pages))

    // Page furniture across pages is isolated per page.
    XCTAssertFalse(
      TEIRenderer.areConsecutiveSentences(
        [
          (startFrameID: f2, start: fw2, endFrameID: nil, end: fw2),
          (startFrameID: f3, start: fw3, endFrameID: nil, end: fw3),
        ],
        in: pages))
  }

  // MARK: - Cross-page broken-word surface resolution in quoteWords

  func testQuoteWordsResolvesCrossPageBrokenWordAndPreservesOpeningIdentity() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w0">Before</w> \
      <w xml:id="w1" part="I" facs="#z1" lemma="hamlet" class="noun">ham</w></s></p>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/>\
      <p><s part="F"><w part="F" facs="#z2">let</w> <w xml:id="w2">after</w><pc>.</pc></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/p1"
    let f2 = "https://example.org/iiif/p2"

    let span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first)
    XCTAssertEqual(span.start.surface, "hamlet")

    let words = TEIRenderer.quoteWords(in: pages, frameID: f1, start: span.start, end: span.end)
    XCTAssertEqual(words.map(\.word.surface), ["Before", "hamlet", "after", "."])
    XCTAssertEqual(words.map(\.frameID), [f1, f1, f2, f2])

    let titled = try XCTUnwrap(words.first(where: \.isTitle))
    XCTAssertEqual(words.filter(\.isTitle).count, 1)
    XCTAssertEqual(titled.frameID, f1)
    XCTAssertEqual(titled.word.surface, "hamlet")
    XCTAssertEqual(titled.word.place, TEIWordPlace(line: 1, word: 2))
    XCTAssertEqual(titled.word.id, "w1")
    XCTAssertEqual(titled.word.zones, ["z1"])
    XCTAssertEqual(titled.word.lemma, "hamlet")
    XCTAssertEqual(titled.word.wordClass, "noun")

    // Even when another word in the sentence is anchored, the broken word still resolves whole.
    let w0Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w0"], on: pages[0])?.first)
    let wordsFromW0 = TEIRenderer.quoteWords(in: pages, frameID: f1, start: w0Span.start, end: w0Span.end)
    XCTAssertEqual(wordsFromW0.map(\.word.surface), ["Before", "hamlet", "after", "."])
    XCTAssertEqual(wordsFromW0.filter(\.isTitle).map(\.word.surface), ["Before"])
  }

  func testQuoteWordsResolvesCrossPageBrokenWordInterruptedByNoteOnPageTwo() throws {
    let xml = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1" part="I" facs="#z1">ham</w></s></p>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/>\
      <note xml:id="n1"><w xml:id="wn">ed</w></note>\
      <p><s part="F"><w part="F" facs="#z2">let</w> <w xml:id="w2">spoke</w><pc>.</pc></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: xml)
    let f1 = "https://example.org/iiif/p1"

    let span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first)
    XCTAssertEqual(span.start.surface, "hamlet")

    let words = TEIRenderer.quoteWords(in: pages, frameID: f1, start: span.start, end: span.end)
    XCTAssertEqual(words.map(\.word.surface), ["hamlet", "spoke", "."])
    let titled = try XCTUnwrap(words.first(where: \.isTitle))
    XCTAssertEqual(titled.word.surface, "hamlet")
    XCTAssertEqual(titled.word.place, TEIWordPlace(line: 1, word: 1))
    XCTAssertEqual(titled.word.id, "w1")
    XCTAssertEqual(titled.word.zones, ["z1"])

    // Unsegmented pages (no <s>) also resolve the complete surface and exclude the page-2 note.
    let unsegmented = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/u1/full/100,/0/default.jpg"/>\
      <p><w xml:id="w1" part="I" facs="#z1">ham</w></p>\
      <pb n="2" facs="https://example.org/iiif/u2/full/100,/0/default.jpg"/>\
      <note><w xml:id="wn">ed</w></note>\
      <p><w part="F" facs="#z2">let</w> <w xml:id="w2">spoke</w></p>\
      </body></text></TEI>
      """
    let unsegPages = TEIRenderer.pages(in: unsegmented)
    let unsegSpan = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: unsegPages[0])?.first)
    let unsegWords = TEIRenderer.quoteWords(
      in: unsegPages, frameID: "https://example.org/iiif/u1", start: unsegSpan.start, end: unsegSpan.end)
    XCTAssertEqual(unsegWords.map(\.word.surface), ["hamlet", "spoke"])
    XCTAssertEqual(unsegWords.first?.word.id, "w1")
    XCTAssertEqual(unsegWords.first?.word.zones, ["z1"])
  }

  func testQuoteWordsResolvesThreePageBrokenWordAndIsolatesDanglingNotePart() throws {
    let threePage = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1" part="I" facs="#z1">un</w></s></p>\
      <note><s><w xml:id="wn" part="I">dangling</w></s></note>\
      <pb n="2" facs="https://example.org/iiif/p2/full/100,/0/default.jpg"/>\
      <p><s part="M"><w part="M">der</w></s></p>\
      <pb n="3" facs="https://example.org/iiif/p3/full/100,/0/default.jpg"/>\
      <p><s part="F"><w part="F">stand</w> <w xml:id="w2">now</w></s></p>\
      </body></text></TEI>
      """
    let pages = TEIRenderer.pages(in: threePage)
    let f1 = "https://example.org/iiif/p1"

    let w1Span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: pages[0])?.first)
    XCTAssertEqual(w1Span.start.surface, "understand")
    let bodyWords = TEIRenderer.quoteWords(in: pages, frameID: f1, start: w1Span.start, end: w1Span.end)
    XCTAssertEqual(bodyWords.map(\.word.surface), ["understand", "now"])
    XCTAssertEqual(bodyWords.first?.word.id, "w1")
    XCTAssertEqual(bodyWords.first?.word.zones, ["z1"])
    XCTAssertEqual(bodyWords.first?.isTitle, true)

    // The dangling note `<w part="I">dangling</w>` must not consume page 2's body continuation.
    let wnSpan = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["wn"], on: pages[0])?.first)
    XCTAssertEqual(wnSpan.start.surface, "dangling")
    let noteWords = TEIRenderer.quoteWords(in: pages, frameID: f1, start: wnSpan.start, end: wnSpan.end)
    XCTAssertEqual(noteWords.map(\.word.surface), ["dangling"])
  }

  func testPunctuationMarkBetweenBrokenWordPartsDoesNotSeverWordIntraPageOrCrossPage() throws {
    // Intra-page hyphen `<pc>-</pc>` between `<w part="I">` and `<w part="F">` keeps one joined word.
    let intraPage = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/p1/full/100,/0/default.jpg"/>\
      <p><s><w xml:id="w1" part="I" facs="#z1">un</w><pc>-</pc><lb/><w part="F" facs="#z2">known</w> <w xml:id="w2">land</w></s></p>\
      </body></text></TEI>
      """
    let intraPages = TEIRenderer.pages(in: intraPage)
    let intraWords = TEIRenderer.words(of: intraPages[0])
    XCTAssertEqual(intraWords.map(\.surface), ["unknown", "-", "land"])
    let w1 = try XCTUnwrap(intraWords.first { $0.id == "w1" })
    XCTAssertEqual(w1.surface, "unknown")
    XCTAssertEqual(w1.zones, ["z1", "z2"])

    // Cross-page hyphen `<pc>-</pc>` at the end of page 1 must not sever page 2's `<w part="F">`.
    let crossPage = """
      <TEI><text><body>\
      <pb n="1" facs="https://example.org/iiif/c1/full/100,/0/default.jpg"/>\
      <p><s part="I"><w xml:id="w1" part="I" facs="#z1">un</w><pc>-</pc></s></p>\
      <pb n="2" facs="https://example.org/iiif/c2/full/100,/0/default.jpg"/>\
      <p><s part="F"><w part="F" facs="#z2">known</w> <w xml:id="w2">land</w></s></p>\
      </body></text></TEI>
      """
    let crossPages = TEIRenderer.pages(in: crossPage)
    let span = try XCTUnwrap(TEIRenderer.quoteSpans(of: ["w1"], on: crossPages[0])?.first)
    XCTAssertEqual(span.start.surface, "unknown")
    let quoted = TEIRenderer.quoteWords(
      in: crossPages, frameID: "https://example.org/iiif/c1", start: span.start, end: span.end)
    XCTAssertEqual(quoted.map(\.word.surface), ["unknown", "-", "land"])
  }
}
