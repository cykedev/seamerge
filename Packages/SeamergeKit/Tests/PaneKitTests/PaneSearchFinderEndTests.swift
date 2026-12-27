import AppKit
import Testing

@testable import PaneKit

/// The pattern of the find bar against the finder itself, and the ends of the matches: whether
/// the selection is at the last or the first match, and the first and the last match found from
/// the ends of the panes.
///
/// These tests belong to the tests of the finder, which run one after the other: the find
/// pasteboard, which holds the search text and the options, is one for the whole system.
extension PaneSearchFinderTests {
  /// Words that the options of the finder tell apart: case, composed characters, ligatures, the
  /// words a double-click selects, marks, spaces and Japanese.
  static let wordsOfEveryKind = [
    "needle needles _needle needle_ xneedle 1needle needle1 needle.x (needle) NEEDLE Needle",
    "needleNeedle needle-needle café cafe CAFÉ Café cafe\u{301} straße STRASSE strasse",
    "ﬁne fine $needle @needle needle's x.needle needle_x needle",
    "foo bar foo(bar) (foo) x.foo foo. a a ab foo  bar _foo foo_ foo's",
    "日本語の本 語 語彙 東京都 漢字かな交じり文 カタカナ",
    "() [] ... -- foo-bar foo123 123foo ÄÖÜ äöü über naïve",
  ].joined(separator: "\n")

  @Test func patternFindsWhatTheFinderFindsWithEveryOption() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.a.content = PaneContent(text: Self.wordsOfEveryKind, lineNumbers: [0, 1, 2, 3, 4, 5])
      panes.search.sections = [PaneSearch.Section(pane: panes.a, rows: 0..<6)]
      typealias Key = NSPasteboard.PasteboardType.TextFinderOptionKey
      let types: [NSTextFinder.MatchingType] = [.contains, .startsWith, .fullWord]
      let needles = [
        "needle", "NEEDLE", "café", "strasse", "fi", "needle_", "_needle", "edl", " foo", "foo ",
        "()", "語", "日本", "foo bar", "a a", "foo(", ".", "foo.", "x.foo", "カタ", "foo-bar",
        "123", "über", "_foo", "漢字", "  ",
      ]
      for needle in needles {
        for ignoresCase in [true, false] {
          for matchingType in types {
            let options: [String: Any] = [
              Key.textFinderCaseInsensitiveKey.rawValue: ignoresCase,
              Key.textFinderMatchingTypeKey.rawValue: matchingType.rawValue,
            ]
            let pattern = try #require(
              SearchPattern(
                text: needle, ignoresCase: ignoresCase, matchingType: matchingType))
            let found = panes.allMatchesOfFindNext(needle, options: options)
            let text = panes.search.string as NSString
            var expected: [Range<Int>] = []
            var start = 0
            while let match = pattern.firstMatch(
              in: text, within: start..<text.length, backwards: false)
            {
              expected.append(match)
              start = match.upperBound
            }
            #expect(
              found == expected, "\(needle), ignoring case \(ignoresCase), \(matchingType.rawValue)"
            )
          }
        }
      }
    }
  }

  @Test func patternIsTheTextOfTheOpenBarElseOfTheFindPasteboardWithItsOptions() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      let pasteboard = NSPasteboard(name: .find)
      typealias Key = NSPasteboard.PasteboardType.TextFinderOptionKey
      pasteboard.clearContents()
      pasteboard.setString("tail", forType: .string)
      pasteboard.setPropertyList(
        [Key.textFinderMatchingTypeKey.rawValue: NSTextFinder.MatchingType.fullWord.rawValue],
        forType: .findPanelSearchOptions)
      #expect(panes.search.pattern?.text == "tail")
      #expect(panes.search.pattern?.matchingType == .fullWord)

      panes.search.perform(.showFindInterface)
      try enter("pre needle", into: try findField(of: panes.search), in: panes.window)
      #expect(panes.search.pattern?.text == "pre needle")

      try enter("", into: try findField(of: panes.search), in: panes.window)
      #expect(panes.search.pattern == nil)
      panes.search.perform(.hideFindInterface)
    }
  }

  @Test func selectionIsAtTheEndExactlyWhereFindNextGoesRound() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      let pattern = try #require(SearchPattern(text: "needle"))
      let order = panes.allMatchesOfFindNext("needle", options: [:])
      #expect(order.count == 7)
      panes.search.perform(.showFindInterface)
      defer { panes.search.perform(.hideFindInterface) }

      for forward in [true, false] {
        var atEnd: [Bool] = []
        var wentRound: [Bool] = []
        for index in order.indices {
          panes.select(order[index])
          atEnd.append(panes.search.isSelectionAtEnd(of: pattern, forward: forward))
          panes.search.perform(forward ? .nextMatch : .previousMatch)
          let next = try #require(panes.searchRangeOfTheSelection())
          wentRound.append(
            forward
              ? next.lowerBound <= order[index].lowerBound
              : next.lowerBound >= order[index].lowerBound)
        }
        #expect(atEnd == wentRound, "forward \(forward)")
        #expect(atEnd.filter(\.self).count == 1, "forward \(forward)")
        #expect(forward ? atEnd.last == true : atEnd.first == true)
      }
    }
  }

  @Test func selectionPastTheLastMatchAndPanesWithoutMatchesAreAtTheEnd() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      let needle = try #require(SearchPattern(text: "needle"))
      let absent = try #require(SearchPattern(text: "thread"))

      panes.window.makeFirstResponder(panes.result.documentView)
      panes.result.documentView.setSelectedRange(NSRange(location: 40, length: 0))
      #expect(panes.search.isSelectionAtEnd(of: needle, forward: true))
      #expect(!panes.search.isSelectionAtEnd(of: needle, forward: false))
      #expect(panes.search.isSelectionAtEnd(of: absent, forward: true))
      #expect(panes.search.isSelectionAtEnd(of: absent, forward: false))
    }
  }

  @Test func firstAndLastMatchAreFoundFromTheEndsOfThePanesWhereverTheSelectionIs()
    async throws
  {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      let order = panes.allMatchesOfFindNext("needle", options: [:])
      let first = try #require(order.first)
      let last = try #require(order.last)
      panes.search.perform(.showFindInterface)
      defer { panes.search.perform(.hideFindInterface) }

      panes.select(order[3])
      panes.search.findFirstMatch(forward: true)
      #expect(panes.searchRangeOfTheSelection() == first)
      #expect(panes.observer.revealed.last.map { panes.name(of: $0.pane) } == "A")
      #expect(panes.window.firstResponder === panes.a.documentView)

      panes.select(order[3])
      panes.search.findFirstMatch(forward: false)
      #expect(panes.searchRangeOfTheSelection() == last)
      #expect(panes.observer.revealed.last.map { panes.name(of: $0.pane) } == "Result")
      #expect(panes.window.firstResponder === panes.result.documentView)
    }
  }
}

