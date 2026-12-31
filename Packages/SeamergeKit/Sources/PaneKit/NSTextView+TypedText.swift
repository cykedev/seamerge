package import AppKit

/// What keeps text as the user types it: macOS changes text to suit prose, which is wrong in the
/// lines of a file.
extension NSTextView {
  /// Turns off everything by which the view would check, change, complete or predict text.
  ///
  /// The settings of the system decide about each of them until the view says otherwise. Whatever
  /// else the text system finds by checking text, such as where a sentence begins that it would
  /// capitalize, goes with the types of checking.
  package func turnOffChangesToTypedText() {
    isAutomaticQuoteSubstitutionEnabled = false
    isAutomaticDashSubstitutionEnabled = false
    isAutomaticTextReplacementEnabled = false
    isAutomaticSpellingCorrectionEnabled = false
    isAutomaticLinkDetectionEnabled = false
    isAutomaticDataDetectionEnabled = false
    isAutomaticTextCompletionEnabled = false
    isContinuousSpellCheckingEnabled = false
    isGrammarCheckingEnabled = false
    smartInsertDeleteEnabled = false
    inlinePredictionType = .no
    mathExpressionCompletionType = .no
    writingToolsBehavior = .none
    enabledTextCheckingTypes = 0
  }

  /// Types the space of `event`, a key pressed in the view, if a space stands before the insertion
  /// point or the selection, and returns whether it did; the view handles any other key as usual.
  ///
  /// With “Add period with double-space” in the settings of the system, the input context would
  /// put a period in the place of the space before, and no property of a text view turns that
  /// off. The key goes to the input method as usual while it composes text and wherever another
  /// character comes before; after a plain space, it types a plain space also where the input
  /// method would type a wide one.
  package func typesSpaceAfterSpace(_ event: NSEvent) -> Bool {
    let selection = selectedRange()
    guard event.characters == " ",
      event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
      isEditable, !hasMarkedText(), selection.location > 0,
      (string as NSString).character(at: selection.location - 1) == 0x20
    else { return false }
    insertText(" ", replacementRange: NSRange(location: NSNotFound, length: 0))
    return true
  }
}
