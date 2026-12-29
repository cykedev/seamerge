import ByteCompare
import Foundation

/// How a change of bytes is told in words, for VoiceOver.
struct HexChangeText {
  /// The changes, with the file on the left as the old one.
  let changes: [ByteChange]

  /// The most bytes of a side that a name spells out.
  private static let spelledByteCount = 4

  /// The place and the kind of the change at `index`, such as “Change 3 of 4, offset AB0, 12 bytes
  /// added”.
  func summary(of index: Int) -> String {
    let change = changes[index]
    let offset = String(change.old.lowerBound, radix: 16, uppercase: true)
    let number = String(
      localized: "Change \(index + 1) of \(changes.count)", bundle: .module,
      comment: "VoiceOver: an item of the rotor of changes, such as “Change 2 of 9”.")
    return String(
      localized: "\(number), offset \(offset), \(Self.kind(of: change))", bundle: .module,
      comment:
        "VoiceOver: a change of the bytes of two files, its offset in hexadecimal digits, and what changed, such as Change 3 of 4, offset AB0, 12 bytes added."
    )
  }

  /// The summary of the change at `index` with its first bytes, which `oldBytes` and `newBytes`
  /// give for offsets of each file, such as “…, 12 bytes added: 5F 00 5F 05, and 8 more”; the
  /// summary alone if they cannot be read.
  func name(
    of index: Int, oldBytes: @escaping (Range<Int>) -> [UInt8]?,
    newBytes: @escaping (Range<Int>) -> [UInt8]?
  ) -> String {
    let change = changes[index]
    let sides = [(change.old, oldBytes), (change.new, newBytes)].filter { !$0.0.isEmpty }
    let texts = sides.compactMap { range, bytes in
      bytes(range.prefix(Self.spelledByteCount)).map { Self.text(of: $0, among: range.count) }
    }
    guard texts.count == sides.count, let first = texts.first, let last = texts.last else {
      return summary(of: index)
    }
    let bytes =
      texts.count == 1
      ? first
      : String(
        localized: "\(first) to \(last)", bundle: .module,
        comment: "VoiceOver: the bytes before and after a change, such as 04 07 to 05 08.")
    return String(
      localized: "\(summary(of: index)): \(bytes)", bundle: .module,
      comment:
        "VoiceOver: a change of the bytes of two files and its first bytes, such as Change 3 of 4, offset AB0, 12 bytes added: 5F 00 5F 05, and 8 more."
    )
  }

  /// What the change does to the bytes, with their number.
  private static func kind(of change: ByteChange) -> String {
    let (old, new) = (change.old.count, change.new.count)
    if old == 0 {
      return String(
        localized: "\(new) bytes added", bundle: .module,
        comment: "VoiceOver: what a change does to the bytes of a file, such as 12 bytes added.")
    }
    if new == 0 {
      return String(
        localized: "\(old) bytes removed", bundle: .module,
        comment: "VoiceOver: what a change does to the bytes of a file, such as 12 bytes removed.")
    }
    if old == new {
      return String(
        localized: "\(old) bytes changed", bundle: .module,
        comment: "VoiceOver: what a change does to the bytes of a file, such as 2 bytes changed.")
    }
    return String(
      localized: "\(old) bytes replaced by \(new.formatted())", bundle: .module,
      comment:
        "VoiceOver: what a change does to the bytes of a file, such as 12 bytes replaced by 4.")
  }

  /// `bytes`, the first of `count`, as hexadecimal digits, and how many follow.
  private static func text(of bytes: [UInt8], among count: Int) -> String {
    let digits = bytes.map { byte in
      let digits = String(byte, radix: 16, uppercase: true)
      return digits.count < 2 ? "0" + digits : digits
    }.joined(separator: " ")
    guard count > bytes.count else { return digits }
    return String(
      localized: "\(digits), and \(count - bytes.count) more", bundle: .module,
      comment: "VoiceOver: the first bytes of a change and how many follow.")
  }
}
