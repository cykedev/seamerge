import AppKit
import ByteCompare
import MergeModel
import PaneKit

/// Selecting bytes, with the mouse and with keys, and what Copy makes of them.
///
/// A selection is one of bytes of a file, whatever rows show them: it passes over the cells where
/// only the other file has bytes, and takes in what a bar hides between its ends. The other pane
/// shows its place.
extension HexPanes {
  /// Shows the selection in both panes and tells it to VoiceOver as their value.
  func showSelection() {
    let cells = selection.map { selection in
      cell(
        ofByteAt: selection.offsets.lowerBound, on: selection.side)...cell(
          ofByteAt: selection.offsets.upperBound - 1, on: selection.side)
    }
    for (side, rows) in rows {
      rows.selection = cells.map { ($0, selection?.side == side ? selection?.column : nil) }
      let pane = panes[side.role]
      pane?.selectedRows = cells.map { $0.lowerBound.row..<$0.upperBound.row + 1 }
      pane?.setAccessibilityValue(selection?.side == side ? selectionText : nil)
    }
  }

  /// Selects every byte of `side`, in the column of the selection it has, or as bytes.
  func selectAll(on side: Side) {
    guard let count = sides.byteCount(of: side), count > 0 else { return }
    let column = selection?.side == side ? selection?.column : nil
    selection = HexSelection(side: side, anchor: 0, head: count - 1, column: column ?? .bytes)
  }

  /// Selects `offsets` of the file of `side` and brings their first byte to the reading line with
  /// `motion`; the change that holds it becomes the current one.
  ///
  /// - Precondition: The file has these bytes.
  func select(_ offsets: Range<Int>, on side: Side, motion: PaneView.ScrollMotion) {
    selection = HexSelection(
      side: side, anchor: offsets.lowerBound, head: offsets.upperBound - 1, column: .bytes)
    let row = cell(ofByteAt: offsets.lowerBound, on: side).row
    expandRun(hiding: row)
    if let change = layout.rows[row].change?.index {
      setCurrent(change)
    }
    bringToReadingLine(row: row, motion: motion)
    delegate?.hexPanesDidChange(self)
  }

  /// The selected bytes of `side` as Copy puts them on the pasteboard: as hexadecimal digits, or as
  /// the text that they stand for if the user selected characters; `nil` if none are selected
  /// there, or more than Copy copies, or if they cannot be read any more.
  func copiedText(of side: Side) -> String? {
    guard canCopySelection(of: side), let selection, let window = windows[side] else { return nil }
    let bytes: [UInt8]
    do throws(ByteCompareError) {
      var read: [UInt8] = []
      read.reserveCapacity(selection.offsets.count)
      for offset in selection.offsets {
        read.append(try window.byte(at: offset))
      }
      bytes = read
    } catch {
      reportFailure(of: side, because: error)
      return nil
    }
    return switch selection.column {
    case .bytes: HexText.digits(of: bytes)
    case .characters: HexText.characters(of: bytes)
    }
  }

  /// Whether bytes of `side` are selected that Copy can copy.
  func canCopySelection(of side: Side) -> Bool {
    selection.map {
      $0.side == side && $0.offsets.count <= HexSelection.largestCopyByteCount
    } ?? false
  }

  /// The offset of the selected bytes of `side` as Go to Offset takes it, such as `0xA84` or
  /// `0xA84-0xA8F`, or `nil` if none are selected there.
  func copiedOffset(of side: Side) -> String? {
    selection.flatMap { $0.side == side ? HexText.offset(of: $0.offsets) : nil }
  }

