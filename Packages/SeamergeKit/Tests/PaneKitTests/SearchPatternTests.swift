import AppKit
import Testing

@testable import PaneKit

/// The text of the find bar with the options of the finder, searched in any text: Ignore Case,
/// Contains, Starts With and Full Word, forwards and backwards.
@MainActor
struct SearchPatternTests {
  @Test func noTextAndTextWithALineBreakMakeNoPattern() {
    #expect(SearchPattern(text: "") == nil)
    #expect(SearchPattern(text: "two\nlines") == nil)
    #expect(SearchPattern(text: "two\r\nlines") == nil)
    #expect(SearchPattern(text: "one line") != nil)
  }

  @Test func ignoreCaseFoldsTheCaseFullyAndMatchingCaseKeepsIt() throws {
    let ignoring = try #require(SearchPattern(text: "strasse"))
    let matching = try #require(SearchPattern(text: "strasse", ignoresCase: false))

    #expect(ignoring.matchCount(in: "Straße STRASSE strasse") == 3)
    #expect(matching.matchCount(in: "Straße STRASSE strasse") == 1)
  }

  @Test func aComposedCharacterMatchesItsDecomposedFormButNoOtherAccent() throws {
    let pattern = try #require(SearchPattern(text: "café", ignoresCase: false))

    #expect(pattern.matchCount(in: "café cafe\u{301} cafe") == 2)
  }

  @Test func startsWithAndFullWordFollowTheWordsOfTheText() throws {
    let text = "needle needles _needle xneedle needle1 needle.x x.needle needle's (needle)"
    let counts: [(NSTextFinder.MatchingType, Int)] = [
      (.contains, 9), (.startsWith, 6), (.fullWord, 2), (.endsWith, 2),
    ]
    for (matchingType, count) in counts {
      let pattern = try #require(SearchPattern(text: "needle", matchingType: matchingType))
      #expect(pattern.matchCount(in: text) == count, "\(matchingType.rawValue)")
    }
  }

  @Test func optionsTheFindPasteboardLacksAreThoseTheFinderStartsWith() throws {
    typealias Key = NSPasteboard.PasteboardType.TextFinderOptionKey
    let none = try #require(SearchPattern(text: "needle", findPasteboardOptions: nil))
    let some = try #require(
      SearchPattern(
        text: "needle",
        findPasteboardOptions: [
          Key.textFinderCaseInsensitiveKey.rawValue: false,
          Key.textFinderMatchingTypeKey.rawValue: NSTextFinder.MatchingType.fullWord.rawValue,
        ]))

    #expect(none.ignoresCase)
    #expect(none.matchingType == .contains)
    #expect(!some.ignoresCase)
    #expect(some.matchingType == .fullWord)
  }

  @Test func firstMatchLiesWithinTheRangeFromItsStartOrFromItsEnd() throws {
    let text = "aaa needle needles needle" as NSString
    let pattern = try #require(SearchPattern(text: "needle", matchingType: .fullWord))

    #expect(pattern.firstMatch(in: text, within: 0..<25, backwards: false) == 4..<10)
    #expect(pattern.firstMatch(in: text, within: 5..<25, backwards: false) == 19..<25)
    #expect(pattern.firstMatch(in: text, within: 0..<25, backwards: true) == 19..<25)
    #expect(pattern.firstMatch(in: text, within: 0..<24, backwards: true) == 4..<10)
    #expect(pattern.firstMatch(in: text, within: 0..<9, backwards: true) == nil)
  }

  @Test func aMatchWithinAWordIsPassedOverFromEitherEnd() throws {
    let pattern = try #require(SearchPattern(text: "a", matchingType: .fullWord))

    #expect(pattern.firstMatch(in: "ab a", within: 0..<4, backwards: false) == 3..<4)
    #expect(pattern.firstMatch(in: "a ab", within: 0..<4, backwards: true) == 0..<1)
  }

  @Test func aWordMatchStaysWithinOneWordAsADoubleClickSelectsIt() throws {
    let text = "foo bar (foo) foo. x.foo ... 日本語の本 語 語彙"
    let counts: [(String, NSTextFinder.MatchingType, Int)] = [
      (" foo", .startsWith, 0), ("foo ", .startsWith, 0), ("foo bar", .fullWord, 0),
      ("()", .fullWord, 0), (".", .fullWord, 4), ("foo.", .startsWith, 0),
      ("x.foo", .fullWord, 1), ("語", .fullWord, 1), ("語", .startsWith, 2),
      ("日本", .startsWith, 1), ("日本", .fullWord, 0), ("日本語", .fullWord, 1),
    ]
    for (needle, matchingType, count) in counts {
      let pattern = try #require(SearchPattern(text: needle, matchingType: matchingType))
      #expect(pattern.matchCount(in: text) == count, "\(needle) \(matchingType.rawValue)")
    }
  }
}
