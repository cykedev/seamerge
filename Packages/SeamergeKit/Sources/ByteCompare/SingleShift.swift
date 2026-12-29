/// The best alignment of a gap with one shift at most: some bytes face each other from the start
/// of the gap on, the others from its end back.
///
/// It needs no block of bytes that occurs only once, so it holds where ``BlockAnchor`` finds
/// nothing to hold on to: in zeros, in tables, and in records that have all changed.
struct SingleShift {
  /// The parts into which a gap is divided at most to find the place of the shift.
  private static let maximumPartCount = 4096

  /// How many bytes from the start of the gap on face each other.
  var leading: Int

  /// How many bytes before the end of the gap face each other.
  var trailing: Int

  /// How many of these bytes are the same, counted in stretches of at least
  /// ``BytePair/shortestStretch`` bytes.
  var equalCount: Int

  /// Finds the shift of `gap` that makes the most bytes of `pair` equal.
  ///
  /// Its place is known to one part of the gap; the parts on both sides of it belong to neither
  /// the leading nor the trailing bytes, so that what lies there is aligned again.
  init(in gap: ByteGap, of pair: BytePair) throws {
    let length = gap.commonCount
    let partLength = max(
      BytePair.shortestStretch, (length + Self.maximumPartCount - 1) / Self.maximumPartCount)

    func equalCounts(_ gap: ByteGap) throws -> [Int] {
      var counts = [Int](repeating: 0, count: (length + partLength - 1) / partLength)
      try pair.forEachEqualStretch(in: gap) { stretch in
        var start = stretch.lowerBound
        while start < stretch.upperBound {
          let part = start / partLength
          let end = min(stretch.upperBound, (part + 1) * partLength)
          counts[part] += end - start
          start = end
        }
      }
      return counts
    }

    let fromStart = try equalCounts(gap.divided(leading: length, trailing: 0).leading)
    if gap.isEven {
      leading = length
      trailing = 0
      equalCount = fromStart.reduce(0, +)
      return
    }
    let fromEnd = try equalCounts(gap.divided(leading: 0, trailing: length).trailing)
    var count = fromEnd.reduce(0, +)
    var best = (part: 0, equalCount: count)
    for part in fromStart.indices {
      count += fromStart[part] - fromEnd[part]
      if count > best.equalCount {
        best = (part + 1, count)
      }
    }
    leading = max(0, best.part - 1) * partLength
    trailing = max(0, length - (best.part + 1) * partLength)
    equalCount = best.equalCount
  }
}
