import AppKit
import MergeModel
import os

/// The files behind the window: watched on disk and reloaded when they change, and chosen anew
/// with Change Files.
extension SessionWindowController {
  /// Watches the files of the session and the file of the result, each once; files watched
  /// already go on being watched.
  func watchFiles() {
    var urls = presentation.changes.session.inputs.values.compactMap(\.url)
    if let url = saving?.url {
      urls.append(url)
    }
    diskWatch.watch(urls)
  }

  /// Asks about the file of the result if another app changed it while the window opened, once the
  /// window shows, since it asks in a sheet.
  func lookAtResultFileOnceShown() {
    guard looksAtResultFileOnceShown, window?.isVisible == true else { return }
    looksAtResultFileOnceShown = false
    guard let saving, let url = saving.url, FoundResultFile(at: url).bytes != saving.diskBytes
    else { return }
    diskWatch.filesMayHaveChanged()
  }

  /// Asks whether to reload the result file if another app changed it since the window saw it
  /// last, once for every change.
  private func reloadChangedResult() async {
    guard let saving, let url = saving.url, let window, let bytes = FoundResultFile(at: url).bytes,
      bytes != saving.diskBytes, bytes != saving.askedBytes
    else { return }
    await offerToReloadResult(bytes, of: url, in: window)
  }

  /// Asks in `window` whether to reload the result file at `url`, into which another app wrote
  /// `bytes`, and tells whether there is nothing left to save: the user chose to reload, or
  /// `beforeSaving`, not to save.
  ///
  /// Keeping the window's version leaves it to be saved over the file, so the window counts as
  /// unsaved. Reloading takes the file as it is by then as the result, as a step of undo; a merge of
  /// a file with conflict markers has its markers read anew instead. Where that is not possible, or
  /// the user does not go through with it, the window stays as it is and asks again before it saves.
  ///
  /// A file whose conflict markers cannot be read anew does not reload: the window says so and
  /// keeps its version.
  @discardableResult
  func offerToReloadResult(
    _ bytes: Data, of url: URL, beforeSaving: Bool = false, in window: NSWindow
  ) async -> Bool {
    // The file no longer holds what the window shows.
    saving?.askedBytes = bytes
    saving?.saved = nil
    defer { stateDidChange() }
    if let line = await foreignMarkerLine(in: bytes) {
      return await !keepVersion(
        over: bytes, of: url, markedInLine: line, beforeSaving: beforeSaving, in: window)
    }
    let discardedCount = await discardedDecisionCount(reloading: bytes)
    guard !hasFinished else { return true }
    guard
      await prompts.confirmReloadingChangedFile(
        url.lastPathComponent,
        consequence: discardedCount == 0 ? .undoable : .discardsDecisions(discardedCount),
        in: window)
    else {
      saving?.diskBytes = bytes
      return false
    }
    let bytes = await contents(of: url, askedAboutAs: bytes)
    saving?.askedBytes = bytes
    if let line = await foreignMarkerLine(in: bytes) {
      return await !keepVersion(
        over: bytes, of: url, markedInLine: line, beforeSaving: beforeSaving, in: window)
    }
    guard !hasFinished else { return true }
    if await reloadResult(
      from: bytes, of: url, discardingUnasked: discardedCount, in: window)
    {
      saving?.diskBytes = bytes
    }
    return true
  }

  /// The line of the first conflict marker in a result file that holds `bytes` which the result
  /// does not have, or `nil` if there is none.
  ///
  /// It is `nil` as well for a merge of a file with conflict markers as long as they set apart whole
  /// conflicts, which the window reads anew, or are broken, which it says as it reads them.
  private func foreignMarkerLine(in bytes: Data) async -> Int? {
    if context.conflictFile != nil {
      guard case .failure(.noConflictMarkers) = await Self.sides(of: bytes) else { return nil }
    }
    guard let result = presentation.result else { return nil }
    return await Self.foreignMarkerLine(in: bytes, besides: result)
  }

  /// The line of the first conflict marker in `bytes` that `result` does not have, looked for away
  /// from the main actor.
  @concurrent
  private static func foreignMarkerLine(in bytes: Data, besides result: ResultState) async -> Int? {
    SourceFile(bytes: bytes, label: "").text.flatMap { text in
      result.document.firstForeignMarkerLine(in: text, besides: result.text)
    }
  }

