import MergeModel

/// Asks what the window should do while the changed sides of its comparisons are written, and
/// shows the side of the comparison in view that is reloaded instead.
@MainActor
protocol ChangedSidesDelegate: AnyObject {
  /// Asks whether to reload the file called `name`, which another app changed into `file` while it
  /// had copied changes, in place of the window's version, which is then not written; `nil` if it
  /// cannot ask, which ends the writing.
  func changedSides(
    _ sides: ChangedSides, shouldReload file: SourceFile, named name: String
  ) async -> Bool?

  /// Asks whether to write the file `name` in UTF-8, since `encoding`, its encoding on disk,
  /// cannot hold the copied text.
  func changedSides(
    _ sides: ChangedSides, shouldWriteInUTF8 name: String, in encoding: FileEncoding
  ) async -> Bool

  /// Says that the file `name` could not be written, and why.
  func changedSides(_ sides: ChangedSides, didFailToWrite name: String, reason: String) async

  /// Shows `file`, as another app wrote it, in place of `side` of the comparison in view, as a
  /// step of undo.
  func changedSides(_ sides: ChangedSides, reload file: SourceFile, as side: Side) async
}
