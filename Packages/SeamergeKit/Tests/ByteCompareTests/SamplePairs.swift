import Foundation
import RandomTestSupport

/// Two files whose bytes are made for a test.
struct SamplePair {
  var old: [UInt8]
  var new: [UInt8]
}

/// Makes the bytes of files as they occur: programs, tables, archives, zeros.
enum SamplePairs {
  /// Random bytes, in which every block occurs once; `kinds` says how many different bytes occur.
  static func noise(
    _ count: Int, kinds: UInt8 = .max, using random: inout SplitMix64
  ) -> [UInt8] {
    (0..<count).map { _ in UInt8.random(in: 0...kinds, using: &random) }
  }

  /// Records of 32 bytes: a number that grows from `first` by `step`, then the same bytes in each.
  static func records(_ count: Int, from first: UInt64 = 0, step: UInt64 = 1) -> [UInt8] {
    (0..<UInt64(count)).flatMap { index in
      withUnsafeBytes(of: (first + index * step).littleEndian, Array.init)
        + [UInt8]("a record of 24 bytes ...".utf8)
    }
  }

  /// Two files that go apart by up to a dozen random edits: insertions, removals, changed bytes,
  /// and stretches moved or repeated, in contents of at most `longest` bytes that repeat
  /// themselves more or less.
  static func random(using random: inout SplitMix64, longest: Int = 6000) -> SamplePair {
    let kinds: UInt8 = [0, 1, 3, .max].randomElement(using: &random) ?? .max
    var old = noise(.random(in: 0...longest, using: &random), kinds: kinds, using: &random)
    if Int.random(in: 0..<4, using: &random) == 0 {
      let period = Int.random(in: 1...300, using: &random)
      for offset in old.indices.dropFirst(period) {
        old[offset] = old[offset - period]
      }
    }
    var new = old
    for _ in 0..<Int.random(in: 0...12, using: &random) {
      let start = Int.random(in: 0...new.count, using: &random)
      let length = Int.random(in: 0...max(longest / 20, 3), using: &random)
      let range = start..<min(new.count, start + length)
      switch Int.random(in: 0..<5, using: &random) {
      case 0:
        new.insert(contentsOf: noise(length, kinds: kinds, using: &random), at: start)
      case 1:
        new.removeSubrange(range)
      case 2:
        new.replaceSubrange(range, with: noise(range.count, kinds: kinds, using: &random))
      case 3:
        let moved = Array(new[range])
        new.removeSubrange(range)
        new.insert(contentsOf: moved, at: Int.random(in: 0...new.count, using: &random))
      default:
        let copied = Array(new[range])
        new.insert(contentsOf: copied, at: Int.random(in: 0...new.count, using: &random))
      }
    }
    return SamplePair(old: old, new: new)
  }
}
