/// Moves insertions and removals that fit in several places to the roundest offset.
///
/// A record inserted into a table can often be taken for one inserted a few bytes earlier or
/// later, since the bytes there are the same. Files are laid out in multiples of powers of two,
/// so the offset divisible by the highest one is likely the place where the record begins.
struct InsertionPlacer {
  /// The farthest an insertion moves, in bytes.
  private static let maximumDistance = 4 << 10

  /// The longest insertion that moves; it fits in a window together with the room to both sides.
  private static let maximumLength = ByteWindow.capacity / 4

  let pair: BytePair

  /// `changes` with each of them that only inserts or only removes bytes at its roundest offset.
  ///
  /// At least ``ByteChangeList/joinDistance`` equal bytes stay between two changes.
  func placed(_ changes: [ByteChange]) throws -> [ByteChange] {
    var changes = changes
    for index in changes.indices {
      let change = changes[index]
      guard change.old.isEmpty != change.new.isEmpty else { continue }
      let isInsertion = change.old.isEmpty
      let range = isInsertion ? change.new : change.old
      guard range.count <= Self.maximumLength else { continue }
      try Task.checkCancellation()
      let roomBefore =
        index == changes.startIndex
        ? change.old.lowerBound
        : change.old.lowerBound - changes[index - 1].old.upperBound - ByteChangeList.joinDistance
      let roomAfter =
        index == changes.endIndex - 1
        ? pair.old.count - change.old.upperBound
        : changes[index + 1].old.lowerBound - change.old.upperBound - ByteChangeList.joinDistance
      let distances = try distances(
        of: range, in: isInsertion ? pair.newPlace : pair.oldPlace,
        before: min(roomBefore, Self.maximumDistance), after: min(roomAfter, Self.maximumDistance))
      changes[index] = change.moved(
        by: Self.roundest(of: distances, from: change.old.lowerBound))
    }
    return changes
  }

  /// How far the bytes at `range`, read through `window`, can move without a difference in what
  /// they leave behind, at most `before` bytes back and `after` ahead.
  private func distances(
    of range: Range<Int>, in window: ByteWindow, before: Int, after: Int
  ) throws -> ClosedRange<Int> {
    // Both ends at once: read in turn, they would move the window away from each other each time.
    let bytes = try window.bytes(at: range.lowerBound - before..<range.upperBound + after)
    /// Whether the bytes on both sides of a move by one byte, the one that enters and the one that
    /// leaves, are the same.
    func canMove(over offset: Int) -> Bool {
      bytes[before + offset] == bytes[before + offset + range.count]
    }
    var back = 0
    while back < before, canMove(over: -back - 1) { back += 1 }
    var ahead = 0
    while ahead < after, canMove(over: ahead) { ahead += 1 }
    return -back...ahead
  }

  /// The distance that leads from `offset` to the offset divisible by the highest power of two;
  /// none if no other is rounder.
  private static func roundest(of distances: ClosedRange<Int>, from offset: Int) -> Int {
    var roundest = 0
    // Zero, divisible by every power of two, has as many trailing zeros as it has bits.
    for distance in distances
    where (offset + distance).trailingZeroBitCount > (offset + roundest).trailingZeroBitCount {
      roundest = distance
    }
    return roundest
  }
}
