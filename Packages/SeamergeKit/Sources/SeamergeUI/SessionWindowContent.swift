import SessionStorage

/// What a session window shows as it opens, which makes it one kind of window or another.
///
/// The session the window opens with names the files in its headers; with every case but
/// ``lines(keepingWorkIn:)``, it holds none of their lines.
enum SessionWindowContent {
  /// The lines of the session; a merge whose work `keeper` keeps on disk, with one.
  case lines(keepingWorkIn: MergeWorkKeeper?)

  /// The headers of the files above empty panes until `comparison` is ready, then the session
  /// it makes, or why the files cannot be compared; a merge whose work `keeper` keeps, with one,
  /// which puts back the earlier work the keeper looked up once the session shows.
  case pending(PendingComparison, keepingWorkIn: MergeWorkKeeper?)

  /// Why the files of `comparison` cannot be compared, in place of their lines.
  case unavailable(UnavailableComparison)

  /// The images of the files of a comparison, in place of their lines.
  case images(ImageSides)

  /// The headers of `files`, which are neither text nor images, above empty panes until
  /// `comparison` is ready, then their bytes, or why they cannot be compared.
  case hex(PendingHex, of: UnavailableComparison)

  /// Why the files of `merge`, which are not text, show no lines, with the sheet that asks which
  /// side to take as a whole once the window shows.
  case binaryMerge(BinaryMerge)

  /// The images of the files of `merge`, in place of their lines and without a result: the
  /// window takes one of them as a whole.
  case imageMerge(BinaryMerge, ImageSides)

  /// One file of the collection of `navigator` beside the list of its files; with a `firstFile`,
  /// the session names that file without its lines, and the window waits for its comparison.
  case collection(CollectionNavigator, firstFile: PendingFile?)

  /// What keeps the work of the merge on disk, or `nil`.
  var workKeeper: MergeWorkKeeper? {
    switch self {
    case .lines(let keeper), .pending(_, let keeper): keeper
    case .unavailable, .images, .hex, .binaryMerge, .imageMerge, .collection: nil
    }
  }

  /// The comparison whose files cannot be compared, or `nil`.
  var unavailable: UnavailableComparison? {
    if case .unavailable(let comparison) = self { comparison } else { nil }
  }

  /// The images of the files, of a comparison or a merge, or `nil`.
  var images: ImageSides? {
    switch self {
    case .images(let sides), .imageMerge(_, let sides): sides
    default: nil
    }
  }

  /// The merge of images, which takes one of them as a whole, or `nil`.
  var imageMerge: BinaryMerge? {
    if case .imageMerge(let merge, _) = self { merge } else { nil }
  }

  /// The merge of files that are not text, or `nil`.
  var binaryMerge: BinaryMerge? {
    if case .binaryMerge(let merge) = self { merge } else { nil }
  }

  /// What tells which file of a collection the window shows, or `nil` for a window of one
  /// session.
  var collectionNavigator: CollectionNavigator? {
    if case .collection(let navigator, _) = self { navigator } else { nil }
  }
}
