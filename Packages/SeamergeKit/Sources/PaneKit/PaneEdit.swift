/// A change of a pane's text: a range of the text and the text that replaces it.
package struct PaneEdit: Sendable, Hashable {
  /// The replaced range, in UTF-16 code units.
  package var range: Range<Int>

  /// The text that replaces the range.
  package var text: String

  /// Creates an edit that replaces `range` by `text`.
  package init(range: Range<Int>, text: String) {
    self.range = range
    self.text = text
  }
}

extension [PaneEdit] {
  /// Where the edits changed the text, as ranges of the text after the last of them.
  ///
  /// Each edit applies to the text that those before it left. A range holds the text put in, and
  /// is empty where text only went; edits that touch have one range together. The ranges come in
  /// no particular order.
  package var changedRanges: [Range<Int>] {
    var changed: [Range<Int>] = []
    for edit in self {
      let growth = edit.text.utf16.count - edit.range.count
      var lower = edit.range.lowerBound
      var upper = edit.range.upperBound
      changed = changed.compactMap { range in
        guard range.upperBound >= edit.range.lowerBound else { return range }
        guard range.lowerBound <= edit.range.upperBound else {
          return range.lowerBound + growth..<range.upperBound + growth
        }
        lower = Swift.min(lower, range.lowerBound)
        upper = Swift.max(upper, range.upperBound)
        return nil
      }
      changed.append(lower..<upper + growth)
    }
    return changed
  }
}
