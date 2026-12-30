import AppKit
import MergeModel

/// What the user chose when asked about saving with open conflicts.
enum OpenConflictsChoice {
  /// Not to save, and to go to the next open conflict instead.
  case goToNextConflict

  /// To save with conflict markers in place of the open conflicts.
  case saveWithMarkers

  /// Not to save.
  case cancel
}

/// What the user chose when asked about closing a window with unsaved changes.
enum UnsavedChangesChoice {
  /// To save, then close.
  case save

  /// To close without saving.
  case discard

  /// Not to close.
  case cancel
}

/// What a window asks or tells the user before it discards work, while it saves, and when it
/// cannot switch to another comparison.
///
/// A window shows them as sheets; the window takes the prompts when it is made.
@MainActor
protocol SessionPrompts: AnyObject {
  /// Asks whether to save although `count` conflicts are open; `gitTakesItAsResolved` says
  /// that Git waits for the file and takes it as resolved once it is saved, and
  /// `readsBackAsWritten` whether the file, read again, holds these conflicts and no others.
  func confirmSavingWithOpenConflicts(
    _ count: Int, gitTakesItAsResolved: Bool, readsBackAsWritten: Bool, in window: NSWindow
  ) async -> OpenConflictsChoice

  /// Asks whether to save the changes of the result of `name` before the window closes; a merge
  /// that `caller` waits for names its open conflicts, `openConflictCount`, and, if it is Git,
  /// what Git does; every merge says that its work is kept until it is finished.
  func confirmClosing(
    _ name: String, openConflictCount: Int, caller: WaitingCaller?, in window: NSWindow
  ) async -> UnsavedChangesChoice

  /// Asks whether to save the image chosen in the merge of `name` before the window closes,
  /// which `caller` waits for; nothing of the merge is kept for later.
  func confirmClosing(imageMerge name: String, caller: WaitingCaller?, in window: NSWindow) async
    -> UnsavedChangesChoice

  /// Asks whether to leave the merge of the images of `name` unresolved, which `caller` waits
  /// for, and tells whether to: no side is chosen yet, or with `discardingChoice` the choice made
  /// is not kept.
  func confirmLeavingUnresolved(
    imageMerge name: String, discardingChoice: Bool, caller: WaitingCaller?, in window: NSWindow
  ) async -> Bool

  /// Tells that another app changed the file `name`, to which the window would write the chosen
  /// side of a merge of images or of another binary file, and asks whether to save over it; a
  /// merge that `caller` waits for says, if it is Git, what Git does with the file otherwise.
  func confirmOverwritingChangedFile(
    _ name: String, caller: WaitingCaller?, in window: NSWindow
  ) async -> Bool

  /// Tells that `encoding` cannot hold the result of `name` and asks whether to save it in UTF-8.
  func offerUTF8(saving name: String, in encoding: FileEncoding, in window: NSWindow) async -> Bool

  /// Tells that the result of `name` could not be saved, and why.
  func reportFailedSaving(_ name: String, reason: String, in window: NSWindow) async

  /// Asks where to save the result, suggesting `name`, and returns the place or `nil`.
  func chooseDestination(suggesting name: String, in window: NSWindow) async -> URL?

  /// Tells that another app changed the file `name`, which has changes of the window that are
  /// not saved, and asks whether to reload it rather than keep the window's version, although
  /// that has `consequence` for those changes.
  func confirmReloadingChangedFile(
    _ name: String, consequence: ReloadConsequence, in window: NSWindow
  ) async -> Bool

  /// Tells that another app changed the file `name`, which has conflict markers, the first in
  /// `line`, so that the window keeps its version; `beforeSaving`, asks whether to save it over the
  /// file, which `caller` waits for. Returns whether to keep it.
  func keepVersion(
    overMarkersIn name: String, line: Int, beforeSaving: Bool, caller: WaitingCaller?,
    in window: NSWindow
  ) async -> Bool

  /// Tells why the window cannot read a file it was asked to reload, as `error` says.
  func reportFailedReading(_ error: SessionLoadingError, in window: NSWindow) async

