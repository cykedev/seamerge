import Foundation
import MergeModel
import RandomTestSupport
import Testing

/// Random edits of both sides of a comparison, in every encoding, line ending and mode, with undo,
/// redo and comparisons between them, against a text reckoned apart from the draft.
struct ComparisonDraftFuzzTests {
  @Test func randomEditsGiveTheTextAndTheBlocksOfItsComparison() async throws {
    let seed: UInt64 = 2125
    var generator = SplitMix64(seed: seed)
    var coverage = DraftCoverage()
    for sequence in 0..<1_500 {
      // Every third time the case with the most readings of a text: CR and LF in the exact mode.
      let input =
        sequence.isMultiple(of: 3)
        ? RandomComparisonInput(mode: .exact, mixesLineEndings: true, using: &generator)
        : RandomComparisonInput(using: &generator)
      var trial = try await DraftTrial(
        input, named: "seed \(seed), sequence \(sequence)", coverage: coverage)
      for _ in 0..<Int.random(in: 1...16, using: &generator) {
        try await trial.takeRandomStep(using: &generator)
      }
      try trial.undoAndRedoEverything()
      coverage = trial.coverage
    }
    print("seed \(seed): \(coverage)")
    #expect(coverage.editsOnFreeRows > 300, "\(coverage)")
    #expect(coverage.editsOfALastLineWithoutEnding > 100, "\(coverage)")
    #expect(coverage.editsInMixedFiles > 300, "\(coverage)")
    #expect(coverage.otherReadings > 50, "\(coverage)")
    #expect(coverage.filesInUTF8Instead > 10, "\(coverage)")
    #expect(coverage.stepsUndone > 500, "\(coverage)")
    #expect(coverage.stepsRedone > 200, "\(coverage)")
    #expect(coverage.rowsLinedUp > 100, "\(coverage)")
    #expect(coverage.comparisons > 500, "\(coverage)")
    #expect(coverage.joinedSteps > 500, "\(coverage)")
    #expect(coverage.emptySteps > 10, "\(coverage)")
  }
}
