/// The rows that hex panes side by side share, so that each row stands beside its counterpart.
package struct HexRowGrid: Sendable {
  /// The most cells of a row: 16, or 8 where the panes are too narrow.
  package let bytesPerRow: Int

  /// How many digits the longest offset of either side has, for which every pane keeps room.
  package let offsetDigitCount: Int

  /// The rows as the panes show them, with the collapsed runs.
  let displayRows: DisplayRows

  /// Creates a grid of `rowCount` rows of at most `bytesPerRow` cells, of which `collapsedRuns`
  /// hide behind bars, for files whose offsets go up to `largestOffset`.
  ///
  /// - Precondition: The runs are sorted, do not overlap and lie within the rows.
  package init(
    rowCount: Int, bytesPerRow: Int, largestOffset: Int, collapsedRuns: [CollapsedRun] = []
  ) {
    self.bytesPerRow = bytesPerRow
    offsetDigitCount = max(
      String(largestOffset, radix: 16).count, Theme.minimumOffsetDigits)
    displayRows = DisplayRows(runs: collapsedRuns, rowCount: rowCount)
  }

  /// The number of rows, those behind bars included.
  package var rowCount: Int { displayRows.rowCount }

  /// The runs of rows behind bars.
  package var collapsedRuns: [CollapsedRun] { displayRows.runs }

  /// The index of the run whose bar hides `row`, if any.
  package func collapsedRun(hiding row: Int) -> Int? {
    displayRows.runIndex(containingRow: row)
  }
}
