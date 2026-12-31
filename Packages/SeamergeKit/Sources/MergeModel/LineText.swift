import Foundation
import TextBasics

/// A UTF-8 text and the byte offsets where its lines start.
struct LineText: Sendable, Hashable {
  /// The text, starting at index 0.
  private(set) var utf8: Data

  /// The byte offset where each line starts, followed by the byte count.
  private(set) var lineStarts: LineStarts

  /// A text split at `lineStarts`.
  init(utf8: Data, lineStarts: LineStarts) {
    self.utf8 = utf8
    self.lineStarts = lineStarts
  }

  /// Splits `utf8` into lines as the engine does in `mode`.
  ///
  /// A line ends after each LF, and in every mode other than ``ComparisonMode/exact`` also after
  /// each CR that no LF follows. An empty text has no line.
  init(splitting utf8: Data, in mode: ComparisonMode) {
    self.init(splitting: utf8, by: .lineEndings(breaksAtLoneCR: mode != .exact))
  }

  /// Splits `utf8` into lines that end where `rule` says.
  ///
  /// The text after the last line ending is no line where it is empty, unless
  /// `withLineAfterLastEnding` asks for that line, or for the one of an empty text.
  init(splitting utf8: Data, by rule: LineBreakRule, withLineAfterLastEnding: Bool = false) {
    var lineStarts = [0]
    utf8.withUnsafeBytes { bytes in
      for lineBreak in rule.lineBreaks(in: bytes) where lineBreak.range.upperBound < bytes.count {
        lineStarts.append(lineBreak.range.upperBound)
      }
    }
    if !utf8.isEmpty { lineStarts.append(utf8.count) }
    if withLineAfterLastEnding, utf8.isEmpty || rule.lineBreak(atEndOf: utf8) != nil {
      lineStarts.append(utf8.count)
    }
    self.init(utf8: utf8, lineStarts: LineStarts(lineStarts))
  }

  /// A text of `lines`, each with its line ending.
  init(lines: some Sequence<Data>) {
    var utf8 = Data()
    var lineStarts = [0]
    for line in lines {
      utf8.append(line)
      lineStarts.append(utf8.count)
    }
    self.init(utf8: utf8, lineStarts: LineStarts(lineStarts))
  }

  /// The number of lines.
  var lineCount: Int { lineStarts.lineCount }

  /// The bytes of `lines`, including the line ending of the last one.
  func byteRange(ofLines lines: Range<Int>) -> Range<Int> {
    lineStarts[lines.lowerBound]..<lineStarts[lines.upperBound]
  }

  /// The text of `lines`, including the line ending of the last one.
  func bytes(ofLines lines: Range<Int>) -> Data {
    utf8.subdata(in: byteRange(ofLines: lines))
  }

  /// The lines `lines` as a text of their own.
  subscript(lines: Range<Int>) -> LineText {
    let start = lineStarts[lines.lowerBound]
    return LineText(
      utf8: bytes(ofLines: lines),
      lineStarts: LineStarts((lines.lowerBound...lines.upperBound).map { lineStarts[$0] - start }))
  }

  /// Replaces the lines `lines`, or for an empty range inserts before the line at its bound,
  /// moving the lines after them.
  mutating func replaceLines(_ lines: Range<Int>, with replacement: LineText) {
    let bytes = byteRange(ofLines: lines)
    let distance = replacement.utf8.count - bytes.count
    var rewritten = lines
    var starts = (0..<replacement.lineCount).map { bytes.lowerBound + replacement.lineStarts[$0] }
    utf8.replaceSubrange(bytes, with: replacement.utf8)
    // The table rewrites one line at least into one line at least, so a line next to the
    // replaced ones, which keeps its place among them, joins them.
    if lines.upperBound < lineCount {
      rewritten = lines.lowerBound..<lines.upperBound + 1
      starts.append(bytes.lowerBound + replacement.utf8.count)
    } else if lines.lowerBound > 0 {
      rewritten = lines.lowerBound - 1..<lines.upperBound
      starts.insert(lineStarts[lines.lowerBound - 1], at: 0)
    } else {
      lineStarts = replacement.lineStarts
      return
    }
    lineStarts.replaceLines(
      rewritten, withLinesStartingAt: Array(starts.dropFirst()), movingLaterLinesBy: distance)
  }

  /// The bytes of a line without its line ending.
  func contentByteRange(ofLine line: Int) -> Range<Int> {
    let start = lineStarts[line]
    let end = lineStarts[line + 1]
    return start..<(end - lineEndingLength(before: end, notBefore: start))
  }

  /// The length of the line ending CRLF, LF or CR that ends just before `end`, looking no
  /// further back than `start`.
  ///
  /// Line endings are ASCII, so their length is the same in bytes and in UTF-16.
  func lineEndingLength(before end: Int, notBefore start: Int) -> Int {
    let rule = LineBreakRule.lineEndings(breaksAtLoneCR: true)
    return rule.lineBreak(endingAt: end, notBefore: start, in: utf8)?.range.count ?? 0
  }
}
