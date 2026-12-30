package import Foundation

/// A file as read from disk: its bytes and, unless it is binary, its decoded text.
package struct LoadedFile: Sendable {
  /// What a file holds.
  package enum Content: Sendable {
    /// Text in a recognized encoding.
    case text(DecodedText)

    /// Bytes that are not compared as text.
    case binary
  }

  /// The bytes of the file, exactly as they are on disk.
  package let bytes: Data

  /// The decoded text, or the verdict that the file is binary.
  package let content: Content

  /// Whether the file is binary and has no text.
  package var isBinary: Bool {
    if case .binary = content { true } else { false }
  }

  /// Reads the file at `url` and recognizes its content.
  ///
  /// The file is memory-mapped where that is safe. See ``init(bytes:)`` for how its content is
  /// recognized.
  ///
  /// - Throws: The error of the file system if the file cannot be read.
  package init(contentsOf url: URL) throws {
    try self.init(bytes: Data(contentsOf: url, options: .mappedIfSafe))
  }

  /// Recognizes the content of `bytes`.
  ///
  /// The first of these that applies decides:
  /// 1. A byte order mark of UTF-8, UTF-16 or UTF-32 that the rest of the bytes are valid in.
  /// 2. A NUL byte in the first 8 KiB makes the bytes binary.
  /// 3. Valid UTF-8.
  /// 4. Windows-1252, ISO 8859-1 or Mac OS Roman, as Foundation's detection suggests. ISO 8859-1
  ///    accepts every byte, so this step always succeeds.
  package init(bytes: Data) {
    self.bytes = bytes
    content = EncodingDetector.content(of: bytes)
  }

  /// How many NUL bytes `bytes` hold that are text but for them: none for any text, and for bytes
  /// that a NUL byte makes binary, their number if they are valid UTF-8; `nil` for anything else.
  package static func nulByteCount(inTextOf bytes: Data) -> Int? {
    guard LoadedFile(bytes: bytes).isBinary else { return 0 }
    return bytes.withUnsafeBytes { buffer in
      do {
        _ = try UTF8Span(validating: buffer.bindMemory(to: UInt8.self).span)
      } catch {
        return nil
      }
      return buffer.count { $0 == 0 }
    }
  }

  /// Decodes `bytes` in `encoding`.
  ///
  /// The bytes are never binary; a byte order mark of `encoding` is recognized and dropped.
  ///
  /// - Throws: ``TextIOError/invalidBytes(_:)`` if the bytes are not valid in `encoding`.
  package init(bytes: Data, encoding: TextEncoding) throws(TextIOError) {
    guard let text = DecodedText(bytes: bytes, encoding: encoding) else {
      throw .invalidBytes(encoding)
    }
    self.bytes = bytes
    content = .text(text)
  }
}
