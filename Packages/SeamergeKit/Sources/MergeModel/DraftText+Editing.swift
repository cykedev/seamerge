import Foundation
import TextBasics

extension DraftText {
  /// A place for the insertion point, told from the text alone.
  struct Place: Sendable, Hashable {
    /// The number of bytes before the place.
    var offset: Int

    /// Whether the place is above the line that starts there, where a free row may be, rather than
    /// in it.
    var isAboveLine = false
  }

  /// The place at `column`, a UTF-16 offset, of a line.
  func place(inLine line: Int, column: Int) -> Place {
    Place(offset: lines.lineStarts[line] + split(line: line, atColumn: column).before.count)
  }

  /// A change of the text and the insertion point after it.
  struct Edit {
    /// The change, or `nil` if the text stays as it is.
    var change: ByteReplacement?

    /// Where the insertion point stands in the text after the change.
    var place: Place
  }

  /// The edit that puts `text` in the place of the text from `start` to `end`, each a line and an
  /// offset in it.
  ///
  /// The text between the two lines goes with their line endings. The last line keeps its line
  /// ending, or has none as before, and so does the first where nothing but lines after it went;
  /// each new line break is that of the first line.
  func edit(
    from start: (line: Int, column: Int), to end: (line: Int, column: Int), with text: String
  ) -> Edit {
    edit(from: start, to: end, with: Self.pieces(of: text))
  }

  /// The edit that puts the lines of `text` in the place of whole lines, or for an empty range
  /// before the line at its bound; a line break at the end of `text` ends its last line.
  ///
  /// The new lines end as the line before them does. Where the text ends within its last line, it
  /// does so after the edit too.
  func edit(replacingWholeLines replaced: Range<Int>, with text: String) -> Edit {
    let start = lines.lineStarts[replaced.lowerBound]
    guard !replaced.isEmpty || !text.isEmpty else {
      return Edit(place: Place(offset: start, isAboveLine: true))
    }
    var pieces = text.isEmpty ? [] : Self.pieces(of: text)
    if replaced.upperBound == lineCount, endsWithinLine {
      let end = (lineCount - 1, length(ofLine: lineCount - 1))
      guard replaced.lowerBound > 0 else {
        return edit(from: (0, 0), to: end, with: pieces.isEmpty ? [Data()] : pieces)
      }
      let previous = replaced.lowerBound - 1
      return edit(
        from: (previous, length(ofLine: previous)), to: end, with: [Data()] + pieces)
    }
    let endsWithLineBreak = pieces.count > 1 && pieces.last?.isEmpty == true
    if endsWithLineBreak { pieces.removeLast() }
    let ending = newLineEnding(near: [replaced.lowerBound - 1, replaced.lowerBound])
    let new = fitted(pieces.map { $0 + ending }, inPlaceOf: replaced)
    var place = Place(
      offset: start + new.lines.prefix(pieces.count).reduce(0) { $0 + $1.count },
      isAboveLine: pieces.isEmpty || endsWithLineBreak)
    if !place.isAboveLine {
      place.offset -= Self.lineEndingLength(of: new.lines[pieces.count - 1])
    }
    return Edit(change: change(of: new.replaced, to: new.lines), place: place)
  }

  private func edit(
    from start: (line: Int, column: Int), to end: (line: Int, column: Int), with pieces: [Data]
  ) -> Edit {
    let kept = split(line: end.line, atColumn: end.column).after
    var new = pieces
    new[0] = split(line: start.line, atColumn: start.column).before + new[0]
    new[new.count - 1] += kept
    let newEnding = newLineEnding(near: [start.line, start.line - 1])
    let isFirstLineAlone =
      new.count == 1 && new[0] == content(ofLine: start.line) && ending(ofLine: end.line) != nil
    let lastEnding = bytesAfterContent(ofLine: isFirstLineAlone ? start.line : end.line)
    for index in new.indices {
      new[index] += index + 1 < new.count ? newEnding : lastEnding
    }
    let fitted = fitted(new, inPlaceOf: start.line..<end.line + 1)
    let last = fitted.lines[new.count - 1]
    let lineStart =
      lines.lineStarts[start.line] + fitted.lines.dropLast().reduce(0) { $0 + $1.count }
    let column = last.count - Self.lineEndingLength(of: last) - kept.count
    return Edit(
      change: change(of: fitted.replaced, to: fitted.lines),
      place: Place(offset: lineStart + max(column, 0)))
  }

