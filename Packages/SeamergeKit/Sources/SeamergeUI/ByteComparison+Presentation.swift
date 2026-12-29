import ByteCompare
import Foundation
import MergeModel

/// How two files that are not text differ, in words.
extension ByteComparison {
  /// How many changes there are and where the first one begins, or that they cover almost
  /// everything, which tells more than their number; for files that differ.
  var changesText: String {
    let changes =
      changesCoverAlmostEverything
      ? String(
        localized: "The changes cover almost the whole file.", bundle: .module,
        comment: "Comparison window: hardly a byte of two files that are not text is unchanged.")
      : countText
    guard alignment == .offset else { return changes }
    return changes + " "
      + String(
        localized: "Too large to align. Compared by offset.", bundle: .module,
        comment:
          "Comparison window: bytes inserted into a very large file are not looked for, so that all bytes after them differ."
      )
  }

  /// Why the changes may cover almost everything although little was edited, or `nil` if they do
  /// not or if the files were compared by offset, which is reason enough.
  var explanation: String? {
    guard changesCoverAlmostEverything, alignment == .insertedBytes else { return nil }
    return String(
      localized: "In a compressed or encrypted file, even a small edit can do this.",
      bundle: .module,
      comment:
        "Comparison window, below The changes cover almost the whole file: why that need not mean much."
    )
  }

  /// How many changes there are, and the offset of the first one.
  private var countText: String {
    let offset = Self.offsetText(changes.first?.old.lowerBound ?? 0)
    return joinsNearbyChanges
      ? String(
        localized: "Over \(Limits.standard.changeCount) changes, the first at offset \(offset).",
        bundle: .module,
        comment:
          "Comparison window: how many changes two files that are not text have, too many to count, and where they begin, such as Over 1,000,000 changes, the first at offset 0x1A40."
      )
      : String(
        localized: "\(changes.count) changes, the first at offset \(offset).", bundle: .module,
        comment:
          "Comparison window: how many changes two files that are not text have, and where they begin, such as 6 changes, the first at offset 0x1A40."
      )
  }

  /// How large the files are; to the byte if they would seem to be equally large otherwise.
  var sizesText: String {
    let (old, new) = (Self.sizeText(oldCount), Self.sizeText(newCount))
    if oldCount == newCount {
      return String(
        localized: "Both files are \(old).", bundle: .module,
        comment: "Comparison window: the size of two files of the same length, such as 2.6 MB.")
    }
    let isExact = old == new
    let (a, b) = (Role.a.letter, Role.b.letter)
    return String(
      localized:
        "\(a) is \(isExact ? Self.exactSizeText(oldCount) : old), \(b) is \(isExact ? Self.exactSizeText(newCount) : new).",
      bundle: .module,
      comment:
        "Comparison window: the sizes of two files, by the letters of their sides, such as A is 2.6 MB, B is 2.7 MB."
    )
  }

  /// `byteCount` as the size of a file, such as “2.6 MB”.
  static func sizeText(_ byteCount: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    // Otherwise, an empty file has “Zero KB”.
    formatter.allowsNonnumericFormatting = false
    return formatter.string(fromByteCount: Int64(byteCount))
  }

  /// `byteCount` to the byte, such as “2,580,492 bytes”.
  private static func exactSizeText(_ byteCount: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = .useBytes
    return formatter.string(fromByteCount: Int64(byteCount))
  }

  /// `offset` as programs write it, such as “0x1A40”.
  private static func offsetText(_ offset: Int) -> String {
    "0x" + String(offset, radix: 16, uppercase: true)
  }
}
