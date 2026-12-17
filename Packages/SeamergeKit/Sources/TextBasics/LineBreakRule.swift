/// Where the lines of a text end.
///
/// Two rules split text. The comparison splits a file at its line endings, LF, CRLF and, in
/// most modes, a CR that no LF follows; with that CR, these are also the line endings a file is
/// read and written with. The text system of the panes breaks paragraphs at NEL, LS and PS as
/// well.
///
/// The rules read UTF-8, where every line break is one to three bytes, and find each line break
/// at its first byte, or, where they look for the one that ends a line, at its last. A CRLF is
/// always one line break, which ends after its LF.
///
/// The rules are inlinable, so that a loop in another module that scans with them is as fast as
/// one written out there. Without `@usableFromInline` on these package types, another module
/// would call the generic code instead, many times slower.
@usableFromInline
package enum LineBreakRule: Sendable, Hashable {
  /// Lines end at LF and CRLF, and if `breaksAtLoneCR` is `true`, at a CR that no LF follows.
  case lineEndings(breaksAtLoneCR: Bool)

  /// Lines end where the text system breaks paragraphs: at LF, CRLF, CR, NEL (U+0085), LS
  /// (U+2028) and PS (U+2029).
  case paragraphs

  /// The line break that starts at `index` of the UTF-8 text `utf8`, or `nil` if none does.
  ///
  /// - Precondition: `index` lies within the indices of `utf8`.
  @inlinable
  package func lineBreak<Bytes: RandomAccessCollection<UInt8>>(
    startingAt index: Int, in utf8: Bytes
  ) -> LineBreak? where Bytes.Index == Int {
    switch utf8[index] {
    case ASCII.lineFeed:
      return LineBreak(range: index..<index + 1, lineEnding: .lf)
    case ASCII.carriageReturn:
      if index + 1 < utf8.endIndex, utf8[index + 1] == ASCII.lineFeed {
        return LineBreak(range: index..<index + 2, lineEnding: .crlf)
      }
      return breaksAtLoneCR ? LineBreak(range: index..<index + 1, lineEnding: .cr) : nil
    case 0xC2 where self == .paragraphs:
      // NEL, U+0085
      guard index + 1 < utf8.endIndex, utf8[index + 1] == 0x85 else { return nil }
      return LineBreak(range: index..<index + 2, lineEnding: nil)
    case 0xE2 where self == .paragraphs:
      // LS and PS, U+2028 and U+2029
      guard index + 2 < utf8.endIndex, utf8[index + 1] == 0x80,
        utf8[index + 2] == 0xA8 || utf8[index + 2] == 0xA9
      else { return nil }
      return LineBreak(range: index..<index + 3, lineEnding: nil)
    default:
      return nil
    }
  }

  /// The line break that ends where `utf8` ends, or `nil` if `utf8` ends within a line.
  ///
  /// A CR at the end counts as a CR that no LF follows.
  @inlinable
  package func lineBreak<Bytes: RandomAccessCollection<UInt8>>(
    atEndOf utf8: Bytes
  ) -> LineBreak? where Bytes.Index == Int {
    lineBreak(endingAt: utf8.endIndex, notBefore: utf8.startIndex, in: utf8)
  }

  /// The line break that ends at offset `end` of the UTF-8 text `utf8` and starts no earlier
  /// than `start`, or `nil` if a line goes on there.
  ///
  /// A CR right before `end` counts as a CR that no LF follows. The rule reads the bytes before
  /// `end` from the back, at most three of them, and needs no slice of the text, so that asking
  /// it for the end of every line of a large file takes little time.
  ///
  /// - Precondition: `start...end` lies within the indices of `utf8` and its end index.
  @inlinable
  package func lineBreak<Bytes: RandomAccessCollection<UInt8>>(
    endingAt end: Int, notBefore start: Int, in utf8: Bytes
  ) -> LineBreak? where Bytes.Index == Int {
    guard end > start else { return nil }
    switch utf8[end - 1] {
    case ASCII.lineFeed:
      if end - 2 >= start, utf8[end - 2] == ASCII.carriageReturn {
        return LineBreak(range: end - 2..<end, lineEnding: .crlf)
      }
      return LineBreak(range: end - 1..<end, lineEnding: .lf)
    case ASCII.carriageReturn:
      return breaksAtLoneCR ? LineBreak(range: end - 1..<end, lineEnding: .cr) : nil
    case 0x85 where self == .paragraphs:
      // NEL, U+0085
      guard end - 2 >= start, utf8[end - 2] == 0xC2 else { return nil }
      return LineBreak(range: end - 2..<end, lineEnding: nil)
    case 0xA8 where self == .paragraphs, 0xA9 where self == .paragraphs:
      // LS and PS, U+2028 and U+2029
      guard end - 3 >= start, utf8[end - 2] == 0x80, utf8[end - 3] == 0xE2 else { return nil }
      return LineBreak(range: end - 3..<end, lineEnding: nil)
    default:
      return nil
    }
  }

  /// The line breaks of the UTF-8 text `utf8`, in order.
  @inlinable
  package func lineBreaks<Bytes: RandomAccessCollection<UInt8>>(
    in utf8: Bytes
  ) -> LineBreaks<Bytes> where Bytes.Index == Int {
    LineBreaks(utf8: utf8, rule: self)
  }

  /// Whether a CR that no LF follows ends a line.
  @inlinable
  package var breaksAtLoneCR: Bool {
    switch self {
    case .lineEndings(let breaksAtLoneCR): breaksAtLoneCR
    case .paragraphs: true
    }
  }

  /// Whether the UTF-16 code unit `unit` is a paragraph break or the first unit of one: LF, CR,
  /// NEL, LS or PS, the rule ``paragraphs`` for text that the text system holds.
  ///
  /// An LF right after a CR belongs to the line break that the CR begins.
  @inlinable
  package static func isParagraphBreak(utf16 unit: UInt16) -> Bool {
    switch unit {
    case UInt16(ASCII.lineFeed), UInt16(ASCII.carriageReturn), 0x85, 0x2028, 0x2029: true
    default: false
    }
  }

  /// Whether `character` is a paragraph break: LF, CRLF, CR, NEL, LS or PS.
  ///
  /// Each of them is a character of its own, as a CRLF is a single character, so its first
  /// UTF-16 code unit tells.
  @inlinable
  package static func isParagraphBreak(_ character: Character) -> Bool {
    character.utf16.first.map { isParagraphBreak(utf16: $0) } ?? false
  }
}