  /// What VoiceOver says of the selection, such as “Offset A 8 4 selected: 5 F” or “12 bytes
  /// selected, offset A B 0 to A B B”.
  var selectionText: String? {
    guard let selection else { return nil }
    let offsets = selection.offsets
    let first = HexRowText.spelled(offsets.lowerBound)
    guard offsets.count > 1 else {
      do {
        guard let byte = try windows[selection.side]?.byte(at: offsets.lowerBound) else {
          return nil
        }
        return String(
          localized: "Offset \(first) selected: \(HexRowText.spelled([byte]))", bundle: .module,
          comment:
            "VoiceOver: a selected byte with its offset, both in hexadecimal digits, such as Offset A 8 4 selected: 5 F."
        )
      } catch {
        return nil
      }
    }
    return String(
      localized:
        "\(offsets.count) bytes selected, offset \(first) to \(HexRowText.spelled(offsets.upperBound - 1))",
      bundle: .module,
      comment:
        "VoiceOver: how many bytes are selected, and the offsets of the first and the last in hexadecimal digits, such as 12 bytes selected, offset A B 0 to A B B."
    )
  }

  // MARK: Places

  private func isLeading(_ side: Side) -> Bool {
    side == leadingSide
  }

  private func cell(ofByteAt offset: Int, on side: Side) -> HexCell {
    layout.cell(ofByteAt: offset, isLeading: isLeading(side))
  }

  /// The side whose bytes `pane` shows.
  private func side(of pane: HexPaneView) -> Side? {
    Side.allCases.first { panes[$0.role] === pane }
  }

  /// The byte of `side` in the cell at `hit`, or `nil` where it has none.
  private func byte(at hit: HexHit, on side: Side) -> Int? {
    let offsets = layout.offsets(inRow: hit.row, isLeading: isLeading(side))
    return offsets.indices.contains(hit.cell) ? offsets[hit.cell] : nil
  }

  /// The byte with which a key begins to select in `side`: the first of the current change if that
  /// is in view, or else the first in view.
  private func firstByteToSelect(on side: Side) -> Int? {
    guard let pane = panes[side.role], let count = sides.byteCount(of: side), layout.rows.count > 0
    else { return nil }
    let row =
      if let current, isInView(current) {
        layout.rows.rows(ofChange: current).lowerBound
      } else {
        pane.row(0, rowsFrom: min(Int(pane.topRow.rounded(.up)), layout.rows.count - 1))
      }
    // The equal bytes before a change may begin its first row.
    let cell = layout.rows[row].change?.cells.lowerBound ?? 0
    return byte(near: HexCell(row: row, cell: cell), on: side, forward: true, of: count)
  }

  /// The byte of `side`, which has `count`, at `cell` or closest to it, in the direction `forward`
  /// first.
  private func byte(near cell: HexCell, on side: Side, forward: Bool, of count: Int) -> Int? {
    let isLeading = isLeading(side)
    return layout.byte(at: cell, isLeading: isLeading, forward: forward, of: count)
      ?? layout.byte(at: cell, isLeading: isLeading, forward: !forward, of: count)
  }

  /// How many bytes of `side` lie before `row`, all of them for the end of the rows.
  private func byteCount(before row: Int, on side: Side) -> Int {
    guard row < layout.rows.count else { return sides.byteCount(of: side) ?? 0 }
    let place = layout.rows.place(ofRow: row)
    return isLeading(side) ? place.old : place.new
  }