  /// Asks whether to save the copied changes of the files `names` before they are lost, as by
  /// closing the window.
  func confirmSavingChanges(to names: [String], in window: NSWindow) async -> UnsavedChangesChoice

  /// Asks whether to reload the files that changed on disk although `count` decisions would be
  /// lost; `name` names the one that changed, or is `nil` if more than one did.
  func confirmReloading(_ name: String?, discarding count: Int, in window: NSWindow) async -> Bool

  /// Asks whether to change the files although `count` decisions would be lost.
  func confirmChangingFiles(discarding count: Int, in window: NSWindow) async -> Bool

  /// Asks which side of the binary file `name` to take as a whole, named `a` and `b`, and
  /// returns it, or `nil` to leave the file unresolved.
  func chooseSide(ofBinaryFile name: String, a: String, b: String, in window: NSWindow) async
    -> Side?

  /// Asks whether to switch although `count` decisions would be lost, and tells whether to.
  func confirmDiscarding(_ count: Int, in window: NSWindow) async -> Bool

  /// Asks whether to reset every decision although it discards the text typed by hand in
  /// `count` blocks, and tells whether to.
  func confirmResettingAll(discardingHandwritingIn count: Int, in window: NSWindow) async -> Bool

  /// Tells that the files could not be compared anew.
  func reportFailedComparison(in window: NSWindow) async

  /// Asks where to export a patch, suggesting `name`, and returns the place or `nil`; a patch of
  /// several files says how many, `fileCount`.
  func choosePatchDestination(
    suggesting name: String, fileCount: Int?, in window: NSWindow
  ) async -> URL?

  /// Tells that a patch could not be exported to the file `name`, or copied for `nil`, and why.
  func reportFailedPatch(_ error: PatchError, exporting name: String?, in window: NSWindow) async
}

