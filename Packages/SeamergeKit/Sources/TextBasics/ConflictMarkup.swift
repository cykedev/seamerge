/// The conflicts that conflict markers set apart in a text, as Git writes them into a file it
/// could not merge.
///
/// A conflict holds the lines of the own side after `<<<<<<<`, in the `diff3` and `zdiff3`
/// styles the lines of the base after `|||||||`, and the lines of the other side after
/// `=======`, up to `>>>>>>>`:
///
/// ```
/// <<<<<<< (label of the own side)
/// (lines of the own side)
/// ||||||| (label of the base)
/// (lines of the base)
/// =======
/// (lines of the other side)
/// >>>>>>> (label of the other side)
/// ```
///
/// A marker starts its line with a run of its character, followed by a space and a label or by
/// the end of the line. The marker that opens a conflict is at least seven characters long, as
/// Git's `conflict-marker-size` allows more; every further marker of the conflict has exactly its
/// length. Any other line is text: a longer or shorter run, one that a label follows without a
/// space, one that does not start the line, the longer markers Git writes for a merge of the
/// merge bases, and outside a conflict, every marker but the opening one, as `=======` that
/// underlines a heading. LF, CRLF and a CR alone each end a line.
package struct ConflictMarkup: Sendable, Hashable {
  /// A conflict, located by UTF-8 offsets in the text.
  package struct Conflict: Sendable, Hashable {
    /// The whole conflict, from the start of its opening marker to the end of the line of its
    /// closing marker.
    package var range: Range<Int>

    /// The lines of the own side, which Git calls `LOCAL`, with their line breaks.
    package var local: Range<Int>

    /// The lines of the base, with their line breaks, or `nil` if the conflict has no base
    /// section.
    package var base: Range<Int>?

    /// The lines of the other side, which Git calls `REMOTE`, with their line breaks.
    package var remote: Range<Int>

    /// The label after `<<<<<<<`, or `nil` if there is none.
    package var localLabel: String?

    /// The label after `|||||||`, or `nil` if there is none.
    package var baseLabel: String?

    /// The label after `>>>>>>>`, or `nil` if there is none.
    package var remoteLabel: String?

    /// The number of the line of the opening marker, counted from 1.
    package var line: Int
  }

  /// The conflicts in the order of the text.
  package let conflicts: [Conflict]

  /// Whether the conflicts have a base section; without conflicts, `false`.
  ///
  /// Either every conflict has one or none has.
  package var hasBase: Bool { conflicts.first?.base != nil }

  /// Finds the conflicts in the UTF-8 text `utf8`, in one pass.
  ///
  /// - Throws: ``ConflictMarkupError`` with the line and the problem if the markers do not set
  ///   apart whole conflicts, or if only some of them have a base section.
  package init(utf8: UnsafeBufferPointer<UInt8>) throws(ConflictMarkupError) {
    var conflicts: [Conflict] = []
    var open: OpenConflict?
    for line in Lines(utf8) {
      guard var conflict = open else {
        if let opening = Self.opening(utf8[line.content]) {
          open = OpenConflict(opening: opening, line: line)
        }
        continue
      }
      let content = utf8[line.content]
      let length = conflict.markerLength
      if Self.label(of: content, kind: .opening, length: length) != nil {
        throw ConflictMarkupError(line: line.number, problem: .nestedConflict)
      } else if let label = Self.label(of: content, kind: .base, length: length) {
        guard conflict.section == .local else {
          throw ConflictMarkupError(line: line.number, problem: .misplacedBase)
        }
        conflict.localEnd = line.start
        conflict.baseStart = line.end
        conflict.baseLabel = label
        conflict.section = .base
      } else if Self.label(of: content, kind: .separator, length: length) != nil {
        guard conflict.section != .remote else {
          throw ConflictMarkupError(line: line.number, problem: .repeatedSeparator)
        }
        if conflict.section == .local {
          conflict.localEnd = line.start
        } else {
          conflict.baseEnd = line.start
        }
        conflict.remoteStart = line.end
        conflict.section = .remote
      } else if let label = Self.label(of: content, kind: .closing, length: length) {
        guard conflict.section == .remote else {
          throw ConflictMarkupError(line: line.number, problem: .missingSeparator)
        }
        conflicts.append(conflict.closed(by: line, label: label))
        open = nil
        continue
      }
      open = conflict
    }
    if let open {
      throw ConflictMarkupError(line: open.line, problem: .unclosedConflict)
    }
    if let first = conflicts.first,
      let other = conflicts.first(where: { ($0.base == nil) != (first.base == nil) })
    {
      throw ConflictMarkupError(line: other.line, problem: .baseInSomeConflicts)
    }
    self.conflicts = conflicts
  }

  /// Finds the conflicts in `text`, in one pass.
  ///
  /// - Throws: As ``init(utf8:)``.
  package init(text: String) throws(ConflictMarkupError) {
    var text = text
    self = try text.withUTF8 { (utf8) throws(ConflictMarkupError) in
      try ConflictMarkup(utf8: utf8)
    }
  }

  /// The shortest length of the markers of a conflict whose sides hold the lines of `texts`,
  /// at which none of those lines counts as a marker of the conflict: seven, unless a line of a
  /// side is a marker of that length, as `=======` under a heading is.
  ///
  /// Markers of that length set apart the sides of the conflict as they were, since every
  /// marker of a conflict has the length of the one that opens it.
  package static func markerLength(avoidingLinesOf texts: [String]) -> Int {
    var taken: Set<Int> = []
    for text in texts {
      var text = text
      text.withUTF8 { utf8 in
        for line in Lines(utf8) {
          if let length = markerLength(of: utf8[line.content]) {
            taken.insert(length)
          }
        }
      }
    }
    var length = minimumLength
    while taken.contains(length) {
      length += 1
    }
    return length
  }

  /// A place in a text that conflict markers mark: a whole conflict, or a marker on its own.
  package struct Mark: Sendable, Hashable {
    /// The number of the line where the place starts, counted from 1.
    package var line: Int

    /// The lines of the place, without what ends the last one and with LF between them.
    package var text: String
  }

  /// The places in `text` that conflict markers mark, in text order: the lines from each
  /// `<<<<<<<` to the next `>>>>>>>`, and every other line that is one of these or `|||||||`.
  ///
  /// Unlike ``init(utf8:)``, this looks for anything a conflict may have left behind: markers of
  /// any length from seven characters on, also after spaces or tabs, as where lines were indented,
  /// and conflicts without `=======`. That line on its own is no mark, since it underlines
  /// headings.
  package static func marks(in text: String) -> [Mark] {
    var text = text
    return text.withUTF8 { utf8 in
      var marks: [Mark] = []
      // The lines from the last `<<<<<<<` on, with the marks they are if no `>>>>>>>` comes.
      var open: (lines: [String], marks: [Mark])?
      for line in Lines(utf8) {
        let content = utf8[line.content]
        let kind = markerKind(of: content.drop { $0 == space || $0 == UInt8(ascii: "\t") })
        guard kind != nil || open != nil else { continue }
        let lineText = String(decoding: content, as: UTF8.self)
        let mark = Mark(line: line.number, text: lineText)
        switch kind {
        case .opening:
          marks += open?.marks ?? []
          open = ([lineText], [mark])
        case .closing:
          let lines = (open?.lines ?? []) + [lineText]
          marks.append(
            Mark(line: open?.marks[0].line ?? mark.line, text: lines.joined(separator: "\n")))
          open = nil
        case .base where open == nil:
          marks.append(mark)
        case .base:
          open?.lines.append(lineText)
          open?.marks.append(mark)
        case .separator, nil:
          open?.lines.append(lineText)
        }
      }
      return marks + (open?.marks ?? [])
    }
  }

  /// The labels of the first complete conflict in `text`, or `nil` if there is none: the own
  /// side's, the base's and the other side's.
  ///
  /// Unlike ``init(utf8:)``, this looks past markers that set apart no conflict: a second
  /// opening marker starts the conflict anew, and a closing marker before the separator, or a
  /// base marker after it, is text. A label of the base is `nil` without a base section.
  package static func firstConflictLabels(
    in text: String
  ) -> (local: String?, base: String?, remote: String?)? {
    var text = text
    return text.withUTF8 { utf8 in
      var open: OpenConflict?
      for line in Lines(utf8) {
        let content = utf8[line.content]
        if let opening = opening(content) {
          open = OpenConflict(opening: opening, line: line)
        } else if var conflict = open {
          let length = conflict.markerLength
          if conflict.section != .remote,
            let label = label(of: content, kind: .base, length: length)
          {
            conflict.baseLabel = label
            open = conflict
          } else if conflict.section != .remote,
            label(of: content, kind: .separator, length: length) != nil
          {
            conflict.section = .remote
            open = conflict
          } else if conflict.section == .remote,
            let label = label(of: content, kind: .closing, length: length)
          {
            return (conflict.localLabel, conflict.baseLabel, label)
          }
        }
      }
      return nil
    }
  }
}

