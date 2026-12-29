import Foundation
import RandomTestSupport
import Testing

@testable import ByteCompare

struct BytePairTests {
  /// Compared eight bytes at a time, the stretches are those of a walk byte by byte.
  @Test func equalStretchesAreThoseFoundByteByByte() throws {
    var random = SplitMix64(seed: 1)
    for round in 0..<200 {
      let old = SamplePairs.noise(.random(in: 0...200, using: &random), using: &random)
      let new = old.map { Int.random(in: 0..<25, using: &random) == 0 ? $0 ^ 1 : $0 }
      var expected: [Range<Int>] = []
      var start = 0
      for offset in 0...old.count where offset == old.count || old[offset] != new[offset] {
        if offset - start >= 16 { expected.append(start..<offset) }
        start = offset + 1
      }

      let (pair, gap) = Self.whole(old, new)
      var stretches: [Range<Int>] = []
      try pair.forEachEqualStretch(in: gap) { stretches.append($0) }

      #expect(stretches == expected, "round \(round)")
    }
  }

  @Test func singleShiftIsFoundToThePartInWhichItLies() throws {
    var random = SplitMix64(seed: 2)
    let old = SamplePairs.noise(10_000, using: &random)
    let new = old[..<6000] + SamplePairs.noise(100, using: &random) + old[6000...]
    let (pair, gap) = Self.whole(old, Array(new))

    let shift = try SingleShift(in: gap, of: pair)

    #expect(shift.equalCount == 10_000)
    #expect((5968...6000).contains(shift.leading) && (3968...4000).contains(shift.trailing))
  }

  private static func whole(_ old: [UInt8], _ new: [UInt8]) -> (BytePair, ByteGap) {
    (
      BytePair(old: ByteSource(Data(old)), new: ByteSource(Data(new))),
      ByteGap(old: 0..<old.count, new: 0..<new.count)
    )
  }
}
