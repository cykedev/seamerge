public import Foundation
public import TextBasics
import TextIO

/// A file that a session compares: its name, its bytes and its text.
///
/// The encoding is recognized when the file is read. The text keeps the line endings of the
/// file; how it is split into lines depends on the comparison mode and is decided by the session.
public struct SourceFile: Sendable {
  /// The name shown for the file.
  public let label: String

  /// Where the file was read from, if it was read from disk.
  public let url: URL?

  /// The bytes of the file, exactly as read.
  public let bytes: Data

  /// The decoded text, or `nil` if the file is binary.
  let decodedText: DecodedText?

  /// The text as UTF-8 with the first byte at index 0, as the engine and the line index expect
  /// it, or `nil` if the file is binary.
  let utf8: Data?

  /// The side of a file of a patch that the file holds, whose lines keep the numbers the hunks
  /// give them and whose placeholder lines stand for the lines the patch passes over; `nil` for
  /// a file whose lines are numbered by their place.
  public private(set) var patchSide: PatchFile.Side?

  /// Reads the file at `url` and recognizes its encoding.
  ///
  /// The file is memory-mapped where that is safe. Reading and decoding take time in proportion
  /// to the size of the file, so large files are best read off the main thread.
  ///
  /// - Throws: The error of the file system if the file cannot be read.
  public init(contentsOf url: URL, label: String) throws {
    try self.init(bytes: Data(contentsOf: url, options: .mappedIfSafe), label: label, url: url)
  }

  /// Creates a file from its bytes and recognizes their encoding.
  public init(bytes: Data, label: String, url: URL? = nil) {
    self.init(LoadedFile(bytes: bytes), label: label, url: url)
  }

  /// Creates a file from bytes that are text in `encoding`, as written for it, without
  /// recognizing the encoding anew.
  ///
  /// - Precondition: `bytes` are valid in `encoding`.
  init(bytes: Data, label: String, url: URL?, encoding: FileEncoding) {
    let loaded: LoadedFile
    do {
      loaded = try LoadedFile(bytes: bytes, encoding: encoding.textEncoding)
    } catch {
      // Every caller passes bytes it wrote in the encoding itself, which no type records.
      preconditionFailure("Bytes written in \(encoding) are valid in it: \(error)")
    }
    self.init(loaded, label: label, url: url)
  }

  private init(_ loaded: LoadedFile, label: String, url: URL?) {
    self.label = label
    self.url = url
    bytes = loaded.bytes
    switch loaded.content {
    case .text(let text):
      decodedText = text
      utf8 = text.utf8.startIndex == 0 ? text.utf8 : Data(text.utf8)
    case .binary:
      decodedText = nil
      utf8 = nil
    }
  }

  /// The file as one that holds `side`, the side of a file of a patch whose text it was read
  /// from.
  public func holding(_ side: PatchFile.Side) -> SourceFile {
    var file = self
    file.patchSide = side
    return file
  }

  /// The file as text in UTF-8 that holds NUL bytes, which otherwise make it binary; the file as
  /// it is if it is text already, or no text in UTF-8 either.
  public var readingNULBytesAsText: SourceFile {
    guard isBinary else { return self }
    let loaded: LoadedFile
    do {
      loaded = try LoadedFile(bytes: bytes, encoding: .utf8)
    } catch {
      return self
    }
    return SourceFile(loaded, label: label, url: url)
  }

  /// Whether the file is binary and has no text to compare.
  public var isBinary: Bool { decodedText == nil }

  /// The text of the file with its line endings, or `nil` if the file is binary.
  public var text: String? { decodedText?.text }

  /// The encoding the file was read in, or `nil` if the file is binary.
  public var encoding: FileEncoding? {
    decodedText.map { FileEncoding($0.encoding) }
  }

  /// Whether the file starts with the byte order mark of its encoding; `false` for a binary
  /// file.
  public var hasByteOrderMark: Bool { decodedText?.hasByteOrderMark ?? false }

  /// The line ending that ends most lines of the text, or `nil` if the file is binary or has
  /// no line break.
  ///
  /// A tie goes to LF, then to CRLF, before CR.
  public var predominantLineEnding: LineEnding? {
    lineEndingStyle?.predominantLineEnding
  }

  /// How the lines of the text end, or `nil` if the file is binary or has no line break.
  public var lineEndingStyle: LineEndingStyle? { decodedText?.lineEndingStyle }

  /// The text of the file, or `nil` if the file is binary.
  var textContent: TextContent? {
    guard let decodedText, let utf8 else { return nil }
    return TextContent(
      utf8: utf8, encoding: FileEncoding(decodedText.encoding),
      lineEndingStyle: decodedText.lineEndingStyle)
  }
}

extension SourceFile {
  /// The text of a file that is not binary: what a session compares, shows and writes back.
  struct TextContent: Sendable {
    /// The text as UTF-8 with the first byte at index 0, with the line endings of the file.
    let utf8: Data

    /// The encoding the file was read in.
    let encoding: FileEncoding

    /// How the lines end, or `nil` if the text has no line break.
    let lineEndingStyle: LineEndingStyle?

    /// The UTF-8 text as a comparison in `mode` sees it.
    ///
    /// The exact mode ends lines only at LF, so a file whose lines all end in CR would be a
    /// single line; its CRs become LFs for the comparison. Both are one byte long, so every
    /// offset stays the same, and the file itself keeps its line endings. A lone CR in a file
    /// with other line endings stays as it is.
    func compared(in mode: ComparisonMode) -> Data {
      guard mode == .exact, lineEndingStyle == .uniform(.cr) else { return utf8 }
      return Data(utf8.map { $0 == UInt8(ascii: "\r") ? UInt8(ascii: "\n") : $0 })
    }
  }
}
