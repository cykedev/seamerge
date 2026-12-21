import Foundation

/// A way to tell which deleted files of two folders moved to which added files.
protocol RenameSearch: Sendable {
  /// The renames from `deleted` files to `added` files, each file in at most one of them; what
  /// the search writes to find them goes into `scratchFolder` and goes again before it returns.
  func renames(
    deleted: [RenameSearchCandidate], added: [RenameSearchCandidate], scratchFolder: URL
  ) -> [RenamePairing.Rename]

  /// Whether the file that moved to `moved`, its later side, might pair otherwise once the
  /// deleted and added files `changed` came or changed, so that it is to be looked for anew.
  func mayPairOtherwise(
    _ moved: RenameSearchCandidate, given changed: [RenameSearchCandidate]
  ) -> Bool
}

/// A deleted or an added file that may have moved: its path in the list and the file that holds
/// its bytes.
struct RenameSearchCandidate: Sendable, Hashable {
  /// The path of the file in the list.
  let path: String

  /// The file that holds its bytes: the deleted file for a deleted one, the added file for an
  /// added one.
  let url: URL
}
