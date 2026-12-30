import ByteCompare
import MergeModel
import PaneKit
import TextBasics

/// The bytes that the user selected in the file of one side: those between two of them, both
/// included, in the order in which they were chosen.
struct HexSelection: Equatable {
  /// The side of the file.
  var side: Side

  /// The offset of the byte where the selection began, which stays as it grows and shrinks.
  var anchor: Int

  /// The offset of the byte that it reaches to, which moves.
  var head: Int

  /// The column that the user selected in, which decides what Copy copies.
  var column: HexColumn

  /// The most bytes that Copy copies: more would hold up the app, and hardly fit anywhere.
  static let largestCopyByteCount = 1_000_000

  /// The offsets of the bytes.
  var offsets: Range<Int> {
    min(anchor, head)..<max(anchor, head) + 1
  }
}

/// A cell of the rows that both panes of bytes share.
struct HexCell: Comparable {
  var row: Int
  var cell: Int

  static func < (lhs: HexCell, rhs: HexCell) -> Bool {
    (lhs.row, lhs.cell) < (rhs.row, rhs.cell)
  }
}

extension HexLayout {
  /// The offsets of the bytes in the cells of the row at `index`, of the file on the left if
  /// `isLeading` or else of the other one; `nil` for a cell without one.
  func offsets(inRow index: Int, isLeading: Bool) -> [Int?] {
    let row = rows[index]
    return isLeading ? row.old : row.new
  }

  /// The cell of the byte at `offset` of the file on the left if `isLeading`, or else of the other
  /// one.
  ///
  /// - Precondition: The file has such a byte.
  func cell(ofByteAt offset: Int, isLeading: Bool) -> HexCell {
    // Rows without a byte of the file begin where the next one with some does, which is the last
    // of them.
    let row =
      (0..<rows.count).partitioningIndex { index in
        let place = rows.place(ofRow: index)
        return (isLeading ? place.old : place.new) > offset
      } - 1
    let cell = offsets(inRow: row, isLeading: isLeading).firstIndex(of: offset)
    return HexCell(row: row, cell: cell ?? 0)
  }

  /// The offset of the byte in `cell` of the file on the left if `isLeading`, or else of the other
  /// one; where the cell has none, of the first byte after it if `forward`, or else of the last
  /// before it; `nil` if there is none in that direction, given that the file has `count` bytes.
  func byte(at cell: HexCell, isLeading: Bool, forward: Bool, of count: Int) -> Int? {
    let place = rows.place(ofRow: cell.row)
    let before =
      offsets(inRow: cell.row, isLeading: isLeading).prefix(cell.cell).lazy.compactMap(\.self)
      .count
    // The byte that follows those in the cells before it, unless the cell itself has none.
    let next = (isLeading ? place.old : place.new) + before
    let offsets = offsets(inRow: cell.row, isLeading: isLeading)
    let hasByte = offsets.indices.contains(cell.cell) && offsets[cell.cell] != nil
    let offset = hasByte || forward ? next : next - 1
    return (0..<count).contains(offset) ? offset : nil
  }
}
