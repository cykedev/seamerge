import Foundation
import TextBasics

/// Lines of a text and the lines that took their place.
struct LineReplacement: Sendable, Hashable {
  /// Where the replaced lines start in the text before.
  var oldStart: Int

  /// The replaced lines, none where lines were inserted.
  var old: LineText

  /// Where the new lines start in the text after.
  var newStart: Int

  /// The new lines, none where lines were removed.
  var new: LineText

  /// The replacement that makes the lines `new` of the lines `old`, without the lines that are the
  /// same at either end, or `nil` if all are.
  init?(from old: LineText, to new: LineText) {
    let shorter = min(old.lineCount, new.lineCount)
    let kept = (0..<shorter).prefix { old.isLine($0, sameAs: $0, of: new) }.count
    let keptAtEnd = (0..<shorter - kept).prefix { distance in
      old.isLine(old.lineCount - 1 - distance, sameAs: new.lineCount - 1 - distance, of: new)
    }.count
    guard max(old.lineCount, new.lineCount) > kept + keptAtEnd else { return nil }
    self.init(
      oldStart: kept, old: old[kept..<old.lineCount - keptAtEnd],
      newStart: kept, new: new[kept..<new.lineCount - keptAtEnd])
  }

  /// A replacement of `old` by `new`, which start at these lines of the text before and after.
  init(oldStart: Int, old: LineText, newStart: Int, new: LineText) {
    self.oldStart = oldStart
    self.old = old
    self.newStart = newStart
    self.new = new
  }

  /// The replaced lines in the text before.
  var oldLines: Range<Int> { oldStart..<oldStart + old.lineCount }

  /// The new lines in the text after.
  var newLines: Range<Int> { newStart..<newStart + new.lineCount }

  /// The replacement as rows of a pane that shows a line on each row.
  var rows: RowReplacement { RowReplacement(rows: oldLines, newRows: newLines) }

  /// The replacement that takes this one back.
  var inverse: LineReplacement {
    LineReplacement(oldStart: newStart, old: new, newStart: oldStart, new: old)
  }
}

extension [LineReplacement] {
  /// The line of the text after the replacements that `line` of the text before became, or `nil`
  /// if it was replaced.
  ///
  /// - Precondition: The replacements are in order, and each refers to the text before and after
  ///   all of them.
  func newLine(ofOldLine line: Int) -> Int? {
    let index = partitioningIndex { $0.oldLines.upperBound > line }
    if index < count, self[index].oldLines.contains(line) { return nil }
    guard index > 0 else { return line }
    return line + self[index - 1].newLines.upperBound - self[index - 1].oldLines.upperBound
  }
}

extension LineText {
  /// Whether `line` has the same bytes as line `otherLine` of `other`.
  fileprivate func isLine(_ line: Int, sameAs otherLine: Int, of other: LineText) -> Bool {
    let bytes = lineStarts.range(ofLine: line)
    let otherBytes = other.lineStarts.range(ofLine: otherLine)
    return bytes.count == otherBytes.count && utf8[bytes] == other.utf8[otherBytes]
  }
}
