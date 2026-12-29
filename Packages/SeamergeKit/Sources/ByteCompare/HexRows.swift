/// The rows in which the bytes of two files stand side by side, worked out from their changes
/// whenever one is asked for, so that a large file takes no memory for them.
///
/// The old file is the ruler: a row ends where it reaches a multiple of the width, so that the
/// rows begin at round offsets again after an insertion, at the cost of one short row. A change
/// takes as many cells as its longer side has bytes; both sides begin at its start, and the shorter
/// one leaves the rest empty.
package struct HexRows: Sendable {
  /// The cells of one row, from the first to the last.
  package struct Row: Sendable, Hashable {
    /// The offset of the byte of the old file in each cell, or `nil` for an empty one.
    package fileprivate(set) var old: [Int?] = []

    /// The offset of the byte of the new file in each cell, or `nil` for an empty one.
    package fileprivate(set) var new: [Int?] = []

    /// The change that takes cells of the row, or `nil` for a row of equal bytes.
    ///
    /// Changes lie at least a full row apart, so that no row holds cells of two.
    package fileprivate(set) var change: ChangedCells?
  }

  /// The cells that a change takes in a row.
  package struct ChangedCells: Sendable, Hashable {
    /// The index of the change.
    package let index: Int

    /// The cells, counted from the start of the row.
    package let cells: Range<Int>
  }

  /// A change, or the equal bytes before, between or after changes.
  private struct Stretch {
    var old: Range<Int>
    var new: Range<Int>

    var cellCount: Int { max(old.count, new.count) }
  }

  /// A cell of a stretch and its place in the rows.
  private struct Place {
    var row: Int
    var column: Int

    /// How many cells of the stretch lie before the cell.
    var offset = 0
  }

  /// How many cells a full row has.
  package let width: Int

  /// How many rows there are.
  package let count: Int

  private let changes: [ByteChange]
  private let oldCount: Int
  private let newCount: Int

  /// Where each stretch begins: the equal bytes before the first change, the first change, the
  /// equal bytes after it, and so on; an empty stretch begins where the next one does.
  private let starts: [Place]

  /// Lays out the files of `comparison` in rows of `width` cells.
  package init(_ comparison: ByteComparison, width: Int) {
    self.init(
      changes: comparison.changes, oldCount: comparison.oldCount, newCount: comparison.newCount,
      width: width)
  }

  /// Lays out files of `oldCount` and `newCount` bytes that differ in `changes` in rows of `width`
  /// cells.
  init(changes: [ByteChange], oldCount: Int, newCount: Int, width: Int) {
    precondition(
      width > 0 && width <= ByteChangeList.joinDistance,
      "A row has a cell, and no more than lie between two changes")
    self.width = width
    self.changes = changes
    self.oldCount = oldCount
    self.newCount = newCount
    let stretchCount = 2 * changes.count + 1
    var starts: [Place] = []
    starts.reserveCapacity(stretchCount)
    var end = Place(row: 0, column: 0)
    for index in 0..<stretchCount {
      let start = Place(row: end.row, column: end.column)
      starts.append(start)
      end = Self.place(
        inRow: .max,
        of: Self.stretch(at: index, of: changes, oldCount: oldCount, newCount: newCount),
        from: start, width: width)
    }
    self.starts = starts
    count = end.column > 0 ? end.row + 1 : end.row
  }

  /// The row at `index`, found in time that grows with the logarithm of the number of changes.
  package subscript(index: Int) -> Row {
    var row = Row()
    forEachPart(ofRow: index) { stretchIndex, stretch, cells in
      if !stretchIndex.isMultiple(of: 2) {
        row.change = ChangedCells(
          index: stretchIndex / 2, cells: row.old.count..<row.old.count + cells.count)
      }
      row.old += cells.map { $0 < stretch.old.count ? stretch.old.lowerBound + $0 : nil }
      row.new += cells.map { $0 < stretch.new.count ? stretch.new.lowerBound + $0 : nil }
    }
    return row
  }

  /// The rows that hold cells of the change at `index`.
  package func rows(ofChange index: Int) -> Range<Int> {
    let (start, end) = (starts[2 * index + 1], starts[2 * index + 2])
    return start.row..<(end.column > 0 ? end.row + 1 : end.row)
  }

  /// How many bytes of each file `rows` hold, which lie between two changes, or before the first or
  /// after the last one, where `changeCount` changes come before them.
  package func equalByteCount(inRows rows: Range<Int>, afterChanges changeCount: Int) -> Int {
    let stretch = Self.stretch(
      at: 2 * changeCount, of: changes, oldCount: oldCount, newCount: newCount)
    let start = starts[2 * changeCount]
    return Self.place(inRow: rows.upperBound, of: stretch, from: start, width: width).offset
      - Self.place(inRow: rows.lowerBound, of: stretch, from: start, width: width).offset
  }

  /// The place of the first cell of the row at `index`.
  package func place(ofRow index: Int) -> BytePlace {
    var place: BytePlace?
    forEachPart(ofRow: index) { _, stretch, cells in
      place =
        place
        ?? BytePlace(
          old: stretch.old.lowerBound + min(cells.lowerBound, stretch.old.count),
          new: stretch.new.lowerBound + min(cells.lowerBound, stretch.new.count))
    }
    guard let place else { preconditionFailure("The row \(index) has no cell") }
    return place
  }

  /// The row that holds the cell at `place`, or the last row for a place past the files.
  ///
  /// - Precondition: There is a row.
  package func row(at place: BytePlace) -> Int {
    precondition(count > 0, "No row holds a place in empty files")
    var (low, high) = (0, count)
    while high - low > 1 {
      let middle = low + (high - low) / 2
      if self.place(ofRow: middle) <= place {
        low = middle
      } else {
        high = middle
      }
    }
    return low
  }

  /// Calls `body` with each stretch that has cells in the row at `index`, its own index, and
  /// those cells, counted from the start of the stretch.
  private func forEachPart(
    ofRow index: Int, _ body: (_ stretchIndex: Int, Stretch, _ cells: Range<Int>) -> Void
  ) {
    precondition(index >= 0 && index < count, "There is no row \(index)")
    var stretchIndex = lastStretch(beginningBy: index)
    while stretchIndex < starts.count, starts[stretchIndex].row <= index {
      let stretch = Self.stretch(
        at: stretchIndex, of: changes, oldCount: oldCount, newCount: newCount)
      let place = Self.place(inRow: index, of: stretch, from: starts[stretchIndex], width: width)
      if place.row == index {
        let cells = Self.cells(of: stretch, inRowOf: place, width: width).cells
        if !cells.isEmpty {
          body(stretchIndex, stretch, cells)
        }
      }
      stretchIndex += 1
    }
  }

  /// The last stretch that begins at the first cell of the row at `index` or before it.
  private func lastStretch(beginningBy index: Int) -> Int {
    var (low, high) = (0, starts.count)
    while low < high {
      let middle = low + (high - low) / 2
      let start = starts[middle]
      if (start.row, start.column) > (index, 0) {
        high = middle
      } else {
        low = middle + 1
      }
    }
    // The first stretch begins at the first cell of all.
    return low - 1
  }

  /// The stretch at `index`, which is a change if `index` is odd.
  private static func stretch(
    at index: Int, of changes: [ByteChange], oldCount: Int, newCount: Int
  ) -> Stretch {
    let next = index / 2
    if !index.isMultiple(of: 2) {
      return Stretch(old: changes[next].old, new: changes[next].new)
    }
    let start = next > 0 ? changes[next - 1] : ByteChange(old: 0..<0, new: 0..<0)
    let end =
      next < changes.count
      ? changes[next]
      : ByteChange(old: oldCount..<oldCount, new: newCount..<newCount)
    return Stretch(
      old: start.old.upperBound..<end.old.lowerBound,
      new: start.new.upperBound..<end.new.lowerBound)
  }

  /// The first cell of `stretch` in the row `row`, or the end of the stretch if that comes first,
  /// for a stretch that begins at `start`.
  private static func place(
    inRow row: Int, of stretch: Stretch, from start: Place, width: Int
  ) -> Place {
    var place = start
    while place.row < row, place.offset < stretch.cellCount {
      let rows = min(
        fullRows(of: stretch, from: place, width: width), row - place.row)
      if rows > 0 {
        place.row += rows
        place.offset += rows * width
        continue
      }
      let (cells, endsRow) = cells(of: stretch, inRowOf: place, width: width)
      place.offset = cells.upperBound
      place.column += cells.count
      if endsRow {
        place.row += 1
        place.column = 0
      }
    }
    return place
  }

  /// How many full rows follow from `place` on before the ruler or the end of `stretch` makes a
  /// shorter one.
  private static func fullRows(of stretch: Stretch, from place: Place, width: Int) -> Int {
    guard place.column == 0 else { return 0 }
    let old = stretch.old.lowerBound + place.offset
    guard old < stretch.old.upperBound else {
      return (stretch.cellCount - place.offset) / width
    }
    return old.isMultiple(of: width) ? (stretch.old.upperBound - old) / width : 0
  }

  /// The cells of `stretch` from `place` to the end of its row, and whether they end the row,
  /// because it is full or because the old file reaches a multiple of the width.
  private static func cells(
    of stretch: Stretch, inRowOf place: Place, width: Int
  ) -> (cells: Range<Int>, endsRow: Bool) {
    let old = stretch.old.lowerBound + place.offset
    let distanceToRuler = width - old % width
    var room = width - place.column
    if distanceToRuler <= stretch.old.upperBound - old {
      room = min(room, distanceToRuler)
    }
    let count = min(room, stretch.cellCount - place.offset)
    return (place.offset..<place.offset + count, count == room)
  }
}
