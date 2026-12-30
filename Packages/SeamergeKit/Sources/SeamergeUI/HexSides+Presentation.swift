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

  /// What to say above the bytes, or `nil` if there is nothing to say.
  var note: HexNote? {
    if areTooLargeToAlign {
      return HexNote(
        text: String(
          localized: "Too large to align. Compared by offset.", bundle: .module,
          comment:
            "Line above the bytes of two files: bytes inserted into a very large file are not looked for, so that all bytes after them differ."
        ))
    }
    if case .textWithNULBytes(let counts) = contents, isMostlyText(nulByteCounts: counts) {
      return HexNote(text: Self.text(ofNULByteCounts: counts.compactMap(\.self)), offersText: true)
    }
    // Of lines, one knows how much of them changed. Someone who compares by offset knows why all
    // bytes after inserted ones differ.
    if case .lines = contents { return nil }
    guard comparison.alignment == .insertedBytes, comparison.changesCoverAlmostEverything else {
      return nil
    }
    return HexNote(
      text: String(
        localized:
          "The changes cover almost the whole file. In a compressed or encrypted file, even a small edit can do this.",
        bundle: .module,
        comment: "Line above the bytes of two files: hardly a byte is the same in both, and why."))
  }

  /// Whether files with `counts` NUL bytes read as text: a file of zeros and small numbers is valid
  /// UTF-8 as well, though no one would call it text.
  private func isMostlyText(nulByteCounts counts: [Int?]) -> Bool {
    zip(counts, [comparison.oldCount, comparison.newCount]).allSatisfy { count, byteCount in
      4 * (count ?? 0) <= byteCount
    }
  }

  /// Why files of text with `counts` NUL bytes show their bytes; a file that has none does not
  /// count.
  private static func text(ofNULByteCounts counts: [Int]) -> String {
    let counts = Set(counts.filter { $0 > 0 })
    guard let count = counts.first, counts.count == 1 else {
      return String(
        localized: "These files are UTF-8 text with NUL bytes.", bundle: .module,
        comment:
          "Line above the bytes of two files, before the button Show as Text: both are text but for bytes that are zero."
      )
    }
    return String(
      localized: "This file is UTF-8 text with \(count) NUL bytes.", bundle: .module,
      comment:
        "Line above the bytes of a file, before the button Show as Text: it is text but for so many bytes that are zero."
    )
  }
}

/// What a window says above the bytes of two files.
struct HexNote {
  /// Why the files show their bytes, or more changes than were made.
  var text: String

  /// Whether the files show as text too, which a button beside the text offers.
  var offersText = false
}
