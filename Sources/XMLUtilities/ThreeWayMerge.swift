#if SERVER
  import Foundation

  /// Reconcile two changes to one page, when they do not touch the same or
  /// neighboring lines.
  ///
  /// Two readers find two faults on a page and ask for both. Neither knew of
  /// the other, so each correction was made from the same starting text: one
  /// spells out the side labels, the other replaces a literal "blank". Both are
  /// right, and refusing the second because the first arrived first would make
  /// the order of two clicks decide what the record says.
  ///
  /// So: a line-wise three-way merge, the one `diff3` and Git do. Where an
  /// unchanged common line separates the two edits, each side's change stands.
  /// Where both sides change the same or neighboring lines to different text
  /// (with no unchanged line between them), nothing is guessed—the merge fails
  /// and a person decides, because a merge of two transcriptions is a third
  /// transcription that nobody made and nobody reviewed.
  public enum ThreeWayMerge {
    public enum Outcome: Sendable, Equatable {
      /// The two changes touch different lines; this is both of them.
      case merged(String)
      /// They disagree about the same line. The lines in question are named so
      /// the page can say where.
      case conflict(lines: [String])
    }

    /// Detailed outcome of a three-way merge including exact UTF-8 byte-level
    /// mutation indicators so overlapping identical edits (`A` and `B` both
    /// `X -> Y`) record empty deltas instead of falsely reversing `A` when `B`
    /// is reverted (`F56`).
    public struct DetailedOutcome: Sendable, Equatable {
      public let outcome: Outcome
      /// `true` iff merged UTF-8 bytes differ from normalized `ours`.
      public let didMutateOurs: Bool
      /// `true` iff merged UTF-8 bytes differ from normalized `base`.
      public let didMutateBase: Bool

      public init(outcome: Outcome, didMutateOurs: Bool, didMutateBase: Bool) {
        self.outcome = outcome
        self.didMutateOurs = didMutateOurs
        self.didMutateBase = didMutateBase
      }
    }

    /// Normalizes CRLF (`\r\n`) and bare CR (`\r`) to LF (`\n`) at the UTF-8
    /// byte level so combining marks and NFC/NFD sequences are preserved verbatim.
    private static func normalizeNewlines(_ text: String) -> String {
      guard text.utf8.contains(0x0D) else { return text }
      let bytes = Array(text.utf8)
      var out: [UInt8] = []
      out.reserveCapacity(bytes.count)
      var i = 0
      while i < bytes.count {
        if bytes[i] == 0x0D {
          out.append(0x0A)
          i += (i + 1 < bytes.count && bytes[i + 1] == 0x0A) ? 2 : 1
        } else {
          out.append(bytes[i])
          i += 1
        }
      }
      return String(decoding: out, as: UTF8.self)
    }

    /// Cumulative alignment work budget across both `base -> ours` and
    /// `base -> theirs` passes (DP cells, occurrence-map scans, and anchor
    /// selection). Exhausting this budget aborts alignment cleanly and returns
    /// `.conflict(lines: [budgetExhaustedConflictMarker])`.
    public static let maxWorkUnits = 12_000_000

    /// Conflict line marker emitted when `maxWorkUnits` is exhausted.
    public static let budgetExhaustedConflictMarker = "[merge budget exceeded]"

    /// Direct LCS DP threshold for small/medium documents (`<= 1,024` lines on
    /// both sides) where global exact LCS is cheap.
    private static let smallDocumentDPThreshold = 262_144
    /// Direct LCS DP threshold for large documents (`> 1,024` lines), keeping
    /// total leaf DP work bounded at `O(N * sqrt(L))` (`128 * N`).
    private static let largeDocumentDPThreshold = 16_384
    private static let smallDocumentLineLimit = 1_024

    private enum AlignmentOutcome {
      case aligned([Int?])
      case budgetExhausted
    }

    /// `exact` (default `true`) aligns and reconciles lines byte-for-byte,
    /// preserving all leading/trailing whitespace and mixed-content formatting.
    /// When `exact` is `false`, trimmed lines are used solely as alignment keys
    /// while merged output is always emitted from the original untrimmed lines,
    /// so authoritative XML is never reconstructed from stripped strings (`F06`).
    /// All comparisons are UTF-8 byte-exact (never Unicode canonically normalized)
    /// so NFC/NFD edits are preserved rather than silently dropped (`F07`).
    public static func merge(base: String, ours: String, theirs: String, exact: Bool = true) -> Outcome {
      merge(base: base, ours: ours, theirs: theirs, exact: exact, workBudget: maxWorkUnits)
    }

    public static func mergeDetailed(
      base: String, ours: String, theirs: String, exact: Bool = true
    ) -> DetailedOutcome {
      mergeDetailed(base: base, ours: ours, theirs: theirs, exact: exact, workBudget: maxWorkUnits)
    }

    static func mergeDetailed(
      base: String, ours: String, theirs: String, exact: Bool = true, workBudget: Int
    ) -> DetailedOutcome {
      let normalizedBase = normalizeNewlines(base)
      let normalizedOurs = normalizeNewlines(ours)
      let normalizedTheirs = normalizeNewlines(theirs)
      let outcome = merge(
        base: normalizedBase, ours: normalizedOurs, theirs: normalizedTheirs,
        exact: exact, workBudget: workBudget)
      switch outcome {
      case .merged(let merged):
        return DetailedOutcome(
          outcome: outcome,
          didMutateOurs: !merged.utf8.elementsEqual(normalizedOurs.utf8),
          didMutateBase: !merged.utf8.elementsEqual(normalizedBase.utf8))
      case .conflict:
        return DetailedOutcome(outcome: outcome, didMutateOurs: false, didMutateBase: false)
      }
    }

    static func merge(
      base: String, ours: String, theirs: String, exact: Bool = true, workBudget: Int
    ) -> Outcome {
      let base = normalizeNewlines(base)
      let ours = normalizeNewlines(ours)
      let theirs = normalizeNewlines(theirs)
      if ours.utf8.elementsEqual(theirs.utf8) { return .merged(ours) }
      if ours.utf8.elementsEqual(base.utf8) { return .merged(theirs) }
      if theirs.utf8.elementsEqual(base.utf8) { return .merged(ours) }

      let rawBaseLines = splitNormalizedLines(base)
      let rawOurLines = splitNormalizedLines(ours)
      let rawTheirLines = splitNormalizedLines(theirs)

      // Intern every raw line's exact UTF-8 bytes into compact integer IDs once so
      // reconciliation compares raw bytes without ever normalizing Unicode or
      // dropping significant whitespace.
      var rawInternTable: [[UInt8]: Int] = [:]
      rawInternTable.reserveCapacity(rawBaseLines.count + rawOurLines.count)
      func internRaw(_ lines: [String]) -> [Int] {
        var ids: [Int] = []
        ids.reserveCapacity(lines.count)
        for line in lines {
          let bytes = Array(line.utf8)
          if let existing = rawInternTable[bytes] {
            ids.append(existing)
          } else {
            let id = rawInternTable.count
            rawInternTable[bytes] = id
            ids.append(id)
          }
        }
        return ids
      }

      let rawBaseIDs = internRaw(rawBaseLines)
      let rawOurIDs = internRaw(rawOurLines)
      let rawTheirIDs = internRaw(rawTheirLines)

      let compareBaseIDs: [Int]
      let compareOurIDs: [Int]
      let compareTheirIDs: [Int]
      if exact {
        compareBaseIDs = rawBaseIDs
        compareOurIDs = rawOurIDs
        compareTheirIDs = rawTheirIDs
      } else {
        var compareInternTable: [[UInt8]: Int] = [:]
        compareInternTable.reserveCapacity(rawBaseLines.count + rawOurLines.count)
        func internTrimmed(_ lines: [String]) -> [Int] {
          var ids: [Int] = []
          ids.reserveCapacity(lines.count)
          for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let bytes = Array(trimmed.utf8)
            if let existing = compareInternTable[bytes] {
              ids.append(existing)
            } else {
              let id = compareInternTable.count
              compareInternTable[bytes] = id
              ids.append(id)
            }
          }
          return ids
        }
        compareBaseIDs = internTrimmed(rawBaseLines)
        compareOurIDs = internTrimmed(rawOurLines)
        compareTheirIDs = internTrimmed(rawTheirLines)
      }

      // Standard diff3: match base -> ours and base -> theirs under one shared
      // cumulative work budget, then reconcile each hunk between consecutive
      // sync anchors using raw byte IDs and raw output lines.
      var remainingWork = max(0, workBudget)
      guard case .aligned(let oursMap) = matchLineIDs(from: compareBaseIDs, to: compareOurIDs, remainingWork: &remainingWork),
        case .aligned(let theirsMap) = matchLineIDs(from: compareBaseIDs, to: compareTheirIDs, remainingWork: &remainingWork)
      else {
        return .conflict(lines: [budgetExhaustedConflictMarker])
      }

      var merged: [String] = []
      merged.reserveCapacity(max(rawOurLines.count, rawTheirLines.count))
      var conflicts: [String] = []
      var prevB = 0
      var prevO = 0
      var prevT = 0

      func reconcileHunk(endB: Int, endO: Int, endT: Int) {
        let baseRun = rawBaseLines[prevB..<endB]
        let ourRun = rawOurLines[prevO..<endO]
        let theirRun = rawTheirLines[prevT..<endT]
        let baseRunIDs = rawBaseIDs[prevB..<endB]
        let ourRunIDs = rawOurIDs[prevO..<endO]
        let theirRunIDs = rawTheirIDs[prevT..<endT]

        if ourRunIDs.elementsEqual(theirRunIDs) {
          merged.append(contentsOf: ourRun)
        } else if ourRunIDs.elementsEqual(baseRunIDs) {
          merged.append(contentsOf: theirRun)
        } else if theirRunIDs.elementsEqual(baseRunIDs) {
          merged.append(contentsOf: ourRun)
        } else {
          conflicts.append(contentsOf: baseRun.isEmpty ? Array(ourRun) : Array(baseRun))
          merged.append(contentsOf: ourRun)
        }
      }

      for b in 0..<rawBaseLines.count {
        guard let o = oursMap[b], let t = theirsMap[b] else { continue }
        reconcileHunk(endB: b, endO: o, endT: t)
        if rawOurIDs[o] == rawTheirIDs[t] {
          merged.append(rawOurLines[o])
        } else if rawOurIDs[o] == rawBaseIDs[b] {
          merged.append(rawTheirLines[t])
        } else if rawTheirIDs[t] == rawBaseIDs[b] {
          merged.append(rawOurLines[o])
        } else {
          conflicts.append(rawBaseLines[b])
          merged.append(rawOurLines[o])
        }
        prevB = b + 1
        prevO = o + 1
        prevT = t + 1
      }
      reconcileHunk(endB: rawBaseLines.count, endO: rawOurLines.count, endT: rawTheirLines.count)

      guard conflicts.isEmpty else { return .conflict(lines: conflicts) }
      return .merged(merged.joined(separator: "\n"))
    }

    private static func splitNormalizedLines(_ normalized: String) -> [String] {
      normalized.utf8.split(separator: 0x0A, omittingEmptySubsequences: false).map {
        String(decoding: $0, as: UTF8.self)
      }
    }

    static func lines(of text: String, exact: Bool = true) -> [String] {
      normalizeNewlines(text).utf8.split(separator: 0x0A, omittingEmptySubsequences: false).map {
        let line = String(decoding: $0, as: UTF8.self)
        return exact ? line : line.trimmingCharacters(in: .whitespaces)
      }
    }

    /// Maps each index of `base` to its matched index in `target` (strictly
    /// increasing) via prefix/suffix trimming + iterative Patience/balanced-
    /// Histogram subdivision and exact LCS under `maxWorkUnits`, comparing
    /// lines by exact UTF-8 bytes.
    static func matchLines(from base: [String], to target: [String]) -> [Int?] {
      var internTable: [[UInt8]: Int] = [:]
      internTable.reserveCapacity(base.count + target.count)
      func intern(_ lines: [String]) -> [Int] {
        lines.map { line in
          let bytes = Array(line.utf8)
          if let existing = internTable[bytes] { return existing }
          let id = internTable.count
          internTable[bytes] = id
          return id
        }
      }
      var remainingWork = maxWorkUnits
      switch matchLineIDs(from: intern(base), to: intern(target), remainingWork: &remainingWork) {
      case .aligned(let mapping): return mapping
      case .budgetExhausted: return [Int?](repeating: nil, count: base.count)
      }
    }

    /// Returns the element of non-empty strictly ascending `sorted` closest to
    /// `target`, breaking ties deterministically with the smaller index.
    private static func closest(in sorted: [Int], to target: Int) -> Int {
      var lo = 0
      var hi = sorted.count
      while lo < hi {
        let mid = lo + (hi - lo) / 2
        if sorted[mid] < target {
          lo = mid + 1
        } else {
          hi = mid
        }
      }
      if lo == 0 { return sorted[0] }
      if lo == sorted.count { return sorted[sorted.count - 1] }
      let left = sorted[lo - 1]
      let right = sorted[lo]
      return (target - left) <= (right - target) ? left : right
    }

    /// Iterative worklist alignment with balanced duplicate-anchor selection
    /// and cumulative work-budget accounting across all subproblems.
    private static func matchLineIDs(
      from base: [Int], to target: [Int], remainingWork: inout Int
    ) -> AlignmentOutcome {
      var result = [Int?](repeating: nil, count: base.count)
      guard !base.isEmpty, !target.isEmpty else { return .aligned(result) }

      let dpLimit =
        (base.count <= smallDocumentLineLimit && target.count <= smallDocumentLineLimit)
        ? smallDocumentDPThreshold
        : largeDocumentDPThreshold

      struct Subproblem {
        let bStart: Int
        let bEnd: Int
        let tStart: Int
        let tEnd: Int
      }

      var stack: [Subproblem] = [Subproblem(bStart: 0, bEnd: base.count, tStart: 0, tEnd: target.count)]

      while let current = stack.popLast() {
        var bStart = current.bStart
        var bEnd = current.bEnd
        var tStart = current.tStart
        var tEnd = current.tEnd

        // Trim common prefix and suffix, charging matched comparisons to budget.
        var trimmed = 0
        while bStart < bEnd && tStart < tEnd && base[bStart] == target[tStart] {
          result[bStart] = tStart
          bStart += 1
          tStart += 1
          trimmed += 1
        }
        while bStart < bEnd && tStart < tEnd && base[bEnd - 1] == target[tEnd - 1] {
          bEnd -= 1
          tEnd -= 1
          result[bEnd] = tEnd
          trimmed += 1
        }
        if trimmed > 0 {
          guard remainingWork >= trimmed else { return .budgetExhausted }
          remainingWork -= trimmed
        }

        let m = bEnd - bStart
        let n = tEnd - tStart
        guard m > 0, n > 0 else { continue }

        let (product, overflow) = m.multipliedReportingOverflow(by: n)
        if !overflow && product <= dpLimit && product <= remainingWork {
          remainingWork -= product
          let cols = n + 1
          var dp = [Int32](repeating: 0, count: (m + 1) * cols)
          for i in stride(from: m - 1, through: 0, by: -1) {
            let rowOffset = i * cols
            let nextRowOffset = (i + 1) * cols
            let bLine = base[bStart + i]
            for j in stride(from: n - 1, through: 0, by: -1) {
              if bLine == target[tStart + j] {
                dp[rowOffset + j] = dp[nextRowOffset + j + 1] + 1
              } else {
                let down = dp[nextRowOffset + j]
                let right = dp[rowOffset + j + 1]
                dp[rowOffset + j] = down >= right ? down : right
              }
            }
          }
          var i = 0
          var j = 0
          while i < m && j < n {
            if base[bStart + i] == target[tStart + j] {
              result[bStart + i] = tStart + j
              i += 1
              j += 1
            } else if dp[(i + 1) * cols + j] >= dp[i * cols + j + 1] {
              i += 1
            } else {
              j += 1
            }
          }
          continue
        }

        // Large unmatched region (or smaller than `dpLimit` when remaining work
        // cannot afford full DP): build occurrence maps once and subdivide via
        // Patience unique anchors or balanced duplicate Histogram anchors.
        let occurrenceCost = m + n
        guard remainingWork >= occurrenceCost else { return .budgetExhausted }
        remainingWork -= occurrenceCost

        var baseOccurrences: [Int: [Int]] = [:]
        baseOccurrences.reserveCapacity(min(m, 4_096))
        for i in bStart..<bEnd {
          baseOccurrences[base[i], default: []].append(i)
        }
        var targetOccurrences: [Int: [Int]] = [:]
        targetOccurrences.reserveCapacity(min(n, 4_096))
        for j in tStart..<tEnd {
          targetOccurrences[target[j], default: []].append(j)
        }

        guard remainingWork >= m else { return .budgetExhausted }
        remainingWork -= m
        var pairs: [(b: Int, t: Int)] = []
        for i in bStart..<bEnd {
          let lineID = base[i]
          if let bs = baseOccurrences[lineID], bs.count == 1,
            let ts = targetOccurrences[lineID], ts.count == 1
          {
            pairs.append((i, ts[0]))
          }
        }

        if !pairs.isEmpty {
          let lisCost = max(1, pairs.count)
          guard remainingWork >= lisCost else { return .budgetExhausted }
          remainingWork -= lisCost

          // Longest increasing subsequence on `t` values of `pairs`.
          var tails: [Int] = []
          var tailIdx: [Int] = []
          var prev = [Int](repeating: -1, count: pairs.count)
          for idx in pairs.indices {
            let val = pairs[idx].t
            var lo = 0
            var hi = tails.count
            while lo < hi {
              let mid = lo + (hi - lo) / 2
              if tails[mid] < val { lo = mid + 1 } else { hi = mid }
            }
            if lo == tails.count {
              tails.append(val)
              tailIdx.append(idx)
            } else {
              tails[lo] = val
              tailIdx[lo] = idx
            }
            if lo > 0 { prev[idx] = tailIdx[lo - 1] }
          }
          var anchors: [(b: Int, t: Int)] = []
          var cur = tailIdx.last ?? -1
          while cur >= 0 {
            anchors.append(pairs[cur])
            cur = prev[cur]
          }
          anchors.reverse()

          var nextSubproblems: [Subproblem] = []
          nextSubproblems.reserveCapacity(anchors.count + 1)
          var curB = bStart
          var curT = tStart
          for anchor in anchors {
            if curB < anchor.b && curT < anchor.t {
              nextSubproblems.append(Subproblem(bStart: curB, bEnd: anchor.b, tStart: curT, tEnd: anchor.t))
            }
            result[anchor.b] = anchor.t
            curB = anchor.b + 1
            curT = anchor.t + 1
          }
          if curB < bEnd && curT < tEnd {
            nextSubproblems.append(Subproblem(bStart: curB, bEnd: bEnd, tStart: curT, tEnd: tEnd))
          }
          // Push larger subproblems first so the smaller subproblems pop first,
          // keeping explicit worklist depth logarithmic.
          nextSubproblems.sort {
            max($0.bEnd - $0.bStart, $0.tEnd - $0.tStart) > max($1.bEnd - $1.bStart, $1.tEnd - $1.tStart)
          }
          stack.append(contentsOf: nextSubproblems)
          continue
        }

        // Balanced duplicate Histogram fallback: pick the shared line and
        // midpoint-closest occurrence pair maximizing split balance, preferring
        // lower frequency among well-balanced anchors and breaking ties
        // deterministically by earliest indices.
        let histogramCost = max(1, baseOccurrences.count)
        guard remainingWork >= histogramCost else { return .budgetExhausted }
        remainingWork -= histogramCost

        let bMid = bStart + m / 2
        let tMid = tStart + n / 2
        let minBalancedB = m / 8
        let minBalancedT = n / 8

        struct Candidate {
          let isBalanced: Bool
          let score: Int
          let balance: Int
          let bPos: Int
          let tPos: Int

          func isBetter(than other: Candidate) -> Bool {
            if isBalanced != other.isBalanced { return isBalanced }
            if isBalanced {
              if score != other.score { return score < other.score }
              if balance != other.balance { return balance > other.balance }
            } else {
              if balance != other.balance { return balance > other.balance }
              if score != other.score { return score < other.score }
            }
            if bPos != other.bPos { return bPos < other.bPos }
            return tPos < other.tPos
          }
        }

        var best: Candidate? = nil
        for (lineID, bs) in baseOccurrences {
          guard let ts = targetOccurrences[lineID] else { continue }
          let bPos = closest(in: bs, to: bMid)
          let tPos = closest(in: ts, to: tMid)
          let bBal = min(bPos - bStart, bEnd - bPos)
          let tBal = min(tPos - tStart, tEnd - tPos)
          let candidate = Candidate(
            isBalanced: bBal >= minBalancedB && tBal >= minBalancedT,
            score: bs.count + ts.count,
            balance: bBal + tBal,
            bPos: bPos,
            tPos: tPos)
          if let currentBest = best {
            if candidate.isBetter(than: currentBest) { best = candidate }
          } else {
            best = candidate
          }
        }

        // No shared lines at all: empty LCS for this subproblem.
        guard let chosen = best else { continue }

        // Expand contiguous matching run around `(chosen.bPos, chosen.tPos)`.
        var runStartB = chosen.bPos
        var runStartT = chosen.tPos
        while runStartB > bStart && runStartT > tStart && base[runStartB - 1] == target[runStartT - 1] {
          runStartB -= 1
          runStartT -= 1
        }
        var runEndB = chosen.bPos + 1
        var runEndT = chosen.tPos + 1
        while runEndB < bEnd && runEndT < tEnd && base[runEndB] == target[runEndT] {
          runEndB += 1
          runEndT += 1
        }
        let runLen = runEndB - runStartB
        guard remainingWork >= runLen else { return .budgetExhausted }
        remainingWork -= runLen
        for offset in 0..<runLen {
          result[runStartB + offset] = runStartT + offset
        }

        let left =
          (bStart < runStartB && tStart < runStartT)
          ? Subproblem(bStart: bStart, bEnd: runStartB, tStart: tStart, tEnd: runStartT) : nil
        let right =
          (runEndB < bEnd && runEndT < tEnd)
          ? Subproblem(bStart: runEndB, bEnd: bEnd, tStart: runEndT, tEnd: tEnd) : nil
        switch (left, right) {
        case (let l?, let r?):
          let lSize = max(l.bEnd - l.bStart, l.tEnd - l.tStart)
          let rSize = max(r.bEnd - r.bStart, r.tEnd - r.tStart)
          if lSize >= rSize {
            stack.append(l)
            stack.append(r)
          } else {
            stack.append(r)
            stack.append(l)
          }
        case (let l?, nil):
          stack.append(l)
        case (nil, let r?):
          stack.append(r)
        case (nil, nil):
          break
        }
      }

      return .aligned(result)
    }
  }
#endif