  /// The lines `new` as they fit into the text in the place of `replaced`, and the lines they
  /// replace then.
  ///
  /// The file reads back as these lines: a byte order mark that would come to start a file without
  /// one goes, and a line of nothing but LF takes CRLF after a line that ends in CR, which would
  /// join the LF.
  private func fitted(
    _ new: [Data], inPlaceOf replaced: Range<Int>
  ) -> (lines: [Data], replaced: Range<Int>) {
    var replaced = replaced
    var new = new
    if new.isEmpty, replaced.upperBound < lineCount {
      // The line after removed lines has another one before it, or none.
      new = [bytes(ofLine: replaced.upperBound)]
      replaced = replaced.lowerBound..<replaced.upperBound + 1
    }
    if replaced.lowerBound == 0, !form.hasByteOrderMark {
      let byteOrderMark = Data("\u{FEFF}".utf8)
      while let first = new.first, first.starts(with: byteOrderMark) {
        new[0] = Data(first.dropFirst(byteOrderMark.count))
      }
    }
    let lineFeed = Data(LineEnding.lf.utf8)
    var previous = replaced.lowerBound > 0 ? bytes(ofLine: replaced.lowerBound - 1) : Data()
    for index in new.indices {
      if new[index] == lineFeed, previous.last == ASCII.carriageReturn {
        new[index] = Data(LineEnding.crlf.utf8)
      }
      previous = new[index]
    }
    if !new.isEmpty, previous.last == ASCII.carriageReturn, replaced.upperBound < lineCount,
      bytes(ofLine: replaced.upperBound) == lineFeed
    {
      new[new.count - 1].append(ASCII.lineFeed)
    }
    return (new, replaced)
  }

  /// The change of the text that makes `new` of the lines `replaced`, or `nil` if they stay as they
  /// are; lines that stay at either end are no part of it.
  private func change(of replaced: Range<Int>, to new: [Data]) -> ByteReplacement? {
    LineReplacement(from: lines[replaced], to: LineText(lines: new)).map { replacement in
      let start = lines.lineStarts[replaced.lowerBound + replacement.oldStart]
      return ByteReplacement(
        oldStart: start, old: replacement.old.utf8, newStart: start, new: replacement.new.utf8)
    }
  }

  /// The number of bytes of the line ending at the end of `line`.
  private static func lineEndingLength(of line: Data) -> Int {
    LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreak(atEndOf: line)?.range.count ?? 0
  }

  /// The text before and after `column` of a line, without its line ending; a column beyond the
  /// line counts as its end, and one between the halves of a character as its start.
  private func split(line: Int, atColumn column: Int) -> (before: Data, after: Data) {
    let content = String(decoding: content(ofLine: line), as: UTF8.self)
    let utf16 = content.utf16
    let index =
      utf16.index(utf16.startIndex, offsetBy: column, limitedBy: utf16.endIndex) ?? utf16.endIndex
    let scalars = content.unicodeScalars
    return (
      Data(String(scalars[..<index]).utf8), Data(String(scalars[index...]).utf8)
    )
  }

  /// The bytes of a line after its content: its line ending, or in the exact mode a CR that ends
  /// the text and no line.
  private func bytesAfterContent(ofLine line: Int) -> Data {
    let end = lines.byteRange(ofLines: line..<line + 1).upperBound
    return lines.utf8.subdata(in: lines.contentByteRange(ofLine: line).upperBound..<end)
  }

  /// The line ending of a new line: that of the first of `neighbors` that has one, or that of the
  /// file.
  private func newLineEnding(near neighbors: [Int]) -> Data {
    neighbors.lazy.filter((0..<lineCount).contains).compactMap(ending(ofLine:)).first
      ?? Data(defaultLineEnding.utf8)
  }

  /// The parts of `text` between its line breaks, one more than it has line breaks.
  private static func pieces(of text: String) -> [Data] {
    let utf8 = Data(text.utf8)
    var pieces: [Data] = []
    var start = 0
    for lineBreak in LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreaks(in: utf8) {
      pieces.append(utf8.subdata(in: start..<lineBreak.range.lowerBound))
      start = lineBreak.range.upperBound
    }
    pieces.append(utf8.subdata(in: start..<utf8.count))
    return pieces
  }
}

