/// A column of a hex pane that shows the bytes of a row.
package enum HexColumn: Sendable, Hashable {
  /// The bytes as hexadecimal digits.
  case bytes

  /// The characters that the bytes stand for.
  case characters
}

/// Where the pointer is among the cells of a hex pane.
package struct HexHit: Sendable, Hashable {
  /// The row of the grid; of a collapsed run, the first that its bar hides.
  package var row: Int

  /// The cell of the row, which may lie past those that a short row has.
  package var cell: Int

  /// The column of the cell.
  package var column: HexColumn

  /// The place of `cell` in `column` of `row`.
  package init(row: Int, cell: Int, column: HexColumn) {
    self.row = row
    self.cell = cell
    self.column = column
  }
}

/// How far a key with Shift moves the end of the selection of a hex pane.
package enum HexSelectionStep: Sendable, Hashable {
  /// To the byte before or after.
  case byte(forward: Bool)

  /// By so many rows, up for a negative number.
  case rows(Int)

  /// To the first or the last byte of the row.
  case rowEnd(forward: Bool)

  /// To the first or the last byte of the file.
  case fileEnd(forward: Bool)
}
