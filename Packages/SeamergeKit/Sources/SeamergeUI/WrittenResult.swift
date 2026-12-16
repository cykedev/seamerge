/// What a session window writes as its result, which makes it save and close as one kind of
/// window: nothing of its own for a comparison, the text of a merge, or one file of a merge as a
/// whole.
enum WrittenResult {
  /// Nothing: a comparison, which writes copied changes only, each to the file it was copied to.
  case none

  /// The text of a merge, with what the window knows about its file; `nil` while the window
  /// waits for the comparison that makes the result.
  case text(ResultSaving?)

  /// One side of a merge of a binary file as a whole, which a sheet asks for once the window
  /// shows.
  case sideAskedInSheet(BinaryMerge)

  /// One file of a merge of images as a whole, which the user chooses in the window.
  case chosenImage(ImageMergeChoice)
}
