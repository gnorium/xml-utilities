#if SERVER
  import Foundation

  /// Reconcile two changes to one page, when they do not touch the same lines.
  ///
  /// Two readers find two faults on a page and ask for both. Neither knew of
  /// the other, so each correction was made from the same starting text: one
  /// spells out the side labels, the other replaces a literal "blank". Both are
  /// right, and refusing the second because the first arrived first would make
  /// the order of two clicks decide what the record says.
  ///
  /// So: a line-wise three-way merge, the one a version control system does.
  /// Where only one side changed a line, that side wins. Where both changed the
  /// same line to different text, nothing is guessed—the merge fails and a
  /// person decides, because a merge of two transcriptions is a third
  /// transcription that nobody made and nobody reviewed.
  public enum ThreeWayMerge {
    public enum Outcome: Sendable {
      /// The two changes touch different lines; this is both of them.
      case merged(String)
      /// They disagree about the same line. The lines in question are named so
      /// the page can say where.
      case conflict(lines: [String])
    }

    /// Normalizes CRLF (`\r\n`) and bare CR (`\r`) to LF (`\n`) so Swift's
    /// extended-grapheme splitting treats every newline consistently.
    private static func normalizeNewlines(_ text: String) -> String {
      guard text.utf8.contains(0x0D) else { return text }
      return text.replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    }

    /// `exact` keeps each line as written: a prompt's indentation is its
    /// Markdown. Otherwise a line is compared, and kept, without the
    /// whitespace around it—a page's markup, indented by its formatter.
    public static func merge(base: String, ours: String, theirs: String, exact: Bool = false) -> Outcome {
      let base = normalizeNewlines(base)
      let ours = normalizeNewlines(ours)
      let theirs = normalizeNewlines(theirs)
      if ours == theirs { return .merged(ours) }
      if ours == base { return .merged(theirs) }
      if theirs == base { return .merged(ours) }

      let baseLines = lines(of: base, exact: exact)
      let ourLines = lines(of: ours, exact: exact)
      let theirLines = lines(of: theirs, exact: exact)

      // Standard diff3: match base -> ours and base -> theirs with exact LCS,
      // then reconcile each hunk between consecutive sync anchors (base lines
      // matched in both versions, preserving blank lines and duplicate tags).
      let oursMap = matchLines(from: baseLines, to: ourLines)
      let theirsMap = matchLines(from: baseLines, to: theirLines)

      var merged: [String] = []
      var conflicts: [String] = []
      var prevB = 0
      var prevO = 0
      var prevT = 0

      func reconcileHunk(endB: Int, endO: Int, endT: Int) {
        let baseRun = baseLines[prevB..<endB]
        let ourRun = ourLines[prevO..<endO]
        let theirRun = theirLines[prevT..<endT]

        if ourRun.elementsEqual(theirRun) {
          merged.append(contentsOf: ourRun)
        } else if ourRun.elementsEqual(baseRun) {
          merged.append(contentsOf: theirRun)
        } else if theirRun.elementsEqual(baseRun) {
          merged.append(contentsOf: ourRun)
        } else {
          conflicts.append(contentsOf: baseRun.isEmpty ? Array(ourRun) : Array(baseRun))
          merged.append(contentsOf: ourRun)
        }
      }

      for b in 0..<baseLines.count {
        guard let o = oursMap[b], let t = theirsMap[b] else { continue }
        reconcileHunk(endB: b, endO: o, endT: t)
        merged.append(baseLines[b])
        prevB = b + 1
        prevO = o + 1
        prevT = t + 1
      }
      reconcileHunk(endB: baseLines.count, endO: ourLines.count, endT: theirLines.count)

      guard conflicts.isEmpty else { return .conflict(lines: conflicts) }
      return .merged(merged.joined(separator: "\n"))
    }

    static func lines(of text: String, exact: Bool = false) -> [String] {
      normalizeNewlines(text).split(separator: "\n", omittingEmptySubsequences: false).map {
        exact ? String($0) : String($0).trimmingCharacters(in: .whitespaces)
      }
    }

    /// Maps each index of `base` to its matched index in `target` (strictly
    /// increasing) via prefix/suffix trimming + exact LCS (with Patience
    /// unique-line subdivision when a middle region exceeds the DP budget).
    static func matchLines(from base: [String], to target: [String]) -> [Int?] {
      var result = [Int?](repeating: nil, count: base.count)
      align(
        base: base, target: target,
        bRange: 0..<base.count, tRange: 0..<target.count,
        into: &result)
      return result
    }

    private static func align(
      base: [String], target: [String],
      bRange: Range<Int>, tRange: Range<Int>,
      into result: inout [Int?]
    ) {
      var bStart = bRange.lowerBound
      var bEnd = bRange.upperBound
      var tStart = tRange.lowerBound
      var tEnd = tRange.upperBound

      while bStart < bEnd && tStart < tEnd && base[bStart] == target[tStart] {
        result[bStart] = tStart
        bStart += 1
        tStart += 1
      }
      while bStart < bEnd && tStart < tEnd && base[bEnd - 1] == target[tEnd - 1] {
        bEnd -= 1
        tEnd -= 1
        result[bEnd] = tEnd
      }

      let m = bEnd - bStart
      let n = tEnd - tStart
      guard m > 0, n > 0 else { return }

      if m * n <= 4_000_000 {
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
        return
      }

      // Large unmatched middle: anchor on lines unique to both slices (Patience LIS),
      // falling back to lowest-frequency Histogram anchors when no line is unique.
      var baseOccurrences: [String: [Int]] = [:]
      for i in bStart..<bEnd {
        baseOccurrences[base[i], default: []].append(i)
      }
      var targetOccurrences: [String: [Int]] = [:]
      for j in tStart..<tEnd {
        targetOccurrences[target[j], default: []].append(j)
      }
      var pairs: [(b: Int, t: Int)] = []
      for i in bStart..<bEnd {
        if let bs = baseOccurrences[base[i]], bs.count == 1,
          let ts = targetOccurrences[base[i]], ts.count == 1
        {
          pairs.append((i, ts[0]))
        }
      }
      if pairs.isEmpty {
        // Histogram fallback: pick the lowest-frequency shared line and align its
        // longest matching run so large repetitive regions still subdivide cleanly.
        var bestLine: String? = nil
        var bestScore = Int.max
        for (line, bs) in baseOccurrences {
          guard let ts = targetOccurrences[line] else { continue }
          let score = bs.count + ts.count
          if score < bestScore || (score == bestScore && (bestLine == nil || line < bestLine!)) {
            bestScore = score
            bestLine = line
          }
        }
        if let line = bestLine, let bs = baseOccurrences[line], let ts = targetOccurrences[line] {
          // Pair occurrences monotonically up to min(bs.count, ts.count).
          let limit = min(bs.count, ts.count)
          if limit == 1 {
            pairs.append((bs[0], ts[0]))
          } else {
            // Find the longest contiguous matching run around a shared anchor, else match
            // the middle occurrence so recursion halves the remaining region.
            let midB = bs[bs.count / 2]
            let midT = ts[ts.count / 2]
            var runStartB = midB
            var runStartT = midT
            while runStartB > bStart && runStartT > tStart && base[runStartB - 1] == target[runStartT - 1] {
              runStartB -= 1
              runStartT -= 1
            }
            var runEndB = midB + 1
            var runEndT = midT + 1
            while runEndB < bEnd && runEndT < tEnd && base[runEndB] == target[runEndT] {
              runEndB += 1
              runEndT += 1
            }
            for offset in 0..<(runEndB - runStartB) {
              pairs.append((runStartB + offset, runStartT + offset))
            }
          }
        }
      }
      guard !pairs.isEmpty else { return }

      // Longest increasing subsequence on `t` values of `pairs`.
      var tails: [Int] = []
      var tailIdx: [Int] = []
      var prev = [Int](repeating: -1, count: pairs.count)
      for idx in pairs.indices {
        let val = pairs[idx].t
        var lo = 0
        var hi = tails.count
        while lo < hi {
          let mid = (lo + hi) / 2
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

      var curB = bStart
      var curT = tStart
      for anchor in anchors {
        align(base: base, target: target, bRange: curB..<anchor.b, tRange: curT..<anchor.t, into: &result)
        result[anchor.b] = anchor.t
        curB = anchor.b + 1
        curT = anchor.t + 1
      }
      align(base: base, target: target, bRange: curB..<bEnd, tRange: curT..<tEnd, into: &result)
    }
  }
#endif
