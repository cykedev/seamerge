import Foundation
import TextBasics
import TextIO

/// The text of one side of a comparison while the user changes it, line by line, and the form its
/// file is written in.
///
/// The lines are at any moment those that a comparison would split the text into, after an edit as
/// well as after one is taken back; in the exact mode, a CR ends a line only while the text has no
/// LF. The last line of the text alone may have no line ending. After a line break typed at the end
/// of such a text it is empty: a line that holds no byte, which only a draft has, and only while
/// the insertion point stands in it.
struct DraftText: Sendable {
  /// The form a file is written in, which no edit changes.
  struct Form: Sendable, Hashable {
    /// The encoding of the file.
    var encoding: FileEncoding

    /// Whether the file starts with the byte order mark of ``encoding``.
    var hasByteOrderMark: Bool
  }

  /// The text with the line endings of the file.
  private(set) var lines: LineText

  /// The form the file is written in.
  var form: Form

  /// The file as the comparison had it.
  private var comparedFile: SourceFile

  /// The comparison mode.
  let mode: ComparisonMode

  /// How often each line ending occurs in the text.
  private(set) var lineEndings: LineEndingCounts

  /// The line ending of a new line in a text without a line break: the one the file had most often,
  /// or else the other file.
  let defaultLineEnding: LineEnding

  /// The text of `file`, compared in `mode` with `other`.
  init(_ file: ComparedFile, comparedWith other: ComparedFile, mode: ComparisonMode) {
    lines = LineText(utf8: file.fileText.utf8, lineStarts: file.lineStarts)
    form = Form(encoding: file.fileText.encoding, hasByteOrderMark: file.file.hasByteOrderMark)
    comparedFile = file.file
    self.mode = mode
    let style = file.fileText.lineEndingStyle
    defaultLineEnding =
      style?.predominantLineEnding ?? other.file.predominantLineEnding ?? .lf
    lineEndings = LineEndingCounts()
    switch style {
    case .mixed(let counts):
      lineEndings = counts
    case .uniform(let lineEnding):
      // The lines are split at the only line ending the text has.
      let isEnded = lines.lineEndingLength(before: lines.utf8.count, notBefore: 0) > 0
      let count = isEnded ? lineCount : lineCount - 1
      switch lineEnding {
      case .lf: lineEndings.lf = count
      case .crlf: lineEndings.crlf = count
      case .cr: lineEndings.cr = count
      }
    case nil:
      break
    }
  }

  /// Whether the comparison reads the CRs that end the lines as if they were LF, as the exact mode
  /// does in a file without any LF.
  private var readsCarriageReturnAsLineFeed: Bool {
    mode == .exact && LineEndingStyle(lineEndings) == .uniform(.cr)
  }

  /// Where a line of the text ends.
  var lineBreaks: LineBreakRule {
    .splitting(lineEndings, in: mode)
  }

  /// The number of lines.
  var lineCount: Int { lines.lineCount }

  /// Whether the last line has no line ending.
  var endsWithinLine: Bool { lineCount > 0 && ending(ofLine: lineCount - 1) == nil }

  /// The removal of the last line if it holds no byte, not even a line ending.
  var removalOfLineWithoutBytes: LineReplacement? {
    guard lineCount > 0, bytes(ofLine: lineCount - 1).isEmpty else { return nil }
    let last = lineCount - 1
    return LineReplacement(
      oldStart: last, old: lines[last..<lineCount], newStart: last,
      new: LineText(lines: [Data]()))
  }

  /// Replaces lines as ``LineText/replaceLines(_:with:)`` does, whose line endings
  /// ``countLineEndings(of:)`` counted.
  mutating func replaceLines(_ replaced: Range<Int>, with replacement: LineText) {
    lines.replaceLines(replaced, with: replacement)
  }

  /// Counts the line endings that `replacements` take and bring, all before the first of them is
  /// carried out, so that the lines are never read as those of a text in between.
  mutating func countLineEndings(of replacements: [LineReplacement]) {
    for replacement in replacements {
      lineEndings.replace(replacement.old.utf8, by: replacement.new.utf8)
    }
  }