extension DraftText {
  /// The replacements of lines that make `changes`, which are in order and each refer to this text
  /// and to the text after all of them, with the insertion point at `place` afterwards.
  ///
  /// Afterwards the lines are those that a comparison would split the new text into, and an empty
  /// last line that holds no byte if the insertion point stands behind the last line ending, or in
  /// a text without a byte.
  ///
  /// - Precondition: The text holds the bytes that `changes` replace.
  func replacements(
    making changes: [ByteReplacement], movingInsertionPointTo place: Place
  ) -> [LineReplacement] {
    var lineEndings = lineEndings
    for change in changes {
      precondition(
        change.oldEnd <= lines.utf8.count
          && lines.utf8[change.oldStart..<change.oldEnd] == change.old,
        "The change at \(change.oldStart) belongs to another text")
      lineEndings.replace(change.old, by: change.new)
    }
    let rule = LineBreakRule.splitting(lineEndings, in: mode)
    let newCount = changes.last.map { lines.utf8.count + $0.newEnd - $0.oldEnd } ?? lines.utf8.count
    let isAtEnd = place.offset == newCount && !place.isAboveLine
    guard rule == lineBreaks else {
      // The first LF of the file came or the last one went, so its CRs end lines no more or now.
      // Each line reads otherwise, even one with the same bytes.
      var utf8 = lines.utf8
      for change in changes.reversed() {
        utf8.replaceSubrange(change.oldStart..<change.oldEnd, with: change.new)
      }
      let new = LineText(splitting: utf8, by: rule, withLineAfterLastEnding: isAtEnd)
      return [LineReplacement(oldStart: 0, old: lines, newStart: 0, new: new)]
    }

    var replacements: [LineReplacement] = []
    var growth = 0
    func replace(_ replaced: Range<Int>, with new: LineText) {
      guard var replacement = LineReplacement(from: lines[replaced], to: new) else { return }
      replacement.oldStart += replaced.lowerBound
      replacement.newStart = replacement.oldStart + growth
      growth += new.lineCount - replaced.count
      replacements.append(replacement)
    }
    var remaining = changes[...]
    var end = 0
    while var change = remaining.popFirst() {
      var (replaced, text) = wholeLines(around: change, endingBy: rule)
      while let next = remaining.first,
        replaced.upperBound == lineCount || next.oldStart < lines.lineStarts[replaced.upperBound]
      {
        // The next change lies in the same lines.
        remaining.removeFirst()
        let between = lines.utf8.subdata(in: change.oldEnd..<next.oldStart)
        change.old += between + next.old
        change.new += between + next.new
        (replaced, text) = wholeLines(around: change, endingBy: rule)
      }
      end = replaced.upperBound
      replace(
        replaced,
        with: LineText(
          splitting: text, by: rule, withLineAfterLastEnding: isAtEnd && end == lineCount))
    }
    if end < lineCount {
      // The end of the text stays, but the insertion point may leave or enter the line there.
      let last = lineCount - 1..<lineCount
      replace(
        last,
        with: LineText(
          splitting: lines.bytes(ofLines: last), by: rule, withLineAfterLastEnding: isAtEnd))
    }
    return replacements
  }

  /// The lines that `change` reaches, and the text of the lines that they become, which end where
  /// `rule` says.
  private func wholeLines(
    around change: ByteReplacement, endingBy rule: LineBreakRule
  ) -> (replaced: Range<Int>, text: Data) {
    let starts = lines.lineStarts
    let all = 0..<lineCount
    var first = all.partitioningIndex { starts[$0 + 1] > change.oldStart }
    if first == lineCount, endsWithinLine { first -= 1 }
    var end =
      change.oldEnd == lines.utf8.count
      ? lineCount : max(all.partitioningIndex { starts[$0] >= change.oldEnd }, first)
    var text = Data()
    if first < lineCount, starts[first] < change.oldStart {
      text += lines.utf8[starts[first]..<change.oldStart]
    }
    text += change.new
    text += lines.utf8[change.oldEnd..<max(starts[end], change.oldEnd)]
    while end < lineCount, !text.isEmpty, rule.lineBreak(atEndOf: text) == nil {
      text += bytes(ofLine: end)
      end += 1
    }
    return (first..<end, text)
  }
}
