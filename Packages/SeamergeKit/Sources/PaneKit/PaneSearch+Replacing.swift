import AppKit

/// Which text Replace takes the place of: a match alone, which it selects first where the
/// selection is none.
///
/// The finder itself replaces whatever is selected, and puts the replacement at the insertion
/// point where nothing is. The search goes through all panes until it replaces, and its match may
/// lie in another pane than the one that text is replaced in, which then has no match selected.
extension PaneSearch {
  /// Whether `range` of the search text is a match of what the find bar searches for, with its
  /// options.
  func isMatch(_ range: NSRange) -> Bool {
    guard let pattern, let range = Range(range) else { return false }
    let string = searchText().string as NSString
    return pattern.firstMatch(in: string, within: range, backwards: false) == range
  }

  /// Selects the next match from the selection and brings it into view, as Find Next does; tells
  /// whether there is one.
  @discardableResult
  func selectNextMatch() -> Bool {
    guard let pattern, pattern.occurs(in: searchText().string) else { return false }
    perform(.nextMatch)
    return true
  }
}
