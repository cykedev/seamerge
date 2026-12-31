import Foundation
import MergeModel
import TextBasics

/// The text of one side of a comparison under edits, reckoned as an array of lines and apart from
/// the draft that a test compares it with.
struct ExpectedText {
  /// The bytes of each line in UTF-8, with its line ending.
  private(set) var lines: [[UInt8]]

  private let mode: ComparisonMode
  private let encoding: FileEncoding
  private let hasByteOrderMark: Bool

  /// The line ending of a new line that has no neighbor.
  private let fallbackEnding: [UInt8]

  /// The text of `side` in `session`.
  init(_ session: Session, _ side: Side) {
    let files = session.inputs
    let file = files[side]
    mode = session.options.mode
    encoding = file.encoding ?? .utf8
    hasByteOrderMark = file.hasByteOrderMark
    let text = Array((file.text ?? "").utf8)
    lines = Self.lines(of: text, in: mode)
    fallbackEnding =
      Self.mostFrequentEnding(of: text)
      ?? Self.mostFrequentEnding(of: Array((files[side.other].text ?? "").utf8)) ?? [0x0A]
  }

  /// The lines of `text` as a comparison in `mode` reads them.
  private static func lines(of text: [UInt8], in mode: ComparisonMode) -> [[UInt8]] {
    let starts = ChangeCopyFuzzTests.lineStarts(of: text, in: mode)
    return zip(starts, starts.dropFirst()).map { Array(text[$0..<$1]) }
  }

  /// Whether a CR ends a line without an LF: in the exact mode only where the text has no LF.
  var breaksAtCR: Bool {
    let text = lines.joined()
    return mode != .exact || text.contains(0x0D) && !text.contains(0x0A)
  }

  /// The line ending that `text` has most often, LF before CRLF before CR where two are as often.
  private static func mostFrequentEnding(of text: [UInt8]) -> [UInt8]? {
    let endings = ChangeCopyFuzzTests.endings(of: text)
    let candidates: [[UInt8]] = [[0x0A], [0x0D, 0x0A], [0x0D]]
    let counts = candidates.map { candidate in endings.count { $0 == candidate } }
    guard let most = counts.max(), most > 0 else { return nil }
    return counts.firstIndex(of: most).map { candidates[$0] }
  }

  /// Drops a last line without a byte.
  mutating func dropLineWithoutBytes() {
    if lines.last?.isEmpty == true { lines.removeLast() }
  }

  /// Whether the last line holds no byte, not even a line ending.
  var hasLineWithoutBytes: Bool { lines.last?.isEmpty == true }

  /// The text of a line without its line ending.
  func text(ofLine line: Int) -> String { Self.text(of: lines[line]) }

  /// Takes over an edit that made `edited` of the lines and left the insertion point in line
  /// `caret`: the text is read anew, and only an insertion point behind the last line ending keeps
  /// an empty line there.
  private mutating func read(_ edited: [[UInt8]], caret: Int?) {
    let text = Array(edited.joined())
    guard text != Array(lines.joined()) else { return }
    let keepsLine = edited.last?.isEmpty == true && caret == edited.count - 1
    lines = Self.lines(of: text, in: mode)
    if keepsLine, lines.isEmpty || lines.last.map(isEnded) == true { lines.append([]) }
  }

  /// The bytes of the file, in UTF-8 if its encoding cannot hold the text.
  var bytes: Data {
    let text = String(decoding: Array(lines.joined()), as: UTF8.self)
    // Foundation writes an accent and its letter as one character where the encoding has one.
    guard let encoded = text.data(using: encoding.foundationEncoding),
      String(data: encoded, encoding: encoding.foundationEncoding)?.utf8.elementsEqual(text.utf8)
        == true
    else { return Data(text.utf8) }
    return Data(hasByteOrderMark ? encoding.byteOrderMark : []) + encoded
  }

  /// The lines as a pane shows them.
  var shownLines: [String] {
    lines.map { line in
      var shown = ""
      for scalar in Self.text(of: line).unicodeScalars {
        switch scalar {
        case "\r": shown.unicodeScalars.append("\u{240D}")
        case "\u{85}", "\u{2028}", "\u{2029}": shown.unicodeScalars.append("\u{2424}")
        default: shown.unicodeScalars.append(scalar)
        }
      }
      return shown
    }
  }

  /// Puts `text` in the place of the text between two offsets in the lines `first` and `last`.
  mutating func replace(
    from first: Int, _ start: Int, to last: Int, _ end: Int, with text: String
  ) {
    let head = String(decoding: Self.text(of: lines[first]).utf16.prefix(start), as: UTF16.self)
    let tail = String(decoding: Self.text(of: lines[last]).utf16.dropFirst(end), as: UTF16.self)
    var parts = Self.parts(of: text)
    parts[0] = head + parts[0]
    parts[parts.count - 1] += tail
    let ending = ending(near: [first, first - 1])
    var keptEnding = Self.ending(of: lines[last])
    if parts.count == 1, Array(parts[0].utf8) == Array(Self.text(of: lines[first]).utf8),
      isEnded(lines[last])
    {
      keptEnding = Self.ending(of: lines[first])
    }
    let new = parts.enumerated().map { index, part in
      Array(part.utf8) + (index + 1 < parts.count ? ending : keptEnding)
    }
    read(putting(new, inPlaceOf: first..<last + 1), caret: first + new.count - 1)
  }

