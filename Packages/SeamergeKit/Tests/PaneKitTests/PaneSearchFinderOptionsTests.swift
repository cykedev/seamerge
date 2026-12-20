import AppKit
import Testing

@testable import PaneKit

/// The options of the find bar as the search over the panes serves them, Ignore Case and how a
/// match stands to the words around it, and where Find Next goes after the last match, as the
/// user guide names them.
///
/// Wrap Around is not set here: the find pasteboard has no public key for it, so the tests hold
/// only what Find Next does as the bar starts.
///
/// The find bar keeps its search text and options on the find pasteboard of the system, which
/// is how these tests set them, and Find Next goes through the matches with them. These tests
/// belong to the tests of the finder, which run one after the other: the find pasteboard is one
/// for the whole system.
extension PaneSearchFinderTests {
  @Test func ignoreCaseFindsEveryCaseAndMatchingCaseOnlyTheSame() async {
    await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      let key = NSPasteboard.PasteboardType.TextFinderOptionKey.textFinderCaseInsensitiveKey

      let ignoringCase = findNext("NEEDLE", options: [key.rawValue: true], in: panes)
      let matchingCase = findNext("NEEDLE", options: [key.rawValue: false], in: panes)
      let sameCase = findNext("needle", options: [key.rawValue: false], in: panes)

      #expect(ignoringCase.count == 7)
      #expect(matchingCase.isEmpty)
      #expect(sameCase == ignoringCase)
    }
  }

  @Test func containsFindsPartsOfWordsWhereStartsWithAndFullWordDoNot() async {
    await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      let key = NSPasteboard.PasteboardType.TextFinderOptionKey.textFinderMatchingTypeKey
      let searches: [(String, NSTextFinder.MatchingType, Int)] = [
        ("eedl", .contains, 7), ("eedl", .startsWith, 0), ("eedl", .fullWord, 0),
        ("needl", .startsWith, 7), ("needl", .fullWord, 0), ("needle", .fullWord, 7),
      ]

      for (needle, matching, count) in searches {
        let found = findNext(needle, options: [key.rawValue: matching.rawValue], in: panes)
        #expect(found.count == count, "\(needle) \(matching.rawValue)")
      }
    }
  }

  @Test func findNextGoesOnFromTheFirstMatchAfterTheLast() async {
    await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }

      let places = findNext("needle", options: [:], times: 9, in: panes)

      #expect(Set(places.prefix(7)).count == 7)
      #expect(Array(places.suffix(2)) == Array(places.prefix(2)))
    }
  }

  /// The places of the matches of `needle` that Find Next reaches, at most `times` times, from
  /// the start of A with the find bar open and `needle` and `options` on the find pasteboard,
  /// in the order it reaches them; without `times`, until it comes back to the first.
  private func findNext(
    _ needle: String, options: [String: Any], times: Int? = nil, in panes: SearchPanes
  ) -> [String] {
    let pasteboard = NSPasteboard(name: .find)
    pasteboard.clearContents()
    pasteboard.setString(needle, forType: .string)
    pasteboard.setPropertyList(options, forType: .findPanelSearchOptions)
    panes.search.perform(.showFindInterface)
    defer { panes.search.perform(.hideFindInterface) }
    panes.window.makeFirstResponder(panes.a.documentView)
    panes.a.documentView.setSelectedRange(NSRange(location: 0, length: 0))
    var places: [String] = []
    for _ in 0..<(times ?? 100) {
      let revealed = panes.observer.revealed.count
      panes.search.perform(.nextMatch)
      guard panes.observer.revealed.count > revealed, let match = panes.observer.revealed.last
      else { break }
      let place = "\(panes.name(of: match.pane)) \(match.range)"
      if times == nil, places.first == place { break }
      places.append(place)
    }
    return places
  }
}
