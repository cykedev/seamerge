import RandomTestSupport
import Testing

@testable import ByteCompare

@Suite(.timeLimit(.minutes(3)))
struct BytePlaceTests {
  /// Random changes of an old file of `oldCount` bytes, with 16 equal bytes or more between two.
  private func comparison(
    oldCount: Int, using random: inout SplitMix64
  ) -> ByteComparison {
    var changes: [ByteChange] = []
    var (old, new) = (0, 0)
    while true {
      let equal = Int.random(in: changes.isEmpty ? 0...80 : 16...80, using: &random)
      let removed = Int.random(in: 0...30, using: &random)
      guard old + equal + removed <= oldCount else { break }
      let added = Int.random(in: removed == 0 ? 1...30 : 0...30, using: &random)
      let (oldStart, newStart) = (old + equal, new + equal)
      (old, new) = (oldStart + removed, newStart + added)
      changes.append(ByteChange(old: oldStart..<old, new: newStart..<new))
    }
    return ByteComparison(
      changes: changes, oldCount: oldCount, newCount: new + oldCount - old,
      alignment: .insertedBytes, joinsNearbyChanges: false)
  }

  /// The places of all cells of `comparison`, and that of its end, gone through one by one.
  private func places(of comparison: ByteComparison) -> [BytePlace] {
    var places: [BytePlace] = []
    var (old, new) = (0, 0)
    let end = ByteChange(
      old: comparison.oldCount..<comparison.oldCount, new: comparison.newCount..<comparison.newCount
    )
    for change in comparison.changes + [end] {
      while old < change.old.lowerBound {
        places.append(BytePlace(old: old, new: new))
        (old, new) = (old + 1, new + 1)
      }
      for cell in 0..<max(change.old.count, change.new.count) {
        places.append(
          BytePlace(old: old + min(cell, change.old.count), new: new + min(cell, change.new.count)))
      }
      (old, new) = (change.old.upperBound, change.new.upperBound)
    }
    return places + [BytePlace(old: old, new: new)]
  }

  @Test(arguments: 0..<20)
  func placeKeepsItsOffsetInTheFileThatStaysAndMovesInTheOther(seed: UInt64) {
    var random = SplitMix64(seed: seed)
    let before = comparison(oldCount: 600, using: &random)
    let after = comparison(oldCount: 600, using: &random)
    let placesNow = places(of: after)

    for place in places(of: before) {
      let expected = placesNow.filter { $0.old == place.old }
        .min { abs($0.new - place.new) < abs($1.new - place.new) }
      #expect(after.currentPlace(of: place) == expected)
      #expect(before.currentPlace(of: place) == place)
    }
  }
}
