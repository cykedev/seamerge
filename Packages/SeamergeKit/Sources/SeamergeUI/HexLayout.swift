import ByteCompare
import MergeModel

/// The rows in which the bytes of two files stand side by side, the one on the left as the ruler,
/// and which runs of equal rows collapse.
///
/// Long runs collapse as those of text do, with the same rows of context around the changes. A
/// run is known by the number of changes before it, which stays the same however wide the rows
/// are.
struct HexLayout: Sendable {
  /// The rows, with the file on the left as the old one.
  let rows: HexRows

  /// The changes, with the file on the left as the old one.
  let changes: [ByteChange]

  /// A run of equal rows that is long enough to collapse.
  struct Run: Sendable {
    /// The number of changes before the run.
    let changesBefore: Int

    /// The rows that the run hides.
    let rows: Range<Int>

    /// How many bytes of each file these rows hold.
    let byteCount: Int
  }

  /// The runs that are long enough to collapse, in their order.
  let runs: [Run]

  /// Lays out the files of `comparison` in rows of `width` cells, the old one on the left.
  init(_ comparison: ByteComparison, width: Int) {
    let rows = HexRows(comparison, width: width)
    self.rows = rows
    changes = comparison.changes
    var runs: [Run] = []
    var start = 0
    for index in 0...changes.count {
      let change = index < changes.count ? rows.rows(ofChange: index) : rows.count..<rows.count
      if change.lowerBound - start >= CollapsedRows.minimumRowCount {
        let first = index == 0 ? 0 : start + CollapsedRows.contextRowCount
        let end =
          index == changes.count ? rows.count : change.lowerBound - CollapsedRows.contextRowCount
        runs.append(
          Run(
            changesBefore: index, rows: first..<end,
            byteCount: rows.equalByteCount(inRows: first..<end, afterChanges: index)))
      }
      start = change.upperBound
    }
    self.runs = runs
  }

  /// The number of cells of a whole row.
  var width: Int { rows.width }
}

/// The rows of two files in either width that a window shows them in.
///
/// Laying out a million changes takes a moment, so that both are made once, away from the main
/// actor, for the old file on the left as every window begins.
struct HexLayouts: Sendable {
  /// The most bytes of a row, where the panes have the room, and where they do not.
  static let widths = (wide: 16, narrow: 8)

  /// Rows of 16 bytes, for panes with the room.
  let wide: HexLayout

  /// Rows of 8 bytes, for any others.
  let narrow: HexLayout

  /// Lays out the files of `comparison`, the old one on the left.
  init(_ comparison: ByteComparison) {
    wide = HexLayout(comparison, width: Self.widths.wide)
    narrow = HexLayout(comparison, width: Self.widths.narrow)
  }
}
