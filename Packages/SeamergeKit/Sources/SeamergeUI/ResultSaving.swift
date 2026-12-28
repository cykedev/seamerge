public import Foundation
import MergeModel

/// What a window knows about the file of its result: how it is written, where it goes, and what
/// was saved there last.
struct ResultSaving {
  /// How the result is written.
  var format: ResultFormat

  /// Where Save writes the result, or `nil` until the user chooses a place.
  var url: URL?

  /// The result as it was saved last, or `nil` if it was never saved; a merge that Git started
  /// counts as unsaved from the start, since its file holds conflict markers.
  var saved: SavedResult?

  /// The bytes of the file at ``url`` as the window knows them, which tell a change by another
  /// app from its own writing; only these may be written over unasked.
  ///
  /// The window knows them as it found, wrote or reloaded them last, or as they were when the
  /// user kept the window's version over them.
  var diskBytes: Data? {
    didSet { askedBytes = nil }
  }

  /// The bytes another app wrote that the window has asked about without an answer that settles
  /// them, as when they could not be reloaded; `nil` once ``diskBytes`` are known anew.
  ///
  /// The window does not ask about them again when it looks at the file, only before it saves.
  var askedBytes: Data?

  /// The saving of the result of `session`, which goes to `url` if there is one; a result
  /// without one counts as saved as it was loaded, like a new document.
  ///
  /// The window knows the file at `url` as `found`, or without one, as it is now.
  init(result: ResultState, session: Session, url: URL?, found: FoundResultFile? = nil) {
    format = ResultFormat(resultOf: session)
    self.url = url
    saved = url == nil ? SavedResult(result, session: session, format: format) : nil
    diskBytes = (found ?? url.map(FoundResultFile.init(at:)))?.bytes
  }

  /// Whether `result` of `session` differs from what was saved last.
  func isEdited(_ result: ResultState, session: Session) -> Bool {
    saved != SavedResult(result, session: session, format: format)
  }
}

/// The file that a merge saves into as it was before the window read the files of the merge.
///
/// Reading and comparing them takes a moment, in which another app may write the file. What the
/// window found before tells that change, which it would otherwise take as known and save over.
public struct FoundResultFile: Sendable {
  /// The bytes of the file, or `nil` if there was none.
  let bytes: Data?

  /// The file that holds `bytes`.
  public init(bytes: Data) {
    self.bytes = bytes
  }

  /// The file at `url` as it is now.
  init(at url: URL) {
    bytes = FileManager.default.contents(atPath: url.path(percentEncoded: false))
  }

  /// The file at `url` as it is now, read away from the main actor.
  @concurrent
  public static func read(at url: URL) async -> FoundResultFile {
    FoundResultFile(at: url)
  }
}

extension ResultFormat {
  /// The format in which writing the text of `file` gives the file again, as far as one line
  /// ending for all lines can.
  ///
  /// Text that this format writes as the same bytes, as it does with plain ASCII in most
  /// encodings, stays in its encoding, and text without a line break leaves the line ending as it
  /// is. A binary file has no format, so this one stays.
  func adopting(formatOf file: SourceFile) -> ResultFormat {
    guard let text = file.text, let encoding = file.encoding else { return self }
    let lineEnding = file.predominantLineEnding ?? lineEnding
    let read = ResultFormat(
      encoding: encoding, writesByteOrderMark: file.hasByteOrderMark, lineEnding: lineEnding)
    var own = self
    own.lineEnding = lineEnding
    do throws(MergeModelError) {
      return try own.encode(text) == read.encode(text) ? own : read
    } catch {
      // This encoding cannot hold the text.
      return read
    }
  }
}

/// What makes up a saved result: the text with the decisions of its blocks, the files it was
/// merged from, and its format.
struct SavedResult: Equatable {
  let text: String
  let segments: [Segment]
  let options: ComparisonOptions
  let sources: [Data?]
  let format: ResultFormat

  init(_ result: ResultState, session: Session, format: ResultFormat) {
    text = result.text
    segments = result.document.segments
    options = session.options
    let files = session.inputs
    sources = Role.allCases.map { files[$0]?.bytes }
    self.format = format
  }

  /// Equal results write the same bytes; texts are compared byte for byte rather than by
  /// canonical equivalence, which would take a composed and a decomposed é as the same.
  static func == (lhs: SavedResult, rhs: SavedResult) -> Bool {
    lhs.segments == rhs.segments && lhs.options == rhs.options && lhs.format == rhs.format
      && haveTheSameBytes(lhs.text, rhs.text) && lhs.sources == rhs.sources
  }

  /// Whether `lhs` and `rhs` consist of the same bytes in UTF-8.
  ///
  /// The window asks whether its result is saved after every step, and a result just saved
  /// shares its text with what was saved; comparing the stored bytes at once takes a few
  /// milliseconds for a result of 50 MB where walking them takes more than a hundred.
  private static func haveTheSameBytes(_ lhs: String, _ rhs: String) -> Bool {
    var lhs = lhs
    var rhs = rhs
    return lhs.withUTF8 { left in
      rhs.withUTF8 { right in
        guard left.count == right.count, let leftStart = left.baseAddress,
          let rightStart = right.baseAddress, leftStart != rightStart
        else { return left.count == right.count }
        return memcmp(leftStart, rightStart, left.count) == 0
      }
    }
  }
}
