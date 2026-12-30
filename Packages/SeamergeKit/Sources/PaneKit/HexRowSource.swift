/// Supplies the rows of one side to a hex pane, which asks for those in view as it draws them.
@MainActor
package protocol HexRowSource: AnyObject {
  /// The row at `index` of the grid that the pane shows.
  func row(at index: Int) -> HexRow

  /// How many bytes `rows`, those of a collapsed run, hide.
  func byteCount(inRows rows: Range<Int>) -> Int

  /// What VoiceOver says for the row at `index`, or `nil` for one whose bytes cannot be read.
  func spokenText(ofRow index: Int) -> String?
}