/// Why conflict markers do not set apart whole conflicts.
public struct ConflictMarkupError: Error, Sendable, Hashable {
  /// What is wrong with the markers.
  public enum Problem: Sendable, Hashable {
    /// The conflict that opens at the line never closes with `>>>>>>>`.
    case unclosedConflict

    /// `>>>>>>>` closes a conflict that has no `=======`.
    case missingSeparator

    /// A second `<<<<<<<` of the same length opens a conflict within a conflict.
    case nestedConflict

    /// `|||||||` comes after `=======`, or a second time.
    case misplacedBase

    /// A second `=======` comes within the same conflict.
    case repeatedSeparator

    /// The conflict has a base section where the first does not, or lacks one where it has.
    case baseInSomeConflicts
  }

  /// The number of the line where the problem shows, counted from 1: the line of the misplaced
  /// marker, or the opening marker of the conflict that is not closed or that differs from the
  /// first in its base section.
  public let line: Int

  /// What is wrong.
  public let problem: Problem

  /// Describes a problem at `line`.
  package init(line: Int, problem: Problem) {
    self.line = line
    self.problem = problem
  }
}

extension ConflictMarkup {
  /// The kinds of marker, by the character they repeat.
  private enum Kind: UInt8 {
    case opening = 0x3C
    case base = 0x7C
    case separator = 0x3D
    case closing = 0x3E
  }

