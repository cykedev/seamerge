import MergeModel
import Testing

/// Two panes that show a draft, as strings: each changes only the rows that the draft names, the
/// way a window does, so that a wrong or a missing row shows.
struct DraftPanes {
  /// The draft the panes show.
  var draft: ComparisonDraft

  /// What each row of the pane of A shows, `nil` for a free row.
  private(set) var rowsOfA: [String?] = []

  /// What each row of the pane of B shows, `nil` for a free row.
  private(set) var rowsOfB: [String?] = []

  /// The lines of each file as a pane without free rows shows them.
  private(set) var linesOfA: [String] = []
  private(set) var linesOfB: [String] = []

  /// Shows the comparison `session`.
  init(_ session: Session) {
    draft = ComparisonDraft(session)
    (rowsOfA, rowsOfB) = (rowsOfDraft(on: .a), rowsOfDraft(on: .b))
    (linesOfA, linesOfB) = (linesOfDraft(on: .a), linesOfDraft(on: .b))
  }

  /// Compares `old` with `new` and shows them.
  init(
    _ old: String, _ new: String, mode: ComparisonMode = .exact, ignoring rules: [IgnoreRule] = []
  ) async throws {
    self.init(try await diff(old, new, mode: mode, ignoring: rules))
  }

  /// What the rows of the pane of `side` show.
  func rows(on side: Side) -> [String?] {
    side == .a ? rowsOfA : rowsOfB
  }

  /// What the rows of a pane without free rows show of the file of `side`.
  func lines(on side: Side) -> [String] {
    side == .a ? linesOfA : linesOfB
  }

  /// What the draft says the rows of `side` show now.
  func rowsOfDraft(on side: Side) -> [String?] {
    (0..<draft.rowCount).map { row in
      draft.line(atRow: row, on: side).map { draft.shownLine($0, on: side).text }
    }
  }

  /// What the draft says the lines of `side` are now.
  func linesOfDraft(on side: Side) -> [String] {
    (0..<draft.lineCount(on: side)).map { draft.shownLine($0, on: side).text }
  }

  /// The rows of each changed block.
  var changedRows: [Range<Int>] {
    draft.blocks.filter { $0.kind == .changed }.map(draft.rows(of:))
  }

  /// Puts `text` in the place of the text between two places of the pane of `side`, each a row and
  /// an offset in it.
  @discardableResult
  mutating func replace(
    from start: (row: Int, column: Int), to end: (row: Int, column: Int), with text: String,
    on side: Side = .b
  ) -> ComparisonDraft.Edit {
    let edit = draft.replace(range(from: start, to: end, on: side), with: text, on: side)
    show(edit.changes)
    return edit
  }

  /// Types `text` at a place of the pane of `side`.
  @discardableResult
  mutating func type(
    _ text: String, at place: (row: Int, column: Int), on side: Side = .b
  ) -> ComparisonDraft.Edit {
    replace(from: place, to: place, with: text, on: side)
  }

  /// Types `text` at `position`, a place that the draft gave.
  @discardableResult
  mutating func type(
    _ text: String, at position: ComparisonDraft.Position, on side: Side = .b
  ) -> ComparisonDraft.Edit {
    let edit = draft.replace(position..<position, with: text, on: side)
    show(edit.changes)
    return edit
  }

  /// Deletes the character before or after a place of the pane of `side`, as ⌫ and ⌦ do.
  @discardableResult
  mutating func delete(
    _ direction: ComparisonDraft.DeletionDirection, at place: (row: Int, column: Int),
    on side: Side = .b
  ) -> ComparisonDraft.Edit {
    let other = neighbor(of: place, direction, on: side)
    let range =
      direction == .backward
      ? range(from: other, to: place, on: side) : range(from: place, to: other, on: side)
    let edit = draft.delete(range, direction, on: side)
    show(edit.changes)
    return edit
  }

  /// Takes `step` back.
  @discardableResult
  mutating func takeBack(_ step: ComparisonDraft.Step) -> ComparisonDraft.Edit {
    let edit = draft.takeBack(step)
    show(edit.changes)
    return edit
  }

  /// The place that ⌫ or ⌦ reaches from `place`: one character on, or the next row.
  private func neighbor(
    of place: (row: Int, column: Int), _ direction: ComparisonDraft.DeletionDirection,
    on side: Side
  ) -> (row: Int, column: Int) {
    let rows = rows(on: side)
    guard rows.indices.contains(place.row) else { return place }
    let text = (rows[place.row] ?? "").utf16
    let index = text.index(text.startIndex, offsetBy: place.column)
    let scalars = (rows[place.row] ?? "").unicodeScalars
    switch direction {
    case .backward:
      if let last = scalars[..<index].last { return (place.row, place.column - last.utf16.count) }
      return place.row > 0 ? (place.row - 1, (rows[place.row - 1] ?? "").utf16.count) : place
    case .forward:
      if let first = scalars[index...].first {
        return (place.row, place.column + first.utf16.count)
      }
      return place.row + 1 < rows.count ? (place.row + 1, 0) : place
    }
  }

  private func range(
    from start: (row: Int, column: Int), to end: (row: Int, column: Int), on side: Side
  ) -> Range<ComparisonDraft.Position> {
    draft.position(
      atRow: start.row, column: start.column, on: side)..<draft.position(
        atRow: end.row, column: end.column, on: side)
  }

  /// Changes the rows that the draft names.
  mutating func show(_ changes: PaneChanges) {
    let rows = (a: rowsOfDraft(on: .a), b: rowsOfDraft(on: .b))
    let lines = (a: linesOfDraft(on: .a), b: linesOfDraft(on: .b))
    Self.carryOut(changes.rows.a, on: &rowsOfA, reading: rows.a)
    Self.carryOut(changes.rows.b, on: &rowsOfB, reading: rows.b)
    Self.carryOut(changes.lines.a, on: &linesOfA, reading: lines.a)
    Self.carryOut(changes.lines.b, on: &linesOfB, reading: lines.b)
  }

  private static func carryOut<Row>(
    _ replacements: [RowReplacement], on rows: inout [Row], reading newRows: [Row]
  ) {
    for replacement in replacements.reversed() {
      rows.replaceSubrange(replacement.rows, with: newRows[replacement.newRows])
    }
  }
}

extension DraftPanes {
  /// The text of the file of `side`.
  func text(on side: Side) -> String? {
    draft.file(on: side).text
  }
}
