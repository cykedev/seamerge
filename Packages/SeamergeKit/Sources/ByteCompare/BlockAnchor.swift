/// Equal bytes in both files around a block that occurs once in the old one, which tell how the
/// files lie against each other there.
struct BlockAnchor {
  /// Where the equal bytes begin in the old file.
  var old: Int

  /// Where they begin in the new file.
  var new: Int

  var count: Int

  /// How many of the bytes lie before the block.
  ///
  /// Another anchor may hold on to the same bytes of the old file, as around a stretch that the
  /// new file repeats.
  var lead: Int

  /// How much farther the bytes lie in the new file than in the old one.
  var shift: Int { new - old }

  var oldEnd: Int { old + count }
}

extension BlockAnchor {
  /// The shortest block, as long as the fewest equal bytes that set two changes apart.
  static let shortestBlock = ByteChangeList.joinDistance

  /// The longest gap whose blocks begin at every byte of the old file rather than one after the
  /// other, which finds more of them.
  private static let longestGapOfDenseBlocks = 64 << 10

  /// How many places of the new file a block may anchor.
  ///
  /// A block that occurs once in the old file and thousands of times in the new one, such as
  /// zeros, tells nothing about any of these places, and would take memory for each.
  private static let maximumPlacesOfABlock: UInt8 = 8

  /// The anchors in `gap` of `pair`, in the order of the new file, in which none overlaps
  /// another.
  ///
  /// The hash of each block of the old file goes into an index. A hash that rolls over the new
  /// file byte by byte finds the blocks at any offset; the bytes of a block found are compared,
  /// and the anchor grows to both sides as far as they are the same.
  ///
  /// At most `limit` anchors are kept, which bounds the memory for them where a large file is put
  /// together anew from small blocks. A full list lets go of its shorter ones, since a long stretch
  /// may still follow; the places of those let go lie in the gaps that are aligned next.
  ///
  /// The search is the `part` of the whole work that the progress of `pair` tells.
  static func anchors(
    in gap: ByteGap, of pair: BytePair, limit: Int, part: Range<Double>
  ) throws -> [BlockAnchor] {
    var blockLength = shortestBlock
    while gap.old.count / blockLength > BlockIndex.maximumCount {
      blockLength *= 2
    }
    guard gap.commonCount >= blockLength else { return [] }
    let isDense = gap.old.count <= longestGapOfDenseBlocks
    let blockDistance = isDense ? 1 : blockLength
    let rollingHash = RollingHash(blockLength: blockLength)
    pair.meter.begin(part.part(from: 0, to: 0.2), reading: gap.old.count)
    let index = try blockIndex(
      of: gap.old, blockDistance: blockDistance, hashedBy: rollingHash, in: pair.oldWalk)
    var placeCounts = [UInt8](
      repeating: 0, count: (gap.old.count - blockLength) / blockDistance + 1)

    /// The anchor of the block that seems to begin at `new`, unless its bytes differ; it reaches
    /// back to `covered` at most, where the anchor before ends.
    func anchor(ofBlock number: Int, at new: Int, after covered: Int) throws -> BlockAnchor? {
      guard placeCounts[number] < maximumPlacesOfABlock else { return nil }
      let old = gap.old.lowerBound + number * blockDistance
      let count = try pair.equalCount(
        fromOld: old, new: new, limit: min(gap.old.upperBound - old, gap.new.upperBound - new))
      guard count >= blockLength else { return nil }
      placeCounts[number] += 1
      let lead = try pair.equalCount(
        beforeOld: old, new: new, limit: min(old - gap.old.lowerBound, new - covered))
      return BlockAnchor(old: old - lead, new: new - lead, count: lead + count, lead: lead)
    }

    pair.meter.begin(part.part(from: 0.2, to: 1), reading: gap.new.count)
    var anchors: [BlockAnchor] = []
    var covered = gap.new.lowerBound
    var start = covered
    while start + blockLength <= gap.new.upperBound {
      try Task.checkCancellation()
      let bytes = try pair.newWalk.bytes(
        from: start, atLeast: blockLength, upTo: gap.new.upperBound)
      let lastOffset = bytes.count - blockLength
      var next = start + lastOffset + 1
      var hash = rollingHash.hash(of: bytes, at: 0)
      for offset in 0...lastOffset {
        if let number = index.uniqueBlock(hash),
          let anchor = try anchor(ofBlock: number, at: start + offset, after: covered)
        {
          if anchors.count == limit { removeShorterHalf(of: &anchors) }
          anchors.append(anchor)
          covered = anchor.new + anchor.count
          next = covered
          break
        }
        if offset < lastOffset {
          hash = rollingHash.moved(hash, in: bytes, from: offset)
        }
      }
      start = next
    }
    return anchors
  }

  /// Removes the anchors shorter than the median, and every other one as long as that, so that
  /// equally long ones stay spread over the file; at least one of them, and at least a quarter of many.
  private static func removeShorterHalf(of anchors: inout [BlockAnchor]) {
    let median = anchors.map(\.count).sorted()[anchors.count / 2]
    var removesNext = true
    anchors.removeAll { anchor in
      guard anchor.count == median else { return anchor.count < median }
      defer { removesNext.toggle() }
      return removesNext
    }
  }

  /// The index of the blocks of the old file in `range`, each `blockDistance` bytes after the one
  /// before and numbered from the first, read through `window`.
  private static func blockIndex(
    of range: Range<Int>, blockDistance: Int, hashedBy rollingHash: RollingHash,
    in window: ByteWindow
  ) throws -> BlockIndex {
    let blockLength = rollingHash.blockLength
    let blockCount = (range.count - blockLength) / blockDistance + 1
    var index = BlockIndex(count: blockCount)
    var number = 0
    while number < blockCount {
      try Task.checkCancellation()
      let bytes = try window.bytes(
        from: range.lowerBound + number * blockDistance, atLeast: blockLength,
        upTo: range.upperBound)
      var hash = rollingHash.hash(of: bytes, at: 0)
      index.insert(hash, number: number)
      number += 1
      var offset = blockDistance
      while offset + blockLength <= bytes.count {
        hash =
          blockDistance == 1
          ? rollingHash.moved(hash, in: bytes, from: offset - 1)
          : rollingHash.hash(of: bytes, at: offset)
        index.insert(hash, number: number)
        number += 1
        offset += blockDistance
      }
    }
    return index
  }
}
