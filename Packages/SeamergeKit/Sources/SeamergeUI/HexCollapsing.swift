/// Which of the runs of equal rows that are long enough hide behind bars.
struct HexCollapsing: Equatable {
  /// Whether the runs collapse, apart from those the user expanded.
  private(set) var collapsesUnchangedRows: Bool

  /// The runs that the user expanded, by the number of changes before them.
  private(set) var expandedRuns: Set<Int>

  /// Hides every run apart from `expandedRuns`, or none unless it `collapsesUnchangedRows`.
  init(collapsesUnchangedRows: Bool = true, expandedRuns: Set<Int> = []) {
    self.collapsesUnchangedRows = collapsesUnchangedRows
    self.expandedRuns = expandedRuns
  }

  /// Whether `run` hides behind a bar.
  func hides(_ run: HexLayout.Run) -> Bool {
    collapsesUnchangedRows && !expandedRuns.contains(run.changesBefore)
  }

  /// Expands `run`.
  mutating func expand(_ run: HexLayout.Run) {
    expandedRuns.insert(run.changesBefore)
  }

  /// Expands every run.
  mutating func expandAll() {
    self = HexCollapsing(collapsesUnchangedRows: false)
  }

  /// Collapses every run.
  mutating func collapseAll() {
    self = HexCollapsing()
  }
}
