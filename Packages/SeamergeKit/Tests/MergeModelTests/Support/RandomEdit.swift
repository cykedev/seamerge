import MergeModel
import RandomTestSupport

/// An edit as a user makes it in a pane, at random places: typing, ↩, pasting, deleting with ⌫ and
/// ⌦, and replacing or deleting a selection.
struct RandomEdit: CustomStringConvertible {
  /// A place in a pane, and the same place in the file, told from the rows of the pane.
  struct Place {
    var row: Int
    var column: Int

    /// The number of lines above the row.
    var linesAbove: Int

    /// Whether the row shows no line.
    var isFree: Bool
  }

  private enum Kind {
    case replace(with: String)
    case delete(ComparisonDraft.DeletionDirection)
  }

  /// Where the edit begins and ends; the same place where nothing is selected.
  let start: Place
  let end: Place
  private let kind: Kind

  /// Where the insertion point stands before the edit: at the end of a selection, and else at the
  /// place itself.
  var insertionPoint: Place { end }

  /// Types `text` at a place of the pane of `side`.
  init(typing text: String, atRow row: Int, column: Int, in panes: DraftPanes, on side: Side) {
    let rows = panes.rows(on: side)
    start = Place(
      row: row, column: column, linesAbove: rows.prefix(row).count { $0 != nil },
      isFree: !rows.indices.contains(row) || rows[row] == nil)
    end = start
    kind = .replace(with: text)
  }

  /// Chooses an edit of the pane of `side`.
  init(in panes: DraftPanes, on side: Side, using generator: inout SplitMix64) {
    let rows = panes.rows(on: side)
    let isSelection = Int.random(in: 0..<4, using: &generator) == 0
    func place(inRow row: Int, using generator: inout SplitMix64) -> Place {
      let linesAbove = rows.prefix(row).count { $0 != nil }
      guard rows.indices.contains(row), let text = rows[row] else {
        return Place(row: row, column: 0, linesAbove: linesAbove, isFree: true)
      }
      // An insertion point stands between characters as the user sees them; a selection may take an
      // accent alone.
      let lengths =
        isSelection
        ? text.unicodeScalars.map(\.utf16.count) : text.map(\.utf16.count)
      let columns = lengths.reduce(into: [0]) { $0.append(($0.last ?? 0) + $1) }
      // The ends of a line are where most cases lie.
      let column =
        switch Int.random(in: 0..<4, using: &generator) {
        case 0: 0
        case 1: columns.last ?? 0
        default: columns.randomElement(using: &generator) ?? 0
        }
      return Place(row: row, column: column, linesAbove: linesAbove, isFree: false)
    }
    let row = Int.random(in: 0..<max(rows.count, 1), using: &generator)
    var first = place(inRow: row, using: &generator)
    let lastRow = min(
      row + Int.random(in: 0...4, using: &generator), max(rows.count - 1, 0))
    var second = isSelection ? place(inRow: lastRow, using: &generator) : first
    if isSelection, (first.row, first.column) == (second.row, second.column) {
      // Nothing is selected, so it is an insertion point after all.
      first.column = 0
      second.column = 0
    }
    let isInOrder = (first.row, first.column) <= (second.row, second.column)
    start = isInOrder ? first : second
    end = isInOrder ? second : first
    let texts = [
      "a", "x", " ", "l1", "x # 7", "# 7", "\u{2713}", "\u{1F600}", "\n", "\n", "\n", "l0\n",
      "\r\n", "n\ry0", "\nl4\nl4", "\u{2028}", "\u{FEFF}", "e\u{301}",
      "\u{301}", "\u{1F469}\u{200D}\u{1F4BB}", "\u{1F468}\u{200D}\u{1F4BB}",
    ]
    kind =
      switch Int.random(in: 0..<8, using: &generator) {
      case 0, 1: isSelection ? .replace(with: "") : .delete(.backward)
      case 2: isSelection ? .replace(with: "") : .delete(.forward)
      default: .replace(with: texts.randomElement(using: &generator) ?? "a")
      }
  }

  /// Whether the edit puts text without a line break into a line, or takes some out of it.
  var staysInItsLine: Bool {
    guard case .replace(let text) = kind, start.row == end.row, !start.isFree else { return false }
    return !text.unicodeScalars.contains { $0 == "\n" || $0 == "\r" }
  }

  var description: String {
    let places = "(\(start.row), \(start.column)) to (\(end.row), \(end.column))"
    return switch kind {
    case .replace(let text): "replace \(places) with \(text.debugDescription)"
    case .delete(let direction): "delete \(direction) at \(places)"
    }
  }

  /// Makes the edit in `panes`.
  func carryOut(on panes: inout DraftPanes, side: Side) -> ComparisonDraft.Edit {
    switch kind {
    case .replace(let text):
      panes.replace(
        from: (start.row, start.column), to: (end.row, end.column), with: text, on: side)
    case .delete(let direction):
      panes.delete(direction, at: (start.row, start.column), on: side)
    }
  }

  /// Makes the edit in `text`.
  func carryOut(on text: inout ExpectedText) {
    let line = start.linesAbove
    let shown = text.shownLines
    func length(_ line: Int) -> Int { shown[line].utf16.count }
    switch kind {
    case .replace(let new):
      switch (start.isFree, end.isFree) {
      case (true, true):
        text.replaceLines(line..<end.linesAbove, with: new)
      case (true, false):
        text.replace(from: line, 0, to: end.linesAbove, end.column, with: new)
      case (false, true):
        text.replace(
          from: line, start.column, to: end.linesAbove - 1, length(end.linesAbove - 1), with: new)
      case (false, false):
        text.replace(from: line, start.column, to: end.linesAbove, end.column, with: new)
      }
    case .delete where start.isFree:
      break
    case .delete(.backward):
      if start.column > 0 {
        let scalar = scalarLength(endingAt: start.column, in: shown[line])
        text.replace(from: line, start.column - scalar, to: line, start.column, with: "")
      } else if line > 0 {
        text.replace(from: line - 1, length(line - 1), to: line, 0, with: "")
      }
    case .delete(.forward):
      if start.column < length(line) {
        let rest = shown[line].utf16.dropFirst(start.column)
        let scalar = rest.first.map(UTF16.isLeadSurrogate) == true ? 2 : 1
        text.replace(from: line, start.column, to: line, start.column + scalar, with: "")
      } else if line + 1 < shown.count {
        text.replace(from: line, length(line), to: line + 1, 0, with: "")
      }
    }
  }

  private func scalarLength(endingAt column: Int, in text: String) -> Int {
    text.utf16.prefix(column).last.map(UTF16.isTrailSurrogate) == true ? 2 : 1
  }
}