  /// Says that the window keeps its version over the result file at `url`, which holds `bytes` with
  /// a conflict marker in `line`, and tells whether it does; `beforeSaving`, the user may choose not
  /// to save instead, and saving asks again the next time.
  private func keepVersion(
    over bytes: Data, of url: URL, markedInLine line: Int, beforeSaving: Bool, in window: NSWindow
  ) async -> Bool {
    guard !hasFinished,
      await prompts.keepVersion(
        overMarkersIn: url.lastPathComponent, line: line, beforeSaving: beforeSaving,
        caller: context.waitingCaller, in: window)
    else { return false }
    saving?.diskBytes = bytes
    return true
  }

  /// How many decisions reloading a result file that holds `bytes` discards: those of a merge of
  /// a file with conflict markers about conflicts that the file no longer has.
  private func discardedDecisionCount(reloading bytes: Data) async -> Int {
    guard context.conflictFile != nil, let result = presentation.result,
      case .success(let sides) = await Self.sides(of: bytes),
      let session = await comparison(of: sides)
    else { return 0 }
    return await Self.reloading(result, to: session).discardedDecisionCount
  }

  /// What the file at `url` holds now that the user chose to reload it, once it is at rest if it
  /// changed since the window asked about it with `bytes`; `bytes` if it is gone.
  private func contents(of url: URL, askedAboutAs bytes: Data) async -> Data {
    guard FoundResultFile(at: url).bytes != bytes else { return bytes }
    do {
      try await diskWatch.waitUntilFilesRest()
    } catch {
      // The window closes.
      return bytes
    }
    return FoundResultFile(at: url).bytes ?? bytes
  }

  /// Shows what `bytes`, which the result file at `url` holds, make of the merge, and tells
  /// whether it did: the sides of their conflict markers, if the window merges a file with
  /// markers and it still has some, else their text as the result; asks first if more than
  /// `count` decisions would be lost.
  private func reloadResult(
    from bytes: Data, of url: URL, discardingUnasked count: Int, in window: NSWindow
  ) async -> Bool {
    let file = SourceFile(bytes: bytes, label: url.lastPathComponent)
    if context.conflictFile != nil {
      switch await Self.sides(of: bytes) {
      case .success(let sides):
        return await reloadSides(
          sides, of: url, format: saving?.format.adopting(formatOf: file), discardingUnasked: count)
      case .failure(.malformedMarkers(let markup)):
        await prompts.reportFailedReading(.malformedConflictMarkers(url, markup), in: window)
        return false
      // Another app resolved the conflicts, or changed the file after the user did.
      case .failure(.noConflictMarkers), .failure(.unreadableFile):
        break
      }
    }
    guard let text = file.text else {
      await prompts.reportFailedReading(.binaryFile(url), in: window)
      return false
    }
    return await takeOverResult(text, of: file, in: window)
  }

  /// Makes `text`, that of the result file `file`, the result, as one step of undo, and tells
  /// whether it could.
  ///
  /// Every open conflict is resolved, and the lines that changed count as typed; the blocks
  /// without such lines keep their decisions. The result is written as the file is from now on.
  /// The window goes to the first of the changes, unless one of them is in view.
  ///
  /// The window then shows what the file holds. A merge that no one waits for counts as saved,
  /// as a document reverted to its file does, and undo takes it back to unsaved. A merge that a
  /// command waits for counts as unsaved until the user saves, even if it was saved before: the
  /// file holds what another app wrote, and only saving tells the command that the merge is done.
  private func takeOverResult(
    _ text: String, of file: SourceFile, in window: NSWindow
  ) async -> Bool {
    // The user may decide or type while the texts are compared; that then starts over from the
    // result as it is now.
    while let result = presentation.result {
      let takeover: FileTextPlan
      switch await Self.taking(over: text, in: result) {
      case .success(let success): takeover = success
      case .failure(let error):
        Self.logger.notice("The changed file cannot be compared: \(error, privacy: .public)")
        await prompts.reportFailedComparison(in: window)
        return false
      }
      guard !hasFinished else { return false }
      guard isShowing(result) else { continue }
      // Both steps go into the group of undo of this event.
      let previousBlock = presentation.currentBlock
      resultUndo.carryOut(takeover.plan, named: Self.reloadName, revealing: true)
      if let saving {
        setResultFormat(saving.format.adopting(formatOf: file), named: Self.reloadName)
      }
      if var saving, let result = presentation.result {
        saving.saved =
          context.waitingCaller == nil
          ? SavedResult(result, session: presentation.changes.session, format: saving.format)
          : nil
        self.saving = saving
      }
      stateDidChange()
      presentation.announceOutcome(
        Self.reloadOutcome(changeCount: takeover.changeCount), comingFrom: previousBlock)
      return true
    }
    return false
  }

