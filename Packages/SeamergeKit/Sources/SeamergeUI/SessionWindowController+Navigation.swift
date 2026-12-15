import AppKit

extension SessionWindowController {
  /// Jumps to the next open conflict.
  @objc func selectNextConflict(_ sender: Any?) {
    jump(.nextOpenConflict)
  }

  /// Jumps to the previous open conflict.
  @objc func selectPreviousConflict(_ sender: Any?) {
    jump(.previousOpenConflict)
  }

  /// Jumps to the next change.
  @objc func selectNextChange(_ sender: Any?) {
    jump(.nextChange)
  }

  /// Jumps to the previous change.
  @objc func selectPreviousChange(_ sender: Any?) {
    jump(.previousChange)
  }

  /// Jumps to the first change.
  @objc func selectFirstChange(_ sender: Any?) {
    jump(.firstChange)
  }

  /// Jumps to the last change.
  @objc func selectLastChange(_ sender: Any?) {
    jump(.lastChange)
  }

  /// Jumps from the current block, an end of a move, to the other end.
  @objc func goToOtherEndOfMove(_ sender: Any?) {
    guard let block = presentation.otherEndOfMove else { return }
    presentation.jump(to: block)
    presentation.announcePlace(ofBlock: block)
  }

  private func jump(_ jump: BlockNavigation.Jump) {
    guard let block = presentation.navigation.target(of: jump) else { return }
    presentation.jump(to: block)
    presentation.announcePlace(ofBlock: block)
  }

  /// What VoiceOver hears for a key of block mode that jumps nowhere, as no block lies in its
  /// direction.
  static func noTargetAnnouncement(of jump: BlockNavigation.Jump) -> String {
    switch jump {
    case .nextOpenConflict:
      String(
        localized: "No next conflict", bundle: .module,
        comment: "VoiceOver: a key that jumps to the next open conflict found none.")
    case .previousOpenConflict:
      String(
        localized: "No previous conflict", bundle: .module,
        comment: "VoiceOver: a key that jumps to the previous open conflict found none.")
    case .nextChange:
      String(
        localized: "No next change", bundle: .module,
        comment: "VoiceOver: a key that jumps to the next change found none.")
    case .previousChange:
      String(
        localized: "No previous change", bundle: .module,
        comment: "VoiceOver: a key that jumps to the previous change found none.")
    case .firstChange, .lastChange:
      String(
        localized: "No changes", bundle: .module,
        comment: "VoiceOver: a key that jumps to the first or last change found no change.")
    }
  }
}
