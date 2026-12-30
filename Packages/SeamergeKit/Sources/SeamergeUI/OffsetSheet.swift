import AppKit

/// The sheet of Go to Offset: a field for an offset or a range, which says what it takes and goes
/// only to bytes that the file has.
@MainActor
final class OffsetSheet: NSObject, NSTextFieldDelegate {
  /// The alert that asks, with the button that goes to the offsets first.
  let alert = NSAlert()
  private let byteCount: Int

  /// The field for the offset.
  let field = NSTextField(string: "")

  /// Creates the sheet for the file `fileName`, which has `byteCount` bytes.
  init(fileName: String, byteCount: Int) {
    self.byteCount = byteCount
    super.init()
    alert.messageText = String(
      localized: "Go to Offset in \(fileName)", bundle: .module,
      comment: "Title of the sheet of Go to Offset, with the side that it goes to, such as main.")
    alert.addButton(
      withTitle: String(localized: "Go", bundle: .module, comment: "Button: jump to the line."))
    alert.addButton(
      withTitle: String(
        localized: "Cancel", bundle: .module, comment: "Button: close the sheet and do nothing."))
    field.placeholderString = String(
      localized: "Offset", bundle: .module, comment: "Placeholder of the field of Go to Offset.")
    field.setAccessibilityLabel(field.placeholderString)
    field.frame.size.width = WindowMetrics.offsetFieldWidth
    field.delegate = self
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    showWhatTheFieldTakes()
  }

  /// The offsets that the field names, or `nil` while it names none that the file has.
  var offsets: Range<Int>? {
    HexText.offsets(in: field.stringValue).flatMap { offsets in
      offsets.upperBound < byteCount ? offsets.lowerBound..<offsets.upperBound + 1 : nil
    }
  }

  /// Asks in a sheet on `window`, and returns the offsets of the bytes that the user names, or `nil`
  /// if the user cancels.
  func ask(in window: NSWindow) async -> Range<Int>? {
    await alert.beginSheetModal(for: window) == .alertFirstButtonReturn ? offsets : nil
  }

  func controlTextDidChange(_ notification: Notification) {
    showWhatTheFieldTakes()
  }

  /// Offers to go only to bytes that the file has, and says what the field takes, or that the file
  /// ends before.
  private func showWhatTheFieldTakes() {
    let liesBeyondTheEnd = HexText.offsets(in: field.stringValue) != nil && offsets == nil
    let text =
      liesBeyondTheEnd
      ? String(
        localized: "The last byte is at \(HexText.number(byteCount - 1)).", bundle: .module,
        comment: "Go to Offset: the offset typed lies beyond the end of the file.")
      : String(
        localized:
          "Hexadecimal, as beside the bytes, such as 0A84 or 0xA84. A range has a dash: 0xA84-0xA8F.",
        bundle: .module,
        comment: "Go to Offset: what the field takes, a hexadecimal number or a range.")
    alert.buttons[0].isEnabled = offsets != nil
    guard text != alert.informativeText else { return }
    alert.informativeText = text
    if liesBeyondTheEnd {
      NSAccessibility.post(
        element: field, notification: .announcementRequested, userInfo: [.announcement: text])
    }
  }
}
