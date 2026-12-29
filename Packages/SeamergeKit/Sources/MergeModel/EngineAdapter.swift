import Foundation
import MergeEngine
import TextBasics

/// The bridge to the diff and merge engine, and the only place that knows its types.
///
/// Everything the engine reports is translated into the types of this module here, so that a
/// change of the engine's interface stays within this file.
enum EngineAdapter {
  /// The blocks of a comparison and the engine's split of each input into lines.
  struct Comparison {
    /// The blocks in input order.
    var blocks: [Block]

    /// The byte offset where each line of an input starts, followed by its byte count.
    var lineStarts: Session.Inputs<LineStarts>
  }

  /// The runs of tokens in which two texts differ.
  struct TokenComparison {
    /// A run of tokens in the first text and the run in the second text it was replaced by;
    /// either may be empty.
    struct Run {
      /// The bytes of the run in the first text.
      var first: Range<Int>

      /// The bytes of the run in the second text.
      var second: Range<Int>

      /// The number of tokens in both runs together.
      var tokenCount: Int
    }

    /// The number of tokens in both texts together.
    var tokenCount: Int

    /// The changed runs, in text order.
    var changedRuns: [Run]
  }

  /// Merges the changes in `texts` from the base to A and from the base to B, or merges A and B
  /// as if the base were empty when there is none.
  static func merge(
    _ texts: Session.Inputs<Data>, options: ComparisonOptions
  ) throws(MergeModelError) -> Comparison {
    let merge: Merge
    do {
      merge = try Merge(
        base: texts.base ?? Data(), a: texts.a, b: texts.b, whitespace: Whitespace(options.mode),
        strategy: texts.base == nil ? .twoWay : MergeEngine.MergeStrategy(options.strategy))
    } catch {
      throw MergeModelError(error)
    }
    let lineStarts = Session.Inputs(
      base: texts.base.map { _ in Self.lineStarts(of: merge.base) },
      a: Self.lineStarts(of: merge.a), b: Self.lineStarts(of: merge.b))
    let blocks = merge.blocks.enumerated().map { index, block in
      Block(
        id: index, kind: Block.Kind(block.kind), base: block.base.lines, a: block.a.lines,
        b: block.b.lines)
    }
    return Comparison(blocks: blocks, lineStarts: lineStarts)
  }

  /// Compares two files line by line; the older file becomes A, the newer B.
  static func diff(
    old: Data, new: Data, mode: ComparisonMode
  ) throws(MergeModelError) -> Comparison {
    let diff: Diff
    do {
      diff = try Diff(old, new, whitespace: Whitespace(mode))
    } catch {
      throw MergeModelError(error)
    }
    let blocks = diff.blocks.enumerated().map { index, block in
      Block(
        id: index, kind: block.kind == .equal ? .unchanged : .changed, base: 0..<0,
        a: block.a.lines, b: block.b.lines)
    }
    return Comparison(
      blocks: blocks,
      lineStarts: Session.Inputs(a: lineStarts(of: diff.a), b: lineStarts(of: diff.b)))
  }

  /// Whether two texts have the same lines under `mode`, as a comparison of two files decides.
  static func linesAreEqual(
    _ first: Data, _ second: Data, mode: ComparisonMode
  ) throws(MergeModelError) -> Bool {
    do {
      return try Diff(first, second, whitespace: Whitespace(mode)).isIdentical
    } catch {
      throw MergeModelError(error)
    }
  }

  /// The runs of lines that two texts share under `mode`, as a comparison of two files finds
  /// them: each the lines of the first text and the lines of the second, in text order.
  static func equalLines(
    _ first: Data, _ second: Data, mode: ComparisonMode
  ) throws(MergeModelError) -> [(first: Range<Int>, second: Range<Int>)] {
    let diff: Diff
    do {
      diff = try Diff(first, second, whitespace: Whitespace(mode))
    } catch {
      throw MergeModelError(error)
    }
    return diff.blocks.filter { $0.kind == .equal }.map { ($0.a.lines, $0.b.lines) }
  }