  /// Takes over `file`, which a comparison of the text read anew.
  mutating func adopt(_ file: ComparedFile) {
    precondition(
      lines.lineStarts == file.lineStarts, "A comparison splits the text as the draft does")
    comparedFile = file.file
  }

  /// The lines `lines` as the comparison sees them.
  ///
  /// Both a CR and an LF are one byte long, so the lines stay where they are.
  func comparedLines(_ lines: Range<Int>) -> LineText {
    let own = self.lines[lines]
    guard readsCarriageReturnAsLineFeed else { return own }
    let utf8 = Data(own.utf8.map { $0 == ASCII.carriageReturn ? ASCII.lineFeed : $0 })
    return LineText(utf8: utf8, lineStarts: own.lineStarts)
  }

  /// The bytes of a line without its line ending.
  func content(ofLine line: Int) -> Data {
    lines.utf8.subdata(in: lines.contentByteRange(ofLine: line))
  }

  /// The length of a line without its line ending, in UTF-16 code units.
  func length(ofLine line: Int) -> Int {
    String(decoding: content(ofLine: line), as: UTF8.self).utf16.count
  }

  /// `column`, a UTF-16 offset in a line, or behind the character there if it lies within one that
  /// the user sees as one, such as a letter and its accent; the end of the line if it lies beyond.
  func columnBehindCharacter(at column: Int, inLine line: Int) -> Int {
    let content = String(decoding: content(ofLine: line), as: UTF8.self)
    let utf16 = content.utf16
    guard
      var index = utf16.index(utf16.startIndex, offsetBy: column, limitedBy: utf16.endIndex)
    else { return utf16.count }
    if String.Index(index, within: content) == nil {
      index = content.index(after: index)
    }
    return utf16.distance(from: utf16.startIndex, to: index)
  }

  /// The bytes of a line with its line ending.
  func bytes(ofLine line: Int) -> Data {
    lines.bytes(ofLines: line..<line + 1)
  }

  /// The bytes of the line ending of a line, or `nil` if the text ends within the line.
  func ending(ofLine line: Int) -> Data? {
    let bytes = lines.byteRange(ofLines: line..<line + 1)
    return lineBreaks.lineBreak(
      endingAt: bytes.upperBound, notBefore: bytes.lowerBound, in: lines.utf8
    ).map { lines.utf8.subdata(in: $0.range) }
  }

  /// The file with the text as it is now.
  ///
  /// Every line that no edit touched keeps its bytes. If the encoding of the file cannot hold the
  /// text, the file holds it in UTF-8 without a byte order mark.
  func file() -> SourceFile {
    let compared = comparedFile
    guard
      compared.utf8 != lines.utf8 || compared.encoding != form.encoding
        || compared.hasByteOrderMark != form.hasByteOrderMark
    else { return compared }
    do {
      let bytes = try form.encoding.textEncoding.encode(
        utf8: Array(lines.utf8), withByteOrderMark: form.hasByteOrderMark)
      let file = SourceFile(
        bytes: bytes, label: compared.label, url: compared.url, encoding: form.encoding)
      // An encoding of single bytes may hold a letter and its accent as one character, which
      // would read as another text.
      if file.utf8 == lines.utf8 { return file }
    } catch {
      // UTF-8 holds what the encoding cannot, and its name tells the caller.
    }
    return SourceFile(
      bytes: lines.utf8, label: compared.label, url: compared.url, encoding: .utf8)
  }
}

extension LineBreakRule {
  /// Where a comparison in `mode` ends the lines of a text with `lineEndings`: in the exact mode at
  /// a CR only if the text has no LF, and in every other mode at any CR.
  static func splitting(_ lineEndings: LineEndingCounts, in mode: ComparisonMode) -> LineBreakRule {
    .lineEndings(
      breaksAtLoneCR: mode != .exact || LineEndingStyle(lineEndings) == .uniform(.cr))
  }
}

extension LineEndingCounts {
  /// Counts the line endings of `new` in place of those of `old`.
  mutating func replace(_ old: Data, by new: Data) {
    let removed = old.withUnsafeBytes { LineEndingCounts(utf8: $0) }
    let added = new.withUnsafeBytes { LineEndingCounts(utf8: $0) }
    lf += added.lf - removed.lf
    crlf += added.crlf - removed.crlf
    cr += added.cr - removed.cr
  }
}
