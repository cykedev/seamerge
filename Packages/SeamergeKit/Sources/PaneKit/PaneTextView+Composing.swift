import AppKit

extension PaneTextView {
  /// Marks `string` as the text that an input method composes.
  ///
  /// At a preview or over one, the string is typed first and marked where it came to stand, so
  /// that composed text goes where typed text goes and is taken back with what it replaced.
  ///
  /// The editing delegate may answer an edit there with others, around the preview. The text view
  /// would take that for a refusal and leave the marked text as typed, so that the next one came
  /// after it rather than in its place.
  override func setMarkedText(
    _ string: Any, selectedRange: NSRange, replacementRange: NSRange
  ) {
    let replaced =
      replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
    guard !hasMarkedText(), needsTypingBeforeMarking(over: replaced) else {
      super.setMarkedText(
        string, selectedRange: selectedRange, replacementRange: replacementRange)
      return
    }
    guard let typed = type(string, over: replaced) else {
      inputContext?.discardMarkedText()
      return
    }
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: typed)
  }

  /// Whether text that an input method is about to mark in the place of `range` has to be typed
  /// there first.
  private func needsTypingBeforeMarking(over range: NSRange) -> Bool {
    guard isEditable, let range = Range(range) else { return false }
    return previewSpans.contains {
      $0.lowerBound <= range.upperBound && range.lowerBound <= $0.upperBound
    }
  }

  /// Puts `string` in the place of `range` as if the user typed it, and returns where it stands
  /// then, or `nil` if it was not typed: where the range reaches behind a collapsed run, which the
  /// first key only expands, or where the editing delegate refuses.
  private func type(_ string: Any, over range: NSRange) -> NSRange? {
    let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
    let version = textVersion.value
    lastReportedEdit = nil
    insertText(text, replacementRange: range)
    guard textVersion.value != version else { return nil }
    // The last of the edits that carry out one of the user puts in its text. An owner that
    // changed the rows itself reports none and leaves the insertion point after the text.
    let start = lastReportedEdit?.range.lowerBound ?? selectedRange().location - text.utf16.count
    return NSRange(location: start, length: text.utf16.count)
  }
}