  /// Puts the lines of `text` in the place of the whole lines `replaced`.
  mutating func replaceLines(_ replaced: Range<Int>, with text: String) {
    guard !text.isEmpty || !replaced.isEmpty else { return }
    if replaced.upperBound == lines.count, let last = lines.last, !isEnded(last) {
      let end = Self.text(of: last).utf16.count
      if replaced.lowerBound > 0 {
        let above = replaced.lowerBound - 1
        replace(
          from: above, Self.text(of: lines[above]).utf16.count, to: lines.count - 1, end,
          with: text.isEmpty ? "" : "\n" + text)
      } else {
        replace(from: 0, 0, to: lines.count - 1, end, with: text)
      }
      return
    }
    var parts = text.isEmpty ? [] : Self.parts(of: text)
    if parts.count > 1, parts.last?.isEmpty == true { parts.removeLast() }
    let ending = ending(near: [replaced.lowerBound - 1, replaced.lowerBound])
    read(putting(parts.map { Array($0.utf8) + ending }, inPlaceOf: replaced), caret: nil)
  }

  /// The lines with `new` in the place of `replaced`.
  private func putting(_ new: [[UInt8]], inPlaceOf replaced: Range<Int>) -> [[UInt8]] {
    var lines = lines
    lines.replaceSubrange(replaced, with: new)
    let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    while !hasByteOrderMark, replaced.lowerBound == 0, let first = lines.first,
      first.starts(with: byteOrderMark)
    {
      lines[0].removeFirst(3)
    }
    // An LF alone after a CR would be read as one line ending with it.
    let end = replaced.lowerBound + new.count
    for index in max(replaced.lowerBound, 1)..<max(end + 1, 1)
    where index < lines.count && lines[index] == [0x0A] && lines[index - 1].last == 0x0D {
      if index == end, !new.isEmpty {
        lines[index - 1].append(0x0A)
      } else {
        lines[index] = [0x0D, 0x0A]
      }
    }
    return lines
  }

  private func ending(near neighbors: [Int]) -> [UInt8] {
    for index in neighbors where lines.indices.contains(index) && isEnded(lines[index]) {
      return Self.ending(of: lines[index])
    }
    return fallbackEnding
  }

  private func isEnded(_ line: [UInt8]) -> Bool {
    line.last == 0x0A || breaksAtCR && line.last == 0x0D
  }

  /// The line ending of a line, or a CR at its end.
  private static func ending(of line: [UInt8]) -> [UInt8] {
    if line.suffix(2) == [0x0D, 0x0A] { return [0x0D, 0x0A] }
    return line.last.map { $0 == 0x0A || $0 == 0x0D ? [$0] : [] } ?? []
  }

  private static func text(of line: [UInt8]) -> String {
    String(decoding: line.dropLast(ending(of: line).count), as: UTF8.self)
  }

  /// The parts of `text` between its line breaks.
  private static func parts(of text: String) -> [String] {
    let unified = String(
      String.UnicodeScalarView(
        text.replacing("\r\n", with: "\n").unicodeScalars.map { $0 == "\r" ? "\n" : $0 }))
    return unified.split(separator: "\n" as Character, omittingEmptySubsequences: false)
      .map(String.init)
  }

  /// What the comparison compares of each line of `range`, the same string for equal lines.
  ///
  /// A line that the rules of `session` match entirely begins with NUL, and a line without a byte
  /// is empty.
  func comparedLines(_ range: Range<Int>, by session: Session) -> [String] {
    lines[range].map { line in
      guard !line.isEmpty else { return "" }
      let content = Self.text(of: line)
      var remainder = content
      for rule in session.ignoreRules {
        remainder = remainder.replacingOccurrences(
          of: rule.pattern, with: "", options: .regularExpression)
      }
      if remainder != content, normalized(remainder).isEmpty, !normalized(content).isEmpty {
        remainder = "\u{0}"
      }
      var ending = ""
      if mode == .exact {
        ending = String(decoding: Self.ending(of: line), as: UTF8.self)
        if breaksAtCR, ending == "\r" { ending = "\n" }
      }
      return normalized(remainder) + "$" + ending
    }
  }

  /// `text` without the whitespace that the comparison mode ignores.
  ///
  /// The comparison reads scalars: a space counts as one even with an accent on it.
  private func normalized(_ text: String) -> String {
    let isSpace: (Unicode.Scalar) -> Bool = { $0 == " " || $0 == "\t" }
    let scalars = text.unicodeScalars
    switch mode {
    case .exact, .ignoreLineEndings:
      return text
    case .ignoreAllWhitespace:
      return String(String.UnicodeScalarView(scalars.filter { !isSpace($0) }))
    case .ignoreWhitespaceAmount:
      let words = scalars.split(whereSeparator: isSpace).map { String($0) }.joined(separator: " ")
      return !words.isEmpty && scalars.first.map(isSpace) == true ? " " + words : words
    }
  }
}
