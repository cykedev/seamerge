import Foundation
import TextBasics

extension ComparisonDraft {
  /// A place for the insertion point in the file of a side.
  ///
  /// It stays the same place while rows come and go above it, as when the lines are lined up
  /// anew; an edit above it moves the text away from it. No place that a draft gave is ever
  /// invalid: where its line or its free rows are gone, it stands for the nearest place that
  /// ``ComparisonDraft/place(of:on:)`` gives, and edits begin there.
  public enum Position: Sendable, Hashable, Comparable {
    /// The place before a UTF-16 offset in a line; the length of the line stands for its end.
    case line(Int, column: Int)

    /// The free rows above a line, which may be the one after the last: the place for lines the
    /// other side has more.
    case freeRow(above: Int)

    /// Whether `first` comes before `second` in the pane.
    public static func < (first: Position, second: Position) -> Bool {
      first.order < second.order
    }

    /// The line, whether the place lies in it rather than above it, and the column.
    private var order: (Int, Int, Int) {
      switch self {
      case .line(let line, let column): (line, 1, column)
      case .freeRow(let line): (line, 0, 0)
      }
    }
  }

  /// The place at `column`, a UTF-16 offset, of a row of the pane of `side`.
  ///
  /// Every row of a run of free rows is the same place. A grid without rows has one, row 0.
  ///
  /// - Precondition: `row` lies within `0..<max(rowCount, 1)`.
  public func position(atRow row: Int, column: Int, on side: Side) -> Position {
    guard rowCount > 0 else { return .freeRow(above: 0) }
    return line(atRow: row, on: side).map { .line($0, column: column) }
      ?? .freeRow(above: grid.rows.lineCount(above: row, in: side.role))
  }

  /// The row and the UTF-16 offset in it where the pane of `side` shows `position`.
  ///
  /// The place of free rows is the first of them. Where there are none any more, it is the end of
  /// the line above, or the start of the file. A place in a line behind the last one, such as the
  /// empty line that ``lineUp()`` takes away, is that of the free rows there, or else the end of the
  /// file, and one behind the end of its line is that end. A place that came to lie within a
  /// character that the user sees as one is behind it.
  public func place(of position: Position, on side: Side) -> (row: Int, column: Int) {
    switch resolved(position, on: side) {
    case .line(let line, let column):
      (grid.rows.row(ofLine: line, in: side.role), column)
    case .freeRow(let line):
      (grid.firstRow(afterLine: line - 1, on: side), 0)
    }
  }

  /// `position` as a place that the grid shows now: in a line, or on a free row that is there; in
  /// a grid without rows, above the first line.
  ///
  /// Places keep their order.
  func resolved(_ position: Position, on side: Side) -> Position {
    let lineCount = lineCount(on: side)
    switch position {
    case .line(let line, let column) where line < lineCount:
      return .line(line, column: texts[side].columnBehindCharacter(at: column, inLine: line))
    case .line(let line, _), .freeRow(let line):
      let line = min(line, lineCount)
      if hasFreeRow(above: line, on: side) || lineCount == 0 { return .freeRow(above: line) }
      return line > 0
        ? .line(line - 1, column: texts[side].length(ofLine: line - 1)) : .line(0, column: 0)
    }
  }

  /// The place in the grid of `place` in the text of `side`.
  ///
  /// It never lies within a character that the user sees as one, such as a letter and its accent,
  /// but behind it. Above a line without a free row, it is the start of the line, or the end of the
  /// file.
  func position(of place: DraftText.Place, on side: Side) -> Position {
    let lines = texts[side].lines
    let starts = lines.lineStarts
    if place.isAboveLine {
      let line = (0..<lines.lineCount).partitioningIndex { starts[$0] >= place.offset }
      return line < lines.lineCount && !hasFreeRow(above: line, on: side)
        ? .line(line, column: 0) : resolved(.freeRow(above: line), on: side)
    }
    guard lines.lineCount > 0 else { return .freeRow(above: 0) }
    let line = starts.line(containing: place.offset)
    let text = texts[side].content(ofLine: line).prefix(place.offset - starts[line])
    let column = String(decoding: text, as: UTF8.self).utf16.count
    return .line(line, column: texts[side].columnBehindCharacter(at: column, inLine: line))
  }

  /// The place in the text of `side` of `position`, which the grid shows now.
  func textPlace(of position: Position, on side: Side) -> DraftText.Place {
    switch position {
    case .line(let line, let column):
      texts[side].place(inLine: line, column: column)
    case .freeRow(let line):
      DraftText.Place(offset: texts[side].lines.lineStarts[line], isAboveLine: true)
    }
  }

  /// `range` as places that the grid shows now.
  ///
  /// An empty range is the insertion point and never lies within a character that the user sees as
  /// one. The bounds of any other range stay as they are, since a key may delete an accent alone.
  func resolved(_ range: Range<Position>, on side: Side) -> Range<Position> {
    guard !range.isEmpty else {
      let position = resolved(range.lowerBound, on: side)
      return position..<position
    }
    func bound(_ position: Position) -> Position {
      guard case .line(let line, let column) = position, line < lineCount(on: side) else {
        return resolved(position, on: side)
      }
      return .line(line, column: min(column, texts[side].length(ofLine: line)))
    }
    return bound(range.lowerBound)..<bound(range.upperBound)
  }

  /// Whether the pane of `side` shows a free row above `line`, which may be the line after the
  /// last.
  private func hasFreeRow(above line: Int, on side: Side) -> Bool {
    let row = grid.firstRow(afterLine: line - 1, on: side)
    return row < rowCount && self.line(atRow: row, on: side) == nil
  }
}
