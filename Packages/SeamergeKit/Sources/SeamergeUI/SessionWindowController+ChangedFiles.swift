import AppKit
import FolderCompare
import MergeModel

/// The files of a comparison with copied changes as the window shows them: marked in their
/// headers, the close button and the list of the files, asked about, and saved, each into its own
/// file as it is on disk, through ``ChangedSides``.
extension SessionWindowController {
  /// Finds the files of the comparison shown whose copied changes are not saved, says so in
  /// their headers, the close button and the list of the files, and tells VoiceOver nothing,
  /// since the copy itself was announced.
  ///
  /// Only the files of a comparison whose lines the window holds count; while it waits for the
  /// lines of a file of its collection, its panes stand empty below the headers.
  func updateEditedFiles() {
    if holdsLines, presentation.changes.session.kind == .diff,
      sheetMerge == nil
    {
      changedSides.findEditedSides(context: context)
    } else {
      changedSides.clearEditedSides()
    }
    var headers = presentation.headers
    for role in Array(headers.keys) {
      headers[role]?.isEdited = Side(role).map(changedSides.isEdited) ?? false
    }
    presentation.show(headers)
    markChangedFilesInTheList()
  }

  /// Takes `files` as their files on disk have them, which the window shows from now on in place of
  /// others: it holds no changes of them, and any other bytes on disk are a change, also those that
  /// it saw there before.
  func takeAsOnDisk(_ files: some Collection<SourceFile>) {
    changedSides.forgetOnDisk(files)
    for file in files {
      if let url = file.url {
        diskWatch.remember(file.bytes, at: url)
      }
    }
  }

  /// Shows a dot at each file of the list with copied changes that are not saved.
  func markChangedFilesInTheList() {
    guard let collectionNavigator, let fileList = collectionLayout?.fileList else { return }
    var paths = Set(collectionNavigator.changedFiles.keys)
    if !changedSides.editedSides.isEmpty, let held = collectionNavigator.heldFile {
      paths.insert(held.path)
    }
    fileList.changedPaths = paths
  }

  /// Asks whether to save the files with copied changes, if there are any, and saves them if so;
  /// tells whether the window may go on, which it may not after Cancel, a failed save or once it
  /// has closed meanwhile.
  ///
  /// What is under way ends first, so that all it leaves unsaved is asked about; so is what the
  /// user copies while the window saves.
  func saveChangedFilesAskingFirst() async -> Bool {
    await finishWorkUnderWay()
    guard !hasFinished else { return false }
    let names = changedSides.changedFileNames
    guard !names.isEmpty else { return true }
    guard let window,
      let choice = await saves.ask({
        window.makeKeyAndOrderFront(nil)
        return await prompts.confirmSavingChanges(to: names, in: window)
      })
    else { return false }
    switch choice {
    case .save:
      guard await saveChangedFiles() else { return false }
      return await saveChangedFilesAskingFirst()
    case .discard: return true
    case .cancel: return false
    }
  }

  /// Writes every file with copied changes into its file on disk, as
  /// ``ChangedSides/write()`` describes, and tells whether all of them were written.
  ///
  /// A failure keeps the window as it is, and a sheet says why; other sheets ask first about a
  /// file that another app changed, and about one whose encoding cannot hold the copied text.
  /// The user goes on working meanwhile: a change copied meanwhile counts as unsaved. A save
  /// that begins while another runs waits for it.
  @discardableResult
  func saveChangedFiles() async -> Bool {
    let isSaved = await saves.run { [self] in
      // A reload may have begun while a sheet asked whether to save.
      await wait { isChangingComparison }
      guard window != nil, !hasFinished else { return false }
      let writing = await changedSides.write()
      if writing.reloadsKeptChanges {
        markChangedFilesInTheList()
        stateDidChange()
      }
      didSave(writing.writtenNames)
      return writing.isComplete
    }
    diskWatch.lookAgainIfAsked()
    return isSaved
  }

  /// Marks the saved files anew, and tells VoiceOver which it saved.
  private func didSave(_ names: [String]) {
    guard !names.isEmpty else { return }
    updateEditedFiles()
    stateDidChange()
    presentation.announce(
      names.count == 1
        ? String(
          localized: "Saved \(names[0])", bundle: .module,
          comment: "VoiceOver after saving, such as Saved story.txt.")
        : String(
          localized: "Saved \(names.count) files", bundle: .module,
          comment: "VoiceOver after saving the files of a comparison, such as Saved 2 files."))
  }
}

extension SessionWindowController: ChangedSidesDelegate {
  func changedSides(
    _ sides: ChangedSides, shouldReload file: SourceFile, named name: String
  ) async -> Bool? {
    guard let window, !hasFinished else { return nil }
    let reloads = await prompts.confirmReloadingChangedFile(
      name, consequence: consequence(ofReloading: [file]), in: window)
    // The window may have closed over the question, which is no answer to write over the file.
    return hasFinished ? nil : reloads
  }

  func changedSides(
    _ sides: ChangedSides, shouldWriteInUTF8 name: String, in encoding: FileEncoding
  ) async -> Bool {
    guard let window else { return false }
    return await prompts.offerUTF8(saving: name, in: encoding, in: window)
  }

  func changedSides(_ sides: ChangedSides, didFailToWrite name: String, reason: String) async {
    guard let window else { return }
    await prompts.reportFailedSaving(name, reason: reason, in: window)
  }

  func changedSides(_ sides: ChangedSides, reload file: SourceFile, as side: Side) async {
    await diskWatch.whileReloading {
      // A copy may have begun while the window saved; the file on disk then takes its place, too.
      await wait { comparisonSwitcher.isComparing }
      await reloadFiles([side.role: file])
    }
  }
}