  /// The changes that make `new` of `old`, each the bytes of `old` and those of `new` that replace
  /// them, in text order and with equal lines between them.
  ///
  /// Lines that differ only in how they end are equal, but a line without an ending, the last one
  /// of a text, differs from one with an ending: the text after it would join it. A carriage
  /// return alone would make one ending with a line feed that comes to follow it, so texts that
  /// have any are compared byte for byte.
  static func changes(
    from old: Data, to new: Data
  ) throws(MergeModelError) -> [(old: Range<Int>, new: Range<Int>)] {
    let ignoresLineEndings = ![old, new].contains(where: hasLoneCarriageReturn)
    let diff: Diff
    do {
      diff = try Diff(old, new, whitespace: ignoresLineEndings ? .ignoreLineEndings : .exact)
    } catch {
      throw MergeModelError(error)
    }
    var changes: [(old: Range<Int>, new: Range<Int>)] = []
    var equalEnd = (old: 0, new: 0)
    func addChange(upTo start: (old: Int, new: Int)) {
      if equalEnd != start {
        changes.append((equalEnd.old..<start.old, equalEnd.new..<start.new))
      }
    }
    for block in diff.blocks where block.kind == .equal {
      var lines = (old: block.a.lines, new: block.b.lines)
      let isEnded = (
        old: diff.a.line(lines.old.upperBound - 1).last == UInt8(ascii: "\n"),
        new: diff.b.line(lines.new.upperBound - 1).last == UInt8(ascii: "\n")
      )
      if isEnded.old != isEnded.new {
        lines = (lines.old.dropLast(), lines.new.dropLast())
      }
      guard !lines.old.isEmpty else { continue }
      let bytes = (old: diff.a.byteRange(lines: lines.old), new: diff.b.byteRange(lines: lines.new))
      addChange(upTo: (bytes.old.lowerBound, bytes.new.lowerBound))
      equalEnd = (bytes.old.upperBound, bytes.new.upperBound)
    }
    addChange(upTo: (old.count, new.count))
    return changes
  }

  /// Whether `text` has a carriage return without a line feed after it.
  private static func hasLoneCarriageReturn(_ text: Data) -> Bool {
    text.withUnsafeBytes { bytes in
      bytes.indices.contains { index in
        bytes[index] == UInt8(ascii: "\r")
          && (index + 1 == bytes.count || bytes[index + 1] != UInt8(ascii: "\n"))
      }
    }
  }

  /// Compares two texts in runs of one character class: letters, digits and all non-ASCII
  /// bytes; spaces and other whitespace; punctuation; line endings.
  ///
  /// Every run starts and ends at the start of a Unicode scalar when both texts are valid UTF-8,
  /// because the bytes of a multi-byte scalar all belong to the same class.
  static func compareTokens(
    _ first: Data, _ second: Data
  ) throws(MergeModelError) -> TokenComparison {
    let tokens: TokenDiff
    do {
      tokens = try TokenDiff(first, second, granularity: .characterClasses)
    } catch {
      throw MergeModelError(error)
    }
    let changedRuns = tokens.changes.map { change in
      TokenComparison.Run(
        first: change.a.byteRange, second: change.b.byteRange,
        tokenCount: change.a.tokens.count + change.b.tokens.count)
    }
    return TokenComparison(
      tokenCount: tokens.a.tokenCount + tokens.b.tokenCount, changedRuns: changedRuns)
  }

  /// The byte offset where each line starts, followed by the byte count.
  ///
  /// The buffer does not publish its offsets, but the empty range before each line starts at
  /// them.
  private static func lineStarts(of buffer: LineBuffer) -> LineStarts {
    LineStarts((0...buffer.lineCount).map { buffer.byteRange(lines: $0..<$0).lowerBound })
  }
}

extension Whitespace {
  fileprivate init(_ mode: ComparisonMode) {
    self =
      switch mode {
      case .exact: .exact
      case .ignoreLineEndings: .ignoreLineEndings
      case .ignoreWhitespaceAmount: .ignoreAmount
      case .ignoreAllWhitespace: .ignoreAll
      }
  }
}

extension MergeEngine.MergeStrategy {
  fileprivate init(_ strategy: MergeModel.MergeStrategy) {
    self =
      switch strategy {
      case .optimal: .optimal
      case .guarded: .guarded
      case .diff3: .diff3
      case .guardedDiff3: .guardedDiff3
      }
  }
}

extension Block.Kind {
  fileprivate init(_ kind: Merge.BlockKind) {
    self =
      switch kind {
      case .unchanged: .unchanged
      case .changedInA: .changedInA
      case .changedInB: .changedInB
      case .changedInBoth: .changedInBoth
      case .conflict: .conflict
      }
  }
}

extension MergeModelError {
  fileprivate init(_ error: EngineError) {
    self =
      switch error {
      case .inputTooLarge: .inputTooLarge
      case .outOfMemory: .outOfMemory
      case .internalFailure: .comparisonFailed
      }
  }
}