  /// What VoiceOver hears after a reload of the result file, whose lines differed in
  /// `changeCount` places.
  private static func reloadOutcome(changeCount: Int) -> String {
    changeCount == 0
      ? String(
        localized: "Reloaded: no lines changed", bundle: .module,
        comment:
          "VoiceOver after reloading a result file that differs only in how its lines end or in its encoding."
      )
      : String(
        localized: "Reloaded: \(changeCount) changed places", bundle: .module,
        comment:
          "VoiceOver after reloading a result file that another app changed, such as 3 changed places."
      )
  }

  /// The plan that takes over `text` into `result`, worked out away from the main actor, or why
  /// there is none.
  @concurrent
  private static func taking(
    over text: String, in result: ResultState
  ) async -> Result<FileTextPlan, MergeModelError> {
    do throws(MergeModelError) {
      return .success(try result.document.planTakingOver(text, replacing: result.text))
    } catch {
      return .failure(error)
    }
  }

  /// Compares the files of the session anew if one of them changed on disk.
  ///
  /// A file of a comparison with copied changes is not reloaded without asking: a sheet offers
  /// to keep the window's version, which Save writes over the file later, or to reload it. A
  /// file without such changes reloads at once.
  private func reloadChangedSources() async {
    if let hex = phase.hex, !hex.sides.holdsLines {
      await reloadChangedBytes(of: hex)
      return
    }
    if phase.unavailable != nil {
      await reloadInPlaceOfTheLines()
      return
    }
    guard await !reloadChangedImages() else { return }
    let session = presentation.changes.session
    var changed: [Role: SourceFile] = [:]
    for (role, file) in session.inputs {
      guard let url = file.url,
        let bytes = FileManager.default.contents(atPath: url.path(percentEncoded: false)),
        changedSides.isChange(bytes, of: file), !diskWatch.hasSeen(bytes, at: url)
      else { continue }
      changed[role] = SourceFile(bytes: bytes, label: file.label, url: url)
    }
    guard !changed.isEmpty else { return }
    // SVG documents shown as images reload as text and are drawn again.
    let redraws = phase.images != nil
    if redraws {
      showTextOfDrawings()
    }
    defer {
      if redraws, imageDisplay.showsDrawingsAsImages {
        drawShownFiles()
      }
    }
    collectionNavigator?.shownFileChangedOnDisk()
    // Reloaded or not, the window has seen these bytes: it asks no more about them, and an undo
    // that brings back the files before stays.
    for file in changed.values {
      if let url = file.url {
        diskWatch.remember(file.bytes, at: url)
      }
    }
    var reloaded = changed
    if let window {
      for (role, file) in changed where Side(role).map(changedSides.isEdited) ?? false {
        guard let url = file.url else { continue }
        let name = url.lastPathComponent
        let consequence = consequence(ofReloading: reloaded.values)
        if !(await prompts.confirmReloadingChangedFile(
          name, consequence: consequence, in: window))
        {
          // The file no longer holds what the window knew of it; the window's version stays
          // unsaved.
          changedSides.noteOnDisk([file])
          reloaded[role] = nil
        }
      }
    }
    guard !reloaded.isEmpty else {
      updateEditedFiles()
      stateDidChange()
      return
    }
    await reloadFiles(reloaded)
  }

  /// What reloading `files`, sides of the comparison in view, does to its copied changes.
  func consequence(ofReloading files: some Sequence<SourceFile>) -> ReloadConsequence {
    files.contains { fileAsChosen($0).isBinary } ? .discardsChangesForGood : .undoable
  }

  /// Compares the files of the session anew with `files` in their roles, as they are on disk
  /// now, as one step of undo; asks first if decisions of a merge would be lost.
  ///
  /// Files of a comparison that are no text any more show as what they are.
  func reloadFiles(_ files: [Role: SourceFile]) async {
    let session = presentation.changes.session
    if session.kind == .diff, let binary = files.values.first(where: { fileAsChosen($0).isBinary })
    {
      await showWithoutLines(files, for: binary)
      return
    }
    let inputs = session.inputs.mapValuesWithRoles { role, file in files[role] ?? file }
    guard let reloaded = await compare(inputs, as: session) else {
      if session.kind == .diff, let window {
        await prompts.reportFailedComparison(in: window)
      }
      return
    }
    if session.kind == .diff {
      changedSides.noteOnDisk(files.values)
    }
    let name =
      files.count == 1 ? files.keys.first.flatMap { presentation.headers[$0]?.distinctName } : nil
    await replaceSession(with: reloaded) { count, window in
      await self.prompts.confirmReloading(name, discarding: count, in: window)
    }
  }

