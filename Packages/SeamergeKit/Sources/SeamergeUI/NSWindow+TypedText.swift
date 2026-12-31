import AppKit
import PaneKit

/// The fields of the windows, whose text goes to where every character counts: into a file as the
/// text that replaces a match, into a search or into the pattern of an ignore rule.
extension NSWindow {
  /// Has the field with the focus take the key of `event` as typed, and returns whether that took
  /// care of the key, which nothing else is to see then.
  ///
  /// A window calls this before it hands a key to the view with the focus. Fields type through an
  /// editor of the window or, as those of the find bar, of their own, which each of them sets up
  /// anew when it gets the focus; the editor stays the one of the field, with all it does, and is
  /// told before the first key not to change the text.
  func typesTextOfFieldAsIs(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown, let editor = firstResponder as? NSTextView, editor.isFieldEditor
    else { return false }
    if editor.enabledTextCheckingTypes != 0 {
      editor.turnOffChangesToTypedText()
    }
    return editor.typesSpaceAfterSpace(event)
  }
}