/// A line break in a UTF-8 text.
@usableFromInline
package struct LineBreak: Sendable, Hashable {
  /// The offsets of its bytes in the text.
  @usableFromInline package let range: Range<Int>

  /// The line ending it is, or `nil` for NEL, LS and PS.
  @usableFromInline package let lineEnding: LineEnding?

  /// Describes the line break with the bytes `range`, which is `lineEnding`.
  @inlinable
  package init(range: Range<Int>, lineEnding: LineEnding?) {
    self.range = range
    self.lineEnding = lineEnding
  }
}

/// The line breaks of a UTF-8 text under a ``LineBreakRule``, in order.
@usableFromInline
package struct LineBreaks<Bytes: RandomAccessCollection<UInt8>>: Sequence, IteratorProtocol
where Bytes.Index == Int {
  @usableFromInline let utf8: Bytes
  @usableFromInline let rule: LineBreakRule

  /// Where the search for the next line break goes on.
  @usableFromInline var position: Int

  @inlinable
  init(utf8: Bytes, rule: LineBreakRule) {
    self.utf8 = utf8
    self.rule = rule
    position = utf8.startIndex
  }

  /// The next line break, or `nil` after the last one.
  @inlinable
  package mutating func next() -> LineBreak? {
    while position < utf8.endIndex {
      if let lineBreak = rule.lineBreak(startingAt: position, in: utf8) {
        position = lineBreak.range.upperBound
        return lineBreak
      }
      position += 1
    }
    return nil
  }
}

/// The ASCII bytes that line endings consist of.
@usableFromInline
package enum ASCII {
  /// LF, U+000A.
  @inlinable
  package static var lineFeed: UInt8 { 0x0A }

  /// CR, U+000D.
  @inlinable
  package static var carriageReturn: UInt8 { 0x0D }

  /// Whether `byte` is LF or CR, a byte of a line ending.
  @inlinable
  package static func isLineEnding(_ byte: UInt8) -> Bool {
    byte == lineFeed || byte == carriageReturn
  }
}
