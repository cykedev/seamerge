package import Foundation
package import TextBasics

/// Encodes text for a file with one encoding and one line ending.
///
/// ``FileReplacement`` writes the bytes to the file.
package struct TextWriter: Sendable {
  /// The encoding the file is written in.
  package let encoding: TextEncoding

  /// Whether the file starts with the byte order mark of ``encoding``.
  package let writesByteOrderMark: Bool

  /// The line ending every line break is written as.
  package let lineEnding: LineEnding

  /// Creates a writer for the given form of a file.
  ///
  /// - Precondition: `writesByteOrderMark` is only `true` for an encoding that
  ///   ``TextEncoding/supportsByteOrderMark``.
  package init(encoding: TextEncoding, writesByteOrderMark: Bool, lineEnding: LineEnding) {
    precondition(
      !writesByteOrderMark || encoding.supportsByteOrderMark,
      "\(encoding) has no byte order mark")
    self.encoding = encoding
    self.writesByteOrderMark = writesByteOrderMark
    self.lineEnding = lineEnding
  }

  /// The bytes of a file holding `text`.
  ///
  /// Every line feed, carriage return and pair of both becomes ``lineEnding``. Line breaks are
  /// neither added nor removed, so a text without a final line break is written without one.
  ///
  /// - Throws: ``TextIOError/unrepresentableText(_:)`` if ``encoding`` cannot represent every
  ///   character of `text`.
  package func encode(_ text: String) throws(TextIOError) -> Data {
    try encoding.encode(
      utf8: unifyingLineEndings(of: text), withByteOrderMark: writesByteOrderMark)
  }

  private func unifyingLineEndings(of text: String) -> [UInt8] {
    var text = text
    return text.withUTF8 { source in
      let replacement = lineEnding.utf8
      var unified: [UInt8] = []
      unified.reserveCapacity(source.count)
      var index = 0
      while index < source.count {
        let byte = source[index]
        if byte == ASCII.lineFeed || byte == ASCII.carriageReturn {
          unified.append(contentsOf: replacement)
          let isPair =
            byte == ASCII.carriageReturn && index + 1 < source.count
            && source[index + 1] == ASCII.lineFeed
          index += isPair ? 2 : 1
        } else {
          unified.append(byte)
          index += 1
        }
      }
      return unified
    }
  }
}
