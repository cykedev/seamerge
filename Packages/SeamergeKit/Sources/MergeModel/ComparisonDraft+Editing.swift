extension ComparisonDraft {
  /// What an edit of a draft changed.
  public struct Edit: Sendable {
    /// The rows that changed in the panes; none if the edit only moved the insertion point.
    public let changes: PaneChanges

    /// Where the insertion point goes on the edited side.
    public let insertionPoint: Position

    /// The step that takes the edit back, or `nil` if it left the text as it was.
    public let step: Step?
  }

  /// Puts `text` in the place of `range` in the file of `side`.
  ///
  /// Typing on a free row makes the first of the free rows there a line of the file. Text across
  /// lines joins the lines at its ends, and each line break in `text`, whatever its kind, begins a
  /// new line, which takes the free row below where there is one and else a new row on both sides.
  /// Free rows at the ends of a range are no text: the range reaches from the line after them, or
  /// to the end of the line before them.
  ///
  /// An empty range is the insertion point; it and the bounds of any other range stand for the
  /// places that ``place(of:on:)`` gives. Taking the edit back puts the insertion point at the end
  /// of `range`, behind a selection that comes back.
  public mutating func replace(
    _ range: Range<Position>, with text: String, on side: Side
  ) -> Edit {
    let range = resolved(range, on: side)
    return replace(range, with: text, on: side, movingInsertionPointFrom: range.upperBound)
  }

  /// Puts `text` in the place of `range` while the insertion point stands at `position`; both are
  /// places that the grid shows now.
  private mutating func replace(
    _ range: Range<Position>, with text: String, on side: Side,
    movingInsertionPointFrom position: Position
  ) -> Edit {
    let edit = textEdit(replacing: range, with: text, on: side)
    guard let change = edit.change else {
      return Edit(insertionPoint: self.position(of: edit.place, on: side))
    }
    let step = Step(
      change, on: side, movingInsertionPointFrom: textPlace(of: position, on: side),
      to: edit.place,
      leaving: texts[side].lines.utf8.count + change.new.count - change.old.count,
      form: texts[side].form)
    let changes = carryOut(
      [change], on: side, movingInsertionPointTo: edit.place, form: step.form)
    return Edit(
      changes: changes, insertionPoint: self.position(of: edit.place, on: side), step: step)
  }

  /// The edit of the text of `side` that puts `text` in the place of `range`.
  private func textEdit(
    replacing range: Range<Position>, with text: String, on side: Side
  ) -> DraftText.Edit {
    let file = texts[side]
    switch (range.lowerBound, range.upperBound) {
    case (.freeRow(let first), .freeRow(let end)):
      return file.edit(replacingWholeLines: first..<end, with: text)
    case (.freeRow(let first), .line(let last, let column)):
      return file.edit(from: (first, 0), to: (last, column), with: text)
    case (.line(let first, let column), .freeRow(let end)):
      return file.edit(
        from: (first, column), to: (end - 1, file.length(ofLine: end - 1)), with: text)
    case (.line(let first, let column), .line(let last, let lastColumn)):
      return file.edit(from: (first, column), to: (last, lastColumn), with: text)
    }
  }

  /// Which way a key deletes from the insertion point.
  public enum DeletionDirection: Sendable, Hashable {
    /// Text before the insertion point, as ⌫ does.
    case backward

    /// Text after the insertion point, as ⌦ does.
    case forward
  }

  /// Deletes `range` in the file of `side`, as a key does that deletes text on one side of the
  /// insertion point, which stands at the end of the range that `direction` leads away from.
  ///
  /// The key passes over free rows: from the start of a line back to the end of the line above
  /// them, and from the end of a line on to the line below them. On a free row there is no text;
  /// deleting backward goes to the end of the line above, and deleting forward does nothing.
  ///
  /// The bounds of `range` stand for the places that ``place(of:on:)`` gives. Taking the edit back
  /// puts the insertion point where it stood.
  public mutating func delete(
    _ range: Range<Position>, _ direction: DeletionDirection, on side: Side
  ) -> Edit {
    let range = resolved(range, on: side)
    switch (direction, range.lowerBound, range.upperBound) {
    case (.backward, _, .freeRow(let line)):
      let end = line > 0 ? endOfLine(line - 1, on: side) : range.upperBound
      return Edit(insertionPoint: end)
    case (.backward, .freeRow(let line), .line):
      guard line > 0 else { return Edit(insertionPoint: range.upperBound) }
      return replace(
        endOfLine(line - 1, on: side)..<range.upperBound, with: "", on: side,
        movingInsertionPointFrom: range.upperBound)
    case (.backward, .line, .line):
      return replace(
        range, with: "", on: side, movingInsertionPointFrom: range.upperBound)
    case (.forward, .freeRow, _):
      return Edit(insertionPoint: range.lowerBound)
    case (.forward, .line, .freeRow(let line)):
      guard line < lineCount(on: side) else { return Edit(insertionPoint: range.lowerBound) }
      return replace(
        range.lowerBound..<Position.line(line, column: 0), with: "", on: side,
        movingInsertionPointFrom: range.lowerBound)
    case (.forward, .line, .line):
      return replace(
        range, with: "", on: side, movingInsertionPointFrom: range.lowerBound)
    }
  }

  /// The place at the end of `line`.
  private func endOfLine(_ line: Int, on side: Side) -> Position {
    .line(line, column: texts[side].length(ofLine: line))
  }
}

extension ComparisonDraft.Edit {
  /// An edit that only moves the insertion point.
  init(insertionPoint: ComparisonDraft.Position) {
    self.init(changes: .none, insertionPoint: insertionPoint, step: nil)
  }
}
