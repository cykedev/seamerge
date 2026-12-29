import AppKit
import ByteCompare
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Reads what the panes of bytes of a window show.
@MainActor
enum HexReading {
  /// The row at `index` of `side` as its pane draws it.
  static func row(at index: Int, on side: Side, of hex: HexPanes) throws -> HexRow {
    try #require(hex.rows[side]).row(at: index)
  }
}

extension HexPanes {
  /// The rows in full view, without those behind bars, with the change that each belongs to.
  var visibleRows: [(row: Int, change: Int?, isCurrent: Bool)] {
    guard let pane = panes[.a], let rows = rows[.a] else { return [] }
    let visible = pane.scrollView.contentView.bounds
    return (Int(pane.topRow)..<pane.grid.rowCount).lazy
      .filter { row in !pane.grid.collapsedRuns.contains { $0.rows.contains(row) } }
      .drop { pane.verticalSpan(ofRows: $0..<$0 + 1).lowerBound < visible.minY }
      .prefix { pane.verticalSpan(ofRows: $0..<$0 + 1).upperBound <= visible.maxY }
      .map { row in
        let change = rows.layout.rows[row].change?.index
        return (row, change, change != nil && change == self.current)
      }
  }
}
