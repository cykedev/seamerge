/// Two sources read side by side, which tells where their bytes are the same.
///
/// The walks over long stretches stop with a `CancellationError` once the task is cancelled, so
/// that a comparison that no one waits for any more ends within milliseconds.
final class BytePair {
  /// The fewest equal bytes that count as a stretch of their own; fewer never set two changes
  /// apart.
  static let shortestStretch = ByteChangeList.joinDistance

  let old: ByteSource
  let new: ByteSource

  /// The windows for looking around single places.
  let oldPlace: ByteWindow
  let newPlace: ByteWindow

  /// The windows for walks from one end of a stretch to the other, during which others look
  /// around single places.
  let oldWalk: ByteWindow
  let newWalk: ByteWindow

  /// Counts the bytes that all four windows read.
  let meter: ProgressMeter

  /// The bytes of `old` and `new`, whose comparison calls `report` with each percent it reaches.
  init(
    old: ByteSource, new: ByteSource, reporting report: @escaping @Sendable (Int) -> Void = { _ in }
  ) {
    self.old = old
    self.new = new
    let meter = ProgressMeter(report)
    self.meter = meter
    oldPlace = ByteWindow(old, didRead: meter.didRead)
    newPlace = ByteWindow(new, didRead: meter.didRead)
    oldWalk = ByteWindow(old, didRead: meter.didRead)
    newWalk = ByteWindow(new, didRead: meter.didRead)
  }

  /// How many bytes from `oldStart` and `newStart` on are the same, at most `limit`.
  func equalCount(fromOld oldStart: Int, new newStart: Int, limit: Int) throws -> Int {
    try growingSteps(upTo: limit) { count, length in
      let oldBytes = try oldPlace.bytes(at: oldStart + count..<oldStart + count + length)
      let newBytes = try newPlace.bytes(at: newStart + count..<newStart + count + length)
      return oldBytes.equalCount(with: newBytes)
    }
  }

  /// How many bytes before `oldEnd` and `newEnd` are the same, at most `limit`.
  func equalCount(beforeOld oldEnd: Int, new newEnd: Int, limit: Int) throws -> Int {
    try growingSteps(upTo: limit) { count, length in
      let oldBytes = try oldPlace.bytes(at: oldEnd - count - length..<oldEnd - count)
      let newBytes = try newPlace.bytes(at: newEnd - count - length..<newEnd - count)
      return oldBytes.equalCountAtEnd(with: newBytes)
    }
  }

  /// Adds up what `equalCount` tells of one step after the other until a step holds a difference
  /// or `limit` is reached; `equalCount` gets the bytes counted so far and the length of the step.
  ///
  /// Most looks end after a few bytes, some run through the file: the steps begin short and grow.
  private func growingSteps(
    upTo limit: Int, _ equalCount: (_ count: Int, _ length: Int) throws -> Int
  ) throws -> Int {
    var count = 0
    var step = 256
    while count < limit {
      let length = min(step, limit - count)
      let equal = try equalCount(count, length)
      count += equal
      if equal < length { break }
      step = min(step * 8, ByteWindow.capacity)
      try Task.checkCancellation()
    }
    return count
  }

  /// Calls `body` with each stretch of at least ``shortestStretch`` bytes that are the same at
  /// the same distance from the start of `gap`, as that distance.
  ///
  /// - Precondition: The gap is as long in both files.
  func forEachEqualStretch(in gap: ByteGap, _ body: (Range<Int>) -> Void) throws {
    precondition(gap.isEven, "Only a gap as long in both files is compared byte by byte")
    /// Where the equal bytes under way began, or `nil` within a difference.
    var start: Int?
    var position = 0
    while position < gap.old.count {
      try Task.checkCancellation()
      let length = min(ByteWindow.capacity, gap.old.count - position)
      let (oldStart, newStart) = (gap.old.lowerBound + position, gap.new.lowerBound + position)
      let oldBytes = try oldWalk.bytes(at: oldStart..<oldStart + length)
      let newBytes = try newWalk.bytes(at: newStart..<newStart + length)
      var offset = 0
      while offset < length {
        if let first = start {
          offset += oldBytes.equalCount(with: newBytes, from: offset)
          if offset < length {
            let stretch = first..<position + offset
            if stretch.count >= Self.shortestStretch { body(stretch) }
            start = nil
            offset += 1
          }
        } else if offset + 8 <= length {
          // Equal bytes that end within these eight are too few; those at their end may go on.
          let difference = oldBytes.word(at: offset) ^ newBytes.word(at: offset)
          let equalAtEnd = difference.leadingZeroBitCount / 8
          offset += 8
          if equalAtEnd > 0 { start = position + offset - equalAtEnd }
        } else {
          if oldBytes[offset] == newBytes[offset] { start = position + offset }
          offset += 1
        }
      }
      position += length
    }
    if let start, gap.old.count - start >= Self.shortestStretch {
      body(start..<gap.old.count)
    }
  }
}