  /// Where `step` leads from the byte at `offset` of `side`, which has `count`.
  private func offset(
    after step: HexSelectionStep, from offset: Int, on side: Side, of count: Int
  ) -> Int {
    guard let pane = panes[side.role] else { return offset }
    let start = cell(ofByteAt: offset, on: side)
    switch step {
    case .byte(let forward):
      let next = min(max(offset + (forward ? 1 : -1), 0), count - 1)
      let row = cell(ofByteAt: next, on: side).row
      // Behind a bar, a step a byte at a time would lead nowhere that shows.
      guard let hidden = pane.grid.collapsedRun(hiding: row) else { return next }
      let rows = pane.grid.collapsedRuns[hidden].rows
      return forward
        ? min(byteCount(before: rows.upperBound, on: side), count - 1)
        : max(byteCount(before: rows.lowerBound, on: side) - 1, 0)
    case .rows(let rowCount):
      let row = pane.row(rowCount, rowsFrom: start.row)
      guard row != start.row else { return rowCount < 0 ? 0 : count - 1 }
      let offsets = layout.offsets(inRow: row, isLeading: isLeading(side))
      // Of the bytes of the row, the one in the same cell, the last before it or the first.
      if let first = offsets.lazy.compactMap(\.self).first {
        return offsets.prefix(start.cell + 1).last { $0 != nil }.flatMap(\.self) ?? first
      }
      // Where only the other file has bytes, the closest one beyond the gap.
      let bytesBefore = byteCount(before: row, on: side)
      return min(max(rowCount < 0 ? bytesBefore - 1 : bytesBefore, 0), count - 1)
    case .rowEnd(let forward):
      let offsets = layout.offsets(inRow: start.row, isLeading: isLeading(side))
        .compactMap(\.self)
      return (forward ? offsets.last : offsets.first) ?? offset
    case .fileEnd(let forward):
      return forward ? count - 1 : 0
    }
  }
}

extension HexPanes {
  func hexPane(_ pane: HexPaneView, didSelectAt hit: HexHit?) {
    selection = side(of: pane).flatMap { side in
      hit.flatMap { hit in
        byte(at: hit, on: side).map {
          HexSelection(side: side, anchor: $0, head: $0, column: hit.column)
        }
      }
    }
  }

  func hexPane(_ pane: HexPaneView, didExtendSelectionTo hit: HexHit) {
    guard let side = side(of: pane), let count = sides.byteCount(of: side), count > 0 else {
      return
    }
    let cells = layout.rows[hit.row].old.count
    let target = HexCell(row: hit.row, cell: min(hit.cell, cells - 1))
    guard var extended = selection, extended.side == side else {
      hexPane(pane, didSelectAt: hit)
      return
    }
    // Where the cell has no byte, the selection ends at the last one on the way to it.
    let isBeforeAnchor = target < cell(ofByteAt: extended.anchor, on: side)
    extended.head =
      byte(near: target, on: side, forward: isBeforeAnchor, of: count) ?? extended.head
    selection = extended
  }

  func hexPane(_ pane: HexPaneView, didExtendSelectionBy step: HexSelectionStep) {
    guard let side = side(of: pane), let count = sides.byteCount(of: side), count > 0 else {
      return
    }
    if var extended = selection, extended.side == side {
      extended.head = offset(after: step, from: extended.head, on: side, of: count)
      selection = extended
    } else if let first = firstByteToSelect(on: side) {
      selection = HexSelection(side: side, anchor: first, head: first, column: .bytes)
    }
    guard let selection else { return }
    pane.reveal(row: cell(ofByteAt: selection.head, on: side).row, column: selection.column)
    delegate?.hexPanesDidMoveSelection(self)
  }

  func hexPane(_ pane: HexPaneView, didMoveSelectionTo column: HexColumn) -> Bool {
    guard var moved = selection, side(of: pane) == moved.side else { return false }
    moved.column = column
    guard moved != selection else { return true }
    selection = moved
    pane.reveal(row: cell(ofByteAt: moved.head, on: moved.side).row, column: column)
    delegate?.hexPanesDidMoveSelection(self)
    return true
  }

  /// The menu is about the selection, or about the byte at `hit` if that lies outside, which a
  /// click for the menu selects first.
  func hexPane(_ pane: HexPaneView, menuAt hit: HexHit?) -> NSMenu? {
    guard let side = side(of: pane) else { return nil }
    if let hit, let byte = byte(at: hit, on: side),
      selection?.side != side || selection?.offsets.contains(byte) != true
    {
      hexPane(pane, didSelectAt: hit)
    }
    return delegate?.hexPanes(self, menuForSelectionOf: side)
  }
}
