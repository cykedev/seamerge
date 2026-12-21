import AppKit
import Testing

@testable import PaneKit

/// A search that finds nothing is a result like any other: the search tells its delegate at once
/// that its matches are current and that there are none, and the marks of the last search go.
///
/// The finder tells of its matches only as they change; a search that finds nothing after one
/// that found nothing changes nothing, so these tests never wait for the finder to tell.
extension PaneSearchFinderTests {
  @Test func barThatOpensWithATextThatFindsNothingSaysSoAtOnce() async throws {
    await FindPasteboard.preserving {
      let pasteboard = NSPasteboard(name: .find)
      pasteboard.setString("no such text", forType: .string)
      let panes = SearchPanes()
      defer { panes.window.close() }

      panes.search.perform(.showFindInterface)

      #expect(panes.search.matchesAreCurrent)
      #expect(panes.search.matchCount == 0)
      #expect(panes.search.panesWithMatches.isEmpty)
      #expect(panes.observer.changes.map(\.isCurrent) == [true])
      #expect(panes.observer.changes.map(\.count) == [0])
    }
  }

  @Test func eachTextThatFindsNothingIsAResultOfItsOwn() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      // An empty search field searches for nothing.
      #expect(!panes.search.matchesAreCurrent)
      #expect(panes.observer.changes.isEmpty)

      try enter("haystack", into: findField(of: panes.search), in: panes.window)
      #expect(panes.search.matchesAreCurrent)
      try enter("haystacks", into: findField(of: panes.search), in: panes.window)

      #expect(panes.search.matchesAreCurrent)
      #expect(panes.search.matchCount == 0)
      #expect(panes.observer.changes.map(\.isCurrent) == [true, true])
      #expect(panes.observer.changes.map(\.count) == [0, 0])
    }
  }

  /// The user finds a text, clicks into a pane and back into the search field, and types a text
  /// that finds nothing: the finder dropped its matches as the field lost the focus, which the
  /// search keeps, and finds nothing again, which it does not tell.
  @Test func textThatFindsNothingAfterTheFieldLostTheFocusTakesTheMarksAway() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      try enter("needle", into: findField(of: panes.search), in: panes.window)
      await panes.observer.waitForMatches { panes.search.matches.count == 7 }
      panes.window.makeFirstResponder(panes.a.documentView)
      #expect(panes.search.matchCount == 7)
      #expect(!panes.a.textView.searchMatches.isEmpty)

      try enter("needle haystack", into: findField(of: panes.search), in: panes.window)

      expectNoMatchesAreCurrent(in: panes)
    }
  }

  /// The user finds a text, clicks into a pane and back, and gives the same text again: the
  /// finder dropped its matches as the field lost the focus, and the search keeps them.
  @Test func sameTextAfterTheFieldLostTheFocusKeepsItsMatches() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      try enter("needle", into: findField(of: panes.search), in: panes.window)
      await panes.observer.waitForMatches { panes.search.matches.count == 7 }
      panes.window.makeFirstResponder(panes.a.documentView)

      try enter("needle", into: findField(of: panes.search), in: panes.window)

      #expect(panes.search.matchesAreCurrent)
      #expect(panes.search.matchCount == 7)
      #expect(!panes.a.textView.searchMatches.isEmpty)
    }
  }

  /// The user types on in the search field until the text finds nothing: the finder hands over
  /// the result once it has searched.
  @Test func textThatFindsNothingAsTheUserTypesOnTakesTheMarksAway() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      try enter("needle", into: findField(of: panes.search), in: panes.window)
      await panes.observer.waitForMatches { panes.search.matches.count == 7 }

      try typeOn(" haystack", in: panes)
      await panes.observer.waitForMatches { panes.search.matchCount == 0 }

      expectNoMatchesAreCurrent(in: panes)
    }
  }

  /// The finder drops the matches of its last search right before it hands over those of the
  /// next; the search tells only the matches it hands over.
  @Test func searchThatFindsMatchesAfterOneThatFoundSomeIsNeverToldAsFindingNone() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      try enter("needle", into: findField(of: panes.search), in: panes.window)
      await panes.observer.waitForMatches { panes.search.matches.count == 7 }
      let told = panes.observer.changes.count

      try typeOn(" tail", in: panes)
      await panes.observer.waitForMatches { panes.search.matches.count == 1 }

      let changes = panes.observer.changes.dropFirst(told)
      #expect(changes.map(\.count) == [1])
      let allCurrent = changes.allSatisfy { $0.isCurrent }
      #expect(allCurrent)
    }
  }

  /// The user types on before the finder hands over any matches: the matches it hands over
  /// next may belong to either text, so the search takes them for those of neither, and the
  /// same text given again does not keep them, which the finder may have found for the other.
  @Test func matchesHandedOverAfterTheUserTypedOnBelongToNoText() async throws {
    try await FindPasteboard.preserving {
      let panes = SearchPanes()
      defer { panes.window.close() }
      panes.search.perform(.showFindInterface)
      // Two searches begin before the main actor lets the finder hand over anything.
      try enter("needle", into: findField(of: panes.search), in: panes.window)
      try typeOn(" tail", in: panes)
      let told = panes.observer.changes.count

      await panes.observer.waitForMatches { panes.search.matchCount > 0 }

      let handedOver = Array(panes.observer.changes.dropFirst(told))
      #expect(handedOver.map(\.searchText) == [""])
      #expect(panes.search.searchTextOfFound == "")
      panes.window.makeFirstResponder(panes.a.documentView)
      try enter("needle tail", into: findField(of: panes.search), in: panes.window)
      #expect(panes.search.matchCount == 0)
    }
  }

  /// Types `text` at the end of the search field, which holds the focus, as the user types on.
  private func typeOn(_ text: String, in panes: SearchPanes) throws {
    let field = try findField(of: panes.search)
    let editor = try #require(field.currentEditor() as? NSTextView)
    editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
    editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
  }

  /// Records an issue unless the search tells that it found nothing, and no pane shows a match.
  private func expectNoMatchesAreCurrent(
    in panes: SearchPanes, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(panes.search.matchesAreCurrent, sourceLocation: sourceLocation)
    #expect(panes.search.matchCount == 0, sourceLocation: sourceLocation)
    #expect(panes.search.panesWithMatches.isEmpty, sourceLocation: sourceLocation)
    for pane in [panes.a, panes.base, panes.result] {
      #expect(
        pane.textView.searchMatches.isEmpty, "\(panes.name(of: pane))",
        sourceLocation: sourceLocation)
      #expect(
        panes.search.matchRows(in: pane).isEmpty, "\(panes.name(of: pane))",
        sourceLocation: sourceLocation)
    }
    #expect(
      panes.observer.changes.last.map { $0.isCurrent && $0.count == 0 } == true,
      sourceLocation: sourceLocation)
  }
}
