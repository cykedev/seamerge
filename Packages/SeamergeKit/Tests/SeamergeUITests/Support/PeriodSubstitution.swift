import AppKit
import ObjectiveC

/// The setting “Add period with double-space” of the system, as if it were on.
///
/// The input context of the active app carries it out, before it types the second space, and a
/// test process is never active. A stand-in for the method through which every key reaches the
/// input context does what that does: a space after a space becomes a period and a space.
///
/// Each test target that needs it has a copy of this file.
@MainActor
enum PeriodSubstitution {
  /// Runs `body` with the setting on.
  static func turnedOn(during body: () throws -> Void) rethrows {
    exchange()
    defer { exchange() }
    try body()
  }

  /// Presses the keys of `text` one after the other, each handed to `handle`: how a view or a
  /// window takes a key.
  static func press(_ text: String, handle: (NSEvent) -> Void) {
    for character in text {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, characters: String(character),
        charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: 0)
      if let event {
        handle(event)
      }
    }
  }

  private static func exchange() {
    guard
      let original = class_getInstanceMethod(
        NSTextInputContext.self, #selector(NSTextInputContext.handleEvent(_:))),
      let standIn = class_getInstanceMethod(
        NSTextInputContext.self, #selector(NSTextInputContext.handleEventWithPeriods(_:)))
    else {
      preconditionFailure("NSTextInputContext has no method to exchange")
    }
    method_exchangeImplementations(original, standIn)
  }
}

extension NSTextInputContext {
  @MainActor @objc fileprivate func handleEventWithPeriods(_ event: NSEvent) -> Bool {
    guard let view = client as? NSTextView, let typed = event.characters else { return false }
    let selection = view.selectedRange()
    let start = selection.location - 1
    if typed == " ", start >= 0,
      (view.string as NSString).substring(with: NSRange(location: start, length: 1)) == " "
    {
      view.insertText(
        ". ", replacementRange: NSRange(location: start, length: selection.length + 1))
    } else {
      view.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    return true
  }
}