/// The prompts of a window as sheets.
@MainActor
final class SessionSheets: SessionPrompts {
  func confirmDiscarding(_ count: Int, in window: NSWindow) async -> Bool {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "The switch discards \(count) decisions.", bundle: .module,
      comment: "Sheet before switching the comparison, such as The switch discards 3 decisions.")
    Self.addDefaultCancelButton(to: alert)
    alert.addButton(
      withTitle: String(localized: "Switch", bundle: .module, comment: "Button: switch anyway."))
    return await Self.confirm(alert, in: window)
  }

  func confirmResettingAll(discardingHandwritingIn count: Int, in window: NSWindow) async -> Bool {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "This discards handwritten text in \(count) blocks.", bundle: .module,
      comment: "Sheet before resetting every decision, such as in 3 blocks.")
    Self.addDefaultCancelButton(to: alert)
    alert.addButton(
      withTitle: String(
        localized: "Reset", bundle: .module,
        comment:
          "Resetting decisions: the button of the sheet before resetting every one, and the submenu of a context menu with the ways to reset."
      ))
    return await Self.confirm(alert, in: window)
  }

  func confirmSavingWithOpenConflicts(
    _ count: Int, gitTakesItAsResolved: Bool, readsBackAsWritten: Bool, in window: NSWindow
  ) async -> OpenConflictsChoice {
    let alert = Self.openConflictsAlert(
      count, gitTakesItAsResolved: gitTakesItAsResolved, readsBackAsWritten: readsBackAsWritten)
    return switch await Self.present(alert, in: window) {
    case .alertFirstButtonReturn: .goToNextConflict
    case .alertSecondButtonReturn: .saveWithMarkers
    default: .cancel
    }
  }

  /// The sheet before saving with `count` open conflicts, as
  /// ``confirmSavingWithOpenConflicts(_:gitTakesItAsResolved:readsBackAsWritten:in:)`` shows
  /// it: Go to Next Conflict, Save with Markers and Cancel; unless the file reads back as
  /// written, it says so before anything is written.
  static func openConflictsAlert(
    _ count: Int, gitTakesItAsResolved: Bool, readsBackAsWritten: Bool = true
  ) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = SessionToolbar.countText(openConflictCount: count, hasConflicts: true)
    let consequence =
      gitTakesItAsResolved
      ? String(
        localized:
          "Open conflicts are written as conflict markers. Git then treats the file as resolved.",
        bundle: .module, comment: "Sheet before saving with open conflicts that Git waits for.")
      : String(
        localized: "Open conflicts are written as conflict markers.", bundle: .module,
        comment: "Sheet before saving with open conflicts outside Git.")
    alert.informativeText =
      readsBackAsWritten
      ? consequence
      : consequence + " "
        + String(
          localized:
            "Some resolved text looks like conflict markers, so the file won’t open again with the same conflicts.",
          bundle: .module,
          comment:
            "Sheet before saving with open conflicts, when lines outside them look like conflict markers."
        )
    for title in [
      String(
        localized: "Go to Next Conflict", bundle: .module,
        comment: "Button of the sheet before saving with open conflicts: do not save, go on."),
      String(
        localized: "Save with Markers", bundle: .module,
        comment: "Button of the sheet before saving with open conflicts: save anyway."),
      Self.cancelTitle,
    ] {
      alert.addButton(withTitle: title)
    }
    return alert
  }

  func confirmClosing(
    _ name: String, openConflictCount: Int, caller: WaitingCaller?, in window: NSWindow
  ) async -> UnsavedChangesChoice {
    let alert = Self.closingAlert(name, openConflictCount: openConflictCount, caller: caller)
    return switch await Self.present(alert, in: window) {
    case .alertFirstButtonReturn: .save
    case .alertSecondButtonReturn: .discard
    default: .cancel
    }
  }

  /// The sheet that asks whether to save the result of `name` before the window closes, as
  /// ``confirmClosing(_:openConflictCount:caller:in:)`` shows it: Save, Don’t Save and Cancel.
  static func closingAlert(
    _ name: String, openConflictCount: Int, caller: WaitingCaller?
  ) -> NSAlert {
    let alert = NSAlert()
    let kept = String(
      localized: "Your work in this window is kept until you finish this merge.",
      bundle: .module,
      comment:
        "Sheet before closing a merge with unsaved changes: the decisions and the text typed stay for when the same merge opens again."
    )
    if let caller {
      alert.messageText = String(
        localized: "Do you want to save the merge of “\(name)”?", bundle: .module,
        comment: "Sheet before closing a merge that a command waits for, with unsaved changes.")
      let consequence =
        caller == .git
        ? String(
          localized: "If you don’t save, Git keeps the file unresolved. \(kept)", bundle: .module,
          comment:
            "Sheet before closing a merge that Git waits for: what follows, then that the work is kept."
        )
        : kept
      alert.informativeText =
        openConflictCount > 0
        ? String(
          localized: "\(openConflictCount) conflicts are still open. \(consequence)",
          bundle: .module,
          comment:
            "Sheet before closing a merge that a command waits for, such as 2 conflicts are still open. If you don’t save…"
        ) : consequence
    } else {
      alert.messageText = String(
        localized: "Do you want to save the changes made to the document “\(name)”?",
        bundle: .module, comment: "Sheet before closing a merge of files with unsaved changes.")
      alert.informativeText = kept
    }
    addSavingButtons(to: alert)
    return alert
  }

  func confirmClosing(imageMerge name: String, caller: WaitingCaller?, in window: NSWindow) async
    -> UnsavedChangesChoice
  {
    switch await Self.present(Self.closingAlert(imageMerge: name, caller: caller), in: window) {
    case .alertFirstButtonReturn: .save
    case .alertSecondButtonReturn: .discard
    default: .cancel
    }
  }

  /// The sheet before a merge of images with a chosen side that is not saved closes, as
  /// ``confirmClosing(imageMerge:caller:in:)`` shows it: Save, Don’t Save and Cancel.
  static func closingAlert(imageMerge name: String, caller: WaitingCaller?) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "Do you want to save the merge of “\(name)”?", bundle: .module,
      comment: "Sheet before closing a merge that a command waits for, with unsaved changes.")
    if caller == .git {
      alert.informativeText = String(
        localized: "If you don’t save, Git keeps the file unresolved.", bundle: .module,
        comment: "Sheet before closing a merge of images that Git waits for, with a side chosen.")
    }
    addSavingButtons(to: alert)
    return alert
  }

  func confirmLeavingUnresolved(
    imageMerge name: String, discardingChoice: Bool, caller: WaitingCaller?, in window: NSWindow
  ) async -> Bool {
    await Self.confirm(
      Self.leavingUnresolvedAlert(
        imageMerge: name, discardingChoice: discardingChoice, caller: caller),
      in: window)
  }

  /// The sheet before a merge of images is left unresolved, as
  /// ``confirmLeavingUnresolved(imageMerge:discardingChoice:caller:in:)`` shows it: Cancel, the
  /// default, and Leave Unresolved.
  static func leavingUnresolvedAlert(
    imageMerge name: String, discardingChoice: Bool, caller: WaitingCaller?
  ) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "Do you want to leave “\(name)” unresolved?", bundle: .module,
      comment: "Sheet before a merge of images is left unresolved.")
    let state =
      discardingChoice
      ? String(
        localized: "The side you chose isn’t kept.", bundle: .module,
        comment: "Sheet before a merge of images is left unresolved after a side was chosen.")
      : String(
        localized: "No side is chosen yet.", bundle: .module,
        comment: "Sheet before closing a merge of images in which no side is chosen yet.")
    let unresolved =
      caller == .git
      ? String(
        localized: "Git keeps the file unresolved.", bundle: .module,
        comment: "Sheet before closing a merge of images that Git waits for, without saving.")
      : nil
    alert.informativeText = [state, unresolved].compactMap(\.self).joined(separator: " ")
    addDefaultCancelButton(to: alert)
    alert.addButton(withTitle: SessionCommand.leaveUnresolved.title)
    return alert
  }

  func confirmOverwritingChangedFile(
    _ name: String, caller: WaitingCaller?, in window: NSWindow
  ) async -> Bool {
    await Self.present(Self.overwritingChangedFileAlert(name, caller: caller), in: window)
      == .alertFirstButtonReturn
  }

  /// The sheet before the chosen side is saved over a file that another app changed, as
  /// ``confirmOverwritingChangedFile(_:caller:in:)`` shows it: Keep My Version, the default, as
  /// when another app changed the file of a result of text, and Don’t Save.
  static func overwritingChangedFileAlert(_ name: String, caller: WaitingCaller?) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "“\(name)” was changed by another app.", bundle: .module,
      comment: "Sheet: another app changed the file the result is saved to.")
    let choices = String(
      localized:
        "Keep your version to save the side you chose over it. If you don’t save, Seamerge leaves the file as it is.",
      bundle: .module,
      comment: "Sheet: another app changed the file a merge of images or of a binary file writes.")
    alert.informativeText = leavingFile(choices, for: caller)
    alert.addButton(
      withTitle: String(
        localized: "Keep My Version", bundle: .module,
        comment: "Button: keep the result of the window and ignore the change on disk."))
    addDontSaveButton(to: alert)
    return alert
  }

  /// `choices`, what a sheet says about saving over a file that another app changed or leaving it,
  /// followed under Git by what Git may do with the file then.
  private static func leavingFile(_ choices: String, for caller: WaitingCaller?) -> String {
    guard caller == .git else { return choices }
    return String(
      localized:
        "\(choices) If you then leave the merge unresolved, Git may put back the file as it was before this window opened.",
      bundle: .module,
      comment:
        "Sheet: another app changed the file that a merge writes, which Git waits for: the choices, then what Git may do."
    )
  }

  func confirmSavingChanges(to names: [String], in window: NSWindow) async -> UnsavedChangesChoice {
    switch await Self.present(Self.savingChangesAlert(to: names), in: window) {
    case .alertFirstButtonReturn: .save
    case .alertSecondButtonReturn: .discard
    default: .cancel
    }
  }

  /// The sheet that asks whether to save the copied changes of the files `names`, as a
  /// document asks: Save, Don’t Save and Cancel.
  static func savingChangesAlert(to names: [String]) -> NSAlert {
    let alert = NSAlert()
    if names.count == 1 {
      alert.messageText = String(
        localized: "Do you want to save the changes made to “\(names[0])”?", bundle: .module,
        comment: "Sheet before copied changes of a file would be lost, such as to “main.swift”.")
      alert.informativeText = String(
        localized: "Your changes will be lost if you don’t save them.", bundle: .module,
        comment: "Sheet before copied changes of a file would be lost: what follows.")
    } else {
      alert.messageText = String(
        localized: "Do you want to save the changes made to \(names.count) files?",
        bundle: .module,
        comment: "Sheet before copied changes of several files would be lost, such as to 2 files.")
      alert.informativeText = String(
        localized:
          "Your changes to \(fileList(names)) will be lost if you don’t save them.",
        bundle: .module,
        comment:
          "Sheet before copied changes of several files would be lost: what follows, such as to main.swift and README.md."
      )
    }
    addSavingButtons(to: alert)
    return alert
  }

  /// The names of `names` as a list in the language of the sheets: three of them, or two and
  /// how many more.
  private static func fileList(_ names: [String]) -> String {
    let shownCount = names.count > 3 ? 2 : names.count
    var items = Array(names.prefix(shownCount))
    if names.count > shownCount {
      items.append(
        String(
          localized: "\(names.count - shownCount) other files", bundle: .module,
          comment: "The end of a list of files with unsaved changes, such as 4 other files."))
    }
    let language = Bundle.module.preferredLocalizations.first ?? "en"
    return items.formatted(.list(type: .and).locale(Locale(identifier: language)))
  }

  /// Adds Save, Don’t Save with Command-D, and Cancel, as a document asks before it closes.
  private static func addSavingButtons(to alert: NSAlert) {
    alert.addButton(withTitle: SessionCommand.save.title)
    addDontSaveButton(to: alert)
    alert.addButton(withTitle: cancelTitle)
  }

  /// Adds Don’t Save with Command-D.
  private static func addDontSaveButton(to alert: NSAlert) {
    let button = alert.addButton(
      withTitle: String(
        localized: "Don’t Save", bundle: .module, comment: "Button: close without saving."))
    button.keyEquivalent = "d"
    button.keyEquivalentModifierMask = .command
  }

  func offerUTF8(saving name: String, in encoding: FileEncoding, in window: NSWindow) async -> Bool
  {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "“\(name)” can’t be saved in \(encoding.name).", bundle: .module,
      comment: "Sheet: the result holds characters the encoding lacks, such as in ISO 8859-1.")
    alert.informativeText = String(
      localized: "Some of its characters don’t exist in \(encoding.name). UTF-8 holds them all.",
      bundle: .module, comment: "Sheet: the result holds characters the encoding lacks.")
    alert.addButton(
      withTitle: String(
        localized: "Save as UTF-8", bundle: .module, comment: "Button: save in UTF-8 instead."))
    alert.addButton(withTitle: Self.cancelTitle)
    return await Self.present(alert, in: window) == .alertFirstButtonReturn
  }

  func reportFailedSaving(_ name: String, reason: String, in window: NSWindow) async {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "Couldn’t Save “\(name)”", bundle: .module, comment: "Sheet after saving failed.")
    alert.informativeText = String(
      localized: "\(reason) The file is unchanged, and the window keeps your work.",
      bundle: .module, comment: "Sheet after saving failed: the reason, then what still holds.")
    _ = await Self.present(alert, in: window)
  }

  func chooseDestination(suggesting name: String, in window: NSWindow) async -> URL? {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = name
    panel.canCreateDirectories = true
    guard await panel.beginSheetModal(for: window) == .OK else { return nil }
    return panel.url
  }

  func confirmReloadingChangedFile(
    _ name: String, consequence: ReloadConsequence, in window: NSWindow
  ) async -> Bool {
    let alert = Self.reloadingChangedFileAlert(name, consequence: consequence)
    return await Self.present(alert, in: window) == .alertSecondButtonReturn
  }

  /// The sheet that asks whether to reload a changed file, as
  /// ``confirmReloadingChangedFile(_:consequence:in:)`` shows it: Keep My Version, the default, and
  /// Reload.
  static func reloadingChangedFileAlert(
    _ name: String, consequence: ReloadConsequence
  ) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "“\(name)” was changed by another app.", bundle: .module,
      comment: "Sheet: another app changed the file the result is saved to.")
    alert.informativeText =
      switch consequence {
      case .undoable:
        String(
          localized:
            "Keep your version to save over it later, or reload the file as it is now. You can undo reloading.",
          bundle: .module, comment: "Sheet: another app changed the result file; the choices.")
      case .discardsDecisions(let count):
        String(
          localized:
            "Keep your version to save over it later, or reload the file as it is now. Reloading discards \(count) decisions. You can undo reloading.",
          bundle: .module,
          comment:
            "Sheet: another app changed a file with conflict markers so that decisions about them would be lost; the choices."
        )
      case .discardsChangesForGood:
        String(
          localized:
            "Keep your version to save over it later, or reload the file as it is now. Reloading discards the changes you copied, and you can’t undo it.",
          bundle: .module,
          comment:
            "Sheet: another app turned a file with copied changes into one that is no text; the choices."
        )
      }
    alert.addButton(withTitle: keepMyVersionTitle)
    alert.addButton(withTitle: reloadTitle)
    return alert
  }

  func keepVersion(
    overMarkersIn name: String, line: Int, beforeSaving: Bool, caller: WaitingCaller?,
    in window: NSWindow
  ) async -> Bool {
    let alert = Self.markedFileAlert(
      name, line: line, beforeSaving: beforeSaving, caller: caller)
    return await Self.present(alert, in: window) == .alertFirstButtonReturn
  }

  /// The sheet that tells that a file with conflict markers cannot be reloaded, as
  /// ``keepVersion(overMarkersIn:line:beforeSaving:caller:in:)`` shows it.
  static func markedFileAlert(
    _ name: String, line: Int, beforeSaving: Bool, caller: WaitingCaller?
  ) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "“\(name)” was changed by another app and has conflict markers.", bundle: .module,
      comment: "Sheet: another app changed the file of a merge, which cannot be reloaded.")
    alert.informativeText =
      beforeSaving
      ? leavingFile(
        String(
          localized:
            "The first is in line \(line). Seamerge can’t reload such a file. Keep your version to save it over the file. If you don’t save, Seamerge leaves the file as it is.",
          bundle: .module,
          comment: "Sheet before saving over a file with conflict markers that another app changed."
        ),
        for: caller)
      : String(
        localized:
          "The first is in line \(line). Seamerge can’t reload such a file and keeps your version. Saving replaces the file.",
        bundle: .module,
        comment: "Sheet: another app changed a file with conflict markers; what happens now.")
    alert.addButton(withTitle: keepMyVersionTitle)
    if beforeSaving {
      addDontSaveButton(to: alert)
    }
    return alert
  }

  func reportFailedReading(_ error: SessionLoadingError, in window: NSWindow) async {
    _ = await Self.present(Self.failedReadingAlert(error), in: window)
  }

  /// The sheet that tells why a file cannot be read anew, as
  /// ``reportFailedReading(_:in:)`` shows it.
  static func failedReadingAlert(_ error: SessionLoadingError) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = error.errorDescription ?? ""
    alert.informativeText = [
      error.recoverySuggestion,
      String(
        localized: "The window keeps what it shows, and reads the file again when it changes.",
        bundle: .module,
        comment: "Sheet after a changed file could not be read anew: what happens next."),
    ].compactMap { $0 }.joined(separator: " ")
    return alert
  }

  func confirmReloading(_ name: String?, discarding count: Int, in window: NSWindow) async -> Bool {
    let alert = NSAlert()
    alert.messageText =
      name.map {
        String(
          localized: "\($0) changed on disk. Reloading discards \(count) decisions.",
          bundle: .module,
          comment:
            "Sheet before reloading a changed file, with the name of its side, such as main changed on disk. Reloading discards 3 decisions."
        )
      }
      ?? String(
        localized: "The files changed on disk. Reloading discards \(count) decisions.",
        bundle: .module, comment: "Sheet before reloading more than one changed file.")
    Self.addDefaultCancelButton(to: alert)
    alert.addButton(withTitle: Self.reloadTitle)
    return await Self.confirm(alert, in: window)
  }

  func confirmChangingFiles(discarding count: Int, in window: NSWindow) async -> Bool {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "Changing the files discards \(count) decisions.", bundle: .module,
      comment: "Sheet before showing other files in a window, such as discards 3 decisions.")
    Self.addDefaultCancelButton(to: alert)
    alert.addButton(
      withTitle: String(
        localized: "Change", bundle: .module,
        comment: "Sheet Change Files: the default button, which shows the files in the window."))
    return await Self.confirm(alert, in: window)
  }

  func chooseSide(ofBinaryFile name: String, a: String, b: String, in window: NSWindow) async
    -> Side?
  {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "“\(name)” is a binary file.", bundle: .module,
      comment: "Merge of a file that is not text, such as “logo.png” is a binary file.")
    alert.informativeText = BinaryMerge.message
    for side in [b, a] {
      alert.addButton(
        withTitle: String(
          localized: "Use \(side)", bundle: .module,
          comment:
            "Button of the sheet of a binary file: take this side as a whole, such as Use main."
        ))
    }
    alert.addButton(withTitle: SessionCommand.leaveUnresolved.title)
    return switch await Self.present(alert, in: window) {
    case .alertFirstButtonReturn: .b
    case .alertSecondButtonReturn: .a
    default: nil
    }
  }

  /// Adds Cancel as the first button, which keeps what would be lost and is the default one.
  ///
  /// An alert gives a button named Cancel the Escape key and no button Return, so Cancel gets
  /// Return here; ``present(_:in:)`` answers Escape with Cancel as well.
  private static func addDefaultCancelButton(to alert: NSAlert) {
    let cancel = alert.addButton(withTitle: cancelTitle)
    cancel.keyEquivalent = "\r"
  }

  /// Shows `alert`, whose first button is Cancel and the default one, as a sheet of `window`, and
  /// tells whether the user pressed the second button.
  private static func confirm(_ alert: NSAlert, in window: NSWindow) async -> Bool {
    await present(alert, in: window) == .alertSecondButtonReturn
  }

  /// Shows `alert` as a sheet of `window` and returns the button pressed; Escape and
  /// Command-Period press its Cancel button, if it has one.
  ///
  /// An alert gives Escape only to a Cancel button that does not hold Return, and Command-Period
  /// to none, so the sheet watches for both while it is open.
  static func present(
    _ alert: NSAlert, in window: NSWindow
  ) async -> NSApplication.ModalResponse {
    let cancelTitle = cancelTitle
    let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard event.window === alert.window, isCancelKey(event),
        let cancel = alert.buttons.first(where: { $0.title == cancelTitle })
      else { return event }
      cancel.performClick(nil)
      return nil
    }
    defer {
      if let monitor {
        NSEvent.removeMonitor(monitor)
      }
    }
    return await alert.beginSheetModal(for: window)
  }

  /// Whether `event` is Escape or Command-Period, the keys that cancel a sheet.
  static func isCancelKey(_ event: NSEvent) -> Bool {
    let escapeKeyCode: UInt16 = 53
    let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    return event.keyCode == escapeKeyCode && modifiers.isEmpty
      || event.charactersIgnoringModifiers == "." && modifiers == .command
  }

  private static var cancelTitle: String {
    String(localized: "Cancel", bundle: .module, comment: "Button: close the sheet and do nothing.")
  }

  private static var keepMyVersionTitle: String {
    String(
      localized: "Keep My Version", bundle: .module,
      comment: "Button: keep the result of the window and ignore the change on disk.")
  }

  private static var reloadTitle: String {
    SessionWindowController.reloadName
  }

  func reportFailedComparison(in window: NSWindow) async {
    let alert = NSAlert()
    alert.messageText = String(
      localized: "Couldn’t Compare the Files Anew", bundle: .module,
      comment: "Sheet after switching the comparison failed.")
    alert.informativeText = String(
      localized: "The window still shows the previous comparison.", bundle: .module,
      comment: "Sheet after switching the comparison failed: what happens next.")
    _ = await Self.present(alert, in: window)
  }
}
