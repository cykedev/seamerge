import AppKit
package import Foundation
import TextBasics

extension PaneView {
  /// The lines of the file that the selection touches in each block, by the index of the block
  /// among the blocks of the content, as zero-based line numbers of the file.
  ///
  /// A line counts whole wherever the selection reaches into it, but not a line that the
  /// selection only reaches up to, at the very start. Rows that stand for no line of the file,
  /// such as filler rows, and rows outside the blocks do not count.
  ///
  /// The time goes with the selected rows, not with the whole text.
  package var selectedLinesByBlock: [Int: IndexSet] {
    let grid = textView.grid
    var lines: [Int: IndexSet] = [:]
    for selection in textView.selectedRanges.map(\.rangeValue) where selection.length > 0 {
      let first = grid.row(containingOffset: selection.location)
      let last = grid.row(containingOffset: selection.location + selection.length - 1)
      var index = content.blocks.partitioningIndex { $0.rows.upperBound > first }
      while index < content.blocks.count, content.blocks[index].rows.lowerBound <= last {
        let rows = content.blocks[index].rows.clamped(to: first..<last + 1)
        for row in rows where !textView.standsForNoLine(row: row) {
          lines[index, default: IndexSet()].insert(Int(content.lineNumbers[row]))
        }
        index += 1
      }
    }
    return lines
  }
}
