import ByteCompare
import Foundation

/// What a window says about how the bytes of two files differ.
extension HexSides {
  /// How many changes there are, as the subtitle says it, such as “4 changes”, or that a new file
  /// is an addition and a deleted one a deletion, as for files of text; for a file that
  /// `isRenamed` without a change, that it moved.
  func subtitle(isRenamed: Bool) -> String {
    guard !comparison.joinsNearbyChanges else {
      return String(
        localized: "Over \(ByteComparison.Limits.standard.changeCount) changes", bundle: .module,
        comment:
          "Subtitle: two files that are not text have too many changes to count, such as Over 1,000,000 changes."
      )
    }
    let count = comparison.changes.count
    let kinds =
      if old == nil {
        SessionSummary.changeKinds(additions: count, edits: 0, deletions: 0)
      } else if new == nil {
        SessionSummary.changeKinds(additions: 0, edits: 0, deletions: count)
      } else {
        SessionSummary.changeKinds(additions: 0, edits: count, deletions: 0)
      }
    return kinds
      ?? (isRenamed ? SessionSummary.renamedWithoutChanges : SessionSummary.noChanges)
  }

  /// Why the files may seem to differ more than they were edited, for the line above their bytes,
  /// or `nil` if there is nothing to say, as where the user compares by offset, which tells why
  /// all bytes after inserted ones differ.
  var note: String? {
    if areTooLargeToAlign {
      return String(
        localized: "Too large to align. Compared by offset.", bundle: .module,
        comment:
          "Line above the bytes of two files: bytes inserted into a very large file are not looked for, so that all bytes after them differ."
      )
    }
    guard comparison.alignment == .insertedBytes, comparison.changesCoverAlmostEverything else {
      return nil
    }
    return String(
      localized:
        "The changes cover almost the whole file. In a compressed or encrypted file, even a small edit can do this.",
      bundle: .module,
      comment: "Line above the bytes of two files: hardly a byte is the same in both, and why.")
  }
}
