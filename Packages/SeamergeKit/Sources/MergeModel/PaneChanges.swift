/// The rows that a change of a draft replaced in the panes.
public struct PaneChanges: Sendable {
  /// The rows in the pane of each side while the panes line the files up on the grid.
  public let rows: Session.Inputs<[RowReplacement]>

  /// The rows in the pane of each side while the panes show the files without free rows, a line on
  /// each row.
  public let lines: Session.Inputs<[RowReplacement]>

  /// No row.
  static let none = PaneChanges(
    rows: Session.Inputs(a: [], b: []), lines: Session.Inputs(a: [], b: []))

  private init(rows: Session.Inputs<[RowReplacement]>, lines: Session.Inputs<[RowReplacement]>) {
    self.rows = rows
    self.lines = lines
  }

  /// The rows that changed between two grids, where `lines` lead from the lines of each side on
  /// the first to those on the second, and nothing changed outside `reached`.
  init(
    from old: BlockRows, to new: BlockRows, of lines: Session.Inputs<[LineReplacement]>,
    in reached: ReachedRows
  ) {
    func replaced(on side: Side) -> [RowReplacement] {
      let replacements = lines[side]
      let takenBack = replacements.map(\.inverse)
      return RowReplacement.differences(
        from: old.map(reached.rows(of: old), in: side.role) { line in
          line.map {
            replacements.newLine(ofOldLine: $0).map(RowReplacement.Content.line) ?? .replaced
          } ?? .free
        },
        to: new.map(reached.rows(of: new), in: side.role) { line in
          line.map { takenBack.newLine(ofOldLine: $0) == nil ? .replaced : .line($0) } ?? .free
        }, firstRow: reached.rowsAbove)
    }
    rows = Session.Inputs(a: replaced(on: .a), b: replaced(on: .b))
    self.lines = lines.mapValues { $0.map(\.rows) }
  }
}

/// Rows of a pane that others take the place of.
///
/// The replacements of a change come in the order of the rows, and leave out every row whose line
/// stayed. The rows before the change and those after it are each counted on their own grid, so a
/// pane that carries the replacements out from the last to the first finds them in place, and
/// reads what the new rows show from the draft.
public struct RowReplacement: Sendable, Hashable {
  /// The replaced rows on the grid before the change, empty where rows are only added.
  public let rows: Range<Int>

  /// The rows in their place on the grid after the change, empty where rows only go.
  public let newRows: Range<Int>

  /// What a row shows, as far as it tells whether the row stays.
  fileprivate enum Content: Equatable {
    /// No line.
    case free

    /// A line that the change replaced, or one that it put in.
    case replaced

    /// A line that stayed, by its number after the change.
    case line(Int)
  }

  /// The replacements that make the rows `new` of the rows `old`, which hold the same lines that
  /// stayed and both start at `firstRow`.
  fileprivate static func differences(
    from old: [Content], to new: [Content], firstRow: Int
  ) -> [RowReplacement] {
    func isLine(_ content: Content) -> Bool {
      if case .line = content { true } else { false }
    }
    var replacements: [RowReplacement] = []
    var start = (old: 0, new: 0)
    while start.old < old.count || start.new < new.count {
      let line = (
        old: old[start.old...].firstIndex(where: isLine) ?? old.count,
        new: new[start.new...].firstIndex(where: isLine) ?? new.count
      )
      var end = line
      while start.old < end.old, start.new < end.new, old[start.old] == .free,
        new[start.new] == .free
      {
        start = (start.old + 1, start.new + 1)
      }
      while start.old < end.old, start.new < end.new, old[end.old - 1] == .free,
        new[end.new - 1] == .free
      {
        end = (end.old - 1, end.new - 1)
      }
      if start != end {
        replacements.append(
          RowReplacement(
            rows: firstRow + start.old..<firstRow + end.old,
            newRows: firstRow + start.new..<firstRow + end.new))
      }
      start = (line.old + 1, line.new + 1)
    }
    return replacements
  }
}

extension BlockRows {
  /// What `transform` makes of the line of the input of `role` on each of `rows`, `nil` for a
  /// filler row.
  fileprivate func map<Transformed>(
    _ rows: Range<Int>, in role: Role, _ transform: (Int?) -> Transformed
  ) -> [Transformed] {
    guard !rows.isEmpty else { return [] }
    var result: [Transformed] = []
    result.reserveCapacity(rows.count)
    var row = rows.lowerBound
    var index = block(atRow: row).id
    while row < rows.upperBound {
      let lines = blocks[index].lines(in: role)
      while row < min(starts[index + 1], rows.upperBound) {
        let line = lines.lowerBound + row - starts[index]
        result.append(transform(line < lines.upperBound ? line : nil))
        row += 1
      }
      index += 1
    }
    return result
  }
}
