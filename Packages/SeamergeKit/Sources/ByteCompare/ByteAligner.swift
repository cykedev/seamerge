/// Finds the changes between two files, also after bytes were inserted or removed.
///
/// What a gap between the files begins and ends with in both of them falls away. In the rest, the
/// blocks that occur once in the old file are found in the new one; the best chain of these
/// anchors divides the gap into smaller ones, which are aligned the same way. Where one shift at
/// most makes as many bytes equal as the anchors do, it wins.
///
/// A change that is not as long in both files is not aligned within, as in a comparison of text:
/// one pair of ranges tells all about it.
struct ByteAligner {
  /// How often a gap is divided before what is left of it counts as one change, unless its bytes
  /// face each other.
  private static let maximumDepth = 6

  /// So few bytes that a single shift leaves unequal are not worth more shifts.
  private static let fewestBytesWorthAShift = 2 * BlockAnchor.shortestBlock

  /// How much of the work on a gap is done once it is divided, as far as anyone can tell before:
  /// the gaps that are left are mostly short.
  private static let shareBeforeDivision = 0.9

  private let pair: BytePair
  private let anchorLimit: Int
  private var list: ByteChangeList

  /// How much of the whole work is done once the first gap is divided.
  private var shareBeforeGapsLeft = 1.0

  /// Aligns the bytes of `pair` within the numbers of changes and anchors that `limits` allow.
  init(_ pair: BytePair, limits: ByteComparison.Limits) {
    self.pair = pair
    anchorLimit = limits.anchorCount
    list = ByteChangeList(limit: limits.changeCount)
  }

  /// The changes that remain once inserted and removed bytes are found.
  mutating func alignedChanges() throws -> ByteChangeList {
    // The first gap comes last, so that the changes are found in their order.
    var gaps = [ByteGap(old: 0..<pair.old.count, new: 0..<pair.new.count)]
    while let gap = gaps.popLast() {
      try Task.checkCancellation()
      let part = part(of: gap)
      pair.meter.begin(part, reading: 2 * gap.commonCount)
      let rest = try withoutEqualEnds(gap)
      let settledShare = 1 - Double(rest.commonCount) / Double(max(gap.commonCount, 1))
      gaps += try gapsLeft(in: rest, part: part.part(from: settledShare, to: 1)).reversed()
    }
    list.joinToLimit()
    return list
  }

  /// The changes with each byte compared to the one at the same offset.
  mutating func changesByOffset() throws -> ByteChangeList {
    let whole = ByteGap(old: 0..<pair.old.count, new: 0..<pair.new.count)
    let parts = whole.divided(leading: whole.commonCount, trailing: 0)
    pair.meter.begin(0..<1, reading: 2 * whole.commonCount)
    let rest = try withoutEqualEnds(parts.leading)
    let settledShare = 1 - Double(rest.commonCount) / Double(max(whole.commonCount, 1))
    pair.meter.begin(settledShare..<1, reading: 2 * rest.commonCount)
    try addChanges(ofEven: rest)
    list.add(parts.middle.change)
    list.joinToLimit()
    return list
  }

  /// The part of the whole work that `gap` is: all of it for the first one; those that it leaves
  /// share the rest by where they lie, since they are aligned in their order.
  private func part(of gap: ByteGap) -> Range<Double> {
    guard gap.depth > 0 else { return 0..<1 }
    let count = Double(pair.old.count + pair.new.count)
    return (shareBeforeGapsLeft..<1).part(
      from: Double(gap.old.lowerBound + gap.new.lowerBound) / count,
      to: Double(gap.old.upperBound + gap.new.upperBound) / count)
  }

  /// `gap` without the bytes that both files begin and end with in it.
  private func withoutEqualEnds(_ gap: ByteGap) throws -> ByteGap {
    var gap = gap
    let atStart = try pair.equalCount(
      fromOld: gap.old.lowerBound, new: gap.new.lowerBound, limit: gap.commonCount)
    gap.old = gap.old.lowerBound + atStart..<gap.old.upperBound
    gap.new = gap.new.lowerBound + atStart..<gap.new.upperBound
    let atEnd = try pair.equalCount(
      beforeOld: gap.old.upperBound, new: gap.new.upperBound, limit: gap.commonCount)
    gap.old = gap.old.lowerBound..<gap.old.upperBound - atEnd
    gap.new = gap.new.lowerBound..<gap.new.upperBound - atEnd
    return gap
  }

  /// Aligns `gap`, which is the `part` of the whole work, one step further: adds the changes that
  /// are certain now, or gives the gaps that are left to align, in their order.
  private mutating func gapsLeft(in gap: ByteGap, part: Range<Double>) throws -> [ByteGap] {
    guard gap.commonCount >= BlockAnchor.shortestBlock else {
      list.add(gap.change)
      return []
    }
    let before = part.part(from: 0, to: Self.shareBeforeDivision)
    if gap.depth == 0 { shareBeforeGapsLeft = before.upperBound }
    pair.meter.begin(
      before.part(from: 0, to: 0.1), reading: (gap.isEven ? 2 : 4) * gap.commonCount)
    let shift = try SingleShift(in: gap, of: pair)
    let isLastDivision = gap.depth >= Self.maximumDepth
    if !isLastDivision, gap.commonCount - shift.equalCount > Self.fewestBytesWorthAShift {
      let chain = try AnchorChain(
        of: BlockAnchor.anchors(
          in: gap, of: pair, limit: anchorLimit, part: before.part(from: 0.1, to: 1)))
      if chain.equalCount > shift.equalCount {
        return Self.gaps(between: chain.anchors, in: gap)
      }
    }
    guard shift.equalCount > 0 else {
      list.add(gap.change)
      return []
    }
    guard !gap.isEven else {
      try addChanges(ofEven: gap)
      return []
    }
    guard !isLastDivision else {
      list.add(gap.change)
      return []
    }
    let parts = gap.divided(leading: shift.leading, trailing: shift.trailing)
    return [parts.leading, parts.middle, parts.trailing]
  }

  /// The parts of `gap` before, between and after `anchors`.
  private static func gaps(between anchors: [BlockAnchor], in gap: ByteGap) -> [ByteGap] {
    var gaps: [ByteGap] = []
    var (old, new) = (gap.old.lowerBound, gap.new.lowerBound)
    for anchor in anchors {
      // Two anchors may hold on to the same bytes of the old file; the first one keeps them.
      let overlap = max(0, old - anchor.old)
      gaps.append(
        ByteGap(
          old: old..<anchor.old + overlap, new: new..<anchor.new + overlap, depth: gap.depth + 1))
      (old, new) = (anchor.oldEnd, anchor.new + anchor.count)
    }
    gaps.append(
      ByteGap(old: old..<gap.old.upperBound, new: new..<gap.new.upperBound, depth: gap.depth + 1))
    return gaps
  }

  /// Adds the changes of `gap`, as long in both files, whose bytes stay as they face each other.
  ///
  /// - Precondition: The files differ in the first and in the last byte of the gap, since fewer
  ///   equal bytes there than set two changes apart would count as changed.
  private mutating func addChanges(ofEven gap: ByteGap) throws {
    var end = 0
    func addChange(upTo start: Int) {
      list.add(
        ByteChange(
          old: gap.old.lowerBound + end..<gap.old.lowerBound + start,
          new: gap.new.lowerBound + end..<gap.new.lowerBound + start))
    }
    try pair.forEachEqualStretch(in: gap) { stretch in
      addChange(upTo: stretch.lowerBound)
      end = stretch.upperBound
    }
    addChange(upTo: gap.old.count)
  }
}
