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
    var lines: [Int: IndexSet] = [:]
    forEachSelectedLineRow { block, row in
      lines[block, default: IndexSet()].insert(Int(content.lineNumbers[row]))
    }
    return lines
  }

  /// The rows within `rows` whose lines Use Selected Lines would take: the rows of lines that
  /// the selection touches, as ``selectedLinesByBlock`` counts them, in the blocks that
  /// ``takesLinesOfBlock`` accepts; none without it, or while ``marksSelectedLines`` is off.
  package func selectedLineRows(within rows: ClosedRange<Int>) -> IndexSet {
    guard marksSelectedLines, let takesLinesOfBlock else { return [] }
    var marked = IndexSet()
    forEachSelectedLineRow(within: rows) { block, row in
      if takesLinesOfBlock(block) {
        marked.insert(row)
      }
    }
    return marked
  }

  /// Calls `body` with the index of the block and the row of each line that the selection
  /// touches, within `limits` if given.
  private func forEachSelectedLineRow(
    within limits: ClosedRange<Int>? = nil, _ body: (_ block: Int, _ row: Int) -> Void
  ) {
    let grid = textView.grid
    for selection in textView.selectedRanges.map(\.rangeValue) where selection.length > 0 {
      var first = grid.row(containingOffset: selection.location)
      var last = grid.row(containingOffset: selection.location + selection.length - 1)
      if let limits {
        first = max(first, limits.lowerBound)
        last = min(last, limits.upperBound)
      }
      guard first <= last else { continue }
      var index = content.blocks.partitioningIndex { $0.rows.upperBound > first }
      while index < content.blocks.count, content.blocks[index].rows.lowerBound <= last {
        for row in content.blocks[index].rows.clamped(to: first..<last + 1)
        where !textView.standsForNoLine(row: row) {
          body(index, row)
        }
        index += 1
      }
    }
  }

  /// Selects one more line of the current block, or one fewer, as Shift with Down Arrow or Up
  /// Arrow does in text, but whole lines and only within the block.
  ///
  /// A selection that lies within the block, such as one made with the mouse, grows or shrinks
  /// at its end, rounded to whole lines. Any other selection starts anew: begun with `.down`,
  /// from the first line of the block downward; begun with `.up`, from its last line upward. A
  /// step back shrinks the selection, down to no line selected; a step past either end of the
  /// block does nothing. Rows that stand for no line, such as filler rows, are passed over, and
  /// a block without lines in the pane has nothing to select.
  ///
  /// The rows of the lines are found once for each selection, so that a step takes as long
  /// however long the block is.
  package func selectLine(_ step: LineSelectionStep) {
    guard let block = currentBlock, content.blocks.indices.contains(block) else { return }
    var selection: BlockLineSelection
    if let kept = lineSelection, kept.block == block, kept.contentGeneration == contentGeneration,
      textView.selectedRanges.map(\.rangeValue) == [kept.range]
    {
      guard let head = kept.head(after: step) else { return }
      selection = kept
      selection.head = head
    } else {
      let rows = content.blocks[block].rows
      let lineRows = rows.filter { !textView.standsForNoLine(row: $0) }
      guard !lineRows.isEmpty else { return }
      if let touched = touchedLines(among: lineRows, within: rows) {
        selection = BlockLineSelection(
          block: block, contentGeneration: contentGeneration, lineRows: lineRows,
          anchor: touched.lowerBound, head: touched.upperBound)
        selection.head = selection.head(after: step) ?? selection.head
      } else {
        let anchor = step == .down ? 0 : lineRows.count
        selection = BlockLineSelection(
          block: block, contentGeneration: contentGeneration, lineRows: lineRows, anchor: anchor,
          head: anchor + (step == .down ? 1 : -1))
      }
    }
    textView.setSelectedRange(textRange(of: selection))
    selection.range = textView.selectedRange()
    lineSelection = selection
    let headRow = selection.lineRows[min(selection.headLine, selection.lineRows.count - 1)]
    textView.scrollRangeToVisible(textRange(ofRows: headRow..<headRow + 1))
  }

  /// Lets go of the lines that the keyboard selected, as the current block changes: a selection
  /// that is still the one the keys made falls back to an insertion point at its start, so that
  /// nothing stays selected out of sight; any other selection stays.
  func letGoOfLineSelection() {
    guard let kept = lineSelection else { return }
    lineSelection = nil
    guard kept.contentGeneration == contentGeneration, kept.range.length > 0,
      textView.selectedRanges.map(\.rangeValue) == [kept.range]
    else { return }
    textView.setSelectedRange(NSRange(location: kept.range.location, length: 0))
  }

  /// The lines among `lineRows`, by their index, that a single selection within `rows` touches,
  /// or `nil` if there is no such selection or it touches no line.
  private func touchedLines(among lineRows: [Int], within rows: Range<Int>) -> Range<Int>? {
    let ranges = textView.selectedRanges.map(\.rangeValue)
    guard ranges.count == 1, let selection = ranges.first, selection.length > 0 else {
      return nil
    }
    let grid = textView.grid
    let first = grid.row(containingOffset: selection.location)
    let last = grid.row(containingOffset: selection.location + selection.length - 1)
    guard rows.contains(first), rows.contains(last) else { return nil }
    let lines =
      lineRows.partitioningIndex { $0 >= first }..<lineRows.partitioningIndex { $0 > last }
    return lines.isEmpty ? nil : lines
  }

  /// The range of the text that `selection` selects: its lines from the start of the first to
  /// the end of the last, line feed included, so that an empty line is selected as well; or,
  /// without lines, an insertion point at its anchor.
  private func textRange(of selection: BlockLineSelection) -> NSRange {
    let grid = textView.grid
    let lines = selection.lines
    let rows = selection.lineRows
    guard let first = lines.first, let last = lines.last else {
      let place =
        selection.anchor < rows.count
        ? grid.offsets(ofRow: rows[selection.anchor]).lowerBound
        : NSMaxRange(textRange(ofRows: rows[rows.count - 1]..<rows[rows.count - 1] + 1))
      return NSRange(location: place, length: 0)
    }
    return NSRange(
      grid.offsets(ofRow: rows[first]).lowerBound..<grid.offsets(ofRow: rows[last]).upperBound)
  }
}