  /// Shows the files of the comparison, of which `files` changed on disk and `binary` is no text any
  /// more, as what they are now, without the copied changes that the user let go.
  ///
  /// The window reads them as the one comparison under way, so that nothing is copied or undone
  /// meanwhile, which would go unasked. Where the other side has copied changes that are not saved,
  /// or a copy still runs, a sheet says why the files are not reloaded, and the window keeps what it
  /// shows.
  private func showWithoutLines(_ files: [Role: SourceFile], for binary: SourceFile) async {
    let keepsChanges = changedSides.editedSides.contains { files[$0.role] == nil }
    if !keepsChanges, !comparisonSwitcher.isComparing {
      await comparisonSwitcher.whileComparingAnew { await reloadInPlaceOfTheLines() }
    } else if let window, let url = binary.url {
      await prompts.reportFailedReading(.binaryFile(url), in: window)
    }
  }

  /// `file` as the window reads it: where the user chose to see it as text, NUL bytes make it no
  /// less one.
  private func fileAsChosen(_ file: SourceFile) -> SourceFile {
    chosenViews[shownPath] == .text ? file.readingNULBytesAsText : file
  }

  /// The comparison of `files` in the kind and with the options and ignore rules of `session`,
  /// or `nil` if they cannot be compared, such as after one became binary; the window then keeps
  /// what it shows.
  func compare(
    _ files: Session.Inputs<SourceFile>, as session: Session
  ) async -> Session? {
    let files = files.mapValues(fileAsChosen)
    do {
      switch session.kind {
      case .merge:
        return try await Session.merge(
          base: files.base, a: files.a, b: files.b, options: session.options)
      case .diff:
        return try await Session.diff(
          old: files.a, new: files.b, mode: session.options.mode, ignoring: session.ignoreRules)
      }
    } catch {
      Self.logger.notice("The changed files cannot be compared: \(error, privacy: .public)")
      return nil
    }
  }

  /// Shows `session`, a comparison of the files of the window as they are now, keeping each
  /// decision that belongs to the same block without doubt, as one step of undo; tells whether
  /// it did.
  ///
  /// If decisions would be lost, `ask` asks first with their number. With a `format`, the result
  /// is written in it from now on, which belongs to the same step.
  @discardableResult
  func replaceSession(
    with session: Session, format: ResultFormat? = nil,
    askingWith ask: (Int, NSWindow) async -> Bool
  ) async -> Bool {
    guard let window else { return false }
    guard presentation.result != nil else {
      show(await prepared(.comparison(session)), named: Self.reloadName)
      return true
    }
    // The user may decide or type while the new comparison is made ready; it then starts over
    // from the result as it is now.
    while let result = presentation.result {
      let reload = await Self.reloading(result, to: session)
      if reload.discardedDecisionCount > 0 {
        guard await ask(reload.discardedDecisionCount, window) else { return false }
        // Asking took a moment; a decision made meanwhile goes into the reload as well.
        guard isShowing(result) else { continue }
      }
      let prepared = await prepared(.merge(reload.result))
      guard isShowing(result) else { continue }
      show(prepared, named: Self.reloadName)
      if let format {
        // Both steps go into the group of undo of this event.
        setResultFormat(format, named: Self.reloadName)
      }
      return true
    }
    return false
  }

  /// What reloading `result` with `session`, a comparison of the files as they are now, makes
  /// of it: the result of the new merge with each decision that belongs to the same block
  /// without doubt, and how many decisions it discards; worked out away from the main actor.
  @concurrent
  private static func reloading(
    _ result: ResultState, to session: Session
  ) async -> (result: ResultState, discardedDecisionCount: Int) {
    let reload = result.document.planReloading(to: session, text: result.text)
    var document = result.document
    _ = document.apply(reload.plan, replacedTexts: [result.text])
    return (
      ResultState(document: document, text: reload.plan.replacements.map(\.text).joined()),
      reload.discardedDecisionCount
    )
  }

  /// What Undo calls reloading files that changed on disk, and the button of the sheets that
  /// ask whether to.
  static var reloadName: String {
    String(
      localized: "Reload", bundle: .module,
      comment:
        "Files that changed on disk: the button of a sheet that offers to show them as they are now, and the step of the Undo menu that did."
    )
  }

