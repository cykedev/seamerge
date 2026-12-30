import Foundation
import PaneKit

/// How a row of the bytes of one side is told in words, for VoiceOver.
struct HexRowText {
  /// What a change does to the bytes of a side.
  enum Kind {
    case added, removed, changed
  }

  /// A run of cells next to each other of which the same can be said.
  private enum Part {
    /// Bytes that are the same in the other file.
    case unchanged([UInt8])

    /// Bytes that are not.
    case changed([UInt8])

    /// So many cells without a byte, beside bytes of the other file.
    case missing(Int)
  }

  /// The offset of the first byte, or `nil` for a row without bytes.
  private let offset: Int?

  /// What the change of the row does to its bytes.
  private let kind: Kind

  private var parts: [Part] = []

  /// The words for `row`, whose change is of `kind`; with `isBesideAMissingFile`, every byte of a
  /// change changed, though none stands out.
  init(_ row: HexRow, kind: Kind, isBesideAMissingFile: Bool) {
    offset = row.offset
    self.kind = kind
    for cell in row.cells {
      switch (cell, parts.last) {
      case (.missing, .missing(let count)):
        parts[parts.count - 1] = .missing(count + 1)
      case (.missing, _):
        parts.append(.missing(1))
      case (.byte(let byte, let isHighlighted), let last):
        let isChanged = isHighlighted || isBesideAMissingFile && row.change != nil
        switch last {
        case .changed(let bytes) where isChanged:
          parts[parts.count - 1] = .changed(bytes + [byte])
        case .unchanged(let bytes) where !isChanged:
          parts[parts.count - 1] = .unchanged(bytes + [byte])
        default:
          parts.append(isChanged ? .changed([byte]) : .unchanged([byte]))
        }
      }
    }
  }

  /// The place, and part by part what changed with the bytes, such as “Offset A B 0, 2 bytes added:
  /// 5 F, 0 0; unchanged: 5 E, 0 1”.
  var description: String {
    guard !parts.isEmpty else {
      return String(
        localized: "No bytes", bundle: .module,
        comment: "VoiceOver: the bytes of a file that is missing on one side.")
    }
    let parts = parts.map(text(of:)).joined(separator: "; ")
    guard let offset else { return parts }
    return String(
      localized: "Offset \(Self.spelled(offset)), \(parts)", bundle: .module,
      comment:
        "VoiceOver: a row of bytes with its offset in hexadecimal digits, and what changed in it, such as Offset A B 0, 2 bytes added: 5 F, 0 0; unchanged: 5 E, 0 1."
    )
  }

  /// The description of the row with which the change at `index` of `count` begins.
  func description(beginningChange index: Int, of count: Int) -> String {
    let number = String(
      localized: "Change \(index + 1) of \(count)", bundle: .module,
      comment: "VoiceOver: an item of the rotor of changes, such as “Change 2 of 9”.")
    return String(
      localized: "\(number). \(description)", bundle: .module,
      comment:
        "VoiceOver: the first row of a change of bytes, such as Change 3 of 4. Offset A B 0, 2 bytes added: 5 F, 0 0."
    )
  }

  private func text(of part: Part) -> String {
    switch part {
    case .missing(let count):
      String(
        localized: "\(count) bytes missing", bundle: .module,
        comment: "VoiceOver: a gap in a row of bytes, where only the other file has some.")
    case .unchanged(let bytes):
      Self.text(
        of: bytes,
        in: String(
          localized: "unchanged", bundle: .module,
          comment: "VoiceOver: bytes in a row that are the same in both files."))
    case .changed(let bytes):
      Self.text(
        of: bytes,
        in: HexChangeText.kind(
          removing: kind == .added ? 0 : bytes.count, adding: kind == .removed ? 0 : bytes.count))
    }
  }

  /// `bytes` after what is said of them, their `state`.
  private static func text(of bytes: [UInt8], in state: String) -> String {
    String(
      localized: "\(state): \(spelled(bytes))", bundle: .module,
      comment: "VoiceOver: what is said of bytes in a row, and these, such as unchanged: 5 E, 0 1.")
  }

  /// `offset` in hexadecimal digits, one by one, since VoiceOver would read some of them as words
  /// or numbers.
  static func spelled(_ offset: Int) -> String {
    spelled(digits: String(offset, radix: 16, uppercase: true))
  }

  /// `bytes` as two hexadecimal digits each, one by one.
  static func spelled(_ bytes: [UInt8]) -> String {
    bytes.map { byte in
      let digits = String(byte, radix: 16, uppercase: true)
      return spelled(digits: digits.count < 2 ? "0" + digits : digits)
    }.joined(separator: ", ")
  }

  private static func spelled(digits: String) -> String {
    digits.map(String.init).joined(separator: " ")
  }
}
