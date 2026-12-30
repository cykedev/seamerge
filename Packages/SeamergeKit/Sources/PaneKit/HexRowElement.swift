package import AppKit

/// A row of bytes for VoiceOver, framed where the row stands on the screen whenever VoiceOver asks,
/// however far the pane has scrolled since.
///
/// `NSAccessibilityElement` does not take on the protocol that an element of a rotor needs; the row
/// does, with an identifier of its own.
package final class HexRowElement: NSAccessibilityElement, NSAccessibilityElementProtocol {
  /// The index of the row in the grid.
  package let row: Int

  private let screenFrame: @MainActor @Sendable () -> CGRect

  /// Creates the element of `row`, for which VoiceOver says `text`, in `parent`; `screenFrame` tells
  /// where the row stands on the screen.
  init(
    row: Int, text: String, parent: NSView, screenFrame: @escaping @MainActor @Sendable () -> CGRect
  ) {
    self.row = row
    self.screenFrame = screenFrame
    super.init()
    setAccessibilityRole(.staticText)
    setAccessibilityEnabled(true)
    setAccessibilityLabel(text)
    setAccessibilityParent(parent)
  }

  package override func accessibilityFrame() -> NSRect {
    let screenFrame = screenFrame
    // VoiceOver asks for the frame on the main thread.
    return MainActor.assumeIsolated { screenFrame() }
  }

  package override func accessibilityIdentifier() -> String {
    "row-\(row)"
  }
}