extension PaneSearchFinderTests {
  @Test func matchesOfTextShownAnewAreFoundAgainOnlyWithTheFocusInTheSearchField() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      let field = try findField(of: panes.search)
      try enter("needle", into: field, in: panes.window)
      await panes.observer.waitForMatches {
        panes.search.matchesAreCurrent && panes.search.matchCount == 7
      }
      let editor = try #require(panes.window.firstResponder as? NSTextView)
      editor.setSelectedRange(NSRange(location: 2, length: 0))

      panes.a.content = PaneContent(text: "x needle\nneedle", lineNumbers: [0, 1])
      panes.search.sections = [PaneSearch.Section(pane: panes.a, rows: 0..<2)]
      #expect(!panes.search.matchesAreCurrent)
      #expect(panes.search.findMatchesAgain())
      await panes.observer.waitForMatches {
        panes.search.matchesAreCurrent && panes.search.matchCount == 2
      }

      #expect(panes.window.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: 2, length: 0))
      panes.window.makeFirstResponder(panes.a.documentView)
      #expect(!panes.search.findMatchesAgain())
      #expect(panes.window.firstResponder === panes.a.documentView)
      panes.search.perform(.hideFindInterface)
    }
  }

  /// With the focus outside the search field, where the finder marks nothing, Find Next and
  /// Find Previous mark the matches of a text shown anew.
  @Test(arguments: [NSTextFinder.Action.nextMatch, .previousMatch])
  func findCommandMarksTheMatchesOfTextShownAnewWithTheFocusElsewhere(
    action: NSTextFinder.Action
  ) async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      let field = try findField(of: panes.search)
      try enter("needle", into: field, in: panes.window)
      await panes.observer.waitForMatches {
        panes.search.matchesAreCurrent && panes.search.matchCount == 7
      }
      panes.window.makeFirstResponder(panes.a.documentView)
      panes.a.content = PaneContent(text: "x needle\nneedle", lineNumbers: [0, 1])
      panes.search.sections = [PaneSearch.Section(pane: panes.a, rows: 0..<2)]
      #expect(!panes.search.matchesAreCurrent)

      panes.search.perform(action)
      await panes.observer.waitForMatches { panes.search.matchesAreCurrent }

      #expect(panes.search.matches.map(\.range) == [2..<8, 9..<15])
      #expect(panes.window.firstResponder === panes.a.documentView)
      panes.search.perform(.hideFindInterface)
      #expect(panes.search.matches.isEmpty)
    }
  }
}

extension SearchPanes {
  /// The ranges in the search text of the matches of `needle` that Find Next reaches with
  /// `options` from the start of A until it comes back to the first, in order, with the find bar
  /// open for the while.
  func allMatchesOfFindNext(_ needle: String, options: [String: Any]) -> [Range<Int>] {
    let pasteboard = NSPasteboard(name: .find)
    pasteboard.clearContents()
    pasteboard.setString(needle, forType: .string)
    pasteboard.setPropertyList(options, forType: .findPanelSearchOptions)
    search.perform(.showFindInterface)
    defer { search.perform(.hideFindInterface) }
    window.makeFirstResponder(a.documentView)
    a.documentView.setSelectedRange(NSRange(location: 0, length: 0))
    var found: [Range<Int>] = []
    for _ in 0..<1_000 {
      let revealed = observer.revealed.count
      search.perform(.nextMatch)
      guard observer.revealed.count > revealed, let range = searchRangeOfTheSelection(),
        found.first != range
      else { break }
      found.append(range)
    }
    return found
  }

  /// Selects `range` of the search text in its pane, which takes the focus.
  func select(_ range: Range<Int>) {
    let text = search.searchText()
    guard let place = text.paneRange(of: range) else { return }
    let pane = search.panes[place.pane]
    window.makeFirstResponder(pane.documentView)
    pane.documentView.setSelectedRange(NSRange(place.range))
  }

  /// The selection that Find Next starts from, in the search text.
  func searchRangeOfTheSelection() -> Range<Int>? {
    Range(search.firstSelectedRange)
  }
}
