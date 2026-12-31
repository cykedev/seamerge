import AppKit
import MergeModel
import TextBasics
import os

/// Saving the result of a merge and closing its window, each way out reported exactly once.
extension SessionWindowController {
  /// Writes the result to its file, after asking where the first time if it has none; in a
  /// merge of images, writes the chosen file; in a comparison, writes every file with copied
  /// changes.
  @objc func saveChanges(_ sender: Any?) {
    guard canPerform(.save) else { return }
    Task { await saveWhatTheWindowChanged() }
  }

  /// Writes what the window changed, as ``saveChanges(_:)`` describes, and tells whether it was
  /// written.
  @discardableResult
  private func saveWhatTheWindowChanged() async -> Bool {
    switch writtenResult {
    case .none: await saveChangedFiles()
    case .text(.some): await save()
    case .chosenImage: await saveChosenImage()
    // A merge waiting for its result, and one whose sheet takes a side, have nothing to save.
    case .text(.none), .sideAskedInSheet: false
    }
  }

  /// Writes the result to a file that the user chooses.
  ///
  /// A merge that someone waits for keeps its own file: the copy is an export, and Save still
  /// writes to the file the caller reads. Any other merge goes on saving to the chosen file.
  @objc func saveResultAs(_ sender: Any?) {
    guard canPerform(.saveAs) else { return }
    Task { await save(choosingPlace: true) }
  }

  /// Writes the result to its file, or the files with copied changes, and closes the window,
  /// which reports the session as saved.
  @objc func saveAndClose(_ sender: Any?) {
    guard canPerform(.saveAndClose) else { return }
    Task { await saveAndCloseWindow() }
  }

  /// Writes the result to its file, or the files with copied changes, then closes the window
  /// and reports the session as saved, and tells whether it did; if saving does not happen, the
  /// window stays open.
  ///
  /// What the user changed while the window saved is asked about before the window closes, as
  /// closing asks.
  @discardableResult
  func saveAndCloseWindow() async -> Bool {
    guard await saveWhatTheWindowChanged() else { return false }
    guard !hasUnsavedChanges else {
      return await closeAskingFirst()
    }
    finish(.saved)
    close()
    return true
  }

  /// Closes a merge that Git waits for without saving, so that Git keeps the file unresolved; a
  /// merge of a file with conflict markers closes so whether anyone waits for it or not, and the
  /// file keeps its markers.
  ///
  /// A merge of text asks nothing: the window keeps its work until the merge is finished, and
  /// opening the same merge again puts it back. A merge of images keeps no work, so once a side
  /// is chosen, it asks first.
  @objc func leaveUnresolved(_ sender: Any?) {
    guard canPerform(.leaveUnresolved) else { return }
    if imageMerge?.chosen != nil {
      Task { await leaveImageMergeUnresolvedAskingFirst() }
      return
    }
    cancel()
  }

  /// Whether the result differs from what was saved last; a merge that someone waits for counts
  /// as unsaved until it is saved.
  ///
  /// The result of a merge of images is the chosen file.
  var isResultEdited: Bool {
    switch writtenResult {
    case .text(let saving?):
      guard let result = presentation.result else { return false }
      return saving.isEdited(result, session: presentation.changes.session)
    case .chosenImage(let choice):
      return choice.isEdited
    case .none, .text(.none), .sideAskedInSheet:
      return false
    }
  }

  /// The name of the result in a sheet: that of its file, or the title of the window.
  var resultName: String {
    saving?.url?.lastPathComponent ?? window?.title ?? ""
  }

  /// Closes the window, after asking whether to save first while the result or a file of a
  /// comparison has unsaved changes, and tells whether it closed.
  ///
  /// A save, a copy, undo or a reload under way ends first; what it left unsaved, such as what the
  /// user typed meanwhile, is asked about. Saving that fails or is cancelled keeps the window open.
  /// Closing a merge without saving reports the session as cancelled; a comparison counts as
  /// seen either way, so that Git goes on to the next file, unless the app quits, which ends the
  /// run of Git. A window that closes otherwise meanwhile ends the question.
  @discardableResult
  public func closeAskingFirst(asTheAppQuits quits: Bool = false) async -> Bool {
    await finishWorkUnderWay()
    guard !hasFinished else { return true }
    switch writtenResult {
    case .chosenImage:
      let isClosed = await closeImageMergeAskingFirst()
      return isClosed || hasFinished
    case .text(.some): break
    case .none:
      guard await saveChangedFilesAskingFirst() else { return hasFinished }
      fallthrough
    // A merge waiting for its result, and one whose sheet takes a side, have nothing to save.
    case .text(.none), .sideAskedInSheet:
      if quits {
        cancel()
      } else {
        close()
      }
      return true
    }
    guard isResultEdited, let window, let result = presentation.result else {
      close()
      return true
    }
    let asked = await saves.ask {
      window.makeKeyAndOrderFront(nil)
      return await prompts.confirmClosing(
        resultName, openConflictCount: result.document.openConflictCount,
        caller: context.waitingCaller, in: window)
    }
    guard let choice = asked else { return false }
    switch choice {
    case .save:
      guard await save() else { return hasFinished }
      finish(.saved)
    case .discard:
      finish(.cancelled)
    case .cancel:
      return hasFinished
    }
    close()
    return true
  }

