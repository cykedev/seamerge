import ByteCompare

/// Where a window stands in the bytes of two files, which it keeps while it shows another file and
/// while it compares the files anew.
///
/// Everything in it is told by places in the files rather than by numbers of rows or changes, so
/// that it still holds, as far as it can, once the files have changed.
struct HexPlace: Equatable {
  /// What the file system told of the two files that the place lies in, which tells later whether
  /// one of them is still the same.
  var states: [FileState?]

  /// Where the current change begins, or the one that was current before the bytes were compared
  /// anew and that it took in; `nil` without one.
  var current: BytePlace?

  /// How many rows below the top of the view the place in the current change stands, or `nil` while
  /// it is out of view.
  var rowsAboveCurrent: Double?

  /// The first byte at the top of the view.
  var top: BytePlace

  /// How far the view begins below the upper edge of the row of that byte, as a fraction of it.
  var fraction: Double

  /// Whether long runs of equal rows collapse, apart from the expanded ones.
  var collapsesUnchangedRows: Bool

  /// Where the runs begin that the user expanded.
  var expandedRuns: [BytePlace]

  /// The same place with each place in the files changed by `move`.
  func moved(by move: (BytePlace) -> BytePlace) -> HexPlace {
    var place = self
    place.current = current.map(move)
    place.top = move(top)
    place.expandedRuns = expandedRuns.map(move)
    return place
  }
}
