import Darwin
import MergeModel
import Testing

/// What an edit costs in a large file: in proportion to the lines at most, without a clock.
struct ComparisonDraftCostTests {
  /// The least processor time of the calling thread, over five runs, that typing a character near
  /// the top of a file of `lineCount` lines takes, a third of which are changed.
  private static func leastTime(lineCount: Int) async throws -> UInt64 {
    func file(_ mark: String) -> String {
      (0..<lineCount).map { "line \($0)\($0.isMultiple(of: 3) ? mark : "")\n" }.joined()
    }
    var draft = ComparisonDraft(try await diff(file(""), file(" changed")))
    let place = ComparisonDraft.Position.line(1, column: 2)

    var least = UInt64.max
    for _ in 0..<5 {
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let edit = draft.replace(place..<place, with: "x", on: .b)
      least = min(least, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      #expect(edit.changes.rows.b.map(\.rows) == [1..<2])
    }
    return least
  }

  /// Four times the lines take about four times the time; work that grew with the square of the
  /// lines would take sixteen times as long.
  @Test func aCharacterCostsInProportionToTheLines() async throws {
    let small = try await Self.leastTime(lineCount: 5_000)
    let large = try await Self.leastTime(lineCount: 20_000)

    #expect(Double(large) < 8 * Double(small), "\(small) ns, then \(large) ns")
  }
}