  /// Returns once no save is under way and the comparison in view is not about to change.
  ///
  /// The window comes to the front unless it has closed, since what is under way may ask in a
  /// sheet.
  func finishWorkUnderWay() async {
    if isChangingComparison, !hasFinished {
      window?.makeKeyAndOrderFront(nil)
    }
    while saves.state == .writing || isChangingComparison {
      await saves.waitUntilDone()
      await wait { isChangingComparison }
    }
  }

  /// Writes the result to its file, or with `choosingPlace` to one the user chooses, and tells
  /// whether it was written.
  ///
  /// With open conflicts, a sheet asks first and can go to the next one instead. The file is
  /// replaced atomically: a failure leaves it as it was and the window as it is, and a sheet
  /// says why. If the encoding cannot hold the result, a sheet offers UTF-8. Files that change
  /// on disk meanwhile are reloaded only afterwards, so that what is written is what the window
  /// shows.
  ///
  /// The result is written as the window shows it once the sheets are answered, away from the
  /// main actor, while the user goes on working: what changes meanwhile counts as unsaved, and a
  /// format chosen meanwhile stays. A save that begins while another runs waits for it.
  @discardableResult
  func save(choosingPlace: Bool = false) async -> Bool {
    let isSaved = await saves.run { [self] in await saveResult(choosingPlace: choosingPlace) }
    diskWatch.lookAgainIfAsked()
    return isSaved
  }

  /// Writes the result as ``save(choosingPlace:)`` describes, once no other save runs.
  private func saveResult(choosingPlace: Bool) async -> Bool {
    guard let window, !hasFinished, saving != nil, let shown = presentation.result else {
      return false
    }
    resultUndo.endTypingRun()
    let openCount = shown.document.openConflictCount
    if openCount > 0 {
      let readsBack = await Self.readsBack(
        shown.document, text: shown.text, labels: conflictLabels, as: openCount)
      switch await prompts.confirmSavingWithOpenConflicts(
        openCount, gitTakesItAsResolved: context.waitingCaller == .git && !choosingPlace,
        readsBackAsWritten: readsBack, in: window)
      {
      case .goToNextConflict:
        let navigation = presentation.navigation
        if let conflict = navigation.nextOpenConflict ?? navigation.firstOpenConflict {
          presentation.jump(to: conflict)
          presentation.announcePlace(ofBlock: conflict)
        }
        return false
      case .cancel:
        return false
      case .saveWithMarkers:
        break
      }
    }
    let isExport = choosingPlace && context.waitingCaller != nil
    var url = choosingPlace ? nil : self.saving?.url
    if url == nil {
      url = await prompts.chooseDestination(suggesting: resultName, in: window)
    }
    guard let url else { return false }
    // What the window shows now, after the sheets.
    guard var saving, let result = presentation.result else { return false }
    let session = presentation.changes.session
    let chosenFormat = saving.format
    let content = await Self.exportText(
      of: result.document, text: result.text, labels: conflictLabels)
    let bytes: Data
    writing: while true {
      // Right before writing, after every sheet: a change by another app is asked about rather
      // than overwritten, and after reloading it the window stays open to show it.
      if url == saving.url, await resultFileChangedAndReloaded(url, in: window) {
        return false
      }
      guard !hasFinished else { return false }
      switch await Self.write(content, as: saving.format, to: url) {
      case .success(let written):
        bytes = written
        break writing
      case .failure(.unrepresentableText(let encoding)):
        guard await prompts.offerUTF8(saving: url.lastPathComponent, in: encoding, in: window)
        else { return false }
        saving.format = saving.format.with(encoding: .utf8)
      case .failure(let error):
        await prompts.reportFailedSaving(
          url.lastPathComponent, reason: Self.reason(error), in: window)
        return false
      }
    }
    if var current = self.saving {
      // A format the user chose while the result was written stands; else the one written.
      if current.format == chosenFormat {
        current.format = saving.format
      }
      if !isExport {
        current.url = url
        current.saved = SavedResult(result, session: session, format: saving.format)
      }
      // An export may go to the very file that the caller reads.
      if url == current.url {
        current.diskBytes = bytes
      }
      self.saving = current
    }
    if !isExport {
      window.representedURL = url
    }
    watchFiles()
    showResultFormat()
    stateDidChange()
    presentation.announce(
      String(
        localized: "Saved \(url.lastPathComponent)", bundle: .module,
        comment: "VoiceOver after saving, such as Saved story.txt."))
    return true
  }

  /// The text that `document` writes for `text`, with `labels` after its conflict markers,
  /// worked out away from the main actor.
  @concurrent
  private static func exportText(
    of document: ResultDocument, text: String, labels: ConflictLabels
  ) async -> String {
    document.exportText(of: text, labels: labels)
  }

