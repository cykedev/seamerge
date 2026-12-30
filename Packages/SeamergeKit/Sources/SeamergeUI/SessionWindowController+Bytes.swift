import AppKit
import MergeModel
import PaneKit

/// Copying the bytes that the user selected.
extension SessionWindowController {
  /// The bytes of the window with the side that has the keyboard focus, or `nil` while none has.
  var focusedBytes: (hex: HexPanes, side: Side)? {
    guard let hex = phase.hex, let side = focusedHexSide.flatMap({ Side($0.role) }) else {
      return nil
    }
    return (hex, side)
  }

  /// Copies the selected bytes of the pane with the focus: as hexadecimal digits, or as the text
  /// that they stand for if they were selected as characters.
  ///
  /// Of a file that another app changed since, it copies nothing, which sounds, and the window
  /// compares it anew.
  @objc func copy(_ sender: Any?) {
    guard let focused = focusedBytes, focused.hex.canCopySelection(of: focused.side) else { return }
    guard let text = focused.hex.copiedText(of: focused.side) else {
      NSSound.beep()
      return
    }
    copyToPasteboard(text)
  }

  /// Copies the offset of the selected bytes of the pane with the focus, or for several the first
  /// and the last.
  @objc func copyOffset(_ sender: Any?) {
    guard let focused = focusedBytes, let text = focused.hex.copiedOffset(of: focused.side) else {
      return
    }
    copyToPasteboard(text)
  }

  private func copyToPasteboard(_ text: String) {
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
  }

  /// Selects every byte of the pane with the focus.
  public override func selectAll(_ sender: Any?) {
    guard let focused = focusedBytes else { return }
    focused.hex.selectAll(on: focused.side)
    announceSelection(of: focused.hex)
  }

  /// Whether `action`, Copy or Select All, which the panes of lines carry out themselves, has an
  /// effect on bytes; `nil` for any other action.
  func validityBesideBytes(of action: Selector?) -> Bool? {
    switch action {
    case #selector(copy(_:)):
      focusedBytes.map { $0.hex.canCopySelection(of: $0.side) } ?? false
    case #selector(selectAll(_:)):
      focusedBytes.map { ($0.hex.sides.byteCount(of: $0.side) ?? 0) > 0 } ?? false
    default: nil
    }
  }

  private func announceSelection(of hex: HexPanes) {
    if let text = hex.selectionText {
      presentation.announce(text)
    }
  }

  func hexPanesDidMoveSelection(_ panes: HexPanes) {
    announceSelection(of: panes)
  }

  /// Copy and Copy Offset, both disabled while nothing is selected.
  func hexPanes(_ panes: HexPanes, menuForSelectionOf side: Side) -> NSMenu? {
    let menu = NSMenu()
    menu.autoenablesItems = false
    let copy = item(Self.copyTitle, action: #selector(copy(_:)), target: self)
    copy.isEnabled = panes.canCopySelection(of: side)
    let command = SessionCommand.copyOffset
    let copyOffset = item(command.title, action: command.action, target: self)
    copyOffset.isEnabled = panes.copiedOffset(of: side) != nil
    menu.items = [copy, copyOffset]
    return menu
  }
}
