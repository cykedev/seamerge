/// Supplies the rows of one side to a hex pane, which asks for those in view as it draws them.
@MainActor
package protocol HexRowSource: AnyObject {
  /// The row at `index` of the grid that the pane shows.
  func row(at index: Int) -> HexRow

  /// How many bytes `rows`, those of a collapsed run, hide.
  func byteCount(inRows rows: Range<Int>) -> Int

  /// The changes that have cells in `rows`, each with its rows and what VoiceOver calls it.
  func changes(inRows rows: Range<Int>) -> [NamedHexChange]
}

/// A change of bytes for VoiceOver.
package struct NamedHexChange {
  /// The rows of the change.
  package var rows: Range<Int>

  /// What VoiceOver says for the change.
  package var name: String

  /// Creates the change at `rows` called `name`.
  package init(rows: Range<Int>, name: String) {
    self.rows = rows
    self.name = name
  }
}
