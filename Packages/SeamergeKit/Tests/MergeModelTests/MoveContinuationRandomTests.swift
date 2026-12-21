import RandomTestSupport
import Testing

@testable import MergeModel

/// Checks continuations of moves in random comparisons where a run of lines moved and a few lines
/// in it changed.
struct MoveContinuationRandomTests {
  @Test func randomMovesContinueOnlyNextToAMoveOfTheirOwnInTheSameBlocks() async throws {
    let seed: UInt64 = 104
    var generator = SplitMix64(seed: seed)
    var continuationCount = 0
    for run in 0..<1000 {
      let input = RandomEditedMoveInput(using: &generator)
      let mode = ComparisonMode.allCases.randomElement(using: &generator) ?? .exact
      let context = Comment(rawValue: "seed \(seed), run \(run), \(mode), \(input)")
      let session = try await diff(input.oldText, input.newText, mode: mode)
      let engineBlocks = try MoveSplitTests.engineBlocks(of: input.oldText, input.newText, in: mode)
      func changedBlock(holding lines: Range<Int>, in role: Role) -> Int? {
        engineBlocks.firstIndex { block in
          let blockLines = role == .a ? block.a : block.b
          return block.isChanged && blockLines.clamped(to: lines) == lines
        }
      }

      for move in session.moves {
        let moved = (
          input.old[move.source.lines].map { $0 + "\n" }.joined(),
          input.new[move.destination.lines].map { $0 + "\n" }.joined()
        )
        let comparison = try MoveSplitTests.engineBlocks(of: moved.0, moved.1, in: mode)
        #expect(!comparison.contains { $0.isChanged }, context)
        #expect(changedBlock(holding: move.source.lines, in: .a) != nil, context)
        #expect(changedBlock(holding: move.destination.lines, in: .b) != nil, context)
      }
      // A move too short to stand alone continues one that does, next to it in the same blocks.
      func continues(_ part: Move, _ other: Move) -> Bool {
        let (first, second) =
          part.source.lines.lowerBound < other.source.lines.lowerBound
          ? (part, other) : (other, part)
        let skipped = (
          a: second.source.lines.lowerBound - first.source.lines.upperBound,
          b: second.destination.lines.lowerBound - first.destination.lines.upperBound
        )
        return (0...2).contains(skipped.a) && (0...2).contains(skipped.b)
          && changedBlock(holding: part.source.lines, in: .a)
            == changedBlock(holding: other.source.lines, in: .a)
          && changedBlock(holding: part.destination.lines, in: .b)
            == changedBlock(holding: other.destination.lines, in: .b)
      }
      let standsAlone = session.moves.filter { input.alphanumericCount(of: $0.source.lines) >= 20 }
      for move in session.moves where input.alphanumericCount(of: move.source.lines) < 20 {
        continuationCount += 1
        #expect(input.alphanumericCount(of: move.source.lines) >= 15, context)
        #expect(standsAlone.contains { continues(move, $0) }, context)
      }
    }
    #expect(continuationCount > 20, "seed \(seed), \(continuationCount) continuations")
  }

  @Test func continuationsDoNotDependOnTheOrderOfTheMoves() async throws {
    let seed: UInt64 = 7
    var generator = SplitMix64(seed: seed)
    var continuationCount = 0
    for run in 0..<1500 {
      let input = RandomEditedMoveInput(using: &generator)
      let mode = ComparisonMode.allCases.randomElement(using: &generator) ?? .exact
      let context = Comment(rawValue: "seed \(seed), run \(run), \(mode), \(input)")
      let files = try await diff(input.oldText, input.newText, mode: mode).files
      let blocks = try EngineAdapter.diff(
        old: files.a.compared.utf8, new: files.b.compared.utf8, mode: mode
      ).blocks
      let removed = ChangedLines(of: .a, in: blocks, file: files.a, mode: mode)
      let added = ChangedLines(of: .b, in: blocks, file: files.b, mode: mode)
      let anchored = try MoveDetection.anchoredRuns(
        removed: removed, added: added, files: files, mode: mode)
      func continuations(of runs: [MoveDetection.Run]) throws -> [MoveDetection.Run] {
        try MoveDetection.continuations(
          of: runs, removed: removed, added: added, files: files, mode: mode)
      }

      let inOrder = try continuations(of: anchored)
      #expect(try continuations(of: anchored.reversed()) == inOrder, context)
      continuationCount += inOrder.count
    }
    #expect(continuationCount > 20, "seed \(seed), \(continuationCount) continuations")
  }
}

/// Two files of code-like lines where the newer one moves a run of lines of the older one and
/// changes, inserts or removes a few lines inside it.
struct RandomEditedMoveInput: CustomStringConvertible {
  let old: [String]
  let new: [String]

  init(using generator: inout SplitMix64) {
    var lines = (0..<Int.random(in: 4...30, using: &generator)).map { _ in
      RandomMoveInput.vocabulary.randomElement(using: &generator) ?? ""
    }
    for index in lines.indices where Bool.random(using: &generator) {
      lines[index] += " \(Int.random(in: 0...999, using: &generator))"
    }
    old = lines
    let start = Int.random(in: 0..<lines.count, using: &generator)
    let end = Int.random(in: start + 1...min(lines.count, start + 10), using: &generator)
    var run = Array(lines[start..<end])
    lines.removeSubrange(start..<end)
    for _ in 0..<Int.random(in: 1...3, using: &generator) {
      let index = Int.random(in: 0..<run.count + 1, using: &generator)
      let number = Int.random(in: 0...9, using: &generator)
      switch Int.random(in: 0...2, using: &generator) {
      case 0 where index < run.count: run[index] = "let changed = \(number)"
      case 1 where index < run.count && run.count > 1: run.remove(at: index)
      default: run.insert("let added = \(number)", at: index)
      }
    }
    lines.insert(contentsOf: run, at: Int.random(in: 0...lines.count, using: &generator))
    new = lines
  }

  var oldText: String { old.map { $0 + "\n" }.joined() }

  var newText: String { new.map { $0 + "\n" }.joined() }

  var description: String {
    "old: \(oldText.debugDescription) new: \(newText.debugDescription)"
  }

  /// The number of letters and digits in `lines` of the older file.
  func alphanumericCount(of lines: Range<Int>) -> Int {
    old[lines].joined().unicodeScalars.count {
      $0.properties.isAlphabetic || $0.properties.numericType != nil
    }
  }
}
