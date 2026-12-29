/// A stretch of both files that is still to be aligned.
struct ByteGap {
  var old: Range<Int>
  var new: Range<Int>

  /// How many times the gap was divided before.
  var depth = 0

  /// The most bytes that can be the same in both files.
  var commonCount: Int { min(old.count, new.count) }

  /// Whether the gap is as long in both files.
  var isEven: Bool { old.count == new.count }

  /// The gap as one change.
  var change: ByteChange { ByteChange(old: old, new: new) }

  /// The first `leading` bytes of both files, the last `trailing`, and what lies between.
  func divided(
    leading: Int, trailing: Int
  ) -> (leading: ByteGap, middle: ByteGap, trailing: ByteGap) {
    let start = (old: old.lowerBound + leading, new: new.lowerBound + leading)
    let end = (old: old.upperBound - trailing, new: new.upperBound - trailing)
    return (
      ByteGap(
        old: old.lowerBound..<start.old, new: new.lowerBound..<start.new, depth: depth + 1),
      ByteGap(old: start.old..<end.old, new: start.new..<end.new, depth: depth + 1),
      ByteGap(old: end.old..<old.upperBound, new: end.new..<new.upperBound, depth: depth + 1)
    )
  }
}
