import AppKit
import MergeModel

/// The merge of images: choosing a file as the result and taking the choice back.
extension SessionWindowController {
  /// The commands that have an effect in a merge of images, as far as their requirements hold:
  /// those that choose a file as the result, take the choice back and leave the file
  /// unresolved, and while the images show those that zoom them, couple and arrange their panes,
  /// hide the base, open a file in an editor and show the details of a side.
  static let commandsOfImageMerges: Set<SessionCommand> = [
    .useA, .useBase, .useB, .resetChange, .leaveUnresolved, .toggleFooter,
    .zoomIn, .zoomOut, .actualSize, .zoomToFit, .toggleScrollSynchronization, .showAlignedLines,
    .showConnectedSides, .toggleBase, .openInEditor, .showDetails, .nextPane, .previousPane,
  ]

  /// The commands that act on the images the window shows: those of a merge of images, or those
  /// of a comparison.
  var commandsOfShownImages: Set<SessionCommand> {
    imageMerge == nil ? Self.commandsOfImages : Self.commandsOfImageMerges
  }

  /// Whether `command` can have an effect in a merge of images, or `nil` for a command of the
  /// images that its requirement decides.
  ///
  /// A file can be chosen unless it is chosen already.
  func validityInImageMerge(of command: SessionCommand) -> Bool? {
    guard let imageMerge, Self.commandsOfImageMerges.contains(command) else { return false }
    switch command {
    case .useA, .useBase, .useB:
      guard let role = command.chosenRoles?.first else { return false }
      return imageMerge.roles.contains(role) && imageMerge.chosen != role
        && saves.state != .asking
    case .resetChange:
      return imageMerge.chosen != nil && saves.state != .asking
    case .leaveUnresolved:
      return context.waitingCaller != nil && saves.state == .idle
    case .toggleFooter:
      return true
    default:
      return phase.images == nil ? false : nil
    }
  }

  /// Chooses the file that `command`, Use A, Use Base or Use B, names as the result.
  func chooseImage(by command: SessionCommand) {
    guard canPerform(command), let role = command.chosenRoles?.first else { return }
    setImageChoice(role, named: command.undoName ?? command.title)
  }

  /// Takes the choice back, which opens the conflict again.
  func resetImageChoice() {
    guard canPerform(.resetChange) else { return }
    setImageChoice(nil, named: SessionCommand.resetChange.undoName ?? "")
  }

  /// Makes `role` the chosen file, or none for `nil`, as a step of undo named `name` that brings
  /// back the choice before, shows it and tells VoiceOver.
  private func setImageChoice(_ role: Role?, named name: String) {
    guard var imageMerge, imageMerge.chosen != role else { return }
    let previous = imageMerge.chosen
    imageMerge.chosen = role
    self.imageMerge = imageMerge
    sessionUndoManager.registerUndo(withTarget: self) { controller in
      controller.setImageChoice(previous, named: name)
    }
    sessionUndoManager.setActionName(name)
    showImageInfoInHeaders()
    stateDidChange()
    let count = SessionToolbar.countText(toolbarCount)
    guard let role else {
      presentation.announce(count)
      return
    }
    let outcome = ResultChoiceButton.chosenTitle(of: role)
    presentation.announce(
      String(
        localized: "\(outcome). \(count)", bundle: .module,
        comment: "VoiceOver after a decision, such as Chosen: B. 2 Conflicts Left."))
  }
}
