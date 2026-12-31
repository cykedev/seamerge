import AppKit
import Testing

@testable import PaneKit

/// Replace and Replace & Find in the find bar change matches of the search alone: with anything
/// else selected, or only an insertion point, they select the next match first.
///
/// The result reads "needle", a preview, "pre ", a preview, " post" and "end needle"; its matches
/// lie at 0..<6 and 34..<40. The finder asks for the selection whatever it holds, so these tests
/// go through the finder; they belong to its tests, which run one after the other.
extension PaneSearchFinderTests {
  /// A search under way in all panes shows its match in another pane, here the first of A; the
  /// field for replacing limits the search to the result, which had no match selected.
  @Test func fieldForReplacingSelectsTheNextMatchOfTheResult() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.result.documentView.setSelectedRange(NSRange(location: 28, length: 0))
      hold("needle")
      panes.search.perform(.showFindInterface)
      await panes.observer.waitForMatches { panes.search.matches.count == 7 }

      panes.search.scope = .pane(panes.result)
      panes.search.perform(.showReplaceInterface)

      #expect(panes.result.documentView.selectedRange() == NSRange(location: 34, length: 6))
      try replace(.replace, with: "pin", in: panes)
      #expect(panes.result.documentView.string == "needle\nneedle\npre needle post\nend pin")
    }
  }

  /// Opening the bar for replacing with the text of an earlier search is no search yet, and
  /// leaves the selection where the user put it.
  @Test func openingTheBarForReplacingLeavesTheSelection() async {
    await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      open(replacing: "needle", from: NSRange(location: 28, length: 0), in: panes)
      #expect(panes.result.documentView.selectedRange() == NSRange(location: 28, length: 0))
    }
  }

  @Test(
    arguments: [NSTextFinder.Action.replace, .replaceAndFind],
    [
      // The insertion point, before and after the last match, and text that is no match.
      (NSRange(location: 28, length: 0), 34), (NSRange(location: 40, length: 0), 0),
      (NSRange(location: 30, length: 3), 34), (NSRange(location: 1, length: 3), 34),
    ])
  func selectionThatIsNoMatchIsNotReplacedButTheNextMatchSelected(
    action: NSTextFinder.Action, place: (selection: NSRange, match: Int)
  ) async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      open(replacing: "needle", from: place.selection, in: panes)

      try replace(action, with: "pin", in: panes)
      #expect(panes.result.documentView.string == SearchPanes.resultText)
      #expect(panes.editor.asked.isEmpty)
      #expect(
        panes.result.documentView.selectedRange() == NSRange(location: place.match, length: 6))

      try replace(action, with: "pin", in: panes)
      #expect(
        panes.editor.asked == [PaneEdit(range: place.match..<place.match + 6, text: "pin")])
    }
  }

  @Test func matchIsWhatTheOptionsOfTheSearchSay() async throws {
    try await FindPasteboard.preserving {
      typealias Key = NSPasteboard.PasteboardType.TextFinderOptionKey
      let word = NSTextFinder.MatchingType.fullWord.rawValue
      let searches: [(String, [String: Any], replaces: Bool)] = [
        ("NEEDLE", [Key.textFinderCaseInsensitiveKey.rawValue: true], true),
        ("NEEDLE", [Key.textFinderCaseInsensitiveKey.rawValue: false], false),
        ("needl", [Key.textFinderMatchingTypeKey.rawValue: word], false),
        ("needle", [Key.textFinderMatchingTypeKey.rawValue: word], true),
      ]
      for (needle, options, replaces) in searches {
        let panes = SearchPanes()
        defer { panes.window.close() }
        var beeps = 0
        panes.search.beep = { beeps += 1 }
        let selection = NSRange(location: 34, length: needle.utf16.count)
        open(replacing: needle, options: options, from: selection, in: panes)

        try replace(.replace, with: "pin", in: panes)

        #expect(panes.editor.asked.count == (replaces ? 1 : 0), "\(needle) \(options)")
        #expect(beeps == (replaces ? 0 : 1), "\(needle) \(options)")
      }
    }
  }

  @Test(arguments: [NSTextFinder.Action.replace, .replaceAndFind])
  func beepTellsThatThereIsNoMatchToReplace(action: NSTextFinder.Action) async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      var beeps = 0
      panes.search.beep = { beeps += 1 }
      // "alpha" occurs in A alone.
      let selection = NSRange(location: 28, length: 0)
      open(replacing: "alpha", from: selection, in: panes)

      try replace(action, with: "pin", in: panes)

      #expect(beeps == 1)
      #expect(panes.result.documentView.string == SearchPanes.resultText)
      #expect(panes.result.documentView.selectedRange() == selection)
      #expect(panes.editor.undoManager?.canUndo == false)
    }
  }

  /// Opens the find bar for replacing `needle` in the result, with `options` as the finder keeps
  /// them, once `selection` is selected there.
  private func open(
    replacing needle: String, options: [String: Any] = [:], from selection: NSRange,
    in panes: SearchPanes
  ) {
    hold(needle, options: options)
    panes.result.documentView.setSelectedRange(selection)
    panes.search.scope = .pane(panes.result)
    panes.search.perform(.showReplaceInterface)
  }

  /// Carries out `action` with `replacement` in the field for replacing.
  private func replace(
    _ action: NSTextFinder.Action, with replacement: String, in panes: SearchPanes
  ) throws {
    let bar = try #require(panes.search.findBar.findBarView)
    let fields = Self.views(in: bar).compactMap { $0 as? NSTextField }
    try #require(fields.first { !($0 is NSSearchField) && $0.isEditable }).stringValue = replacement
    panes.search.perform(action)
  }

  /// Puts `needle` and `options` on the find pasteboard, which the find bar opens with.
  private func hold(_ needle: String, options: [String: Any] = [:]) {
    let pasteboard = NSPasteboard(name: .find)
    pasteboard.clearContents()
    pasteboard.setString(needle, forType: .string)
    pasteboard.setPropertyList(options, forType: .findPanelSearchOptions)
  }
}
