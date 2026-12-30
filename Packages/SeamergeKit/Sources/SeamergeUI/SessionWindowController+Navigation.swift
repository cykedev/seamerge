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
    if let index = fileIndex(beyond: jump) {
      showFile(at: index, landingOn: jump == .nextChange ? .firstChange : .lastChange)
      return
    }
    if let images = phase.images {
      jumpToChange(of: images, by: jump)
      return
    }
    if let hex = phase.hex {
      jumpToChange(of: hex, by: jump)
      return
    }
    guard let block = presentation.navigation.target(of: jump) else { return }
    presentation.jump(to: block)
    presentation.announcePlace(ofBlock: block)
  }

  /// Brings the change of `images` that `jump` lands on to the middle of the panes, zoomed in
  /// on it, gliding there unless the user asks for less motion, and names it for VoiceOver.
  private func jumpToChange(of images: ImagePanes, by jump: BlockNavigation.Jump) {
    guard let index = images.navigation.target(of: jump) else { return }
    images.showChange(
      index, focused: focusedImageSide?.view,
      glides: !displayOptions.reducesMotion && window?.isVisible == true)
    stateDidChange()
    if let name = images.changes?.spokenName(of: index) {
      presentation.announce(name)
    }
  }

  /// Where the jumps of the Go menu lead: through the blocks of the lines, or through the
  /// changes of the images or bytes that the window shows in their place.
  var navigation: BlockNavigation {
    phase.images?.navigation ?? phase.hex?.navigation ?? presentation.navigation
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
