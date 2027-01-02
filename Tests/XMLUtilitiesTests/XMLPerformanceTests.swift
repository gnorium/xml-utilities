import XCTest

@testable import XMLUtilities

/// Regression and performance tests for XML formatting and namespace scanning:
/// linear-time `PrettyItem.breakability(in:)` across long runs of consecutive
/// XML comments, O(1) active-table `TEIMarkup.NamespaceStack` with undo logs,
/// and consistent `TEIMarkup.maxNestingDepth` (512) enforcement across linear
/// content/span/opening-tag scanners.
final class XMLPerformanceTests: XCTestCase {

  // MARK: - Deterministic PRNG

  private struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
      self.state = seed
    }

    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
      Int(next() % UInt64(upperBound))
    }
  }

  // MARK: - Linear-time breakability & 20,000 consecutive comments

  func testTwentyThousandConsecutiveCommentsFormatAndPrettifyInLinearTime() {
    let commentCount = 20_000
    let xml = "<body>" + String(repeating: "<!--x-->", count: commentCount) + "</body>"
    let expected = "<body>\n" + String(repeating: "  <!--x-->\n", count: commentCount) + "</body>"

    let clock = ContinuousClock()
    var formatted = ""
    let formatElapsed = clock.measure {
      formatted = XMLFormatter.formatted(xml)
    }
    XCTAssertEqual(formatted, expected)
    XCTAssertLessThan(formatElapsed, Duration.seconds(1), "XMLFormatter.formatted took \(formatElapsed)")

    var prettified = ""
    let prettifyElapsed = clock.measure {
      prettified = XMLFormatter.prettified(xml)
    }
    XCTAssertEqual(prettified, expected)
    XCTAssertLessThan(prettifyElapsed, Duration.seconds(1), "XMLFormatter.prettified took \(prettifyElapsed)")

    // Idempotence on already-laid-out comments.
    XCTAssertEqual(XMLFormatter.formatted(formatted), formatted)
    XCTAssertEqual(XMLFormatter.prettified(prettified), prettified)
  }

  func testBreakabilityMatchesBreakableExhaustivelyAcrossEdgeCombinations() {
    let readings: [PrettyItem.Reading] = [.block, .silent, .text]
    let projections: [PrettyItem.Projection] = [.separator, .silent, .word, .text]
    let spaces = ["", " "]

    // Empty and single-item slices.
    XCTAssertEqual(PrettyItem.breakability(in: []), [])
    for rL in readings {
      for rR in readings {
        for pL in projections {
          for pR in projections {
            for space in spaces {
              let items = [
                PrettyItem(text: "a", indent: 0, space: space, reading: (rL, rR), projection: (pL, pR))
              ]
              let fast = PrettyItem.breakability(in: items)
              XCTAssertEqual(fast.count, 1)
              XCTAssertEqual(fast[0], PrettyItem.breakable(before: 0, in: items))
            }
          }
        }
      }
    }

    // Exhaustive 2-item combinations across all active right/left edges and space flags.
    for r0 in readings {
      for p0 in projections {
        for s0 in spaces {
          for r1 in readings {
            for p1 in projections {
              for s1 in spaces {
                let items = [
                  PrettyItem(text: "a", indent: 0, space: s0, reading: (.silent, r0), projection: (.silent, p0)),
                  PrettyItem(text: "b", indent: 0, space: s1, reading: (r1, .silent), projection: (p1, .silent)),
                ]
                let fast = PrettyItem.breakability(in: items)
                for index in 0..<items.count {
                  XCTAssertEqual(
                    fast[index],
                    PrettyItem.breakable(before: index, in: items),
                    "2-item mismatch at \(index): (\(r0),\(p0),\(s0)) -> (\(r1),\(p1),\(s1))")
                }
              }
            }
          }
        }
      }
    }

    // Exhaustive 3-item reading combinations (with neutral separator projection).
    for r0 in readings {
      for s0 in spaces {
        for r1L in readings {
          for r1R in readings {
            for s1 in spaces {
              for r2 in readings {
                for s2 in spaces {
                  let items = [
                    PrettyItem(
                      text: "0", indent: 0, space: s0, reading: (.silent, r0), projection: (.separator, .separator)),
                    PrettyItem(
                      text: "1", indent: 0, space: s1, reading: (r1L, r1R), projection: (.separator, .separator)),
                    PrettyItem(
                      text: "2", indent: 0, space: s2, reading: (r2, .silent), projection: (.separator, .separator)),
                  ]
                  let fast = PrettyItem.breakability(in: items)
                  for index in 0..<items.count {
                    XCTAssertEqual(
                      fast[index],
                      PrettyItem.breakable(before: index, in: items),
                      "3-item reading mismatch at \(index)")
                  }
                }
              }
            }
          }
        }
      }
    }

    // Exhaustive 3-item projection combinations (with neutral block reading).
    for p0 in projections {
      for s0 in spaces {
        for p1L in projections {
          for p1R in projections {
            for s1 in spaces {
              for p2 in projections {
                for s2 in spaces {
                  let items = [
                    PrettyItem(
                      text: "0", indent: 0, space: s0, reading: (.block, .block), projection: (.silent, p0)),
                    PrettyItem(
                      text: "1", indent: 0, space: s1, reading: (.block, .block), projection: (p1L, p1R)),
                    PrettyItem(
                      text: "2", indent: 0, space: s2, reading: (.block, .block), projection: (p2, .silent)),
                  ]
                  let fast = PrettyItem.breakability(in: items)
                  for index in 0..<items.count {
                    XCTAssertEqual(
                      fast[index],
                      PrettyItem.breakable(before: index, in: items),
                      "3-item projection mismatch at \(index)")
                  }
                }
              }
            }
          }
        }
      }
    }

    // Coupled reading/projection edge cases where one resolves before a space boundary
    // while the other continues scanning into the spaced item.
    let trickyCases: [[PrettyItem]] = [
      [
        PrettyItem(text: "0", indent: 0, space: "", reading: (.block, .block), projection: (.separator, .separator)),
        PrettyItem(text: "1", indent: 0, space: " ", reading: (.silent, .silent), projection: (.silent, .silent)),
        PrettyItem(text: "2", indent: 0, space: "", reading: (.text, .text), projection: (.text, .text)),
      ],
      [
        PrettyItem(text: "0", indent: 0, space: "", reading: (.text, .text), projection: (.word, .word)),
        PrettyItem(text: "1", indent: 0, space: "", reading: (.silent, .silent), projection: (.word, .silent)),
        PrettyItem(text: "2", indent: 0, space: " ", reading: (.block, .block), projection: (.text, .text)),
      ],
      [
        PrettyItem(text: "0", indent: 0, space: "", reading: (.text, .text), projection: (.word, .word)),
        PrettyItem(text: "1", indent: 0, space: "", reading: (.block, .silent), projection: (.silent, .silent)),
        PrettyItem(text: "2", indent: 0, space: " ", reading: (.text, .text), projection: (.text, .text)),
      ],
      [
        PrettyItem(text: "0", indent: 0, space: " ", reading: (.silent, .block), projection: (.silent, .silent)),
        PrettyItem(text: "1", indent: 0, space: "", reading: (.text, .text), projection: (.text, .text)),
      ],
      [
        PrettyItem(text: "0", indent: 0, space: " ", reading: (.silent, .silent), projection: (.silent, .text)),
        PrettyItem(text: "1", indent: 0, space: "", reading: (.block, .text), projection: (.text, .text)),
      ],
    ]
    for items in trickyCases {
      let fast = PrettyItem.breakability(in: items)
      for index in 0..<items.count {
        XCTAssertEqual(fast[index], PrettyItem.breakable(before: index, in: items))
      }
    }
  }

  func testBreakabilityMatchesBreakableOnRandomizedSequences() {
    let readings: [PrettyItem.Reading] = [.block, .silent, .silent, .text]
    let projections: [PrettyItem.Projection] = [.separator, .silent, .silent, .word, .text]
    var rng = SplitMix64(seed: 0x38F0_7E57_2026_1225)

    for trial in 0..<1_500 {
      let count = 1 + rng.nextInt(upperBound: 24)
      var items: [PrettyItem] = []
      items.reserveCapacity(count)
      for i in 0..<count {
        let rL = readings[rng.nextInt(upperBound: readings.count)]
        let rR = readings[rng.nextInt(upperBound: readings.count)]
        let pL = projections[rng.nextInt(upperBound: projections.count)]
        let pR = projections[rng.nextInt(upperBound: projections.count)]
        let space = rng.nextInt(upperBound: 4) == 0 ? " " : ""
        items.append(PrettyItem(text: "\(i)", indent: 0, space: space, reading: (rL, rR), projection: (pL, pR)))
      }
      let fast = PrettyItem.breakability(in: items)
      XCTAssertEqual(fast.count, items.count)
      for index in 0..<items.count {
        let reference = PrettyItem.breakable(before: index, in: items)
        if fast[index] != reference {
          XCTFail("Mismatch in trial \(trial) at index \(index) of \(count)")
          return
        }
      }
    }
  }

  // MARK: - Nesting depth enforcement & O(1) NamespaceStack

  func testTwentyThousandDeepNestingRejectedFastAcrossAllLinearScanners() {
    let depth = 20_000
    let deep = String(repeating: "<div>", count: depth) + "<text>x</text>" + String(repeating: "</div>", count: depth)

    let clock = ContinuousClock()
    var extractedText: String? = "sentinel"
    let textElapsed = clock.measure {
      extractedText = XMLFormatter.text(of: deep)
    }
    XCTAssertNil(extractedText)
    XCTAssertLessThan(textElapsed, Duration.milliseconds(500), "XMLFormatter.text took \(textElapsed)")

    var contentFound = true
    let contentElapsed = clock.measure {
      contentFound = TEIMarkup.elementContentWithContext(named: "text", in: deep, teiOnly: true) != nil
    }
    XCTAssertFalse(contentFound)
    XCTAssertLessThan(contentElapsed, Duration.milliseconds(500))

    var spans: [TEIMarkup.ElementSpan] = []
    let spansElapsed = clock.measure {
      spans = TEIMarkup.elementSpans(named: "text", in: deep, teiOnly: true)
    }
    XCTAssertTrue(spans.isEmpty)
    XCTAssertLessThan(spansElapsed, Duration.milliseconds(500))

    var opening: (tag: String, rawName: String)?
    let openingElapsed = clock.measure {
      opening = XMLFormatter.openingElement("text", in: deep)
    }
    XCTAssertNil(opening)
    XCTAssertLessThan(openingElapsed, Duration.milliseconds(500))

    // Overflow occurring inside an already-opened matching element must also abort cleanly.
    let deepInside = "<text>" + String(repeating: "<div>", count: 600) + "x" + String(repeating: "</div>", count: 600) + "</text>"
    XCTAssertNil(XMLFormatter.text(of: deepInside))
    XCTAssertTrue(TEIMarkup.elementSpans(named: "text", in: deepInside, teiOnly: true).isEmpty)
  }

  func testExactMaxNestingDepthBoundaryAndSiblingReset() throws {
    let limit = TEIMarkup.maxNestingDepth  // 512

    // 511 outer wrappers + <text> = depth 512 (accepted across all scanners).
    let atLimit = String(repeating: "<div>", count: limit - 1) + "<text>ok</text>" + String(repeating: "</div>", count: limit - 1)
    XCTAssertEqual(XMLFormatter.text(of: atLimit), "ok")
    let ctx = try XCTUnwrap(TEIMarkup.elementContentWithContext(named: "text", in: atLimit, teiOnly: true))
    XCTAssertEqual(String(atLimit[ctx.range]), "ok")
    let spans = TEIMarkup.elementSpans(named: "text", in: atLimit, teiOnly: true)
    XCTAssertEqual(spans.count, 1)
    XCTAssertEqual(spans[0].content.map { String(atLimit[$0]) }, "ok")
    let open = try XCTUnwrap(XMLFormatter.openingElement("text", in: atLimit))
    XCTAssertEqual(open.tag, "<text>")
    XCTAssertEqual(open.rawName, "text")

    // 512 outer wrappers + <text> = depth 513 (rejected across all scanners).
    let overLimit = String(repeating: "<div>", count: limit) + "<text>deep</text>" + String(repeating: "</div>", count: limit)
    XCTAssertNil(XMLFormatter.text(of: overLimit))
    XCTAssertNil(TEIMarkup.elementContentWithContext(named: "text", in: overLimit, teiOnly: true))
    XCTAssertTrue(TEIMarkup.elementSpans(named: "text", in: overLimit, teiOnly: true).isEmpty)
    XCTAssertNil(XMLFormatter.openingElement("text", in: overLimit))

    // Self-closing <text/> at depth 513 is also consistently rejected.
    let overLimitSelfClosing = String(repeating: "<div>", count: limit) + "<text/>" + String(repeating: "</div>", count: limit)
    XCTAssertNil(TEIMarkup.elementContentWithContext(named: "text", in: overLimitSelfClosing, teiOnly: true))
    XCTAssertTrue(TEIMarkup.elementSpans(named: "text", in: overLimitSelfClosing, teiOnly: true).isEmpty)
    XCTAssertNil(XMLFormatter.openingElement("text", in: overLimitSelfClosing))

    // A 512-deep tree that closes cleanly back to depth 0 allows subsequent sibling elements.
    let siblingAfterLimit =
      String(repeating: "<div>", count: limit) + "leaf" + String(repeating: "</div>", count: limit) + "<text>after</text>"
    XCTAssertEqual(XMLFormatter.text(of: siblingAfterLimit), "after")
    XCTAssertEqual(TEIMarkup.elementSpans(named: "text", in: siblingAfterLimit, teiOnly: true).count, 1)
    XCTAssertEqual(XMLFormatter.openingElement("text", in: siblingAfterLimit)?.tag, "<text>")
  }

  func testNamespaceStackShadowingRestoringTruncatingAndValueSemantics() {
    var ns = TEIMarkup.NamespaceStack(initialBindings: [
      "": TEIMarkup.teiNamespace,
      "a": "urn:init-a",
    ])

    XCTAssertEqual(ns.resolve(prefix: nil), TEIMarkup.teiNamespace)
    XCTAssertEqual(ns.resolve(prefix: "a"), "urn:init-a")
    XCTAssertNil(ns.resolve(prefix: "b"))
    XCTAssertTrue(ns.isTEI(prefix: nil))
    XCTAssertTrue(ns.isTEI(prefix: "tei"))
    XCTAssertEqual(ns.activeBindings, ["": TEIMarkup.teiNamespace, "a": "urn:init-a"])

    // Push a frame shadowing default namespace and `a`, and adding `b` + non-TEI `tei`.
    ns.push(
      rawName: "outer", localName: "outer", prefix: nil,
      token: #"<outer xmlns="urn:other" xmlns:a="urn:a1" xmlns:b="urn:b1" xmlns:tei="urn:not-tei">"#[...])
    XCTAssertEqual(ns.resolve(prefix: nil), "urn:other")
    XCTAssertFalse(ns.isTEI(prefix: nil))
    XCTAssertEqual(ns.resolve(prefix: "a"), "urn:a1")
    XCTAssertEqual(ns.resolve(prefix: "b"), "urn:b1")
    XCTAssertEqual(ns.resolve(prefix: "tei"), "urn:not-tei")
    XCTAssertFalse(ns.isTEI(prefix: "tei"))
    // ownBindings override takes precedence without mutating active state.
    XCTAssertEqual(ns.resolve(prefix: "a", ownBindings: ["a": "urn:own"]), "urn:own")
    XCTAssertTrue(ns.isTEI(prefix: nil, ownBindings: ["": TEIMarkup.teiNamespace]))
    XCTAssertEqual(ns.resolve(prefix: "a"), "urn:a1")

    // Push a deeper frame unbinding default namespace (`xmlns=""`) and re-shadowing `a` and `tei`.
    ns.push(
      rawName: "mid", localName: "mid", prefix: nil,
      token: #"<mid xmlns="" xmlns:a="urn:a2" xmlns:tei="http://www.tei-c.org/ns/1.0">"#[...])
    XCTAssertEqual(ns.resolve(prefix: nil), "")
    XCTAssertFalse(ns.isTEI(prefix: nil))
    XCTAssertEqual(ns.resolve(prefix: "a"), "urn:a2")
    XCTAssertTrue(ns.isTEI(prefix: "tei"))

    // Push an inner frame via `pushFrame` adding `c` and shadowing `b`.
    ns.pushFrame(
      TEIMarkup.NamespaceStack.Frame(
        rawName: "inner", localName: "inner", prefix: nil,
        bindings: ["b": "urn:b2", "c": "urn:c1"],
        namespaceURI: "", isTEI: false, language: nil, space: nil, type: nil))
    XCTAssertEqual(ns.resolve(prefix: "b"), "urn:b2")
    XCTAssertEqual(ns.resolve(prefix: "c"), "urn:c1")

    // Snapshot preserves independent copy-on-write state across subsequent pops.
    let snapshot = ns

    // Popping `mid` unwinds both `inner` and `mid` in reverse order.
    ns.pop(rawName: "mid", localName: "mid")
    XCTAssertEqual(ns.frames.count, 1)
    XCTAssertEqual(ns.resolve(prefix: nil), "urn:other")
    XCTAssertEqual(ns.resolve(prefix: "a"), "urn:a1")
    XCTAssertEqual(ns.resolve(prefix: "b"), "urn:b1")
    XCTAssertNil(ns.resolve(prefix: "c"))
    XCTAssertEqual(ns.resolve(prefix: "tei"), "urn:not-tei")
    XCTAssertEqual(
      ns.activeBindings,
      ["": "urn:other", "a": "urn:a1", "b": "urn:b1", "tei": "urn:not-tei"])

    // Snapshot remained completely untouched.
    XCTAssertEqual(snapshot.frames.count, 3)
    XCTAssertEqual(snapshot.resolve(prefix: "a"), "urn:a2")
    XCTAssertEqual(snapshot.resolve(prefix: "b"), "urn:b2")
    XCTAssertEqual(snapshot.resolve(prefix: "c"), "urn:c1")
    XCTAssertTrue(snapshot.isTEI(prefix: "tei"))

    // Truncating to 0 restores exact initialBindings.
    ns.truncate(to: 0)
    XCTAssertTrue(ns.frames.isEmpty)
    XCTAssertEqual(ns.resolve(prefix: nil), TEIMarkup.teiNamespace)
    XCTAssertEqual(ns.resolve(prefix: "a"), "urn:init-a")
    XCTAssertNil(ns.resolve(prefix: "b"))
    XCTAssertNil(ns.resolve(prefix: "tei"))
    XCTAssertTrue(ns.isTEI(prefix: nil))
    XCTAssertTrue(ns.isTEI(prefix: "tei"))
    XCTAssertEqual(ns.activeBindings, ["": TEIMarkup.teiNamespace, "a": "urn:init-a"])
  }

  func testNestedDocumentWithinLimitResolvesShadowedAndRestoredNamespaces() throws {
    // Valid nested document near the depth ceiling with shadowed/restored `xmlns`, `xmlns:t`, and `xmlns:tei`.
    let wrappers = 250
    let xml =
      #"<TEI xmlns="http://www.tei-c.org/ns/1.0" xmlns:t="http://www.tei-c.org/ns/1.0">"#
      + String(repeating: "<div>", count: wrappers)
      + #"<foreign xmlns="urn:foreign" xmlns:t="urn:not-tei" xmlns:tei="urn:not-tei">"#
      + #"<text>ignored-default</text><t:text>ignored-prefixed</t:text><tei:text>ignored-tei</tei:text>"#
      + #"<nested xmlns="http://www.tei-c.org/ns/1.0"><skip/></nested>"#
      + "</foreign>"
      + #"<tei:text xml:lang="en">restored</tei:text>"#
      + String(repeating: "</div>", count: wrappers)
      + "</TEI>"

    let extracted = XMLFormatter.text(of: xml)
    XCTAssertEqual(extracted, "restored")

    let spans = TEIMarkup.elementSpans(named: "text", in: xml, teiOnly: true)
    XCTAssertEqual(spans.count, 1)
    let span = try XCTUnwrap(spans.first)
    XCTAssertEqual(span.content.map { String(xml[$0]) }, "restored")
    XCTAssertEqual(span.outerBindings[""], TEIMarkup.teiNamespace)
    XCTAssertEqual(span.outerBindings["t"], TEIMarkup.teiNamespace)
    XCTAssertNil(span.outerBindings["tei"])

    let opening = try XCTUnwrap(XMLFormatter.openingElement("text", in: xml))
    XCTAssertEqual(opening.tag, #"<tei:text xml:lang="en">"#)
    XCTAssertEqual(opening.rawName, "tei:text")
  }

  func testPageBearingNestingDepthLimitIsConsistentAt512And513() {
    func buildPageDoc(divCount: Int) -> String {
      #"<TEI xmlns="http://www.tei-c.org/ns/1.0"><text><body>"#
        + String(repeating: "<div>", count: divCount)
        + #"<pb n="1" facs="https://example.org/iiif/depth/full/max/0/default.jpg"/><p>ok</p>"#
        + String(repeating: "</div>", count: divCount)
        + "</body></text></TEI>"
    }

    // 3 outer tags (<TEI>, <text>, <body>) + 508 <div>s = 511 open ancestors -> <pb/> and <p> at depth 512.
    let atLimit = buildPageDoc(divCount: 508)
    XCTAssertEqual(TEIRenderer.pageRanges(in: atLimit).count, 1)
    XCTAssertEqual(TEIRenderer.pageFrames(in: atLimit).count, 1)
    XCTAssertEqual(TEIRenderer.outerTextPageSpans(in: atLimit).count, 1)
    XCTAssertEqual(TEIRenderer.pages(in: atLimit).count, 1)
    XCTAssertEqual(TEIRenderer.buildPageRangeIndex(in: atLimit).ranges.count, 1)

    // 3 outer tags + 509 <div>s = 512 open ancestors -> <pb/> at depth 513 must be rejected identically.
    let pastLimit = buildPageDoc(divCount: 509)
    XCTAssertTrue(TEIRenderer.pageRanges(in: pastLimit).isEmpty)
    XCTAssertTrue(TEIRenderer.pageFrames(in: pastLimit).isEmpty)
    XCTAssertTrue(TEIRenderer.outerTextPageSpans(in: pastLimit).isEmpty)
    XCTAssertTrue(TEIRenderer.pages(in: pastLimit).isEmpty)
    XCTAssertTrue(TEIRenderer.buildPageRangeIndex(in: pastLimit).ranges.isEmpty)
  }
}
