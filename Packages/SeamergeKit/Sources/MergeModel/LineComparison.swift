import Foundation
import TextBasics

/// Compares some lines of the two files of a comparison as the comparison of the whole files does:
/// in its mode, and without the text that its ignore rules match.
struct LineComparison: Sendable {
  /// The most lines of a file that are compared while the user waits.
  static let maximumLineCount = 2_000

  /// The comparison mode.
  private let mode: ComparisonMode

  /// The patterns of the ignore rules that took effect.
  private let expressions: [NSRegularExpression]

  /// Compares as `session` did.
  init(_ session: Session) {
    mode = session.options.mode
    expressions = session.ignoreRules.compactMap { rule in
      guard session.ignoreRuleProblems[rule] == nil, case .valid(let expression) = rule.validated()
      else { return nil }
      return expression
    }
  }

  /// Compares each line of A with the line of B that has the same number, and returns blocks that
  /// tell which are equal, without moving a line next to another one.
  ///
  /// The lines one side has more are changed, except those that a comparison of the files passes
  /// over: lines that the rules match entirely, and one that holds no byte. Two that hold none are
  /// equal.
  ///
  /// - Throws: The error of the comparison.
  func compareLineByLine(_ lines: Session.Inputs<LineText>) throws(MergeModelError) -> [Block] {
    let compared = comparedLines(of: lines)
    let (a, b) = (compared.a.text, compared.b.text)
    // The engine compares whole texts and may pair a line with one further on. It only gets the
    // lines that look alike where they stand, so that it pairs them as they are and has the last
    // word.
    let pairedLines = 0..<min(a.lineCount, b.lineCount)
    let alike = pairedLines.filter { line in
      !a.isWithoutBytes(line)
        && MoveDetection.fingerprint(ofLine: line, in: a, mode: mode)
          == MoveDetection.fingerprint(ofLine: line, in: b, mode: mode)
    }
    var equalLines = IndexSet(
      pairedLines.filter { a.isWithoutBytes($0) && b.isWithoutBytes($0) })
    let runs = try EngineAdapter.equalLines(a.joined(alike), b.joined(alike), mode: mode)
    for run in runs {
      for (first, second) in zip(run.first, run.second) where first == second {
        equalLines.insert(alike[first])
      }
    }
    var blocks: [Block] = []
    for line in 0..<max(a.lineCount, b.lineCount) {
      let isUnchanged =
        equalLines.contains(line) || line >= b.lineCount && compared.a.passesOver(line)
        || line >= a.lineCount && compared.b.passesOver(line)
      blocks.append(
        joining: Block(
          isUnchanged ? .unchanged : .changed,
          a: min(line, a.lineCount)..<min(line + 1, a.lineCount),
          b: min(line, b.lineCount)..<min(line + 1, b.lineCount)))
    }
    return blocks
  }

  /// Compares the lines of A with those of B as two files, and returns the blocks that line them
  /// up.
  ///
  /// - Precondition: Every line holds a byte.
  /// - Throws: The error of the comparison.
  func compare(_ lines: Session.Inputs<LineText>) throws(MergeModelError) -> [Block] {
    let compared = comparedLines(of: lines)
    let comparison = try EngineAdapter.diff(
      old: compared.a.text.utf8, new: compared.b.text.utf8, mode: mode)
    precondition(
      comparison.lineStarts == compared.mapValues(\.text.lineStarts),
      "The engine splits the lines of a draft as the draft does")
    return EntirelyMatchedLines.separating(
      comparison.blocks, of: compared.mapValues(\.text),
      entireLines: compared.mapValues(\.entireLines), mode: mode)
  }

  /// Lines as the engine compares them.
  private struct ComparedLines {
    /// The lines without the text that the rules match.
    var text: LineText

    /// The lines that the rules match entirely.
    var entireLines = IndexSet()

    /// Whether a comparison of the files does not count `line` where the other side has none.
    func passesOver(_ line: Int) -> Bool {
      entireLines.contains(line) || text.isWithoutBytes(line)
    }
  }

  private func comparedLines(of lines: Session.Inputs<LineText>) -> Session.Inputs<ComparedLines> {
    guard !expressions.isEmpty else { return lines.mapValues { ComparedLines(text: $0) } }
    let matchers = lines.mapValues(RuleMatcher.init(text:))
    var ranges = Session.Inputs<[Range<Int>]>(a: [], b: [])
    for expression in expressions {
      // A rule that takes too long for one side masks neither, as in the whole comparison.
      guard let inA = matchers.a.ranges(matching: expression),
        let inB = matchers.b.ranges(matching: expression)
      else { continue }
      ranges.a += inA
      ranges.b += inB
    }
    func masked(_ matcher: RuleMatcher, _ ranges: [Range<Int>]) -> ComparedLines {
      let mask = IgnoreMask(matcher, ranges: ranges, mode: mode)
      return ComparedLines(text: mask.masked, entireLines: mask.matches.entireLines)
    }
    return Session.Inputs(a: masked(matchers.a, ranges.a), b: masked(matchers.b, ranges.b))
  }
}

extension LineText {
  /// Whether `line` holds no byte, not even a line ending, as only a last line may.
  fileprivate func isWithoutBytes(_ line: Int) -> Bool {
    byteRange(ofLines: line..<line + 1).isEmpty
  }

  /// The bytes of `lines`, one after the other.
  ///
  /// A CR at the end of a line becomes an LF, which the engine counts as the same end where a CR
  /// ends a line: it would join an LF that comes to follow it here.
  fileprivate func joined(_ lines: [Int]) -> Data {
    lines.reduce(into: Data()) { joined, line in
      joined.append(bytes(ofLines: line..<line + 1))
      if joined.last == ASCII.carriageReturn { joined[joined.count - 1] = ASCII.lineFeed }
    }
  }
}
