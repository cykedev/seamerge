import Foundation
import TextBasics
import TextIO

/// A file of a session split into lines as the comparison split it.
///
/// The split depends on the comparison mode, so it belongs to the session, not to the file.
struct ComparedFile: Sendable {
  /// The file.
  let file: SourceFile

  /// The text of the file, which a session holds for every file it compares.
  let fileText: SourceFile.TextContent

  /// The text of the file as UTF-8 and its lines, as shown.
  ///
  /// It differs from the file's text only where ``SourceFile/TextContent/compared(in:)``
  /// converts line endings, which keeps every offset.
  let text: LineText

  /// The text the engine compared: ``text`` without what the ignore rules match, line for line,
  /// or ``text`` itself in a comparison without rules.
  let compared: LineText

  /// The text that the ignore rules match.
  let ruleMatches: RuleMatches

  /// The UTF-16 positions of the lines.
  let lineIndex: LineIndex

  /// Splits `compared`, the compared text of `file` with the text `text`, at `lineStarts`, for a
  /// comparison without ignore rules.
  ///
  /// - Precondition: `lineStarts` meets the preconditions of `LineIndex`, which the engine's
  ///   split of valid UTF-8 always does: it splits only after CR or LF, and neither byte occurs
  ///   within a multi-byte scalar.
  init(
    file: SourceFile, text: SourceFile.TextContent, compared: Data, lineStarts: LineStarts
  ) {
    self.file = file
    fileText = text
    self.text = LineText(utf8: compared, lineStarts: lineStarts)
    self.compared = self.text
    ruleMatches = .none
    lineIndex = LineIndex(utf8: compared, byteLineStarts: lineStarts)
  }

  /// The file `file` with the text `text` as the engine compared it, masked by `mask`.
  init(file: SourceFile, text: SourceFile.TextContent, mask: IgnoreMask) {
    self.file = file
    fileText = text
    self.text = mask.text
    compared = mask.masked
    ruleMatches = mask.matches
    lineIndex = mask.lineIndex
  }

  /// The text of the file as UTF-8, starting at index 0.
  var utf8: Data { text.utf8 }

  /// The byte offset where each line starts, followed by the byte count.
  var lineStarts: LineStarts { text.lineStarts }

  /// The number of lines.
  var lineCount: Int { lineStarts.lineCount }

  /// The bytes of `lines`, including the line ending of the last one.
  func byteRange(ofLines lines: Range<Int>) -> Range<Int> {
    text.byteRange(ofLines: lines)
  }

  /// The text of `lines` as the file has it, including the line ending of the last one.
  ///
  /// It differs from the compared text only in a file whose lines all end in CR, which the
  /// comparison sees with LF.
  func originalText(ofLines lines: Range<Int>) -> String {
    String(decoding: fileText.utf8[byteRange(ofLines: lines)], as: UTF8.self)
  }

  /// The bytes of a line without its line ending.
  func contentByteRange(ofLine line: Int) -> Range<Int> {
    text.contentByteRange(ofLine: line)
  }

  /// The bytes of a line without its line ending, as ``contentByteRange(ofLine:)`` gives them,
  /// and the number of UTF-16 code units they take.
  func content(ofLine line: Int) -> (bytes: Range<Int>, utf16Length: Int) {
    let bytes = contentByteRange(ofLine: line)
    // Line endings are ASCII, so their length is the same in bytes and in UTF-16.
    let lineEndingLength = lineStarts[line + 1] - bytes.upperBound
    return (bytes, lineIndex.utf16Range(ofLine: line).count - lineEndingLength)
  }

  /// The line that contains the byte at `offset`.
  ///
  /// - Precondition: `offset` lies within `0..<utf8.count`.
  func line(containingByte offset: Int) -> Int {
    precondition((0..<utf8.count).contains(offset), "Byte \(offset) is outside the text")
    return lineStarts.line(containing: offset)
  }

  /// Whether a line starts at byte `offset`, counting the end of the text as the start of the
  /// line after the last one.
  ///
  /// - Precondition: `offset` lies within `0...utf8.count`.
  func startsLine(at offset: Int) -> Bool {
    offset == utf8.count || lineStarts[line(containingByte: offset)] == offset
  }

  /// Whether the content of a line ends at byte `offset`: a line ending follows, or the text
  /// ends there without one.
  ///
  /// - Precondition: `offset` lies within `0...utf8.count`.
  func endsLineContent(at offset: Int) -> Bool {
    guard offset < utf8.count else {
      return utf8.last.map { !ASCII.isLineEnding($0) } ?? true
    }
    return ASCII.isLineEnding(utf8[offset])
  }
}
