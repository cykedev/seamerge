import ByteCompare
import PaneKit
import TextBasics
import os

/// The rows of one side of a comparison of bytes, which its pane asks for as it draws them.
///
/// The bytes are read from the files as their rows come into view, so that files of any size show
/// without being held in memory.
@MainActor
final class HexSideRows: HexRowSource {
  /// The rows of both sides.
  var layout: HexLayout

  /// The index of the current change, if there is one.
  var current: Int?

  /// The cells between the first and the last that the selection takes in, both included, with the
  /// column that the user selected in, or `nil` for the column if the selection is one of the
  /// other side.
  var selection: (cells: ClosedRange<HexCell>, column: HexColumn?)?

  /// Whether the side stands on the left.
  private let isLeading: Bool

  /// The tint of the changes of the side.
  private let style: BlockStyle

  /// The bytes of the side and of the other one, or `nil` for a missing file.
  private let own: ByteWindow?
  private let other: ByteWindow?

  /// Hears why the bytes of the side can no longer be read, as when another app wrote to the file
  /// or its volume is gone.
  private let didFail: @MainActor (ByteCompareError) -> Void

  /// Creates the rows of the side whose bytes `own` reads beside those of `other`, on the left if it
  /// `isLeading`, whose changes are tinted in `style`.
  init(
    layout: HexLayout, isLeading: Bool, style: BlockStyle, own: ByteWindow?, other: ByteWindow?,
    didFail: @escaping @MainActor (ByteCompareError) -> Void
  ) {
    self.layout = layout
    self.isLeading = isLeading
    self.style = style
    self.own = own
    self.other = other
    self.didFail = didFail
  }

  /// The row at `index`; without cells for a missing file, whose rows only have the tint of the
  /// change, and for bytes that cannot be read.
  func row(at index: Int) -> HexRow {
    let row = layout.rows[index]
    let change = row.change.map { change(at: $0.index, inRow: index) }
    guard let own else { return HexRow(change: change) }
    let (offsets, facing) = isLeading ? (row.old, row.new) : (row.new, row.old)
    do throws(ByteCompareError) {
      var cells: [HexRow.Cell] = []
      cells.reserveCapacity(offsets.count)
      for (cell, offset) in offsets.enumerated() {
        guard let offset else {
          cells.append(.missing)
          continue
        }
        let byte = try own.byte(at: offset)
        let isHighlighted =
          if let changed = row.change, changed.cells.contains(cell) {
            differs(byte, fromFacing: facing[cell], in: layout.changes[changed.index])
          } else {
            false
          }
        cells.append(.byte(byte, isHighlighted: isHighlighted))
      }
      return HexRow(
        offset: offsets.lazy.compactMap(\.self).first, cells: cells, change: change,
        selection: selection(inRow: index, of: cells.count))
    } catch {
      didFail(error)
      return HexRow()
    }
  }

  /// The part of the selection in the row at `index`, which has `count` cells.
  private func selection(inRow index: Int, of count: Int) -> HexRow.Selection? {
    guard let (cells, column) = selection, cells.lowerBound.row <= index,
      cells.upperBound.row >= index
    else { return nil }
    let start = index == cells.lowerBound.row ? cells.lowerBound.cell : 0
    let end = index == cells.upperBound.row ? cells.upperBound.cell + 1 : count
    return start < end ? HexRow.Selection(cells: start..<end, column: column) : nil
  }

  /// Whether `byte` stands out from `change`, which it belongs to: in a change as long on both
  /// sides, if it differs from the byte at `offset` that it faces; in any other, always, since
  /// its bytes face each other by chance; and never beside a missing file, where all differ, or one
  /// whose bytes cannot be read any more, where nothing tells which do.
  private func differs(_ byte: UInt8, fromFacing offset: Int?, in change: ByteChange) -> Bool {
    guard let other else { return false }
    guard change.isEven, let offset else { return true }
    do {
      return try other.byte(at: offset) != byte
    } catch {
      // The other side reads the same byte for its own row, and tells the window.
      return false
    }
  }

  /// The change at `index` as the row `row` shows it.
  private func change(at index: Int, inRow row: Int) -> HexRow.Change {
    let change = layout.changes[index]
    let (own, facing) = isLeading ? (change.old, change.new) : (change.new, change.old)
    let marker: Marker? =
      if own.isEmpty || layout.rows.rows(ofChange: index).lowerBound != row {
        nil
      } else if facing.isEmpty {
        isLeading ? .removed : .added
      } else {
        .changed
      }
    return HexRow.Change(marker: marker, style: style, isCurrent: index == current)
  }

  func byteCount(inRows rows: Range<Int>) -> Int {
    let run = layout.runs.partitioningIndex { $0.rows.lowerBound >= rows.lowerBound }
    return run < layout.runs.count ? layout.runs[run].byteCount : 0
  }

  func spokenText(ofRow index: Int) -> String? {
    let row = row(at: index)
    // A row without either is one whose bytes cannot be read.
    guard row.offset != nil || row.change != nil else { return nil }
    let changed = layout.rows[index].change
    let begunChange = changed.map(\.index).flatMap {
      layout.rows.rows(ofChange: $0).lowerBound == index ? $0 : nil
    }
    // A missing file says once that it has no bytes, not in every row beside those of the other.
    guard own != nil || begunChange != nil else { return nil }
    let text = HexRowText(
      row, kind: changed.map { kind(of: layout.changes[$0.index]) } ?? .changed,
      isBesideAMissingFile: other == nil)
    return begunChange.map { text.description(beginningChange: $0, of: layout.changes.count) }
      ?? text.description
  }

  /// What `change` does to the bytes of the side.
  private func kind(of change: ByteChange) -> HexRowText.Kind {
    let facing = isLeading ? change.new : change.old
    return !facing.isEmpty ? .changed : isLeading ? .removed : .added
  }
}
