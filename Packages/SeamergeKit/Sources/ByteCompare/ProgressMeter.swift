/// Tells how far a comparison is, in whole percents, by the bytes that it has read.
///
/// How much there is to read shows only as the files are read: equal bytes are read once, others
/// again and again. The comparison therefore goes through its work part by part, and says of each
/// how many bytes it reads at most. A part that ends early makes the progress jump ahead; it never
/// goes back.
final class ProgressMeter {
  private let report: @Sendable (Int) -> Void

  /// The part of the whole work under way, from 0 to 1, and how many bytes it reads.
  private var part = 0.0..<0.0
  private var expectedCount = 1

  /// How many bytes were read for the part.
  private var readCount = 0

  /// The percents told last.
  private var percent = 0

  /// Creates a meter that calls `report` with each percent that the comparison reaches.
  init(_ report: @escaping @Sendable (Int) -> Void) {
    self.report = report
  }

  /// Begins the `part` of the whole work, from 0 to 1, that reads about `byteCount` bytes.
  func begin(_ part: Range<Double>, reading byteCount: Int) {
    self.part = part
    expectedCount = max(byteCount, 1)
    readCount = 0
  }

  /// Counts `byteCount` bytes as read.
  func didRead(_ byteCount: Int) {
    readCount += byteCount
    let share = min(Double(readCount) / Double(expectedCount), 1)
    let reached = Int(100 * (part.lowerBound + share * (part.upperBound - part.lowerBound)))
    guard reached > percent else { return }
    percent = reached
    report(reached)
  }
}

extension Range<Double> {
  /// The part of the range from `start` to `end`, both from 0 to 1 of its length.
  func part(from start: Double, to end: Double) -> Range<Double> {
    let length = upperBound - lowerBound
    return lowerBound + start * length..<lowerBound + end * length
  }
}
