import Foundation
import TextBasics

/// The labels Git writes after the conflict markers of a merged file.
public struct ConflictMarkerLabels: Sendable, Hashable {
  /// The label after `<<<<<<<`, which names the local side.
  public var local: String?

  /// The label after `|||||||`, which names the base; only there in the `diff3` and `zdiff3`
  /// conflict styles.
  public var base: String?

  /// The label after `>>>>>>>`, which names the remote side.
  public var remote: String?

  /// Creates labels; a missing label is `nil`.
  public init(local: String?, base: String?, remote: String?) {
    self.local = local
    self.base = base
    self.remote = remote
  }
}

/// Reads the conflict markers Git writes into a file it could not merge.
public enum ConflictMarkers {
  /// The labels of the first complete conflict in `text`, or `nil` if there is none.
  ///
  /// A conflict is complete when a marker `<<<<<<<` is followed by a marker `=======` and then by
  /// a marker `>>>>>>>`, optionally with a marker `|||||||` before the `=======`. Markers are
  /// recognized as `ConflictMarkup` in TextBasics says, which reads the sides of such a file: a
  /// marker may be longer than seven characters if every marker of the conflict is, a space may
  /// follow `=======`, as Git accepts it, and only LF, CRLF and a CR alone end a line. A second
  /// `<<<<<<<` starts the conflict anew, and other markers out of place are text. An empty label
  /// is `nil`.
  public static func labels(in text: String) -> ConflictMarkerLabels? {
    ConflictMarkup.firstConflictLabels(in: text).map {
      ConflictMarkerLabels(local: $0.local, base: $0.base, remote: $0.remote)
    }
  }

  /// The labels of the first complete conflict in the file at `url`.
  ///
  /// The file is read in the encoding of its byte order mark, and as UTF-8 without one. Bytes
  /// that are not valid there only garble the labels they are in.
  ///
  /// - Throws: The error of the file system if the file cannot be read.
  static func labels(inContentsOf url: URL) throws -> ConflictMarkerLabels? {
    labels(in: decode(try Data(contentsOf: url, options: .mappedIfSafe)))
  }

  private static func decode(_ bytes: Data) -> String {
    let byteOrderMarks: [([UInt8], String.Encoding)] = [
      ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
      ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
      ([0xFF, 0xFE], .utf16LittleEndian),
      ([0xFE, 0xFF], .utf16BigEndian),
      ([0xEF, 0xBB, 0xBF], .utf8),
    ]
    for (mark, encoding) in byteOrderMarks where bytes.starts(with: mark) {
      if let text = String(data: bytes.dropFirst(mark.count), encoding: encoding) {
        return text
      }
    }
    return String(decoding: bytes, as: UTF8.self)
  }
}
