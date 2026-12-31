import MergeModel

extension DraftPanes {
  /// Lines up what was edited, as when the insertion point leaves the place.
  mutating func lineUp() {
    show(draft.lineUp())
  }

  /// Compares the whole files and shows the result.
  mutating func compare() async throws {
    adopt(try await draft.compared())
  }

  /// Shows the result of a comparison of the whole files, and tells whether the draft took it.
  @discardableResult
  mutating func adopt(_ comparison: ComparisonDraft.Comparison) -> Bool {
    guard let changes = draft.adopt(comparison) else { return false }
    show(changes)
    return true
  }
}
