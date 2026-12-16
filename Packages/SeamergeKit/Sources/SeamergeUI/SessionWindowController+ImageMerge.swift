import AppKit
import Foundation
import MergeModel

/// The merge of images: choosing a file as the result, taking the choice back, writing it, and
/// closing the window.
extension SessionWindowController {
  /// The commands that have an effect in a merge of images, as far as their requirements hold:
  /// those that choose a file as the result, take the choice back, save it and leave the file
  /// unresolved, and while the images show those that zoom them, couple and arrange their panes,
  /// hide the base, open a file in an editor and show the details of a side.
  static let commandsOfImageMerges: Set<SessionCommand> = [
    .useA, .useBase, .useB, .resetChange, .save, .saveAndClose, .leaveUnresolved, .toggleFooter,
    .zoomIn, .zoomOut, .actualSize, .zoomToFit, .toggleScrollSynchronization, .toggleBase,
    .openInEditor, .showDetails, .nextPane, .previousPane,
    .showSideBySide, .showHighlight, .toggleChangeSpotlight, .alignTopLeftCorners, .alignCenters,
    .compareExactPixels, .increaseTolerance, .decreaseTolerance,
  ]

  /// The commands that act on the images the window shows: those of a merge of images, or those
  /// of a comparison.
  var commandsOfShownImages: Set<SessionCommand> {
    imageMerge == nil ? Self.commandsOfImages : Self.commandsOfImageMerges
  }

  /// Whether `command` can have an effect in a merge of images, or `nil` for a command of the
  /// images that its requirement decides.
  ///
  /// A file can be chosen unless it is chosen already, and saving needs a choice: images have no
  /// conflict markers to write in its place.
  func validityInImageMerge(of command: SessionCommand) -> Bool? {
    guard let imageMerge, Self.commandsOfImageMerges.contains(command) else { return false }
    switch command {
    case .useA, .useBase, .useB:
      guard let role = command.chosenRoles?.first else { return false }
      return imageMerge.roles.contains(role) && imageMerge.chosen != role
        && saves.state != .asking
    case .resetChange:
      return imageMerge.chosen != nil && saves.state != .asking
    case .save, .saveAndClose:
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

  /// Writes the chosen file to the file that Git reads, once no other save runs, and tells
  /// whether it was written; a sheet says why if it could not be.
  ///
  /// The file is read and written away from the main actor. If another app changed it since the
  /// window read or wrote it last, a sheet asks first whether to save over it.
  @discardableResult
  func saveChosenImage() async -> Bool {
    await saves.run { [self] in await writeChosenImage() }
  }

  /// Writes the chosen file as ``saveChosenImage()`` describes.
  private func writeChosenImage() async -> Bool {
    guard let merge = imageMerge?.merge, let role = imageMerge?.chosen, let window, !hasFinished
    else { return false }
    let onDisk = await FileStamp.read(merge.output)
    if imageMerge?.outputStamp?.isSame(as: onDisk) != true {
      // Asked once: the window knows the file as it is now, whether it saves over it or not.
      imageMerge?.outputStamp = onDisk
      guard await prompts.confirmOverwritingChangedFile(merge.name, in: window) else {
        stateDidChange()
        return false
      }
    }
    let written: FileStamp?
    switch await Self.write(role, of: merge) {
    case .success(let stamp):
      written = stamp
    case .failure(let error):
      await prompts.reportFailedSaving(merge.name, reason: error.localizedDescription, in: window)
      return false
    }
    imageMerge?.noteWritten(role, stamp: written)
    stateDidChange()
    presentation.announce(
      String(
        localized: "Saved \(merge.name)", bundle: .module,
        comment: "VoiceOver after saving, such as Saved story.txt."))
    return true
  }

  /// Adds the digest of the bytes of the file that Git reads to the stamp the window took as it
  /// opened, computed away from the main actor, unless the file changed meanwhile.
  func stampTheFileThatGitReads() {
    guard let url = imageMerge?.merge.output else { return }
    Task { [weak self] in
      let stamp = await FileStamp.read(url)
      guard let self, let stamp, let known = imageMerge?.outputStamp,
        known.size == stamp.size, known.modified == stamp.modified
      else { return }
      imageMerge?.outputStamp = stamp
    }
  }

  /// Writes the file of `role` of `merge` to the file that Git reads, away from the main actor,
  /// and returns the stamp of what it wrote, or why it could not.
  @concurrent
  private static func write(_ role: Role, of merge: BinaryMerge) async -> Result<
    FileStamp?, any Error
  > {
    do {
      try merge.take(role)
    } catch {
      return .failure(error)
    }
    return .success(await FileStamp.read(merge.output))
  }

  /// Closes the window, after asking first while the chosen file is not written, and tells
  /// whether it closed.
  ///
  /// Without a choice, the sheet offers to leave the file unresolved; with one, to save it.
  /// Nothing of the merge is kept for later, so the sheet promises nothing of the kind.
  func closeImageMergeAskingFirst() async -> Bool {
    guard let imageMerge, imageMerge.isEdited, let window else {
      close()
      return true
    }
    guard imageMerge.chosen != nil else {
      return await leaveImageMergeUnresolvedAskingFirst()
    }
    let asked = await saves.ask {
      window.makeKeyAndOrderFront(nil)
      return await prompts.confirmClosing(
        imageMerge: imageMerge.merge.name, caller: context.waitingCaller, in: window)
    }
    guard let choice = asked else { return false }
    switch choice {
    case .save:
      guard await saveChosenImage() else { return false }
      finish(.saved)
    case .discard:
      finish(.cancelled)
    case .cancel:
      return false
    }
    close()
    return true
  }

  /// Leaves the file unresolved after asking, and tells whether the window closed: the sheet
  /// says that no side is chosen yet, or that the choice made is not kept.
  @discardableResult
  func leaveImageMergeUnresolvedAskingFirst() async -> Bool {
    guard let imageMerge, let window else { return false }
    let asked = await saves.ask {
      window.makeKeyAndOrderFront(nil)
      return await prompts.confirmLeavingUnresolved(
        imageMerge: imageMerge.merge.name, discardingChoice: imageMerge.chosen != nil,
        caller: context.waitingCaller, in: window)
    }
    guard asked == true else { return false }
    cancel()
    return true
  }
}