  /// The part of a conflict that the lines being read belong to.
  private enum Section {
    case local, base, remote
  }

  /// A conflict whose closing marker has not come yet.
  private struct OpenConflict {
    let start: Int
    let line: Int
    let markerLength: Int
    let localLabel: String?
    let localStart: Int
    var section = Section.local
    var localEnd = 0
    var baseStart: Int?
    var baseEnd = 0
    var baseLabel: String?
    var remoteStart = 0

    init(opening: (length: Int, label: String?), line: Line) {
      start = line.start
      self.line = line.number
      markerLength = opening.length
      localLabel = opening.label
      localStart = line.end
    }

    /// The conflict that the closing marker on `line`, with `label`, closes.
    func closed(by line: Line, label: String?) -> Conflict {
      Conflict(
        range: start..<line.end, local: localStart..<localEnd,
        base: baseStart.map { $0..<baseEnd }, remote: remoteStart..<line.start,
        localLabel: localLabel, baseLabel: baseLabel, remoteLabel: label, line: self.line)
    }
  }

  /// The shortest marker, and the length Git writes unless told otherwise.
  private static let minimumLength = 7

  private static let space = UInt8(ascii: " ")

  /// The length of the marker `line` is, of any kind, or `nil` if it is no marker of any
  /// length.
  private static func markerLength(of line: Slice<UnsafeBufferPointer<UInt8>>) -> Int? {
    guard let first = line.first, let kind = Kind(rawValue: first) else { return nil }
    let length = line.prefix { $0 == first }.count
    guard length >= minimumLength,
      label(of: line, kind: kind, length: length) != nil
    else { return nil }
    return length
  }