  /// Asks in a sheet for other files in the roles of the window, filled with those it shows,
  /// and compares those in their place.
  @objc func changeFiles(_ sender: Any?) {
    guard canPerform(.changeFiles), changeFilesSheet == nil, let window,
      let comparison = fileComparison
    else { return }
    let sheetWindow = CompareFilesWindow()
    let sheet = CompareFilesWindowController(
      purpose: .change(presentation.changes.session.kind), displayOptions: displayOptions,
      panels: SystemPanels(), pasteboard: pasteboard, window: sheetWindow
    ) { [weak self] text in self?.presentation.announce(text) }
    sheet.fill(comparison)
    sheet.onOpen = { [weak self] comparison in try await self?.changeFiles(to: comparison) }
    changeFilesSheet = sheet
    window.beginSheet(sheetWindow) { [weak self] _ in self?.changeFilesSheet = nil }
  }

  /// The files of the window in their roles, pasted text as such, or `nil` if a file was not
  /// read from disk.
  var fileComparison: FileComparison? {
    let files = presentation.changes.session.inputs
    guard let left = files.a.url, let right = files.b.url else { return nil }
    let base = files.base
    guard base == nil || base?.url != nil else { return nil }
    return FileComparison(
      left: left, base: base?.url, right: right, pastedTexts: context.pastedTexts)
  }

  /// Compares the files of `comparison` in place of those the window shows, in its comparison
  /// mode, keeping each decision that belongs to the same block without doubt, as one step of
  /// undo; ends the sheet of Change Files once the files are read, and asks first if decisions
  /// would be lost.
  ///
  /// - Throws: Why the files cannot be compared, before anything changes.
  func changeFiles(to comparison: FileComparison) async throws(SessionLoadingError) {
    let file = comparison.sessionFile(at:)
    let mode = comparisonOptions.mode
    let session =
      if let base = comparison.base {
        try await Session.loadMerge(
          base: file(base), a: file(comparison.left), b: file(comparison.right), mode: mode)
      } else {
        try await Session.loadDiff(
          old: file(comparison.left), new: file(comparison.right), mode: mode)
      }
    if let window, let sheetWindow = changeFilesSheet?.window {
      window.endSheet(sheetWindow)
    }
    guard await saveChangedFilesAskingFirst() else { return }
    if session.kind == .diff {
      changedSides.noteOnDisk(session.inputs.values)
    }
    let isReplaced = await replaceSession(with: session) { count, window in
      await self.prompts.confirmChangingFiles(discarding: count, in: window)
    }
    if isReplaced {
      removePastedTexts(apartFrom: session)
    }
    guard isReplaced, var saving else { return }
    saving.format = ResultFormat(resultOf: session)
    self.saving = saving
    showResultFormat()
    stateDidChange()
  }
}

extension SessionWindowController {
  /// Removes the copies of pasted text that `session`, now shown in place of the files before,
  /// no longer compares.
  ///
  /// Undo of Change Files still shows that text, which the window holds; it is no longer known
  /// as pasted, so it stays a side that is never written, as a file that is gone is.
  private func removePastedTexts(apartFrom session: Session) {
    let shown = Set(session.inputs.values.compactMap(\.url))
    for (url, text) in context.pastedTexts where !shown.contains(url) {
      text.remove()
      context.pastedTexts[url] = nil
    }
  }
}

extension SessionWindowController: DiskWatchDelegate {
  /// Whether the window can reload its files: none once it closed or while it shows why they
  /// cannot be compared, unless a file of images or bytes is gone and may come back or another app
  /// kept writing to it, and none yet while it saves, compares or waits for their lines.
  func readinessToReload(for watch: DiskWatch) -> DiskWatch.Readiness {
    if hasFinished { return .nothingToReload }
    if let unavailable = phase.unavailable {
      guard filesInPlaceOfTheLines != nil else { return .nothingToReload }
      switch unavailable.reason {
      case .unreadableFile: return .ready
      case .filesKeepChanging: return .readyAtRest
      default: return .nothingToReload
      }
    }
    return comparisonSwitcher.isComparing || saves.state == .writing || waitsForComparison
      ? .busy : .ready
  }

  /// Reloads what changed on disk: asks about a result file that another app changed, and
  /// compares the files of the session anew, keeping the decisions that belong to the same
  /// blocks, after asking if others would be lost.
  func reloadChangedFiles(for watch: DiskWatch) async {
    await reloadChangedResult()
    await reloadChangedSources()
  }

  /// Gives the commands and buttons back that wait while the window reloads.
  func diskWatchDidReload(_ watch: DiskWatch) {
    guard !hasFinished else { return }
    stateDidChange()
  }
}
