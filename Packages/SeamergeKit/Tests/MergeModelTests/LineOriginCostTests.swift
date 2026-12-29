import Darwin
import MergeModel
import Testing
import TextBasics

/// What telling the origin of each line costs where another app changed all of them: in
/// proportion to the lines, without a clock.
struct LineOriginCostTests {
  /// The least processor time of the calling thread, over three runs, that the origins of
  /// `lineCount` lines take after a formatter indented every one of them.
  private static func leastTime(lineCount: Int) async throws -> UInt64 {
    let lines = (0..<lineCount).map { "line \($0)\n" }
    let base = lines.joined()
    var buffer = try await ResultBuffer(merge(base: base, a: "first\n" + base, b: base))
    let indented = "first\n" + lines.map { "  " + $0 }.joined()
    try #require(buffer.text.utf16.count == "first\n".utf16.count + base.utf16.count)
    buffer.type(indented, replacing: 0..<buffer.text.utf16.count)

    var least = UInt64.max
    for _ in 0..<3 {
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let origins = buffer.document.lineOrigins(of: buffer.text)
      least = min(least, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      #expect(origins.count >= lineCount)
    }
    return least
  }

  /// Four times the lines take about four times the time; work that grew with the square of the
  /// lines would take sixteen times as long.
  @Test func originsCostInProportionToTheChangedLines() async throws {
    let small = try await Self.leastTime(lineCount: 5_000)
    let large = try await Self.leastTime(lineCount: 20_000)

    #expect(Double(large) < 8 * Double(small), "\(small) ns, then \(large) ns")
  }
}