  /// Whether the text that `document` writes for `text`, with `count` open conflicts as conflict
  /// markers labelled `labels`, reads back as just those conflicts, worked out away from the main
  /// actor.
  ///
  /// A line of the resolved text that looks like a conflict marker, as in a text about Git, turns
  /// into a conflict of its own when the file is read again, or breaks the markers.
  @concurrent
  private static func readsBack(
    _ document: ResultDocument, text: String, labels: ConflictLabels, as count: Int
  ) async -> Bool {
    do {
      return try ConflictMarkup(text: document.exportText(of: text, labels: labels)).conflicts
        .count == count
    } catch {
      return false
    }
  }

  /// Writes `text` to the file at `url` as `format` says, away from the main actor, and returns
  /// the bytes written, or why it could not.
  @concurrent
  private static func write(
    _ text: String, as format: ResultFormat, to url: URL
  ) async -> Result<Data, MergeModelError> {
    do throws(MergeModelError) {
      return .success(try format.write(text, to: url))
    } catch {
      return .failure(error)
    }
  }

  /// Why writing the result failed, in the words of a sheet.
  private static func reason(_ error: MergeModelError) -> String {
    if case .writingFailed(_, let reason) = error {
      return reason
    }
    // Writing fails only for one of the two reasons it names.
    logger.fault("Writing the result failed unexpectedly: \(error, privacy: .public)")
    return CocoaError(.fileWriteUnknown).localizedDescription
  }

  /// Asks, as a document does, whether to keep the window's version or to reload the result file
  /// at `url` if another app changed it since the window saw it last, and tells whether the user
  /// chose to reload it, or not to save over it; then there is nothing left to write, and saving has
  /// not happened.
  ///
  /// An answer is about the file as it was when the window asked: one that changed again
  /// meanwhile is asked about again.
  ///
  /// The window watches the file, but while it saves, it looks at changes only afterwards; this
  /// look before writing keeps a change of another app from being overwritten unseen.
  private func resultFileChangedAndReloaded(_ url: URL, in window: NSWindow) async -> Bool {
    while let bytes = FoundResultFile(at: url).bytes, let saving, bytes != saving.diskBytes {
      if await offerToReloadResult(bytes, of: url, beforeSaving: true, in: window) {
        return true
      }
    }
    return false
  }

  /// The names written after the conflict markers: those of the headers, on one line each.
  var conflictLabels: ConflictLabels {
    let headers = presentation.headers
    return ConflictLabels(
      a: headers[.a]?.name ?? Role.a.letter, base: headers[.base]?.name ?? "",
      b: headers[.b]?.name ?? Role.b.letter)
  }

  /// Writes the result as `choice` says, as a step of undo.
  @objc func chooseResultFormat(_ sender: Any?) {
    guard let choice = ResultFormatChoice(item: sender) else { return }
    choose(choice)
  }

  /// Writes the result as `choice` says from now on, as a step of undo that brings back the
  /// format before.
  func choose(_ choice: ResultFormatChoice) {
    guard let saving else { return }
    let format =
      switch choice {
      case .encoding(let encoding): saving.format.with(encoding: encoding)
      case .lineEnding(let lineEnding):
        ResultFormat(
          encoding: saving.format.encoding, writesByteOrderMark: saving.format.writesByteOrderMark,
          lineEnding: lineEnding)
      }
    let name =
      switch choice {
      case .encoding:
        String(
          localized: "Change Encoding", bundle: .module,
          comment: "Undo menu: the encoding of the result was changed.")
      case .lineEnding:
        String(
          localized: "Change Line Endings", bundle: .module,
          comment: "Undo menu: the line endings of the result were changed.")
      }
    setResultFormat(format, named: name)
  }

  /// Writes the result in `format` from now on, as a step of undo named `name`.
  func setResultFormat(_ format: ResultFormat, named name: String) {
    guard var saving, format != saving.format else { return }
    let previous = saving.format
    saving.format = format
    self.saving = saving
    resultUndo.endTypingRun()
    sessionUndoManager.registerUndo(withTarget: self) { controller in
      controller.setResultFormat(previous, named: name)
    }
    sessionUndoManager.setActionName(name)
    showResultFormat()
    workDidChange()
    stateDidChange()
  }

  /// Shows in the result header how the result is written.
  func showResultFormat() {
    guard let saving, var header = layout.resultHeader else { return }
    header.format = saving.format
    header.path = saving.url.map(ResultHeader.path(of:))
    header.bWithMixedLineEndings =
      presentation.changes.session.inputs.b.lineEndingStyle?.isMixed == true
      ? presentation.headers[.b]?.distinctName : nil
    layout.show(header)
  }

  /// Whether the menu item of `choice` can act, with a checkmark at the format in effect.
  func validate(_ choice: ResultFormatChoice, item: NSMenuItem) -> Bool {
    guard let format = saving?.format, phase.unavailable == nil else {
      item.state = .off
      return false
    }
    item.state =
      switch choice {
      case .encoding(let encoding): encoding == format.encoding ? .on : .off
      case .lineEnding(let lineEnding): lineEnding == format.lineEnding ? .on : .off
      }
    return saves.state != .asking
  }
}
