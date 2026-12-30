/// How the bytes of a comparison line up.
package enum ByteAlignment: Sendable, Hashable {
  /// Bytes that were inserted or removed are found, and those after them face their equals again.
  case insertedBytes

  /// Each byte faces the one at the same offset.
  case offset
}

/// How the bytes of two files differ.
package struct ByteComparison: Sendable, Hashable {
  /// How far a comparison goes for large files.
  package struct Limits: Sendable {
    /// The most bytes of a file whose inserted bytes are looked for.
    ///
    /// Not memory sets this limit but the wait: aligning takes about a minute of processor time
    /// for files of a gigabyte that have nothing in common, while comparing them by offset takes
    /// as long as reading them.
    package var alignableByteCount = 1_000_000_000

    /// The most changes told apart; beyond, those close to each other are one.
    package var changeCount = 1_000_000

    /// The most places at which the files are held against each other at a time, which take up to
    /// about 100 MB.
    ///
    /// Of more, the longest stretches of equal bytes stay.
    var anchorCount = 1 << 19

    /// Whether bytes that were inserted are looked for in files of `oldCount` and `newCount`
    /// bytes.
    package func allowAligning(_ oldCount: Int, _ newCount: Int) -> Bool {
      max(oldCount, newCount) <= alignableByteCount
    }

    /// The limits of every comparison that a window shows.
    package static let standard = Limits()
  }

  /// The changes from the first to the last; between them, the files are the same.
  package let changes: [ByteChange]

  /// How many bytes the old file has.
  package let oldCount: Int

  /// How many bytes the new file has.
  package let newCount: Int

  /// How the bytes line up, which is by offset if a file is too long to align.
  package let alignment: ByteAlignment

  /// Whether there were more changes than ``Limits/changeCount``, so that some of them are joined
  /// over bytes that are the same.
  package let joinsNearbyChanges: Bool

  /// How many bytes lie between the changes, the same in both files.
  package var unchangedByteCount: Int {
    changes.reduce(oldCount) { $0 - $1.old.count }
  }

  /// Whether the changes cover almost the whole of both files, as a small edit of a compressed or
  /// encrypted file can cause: at most a tenth of the smaller one lies between them.
  ///
  /// The smaller file counts, so that one that only grew does not seem to have changed. A change
  /// may hold bytes that are the same, as in a table with an edit in every record. Changes that
  /// were joined because there are so many cover more than was found, so they never count. Files
  /// of less than 256 bytes are too short to say so much about.
  package var changesCoverAlmostEverything: Bool {
    let smallerCount = min(oldCount, newCount)
    return !joinsNearbyChanges && smallerCount >= 256
      && unchangedByteCount <= smallerCount / 10
  }

  /// Where `place` lies now, a place in the old file and in the new one as it was before another app
  /// changed it.
  ///
  /// The offset in the old file stands, and that in the new one follows from it. Only beside bytes
  /// that the old file lacks could it be several; it is then the one closest to that of `place`.
  package func currentPlace(of place: BytePlace) -> BytePlace {
    // The change that holds the offset or ends there; equal bytes lie between any two.
    var (low, high) = (0, changes.count)
    while low < high {
      let middle = low + (high - low) / 2
      if changes[middle].old.upperBound < place.old {
        low = middle + 1
      } else {
        high = middle
      }
    }
    guard low < changes.count, changes[low].old.lowerBound <= place.old else {
      let shift = low > 0 ? changes[low - 1].new.upperBound - changes[low - 1].old.upperBound : 0
      return BytePlace(old: place.old, new: place.old + shift)
    }
    let change = changes[low]
    let first =
      change.new.lowerBound + min(place.old - change.old.lowerBound, change.new.count)
    let last = place.old < change.old.upperBound ? first : change.new.upperBound
    return BytePlace(old: place.old, new: min(max(place.new, first), last))
  }

  /// The same comparison with the old and the new file the other way round.
  package var swapped: ByteComparison {
    ByteComparison(
      changes: changes.map { ByteChange(old: $0.new, new: $0.old) }, oldCount: newCount,
      newCount: oldCount, alignment: alignment, joinsNearbyChanges: joinsNearbyChanges)
  }

  /// Compares the bytes of `old` and `new`, lined up as `alignment` says unless one of them is
  /// longer than `limits` allow.
  ///
  /// The work runs off the caller's actor and looks at whether the task is cancelled every few
  /// milliseconds. It holds a few hundred kilobytes of the files at a time. Besides, it takes up to
  /// 64 MB for an index of the blocks of the old file, and as much for the changes and for the
  /// places at which the files are held against each other as `limits` allow.
  ///
  /// It calls `report` with the percents of the work that it has done, each once and none after a
  /// larger one, though it may leave some out: how much there is to do shows only on the way.
  ///
  /// - Throws: ``ByteCompareError`` if a file cannot be read or was written to meanwhile, or
  ///   `CancellationError` if the task is cancelled.
  @concurrent
  package static func compare(
    _ old: ByteSource, _ new: ByteSource, alignment: ByteAlignment = .insertedBytes,
    limits: Limits = .standard, reporting report: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws -> ByteComparison {
    let pair = BytePair(old: old, new: new, reporting: report)
    var aligner = ByteAligner(pair, limits: limits)
    let usedAlignment = limits.allowAligning(old.count, new.count) ? alignment : .offset
    let list: ByteChangeList
    let changes: [ByteChange]
    switch usedAlignment {
    case .insertedBytes:
      list = try aligner.alignedChanges()
      changes = try InsertionPlacer(pair: pair).placed(list.changes)
    case .offset:
      list = try aligner.changesByOffset()
      changes = list.changes
    }
    let comparison = ByteComparison(
      changes: changes, oldCount: old.count, newCount: new.count, alignment: usedAlignment,
      joinsNearbyChanges: list.isCoarse)
    // Bytes read before and after another app wrote to a file make no comparison of either state.
    try old.checkUnchanged()
    try new.checkUnchanged()
    return comparison
  }
}
