/// Bytes and their offsets as text that leaves the app.
enum HexText {
  /// `bytes` as two hexadecimal digits each, such as “5F 00 5F”.
  static func digits(of bytes: [UInt8]) -> String {
    let digits = Array("0123456789ABCDEF".utf8)
    var text: [UInt8] = []
    text.reserveCapacity(3 * bytes.count)
    for byte in bytes {
      if !text.isEmpty { text.append(UInt8(ascii: " ")) }
      text += [digits[Int(byte >> 4)], digits[Int(byte & 0xF)]]
    }
    return String(decoding: text, as: UTF8.self)
  }

  /// The text that `bytes` stand for in UTF-8, with a dot, as the pane shows it, for what is no
  /// text: bytes that are not valid, and control characters other than tabs and line endings.
  static func characters(of bytes: [UInt8]) -> String {
    var text = String.UnicodeScalarView()
    for scalar in String(decoding: bytes, as: UTF8.self).unicodeScalars {
      let isText =
        scalar != "\u{FFFD}"
        && (scalar.properties.generalCategory != .control
          || "\t\n\r".unicodeScalars.contains(scalar))
      text.append(isText ? scalar : "\u{B7}")
    }
    return String(text)
  }

  /// The offset of the first byte of `offsets`, and for several that of the last, such as “0xA84”
  /// and “0xA84-0xA8F”.
  static func offset(of offsets: Range<Int>) -> String {
    let first = number(offsets.lowerBound)
    return offsets.count > 1 ? "\(first)-\(number(offsets.upperBound - 1))" : first
  }

  /// `offset` as a hexadecimal number, such as “0xA84”.
  static func number(_ offset: Int) -> String {
    "0x" + String(offset, radix: 16, uppercase: true)
  }

  /// The offsets that `text` names, as the user types them: one, or the first and the last of a range
  /// with a dash between them; `nil` for anything else.
  ///
  /// Numbers are hexadecimal, as the pane shows the offsets, with or without `0x`. One too large for
  /// any file counts as the largest there is.
  static func offsets(in text: String) -> ClosedRange<Int>? {
    let pattern = /\s*(?:0[xX])?([0-9A-Fa-f]+)\s*(?:[-–]\s*(?:0[xX])?([0-9A-Fa-f]+)\s*)?/
    guard let match = text.wholeMatch(of: pattern) else { return nil }
    let first = Int(match.1, radix: 16) ?? .max
    let last = match.2.map { Int($0, radix: 16) ?? .max } ?? first
    return first <= last ? first...last : nil
  }
}