  /// The kind of marker `line` is, of any length, or `nil` if it is none.
  private static func markerKind(of line: Slice<UnsafeBufferPointer<UInt8>>) -> Kind? {
    markerLength(of: line) == nil ? nil : line.first.flatMap(Kind.init(rawValue:))
  }

  /// The length and the label of `line` if it is a marker that opens a conflict, or `nil` if it
  /// is not.
  private static func opening(_ line: Slice<UnsafeBufferPointer<UInt8>>) -> (
    length: Int, label: String?
  )? {
    var length = 0
    for byte in line {
      guard byte == Kind.opening.rawValue else { break }
      length += 1
    }
    guard length >= minimumLength, let label = label(of: line, after: length) else { return nil }
    return (length, label)
  }

  /// The label of `line` if it is a marker of `kind` that is `length` characters long, or `nil`
  /// if it is not; the inner `nil` stands for a marker without a label.
  private static func label(
    of line: Slice<UnsafeBufferPointer<UInt8>>, kind: Kind, length: Int
  ) -> String?? {
    guard line.count >= length,
      line.prefix(length).allSatisfy({ $0 == kind.rawValue })
    else { return nil }
    return label(of: line, after: length)
  }

  /// The label that follows the first `length` characters of `line`, without spaces and tabs
  /// around it, or `nil` inside if there is none; `nil` outside if neither a space nor the end
  /// of the line follows them.
  private static func label(
    of line: Slice<UnsafeBufferPointer<UInt8>>, after length: Int
  ) -> String?? {
    let rest = line.dropFirst(length)
    guard let first = rest.first else { return .some(nil) }
    guard first == space else { return nil }
    let label = String(decoding: rest, as: UTF8.self).trimmingBlanks
    return .some(label.isEmpty ? nil : label)
  }
}

/// A line of a text.
private struct Line {
  /// The number of the line, counted from 1.
  let number: Int

  /// Where the line starts.
  let start: Int

  /// The bytes of the line without its line break.
  let content: Range<Int>

  /// Where the line ends after its line break.
  let end: Int
}

/// The lines of a UTF-8 text, split at LF, CRLF and a CR alone.
private struct Lines: Sequence, IteratorProtocol {
  let utf8: UnsafeBufferPointer<UInt8>
  var breaks: LineBreaks<UnsafeBufferPointer<UInt8>>
  var start = 0
  var number = 0
  var isDone = false

  init(_ utf8: UnsafeBufferPointer<UInt8>) {
    self.utf8 = utf8
    breaks = LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreaks(in: utf8)
  }

  mutating func next() -> Line? {
    guard !isDone else { return nil }
    number += 1
    if let lineBreak = breaks.next() {
      defer { start = lineBreak.range.upperBound }
      return Line(
        number: number, start: start, content: start..<lineBreak.range.lowerBound,
        end: lineBreak.range.upperBound)
    }
    isDone = true
    // The text after the last line break, if any, is a last line without one.
    guard start < utf8.count else { return nil }
    return Line(number: number, start: start, content: start..<utf8.count, end: utf8.count)
  }
}

extension String {
  /// The string without spaces and tabs at either end.
  fileprivate var trimmingBlanks: String {
    let isBlank = { (character: Character) in character == " " || character == "\t" }
    guard let first = firstIndex(where: { !isBlank($0) }),
      let last = lastIndex(where: { !isBlank($0) })
    else { return "" }
    return String(self[first...last])
  }
}
