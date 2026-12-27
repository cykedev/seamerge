import AppKit

/// Where the selection stands among the matches, and the first and the last match: what a search
/// over several texts needs to go on in the next text once Find Next reaches the last match of
/// the panes, rather than going round to their first.
extension PaneSearch {
  /// What Find Next searches for: the text of the find bar while it shows, else that of the find
  /// pasteboard, which the finder searches for then, with the options that the finder keeps on
  /// the find pasteboard; `nil` while there is no text, or a text with a line break.
  package var pattern: SearchPattern? {
    let pasteboard = NSPasteboard(name: .find)
    let text =
      findBar.isFindBarVisible ? findBar.searchText : pasteboard.string(forType: .string) ?? ""
    return SearchPattern(
      text: text,
      findPasteboardOptions: pasteboard.propertyList(forType: .findPanelSearchOptions)
        as? [String: Any])
  }

  /// Whether the selection that Find Next starts from is at or past the last match of `pattern`,
  /// or, if not `forward`, the selection that Find Previous starts from is at or before the first:
  /// no match follows it, or precedes it, so that the finder would go round to the other end of
  /// the panes; also where the panes hold no match at all.
  ///
  /// Find Next goes on from the end of the selection, Find Previous from its start.
  package func isSelectionAtEnd(of pattern: SearchPattern, forward: Bool) -> Bool {
    let text = searchText()
    let selection = firstSelectedRange
    let searched = forward ? NSMaxRange(selection)..<text.length : 0..<selection.location
    return pattern.firstMatch(in: text.string as NSString, within: searched, backwards: !forward)
      == nil
  }

  /// Selects the first match from the start of the panes, or the last from their end if not
  /// `forward`, as Find Next or Find Previous does, and brings it into view; the focus goes
  /// along to its pane from another pane of the search.
  package func findFirstMatch(forward: Bool) {
    startingSelection = NSRange(location: forward ? 0 : searchText().length, length: 0)
    defer { startingSelection = nil }
    perform(forward ? .nextMatch : .previousMatch)
  }

  /// Has the finder find and mark the matches of the panes again, as it does once the user types,
  /// while the find bar shows with the focus in its search field; tells whether it does.
  ///
  /// The finder searches as the user types only when the search text changes, so that it marks
  /// no match in text that the panes show anew, as another file. Opening the find bar anew
  /// searches again; it would take the focus and select the search text, so it is done only
  /// while the search field has the focus, and the selection of the field stays as it was. With
  /// the focus elsewhere, Find Next and Find Previous mark the matches themselves.
  package func findMatchesAgain() -> Bool {
    guard findBar.isFindBarVisible, findBar.holdsSearchFocus,
      let editor = findBar.window?.firstResponder as? NSTextView
    else { return false }
    let selection = editor.selectedRange()
    perform(.showFindInterface)
    (findBar.window?.firstResponder as? NSTextView)?.setSelectedRange(selection)
    return true
  }

  /// Whether the text in the find bar occurs nowhere in the panes, found out away from the main
  /// actor: a search whose finder has handed over no matches may still be under way.
  package func findsNothing() async -> Bool {
    guard let pattern else { return true }
    return await !Self.occurs(pattern, in: searchText())
  }

  @concurrent
  private static func occurs(_ pattern: SearchPattern, in text: SearchText) async -> Bool {
    pattern.occurs(in: text.string)
  }
}
