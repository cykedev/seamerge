extension MoveDetection {
  /// The most changed lines on each side that a move continues past.
  static let maximumChangedLinesInAMove = 2

  /// The number of letters and digits the lines that continue a move need.
  ///
  /// Fewer than a move of its own needs, since the move next to them vouches for the pairing, so
  /// that the last line of a function and its closing brace continue it where that line has some
  /// substance, as `return value + more`. A `return nil`, a `break` or a brace never does: they
  /// end every other function and match by chance.
  static let minimumContinuationAlphanumericCount = 15

  /// The runs that continue `runs` past a few changed lines, ordered by the removed lines.
  ///
  /// After a run, or before it, the lines of the same changed blocks may stay equal again past at
  /// most ``maximumChangedLinesInAMove`` changed lines on each side, as where a line changed or
  /// came along in a function that moved. Those lines continue the move as a run of their own, and
  /// the changed lines between stay a change. A continuation needs no anchor, but
  /// ``minimumContinuationAlphanumericCount`` letters and digits. Only a run of `runs` is
  /// continued, never a continuation, so that a move never creeps on through a block of lines that
  /// only look alike. The move does not continue where the changed lines could be skipped in more
  /// than one way with as few lines, where they hold lines of another move, where the engine finds
  /// the first pair of lines unequal, or where another continuation reaches for the same lines with
  /// another pairing: a missed continuation is better than a wrong one. Since each continuation is
  /// found from `runs` alone, the order of `runs` does not matter.
  ///
  /// - Parameter runs: Runs with an anchor, as ``anchoredRuns(removed:added:files:mode:)`` finds
  ///   them.
  /// - Throws: The error of the engine's comparison of a continuation.
  static func continuations(
    of runs: [Run], removed: ChangedLines, added: ChangedLines,
    files: Session.Inputs<ComparedFile>, mode: ComparisonMode
  ) throws(MergeModelError) -> [Run] {
    var isMovedInA = [Bool](repeating: false, count: files.a.lineCount)
    var isMovedInB = [Bool](repeating: false, count: files.b.lineCount)
    for run in runs {
      for line in run.a { isMovedInA[line] = true }
      for line in run.b { isMovedInB[line] = true }
    }

    // The run that continues `run` after it for a `step` of 1, before it for -1, with the lines
    // it reaches over: its own and the changed lines between it and `run`.
    func continuation(
      of run: Run, step: Int
    ) throws(MergeModelError) -> (run: Run, reach: (a: Range<Int>, b: Range<Int>))? {
      // A line of another block never continues the move; and as a line beyond either end of
      // its file has no block, the flags are only read for lines of the file.
      func isFree(a lineInA: Int) -> Bool {
        removed.block(ofLine: lineInA) == run.blockInA && !isMovedInA[lineInA]
      }
      func isFree(b lineInB: Int) -> Bool {
        added.block(ofLine: lineInB) == run.blockInB && !isMovedInB[lineInB]
      }
      func pairs(_ lineInA: Int, _ lineInB: Int) -> Bool {
        isFree(a: lineInA) && isFree(b: lineInB)
          && removed.fingerprint(ofLine: lineInA) == added.fingerprint(ofLine: lineInB)
      }
      let next =
        step > 0
        ? (a: run.a.upperBound, b: run.b.upperBound)
        : (a: run.a.lowerBound - 1, b: run.b.lowerBound - 1)
      let most = maximumChangedLinesInAMove
      var skips: [(a: Int, b: Int)] = []
      for skipped in 0...2 * most where skips.isEmpty {
        skips = (max(0, skipped - most)...min(skipped, most)).map { (a: $0, b: skipped - $0) }
          .filter { skip in
            (0..<skip.a).allSatisfy { isFree(a: next.a + step * $0) }
              && (0..<skip.b).allSatisfy { isFree(b: next.b + step * $0) }
              && pairs(next.a + step * skip.a, next.b + step * skip.b)
          }
      }
      guard let skip = skips.first, skips.count == 1 else { return nil }
      let first = (a: next.a + step * skip.a, b: next.b + step * skip.b)
      var count = 1
      while pairs(first.a + step * count, first.b + step * count) { count += 1 }
      let candidate =
        step > 0
        ? (a: first.a..<first.a + count, b: first.b..<first.b + count)
        : (a: first.a - count + 1..<first.a + 1, b: first.b - count + 1..<first.b + 1)
      let shared = try EngineAdapter.equalLines(
        files.a.compared.bytes(ofLines: candidate.a), files.b.compared.bytes(ofLines: candidate.b),
        mode: mode)
      // Only the lines the engine finds equal from the pair next to the run on continue it.
      let a: Range<Int>
      let b: Range<Int>
      if step > 0 {
        guard let equal = shared.first, equal.first.lowerBound == 0, equal.second.lowerBound == 0
        else { return nil }
        a = candidate.a.lowerBound..<candidate.a.lowerBound + equal.first.count
        b = candidate.b.lowerBound..<candidate.b.lowerBound + equal.second.count
      } else {
        guard let equal = shared.last, equal.first.upperBound == count,
          equal.second.upperBound == count
        else { return nil }
        a = candidate.a.upperBound - equal.first.count..<candidate.a.upperBound
        b = candidate.b.upperBound - equal.second.count..<candidate.b.upperBound
      }
      guard
        hasAlphanumerics(
          files.a.compared.bytes(ofLines: a), atLeast: minimumContinuationAlphanumericCount)
      else { return nil }
      let reach =
        step > 0
        ? (a: next.a..<a.upperBound, b: next.b..<b.upperBound)
        : (a: a.lowerBound..<next.a + 1, b: b.lowerBound..<next.b + 1)
      return (Run(blockInA: run.blockInA, a: a, blockInB: run.blockInB, b: b), reach)
    }

    var found: [(run: Run, reach: (a: Range<Int>, b: Range<Int>))] = []
    for run in runs {
      for step in [-1, 1] {
        if let part = try continuation(of: run, step: step) { found.append(part) }
      }
    }
    // Two runs found from both sides of the lines between them are one continuation; a line
    // that two different continuations reach over belongs to neither.
    var reaches: [Run: (a: Set<Int>, b: Set<Int>)] = [:]
    for part in found {
      reaches[part.run, default: ([], [])].a.formUnion(part.reach.a)
      reaches[part.run, default: ([], [])].b.formUnion(part.reach.b)
    }
    var reachesInA = [Int](repeating: 0, count: files.a.lineCount)
    var reachesInB = [Int](repeating: 0, count: files.b.lineCount)
    for reach in reaches.values {
      for line in reach.a { reachesInA[line] += 1 }
      for line in reach.b { reachesInB[line] += 1 }
    }
    return reaches.filter { _, reach in
      reach.a.allSatisfy { reachesInA[$0] == 1 } && reach.b.allSatisfy { reachesInB[$0] == 1 }
    }
    .keys.sorted { $0.a.lowerBound < $1.a.lowerBound }
  }
}
