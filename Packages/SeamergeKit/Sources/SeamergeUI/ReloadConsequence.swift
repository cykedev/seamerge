/// What reloading a file that another app changed does to the changes of the window that are not
/// saved.
enum ReloadConsequence: Equatable {
  /// Undo brings them back.
  case undoable

  /// So many decisions of a merge go with conflicts that the file no longer has; undo brings them
  /// back.
  case discardsDecisions(Int)

  /// The copied changes go for good: the window shows what files are that are no text any more, and
  /// its steps of undo end there.
  case discardsChangesForGood
}
