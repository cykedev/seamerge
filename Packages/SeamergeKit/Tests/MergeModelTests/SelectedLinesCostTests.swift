import Darwin
import Foundation
import MergeModel
import Testing

/// What lines taken in part cost: in proportion to the lines of the block, without a clock.
struct SelectedLinesCostTests {
  /// A conflict of `lineCount` lines on each side.
  private static func conflict(lineCount: Int) async throws -> ResultBuffer {
    func lines(_ prefix: String) -> String {
      (0..<lineCount).map { "\(prefix) line \($0)\n" }.joined()
    }
    return ResultBuffer(
      try await merge(
        base: "top\n" + lines("base") + "end\n", a: "top\n" + lines("a") + "end\n",
        b: "top\n" + lines("b") + "end\n"))
  }

  /// The least processor time of the calling thread, over three runs, that taking every other
  /// line of A and of B into the conflict of `buffer` and telling the origin of each line take.
  private static func leastTime(in buffer: ResultBuffer, lineCount: Int) throws -> UInt64 {
    let conflict = try #require(buffer.blocks.first { $0.kind == .conflict })
    let everyOther = IndexSet(stride(from: 0, to: lineCount, by: 2))
    var least = UInt64.max
    for _ in 0..<3 {
      var run = buffer
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      run.perform(run.document.planUsingLines([conflict: everyOther], of: .a))
      run.perform(run.document.planUsingLines([conflict: everyOther], of: .b))
      let origins = run.document.lineOrigins(of: run.text)
      least = min(least, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      #expect(origins.count == lineCount)
    }
    return least
  }

  /// Twice the lines take about twice the time; work that grew with the square of the lines
  /// would take four times as long.
  @Test func linesTakenInPartCostInProportionToTheLinesOfTheBlock() async throws {
    let small = try Self.leastTime(
      in: try await Self.conflict(lineCount: 4_000), lineCount: 4_000)
    let large = try Self.leastTime(
      in: try await Self.conflict(lineCount: 8_000), lineCount: 8_000)

    #expect(Double(large) < 3 * Double(small), "\(small) ns, then \(large) ns")
  }
}
