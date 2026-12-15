import Testing
import TextBasics

struct LineBreakRuleTests {
  /// Every rule: the line endings of a file with and without a lone CR, and paragraphs.
  static let rules: [LineBreakRule] = [
    .lineEndings(breaksAtLoneCR: false), .lineEndings(breaksAtLoneCR: true), .paragraphs,
  ]

  /// The line breaks of `text` under `rule`, as the bytes of each and the line ending it is.
  static func lineBreaks(of text: String, _ rule: LineBreakRule) -> [LineBreak] {
    Array(rule.lineBreaks(in: Array(text.utf8)))
  }

  /// The line endings of `text`, counted.
  static func counts(of text: String) -> LineEndingCounts {
    Array(text.utf8).withUnsafeBytes { LineEndingCounts(utf8: $0) }
  }

  @Test(arguments: rules)
  func lineFeedEndsALineUnderEveryRule(rule: LineBreakRule) {
    #expect(
      Self.lineBreaks(of: "a\nb\n", rule) == [
        LineBreak(range: 1..<2, lineEnding: .lf), LineBreak(range: 3..<4, lineEnding: .lf),
      ])
  }

  @Test(arguments: rules)
  func carriageReturnAndLineFeedAreOneLineBreakUnderEveryRule(rule: LineBreakRule) {
    #expect(
      Self.lineBreaks(of: "a\r\nb\r\n", rule) == [
        LineBreak(range: 1..<3, lineEnding: .crlf), LineBreak(range: 4..<6, lineEnding: .crlf),
      ])
  }

  @Test func loneCarriageReturnEndsALineOnlyWhereTheRuleBreaksAtIt() {
    let lineBreaks = [LineBreak(range: 1..<2, lineEnding: .cr)]

    #expect(Self.lineBreaks(of: "a\rb", .lineEndings(breaksAtLoneCR: false)).isEmpty)
    #expect(Self.lineBreaks(of: "a\rb", .lineEndings(breaksAtLoneCR: true)) == lineBreaks)
    #expect(Self.lineBreaks(of: "a\rb", .paragraphs) == lineBreaks)
  }

  @Test func carriageReturnAtTheEndIsAloneSinceNoLineFeedFollows() {
    #expect(Self.lineBreaks(of: "a\r", .lineEndings(breaksAtLoneCR: false)).isEmpty)
    #expect(
      Self.lineBreaks(of: "a\r", .lineEndings(breaksAtLoneCR: true)) == [
        LineBreak(range: 1..<2, lineEnding: .cr)
      ])
    #expect(
      Self.lineBreaks(of: "a\r\r\n", .lineEndings(breaksAtLoneCR: true)) == [
        LineBreak(range: 1..<2, lineEnding: .cr), LineBreak(range: 2..<4, lineEnding: .crlf),
      ])
  }

  @Test func nextLineEndsAParagraphButNoLineOfAFile() {
    let text = "a\u{85}b"

    #expect(Self.lineBreaks(of: text, .paragraphs) == [LineBreak(range: 1..<3, lineEnding: nil)])
    #expect(Self.lineBreaks(of: text, .lineEndings(breaksAtLoneCR: true)).isEmpty)
  }

  @Test func lineSeparatorEndsAParagraphButNoLineOfAFile() {
    let text = "a\u{2028}b"

    #expect(Self.lineBreaks(of: text, .paragraphs) == [LineBreak(range: 1..<4, lineEnding: nil)])
    #expect(Self.lineBreaks(of: text, .lineEndings(breaksAtLoneCR: true)).isEmpty)
  }

  @Test func paragraphSeparatorEndsAParagraphButNoLineOfAFile() {
    let text = "a\u{2029}b"

    #expect(Self.lineBreaks(of: text, .paragraphs) == [LineBreak(range: 1..<4, lineEnding: nil)])
    #expect(Self.lineBreaks(of: text, .lineEndings(breaksAtLoneCR: true)).isEmpty)
  }

  @Test func otherCharactersWithTheSameLeadingBytesBreakNoParagraph() {
    // U+00A0, U+2027 and U+20AC share their first bytes with NEL, LS and PS.
    #expect(Self.lineBreaks(of: "\u{A0}\u{2027}\u{20AC}\u{C2}", .paragraphs).isEmpty)
  }

  @Test func aSliceIsReadWithinItsOwnBounds() {
    let bytes = Array("a\r\nb\r".utf8)

    #expect(
      Array(LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreaks(in: bytes[1..<2])) == [
        LineBreak(range: 1..<2, lineEnding: .cr)
      ])
    #expect(
      Array(LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreaks(in: bytes[2...])) == [
        LineBreak(range: 2..<3, lineEnding: .lf), LineBreak(range: 4..<5, lineEnding: .cr),
      ])
  }

  @Test func theLineBreakAtTheEndIsTheWholeOfIt() {
    let rule = LineBreakRule.lineEndings(breaksAtLoneCR: true)

    #expect(
      rule.lineBreak(atEndOf: Array("a\r\n".utf8)) == LineBreak(range: 1..<3, lineEnding: .crlf))
    #expect(rule.lineBreak(atEndOf: Array("a\n".utf8)) == LineBreak(range: 1..<2, lineEnding: .lf))
    #expect(rule.lineBreak(atEndOf: Array("a\r".utf8)) == LineBreak(range: 1..<2, lineEnding: .cr))
    #expect(rule.lineBreak(atEndOf: Array("\n".utf8)) == LineBreak(range: 0..<1, lineEnding: .lf))
    #expect(rule.lineBreak(atEndOf: Array("a".utf8)) == nil)
    #expect(rule.lineBreak(atEndOf: [UInt8]()) == nil)
    #expect(
      LineBreakRule.lineEndings(breaksAtLoneCR: false).lineBreak(atEndOf: Array("a\r".utf8)) == nil)
    #expect(
      LineBreakRule.paragraphs.lineBreak(atEndOf: Array("a\u{2029}".utf8))
        == LineBreak(range: 1..<4, lineEnding: nil))
  }

  @Test func theLineBreakAtTheEndOfASliceLooksNoFurtherBackThanItsStart() {
    let bytes = Array("a\r\n".utf8)

    #expect(
      LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreak(atEndOf: bytes[2...])
        == LineBreak(range: 2..<3, lineEnding: .lf))
  }

  @Test func paragraphBreaksInUTF16AreTheirFirstCodeUnits() {
    let breaks = "\n\r\u{85}\u{2028}\u{2029}".utf16

    #expect(breaks.allSatisfy(LineBreakRule.isParagraphBreak(utf16:)))
    #expect(
      !"a\u{2027}\u{A0}\t\u{0B}\u{0C}".utf16.contains(where: LineBreakRule.isParagraphBreak(utf16:))
    )
  }

  @Test func paragraphBreaksAreCharactersOfTheirOwn() {
    let breaks: [Character] = ["\n", "\r\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"]

    #expect(breaks.allSatisfy(LineBreakRule.isParagraphBreak))
    // Unlike `Character.isNewline`, vertical tab and form feed break no paragraph.
    #expect(!["a", "\u{0B}", "\u{0C}", "\t"].contains(where: LineBreakRule.isParagraphBreak))
  }

  @Test(arguments: LineEnding.allCases)
  func lineEndingIsSpelledInUTF8(lineEnding: LineEnding) {
    let expected: [LineEnding: String] = [.lf: "\n", .crlf: "\r\n", .cr: "\r"]

    #expect(lineEnding.utf8 == Array((expected[lineEnding] ?? "").utf8))
  }

  @Test func countsTellLineEndingsApartAndTakeCRLFAsOne() {
    #expect(
      Self.counts(of: "a\r\nb\nc\r\nd\re\r\r\n")
        == LineEndingCounts(lf: 1, crlf: 3, cr: 2))
    #expect(Self.counts(of: "a\u{2028}b\u{85}") == LineEndingCounts())
  }
}
