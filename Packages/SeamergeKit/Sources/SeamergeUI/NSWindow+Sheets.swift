import AppKit

extension NSWindow {
  /// Ends every sheet of the window, and those on top of them, as Cancel does: as no answer to what
  /// the sheet asks.
  ///
  /// A window that closes takes its sheets along without ending them, and whoever waits for the
  /// answer would wait for good.
  func cancelSheets() {
    for sheet in sheets.reversed() {
      sheet.cancelSheets()
      endSheet(sheet, returnCode: .cancel)
    }
  }
}
