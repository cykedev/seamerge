public import AppKit
public import FolderCompare
import GitSupport
import MergeModel
import PaneKit
public import SessionStorage
import os

/// The comparison of the first file of a collection, which a window that opens without its lines
/// waits for; `nil` if the file cannot even be shown as a file that cannot be compared.
typealias PendingFile = RunningComparison<CollectedComparison?>

/// What a window of a collection opens with: the files it names in its headers, without their
/// lines, and the comparison of its first file, while it runs.
struct CollectionOpening {
  /// The empty comparison of the first file that the list shows, or of the two folders while no
  /// such file is known.
  var session: Session

  var context: SessionContext

  /// The comparison of the first file, or `nil` while there is none.
  var comparison: PendingFile?

  /// Which file of the collection the window shows, and which files its list shows, listed
  /// already.
  var navigator: CollectionNavigator
}

/// A file of a collection ready to show: as the window read it, and what its panes show.
private struct ReadyFile {
  var collected: CollectedComparison
  var prepared: PreparedSession
}

extension SessionWindowController {
  /// Opens a window for `collection`: the list of its files in the sidebar, once there are two
  /// or the collection compares folders, and the first file beside it, drawn and started as
  /// `settings` say.
  ///
  /// The window keeps showing files as the collection receives them. Before the first file of
  /// two folders is known, it says that it compares them; it shows the first file that differs
  /// once they are compared, or the first one known by then if that takes longer than a moment.
  ///
  /// The window waits for the comparison of its first file as a window of one comparison does:
  /// one that is ready within ``comparisonWait`` fills the window before it shows; otherwise it
  /// shows with the headers of the file and empty panes, which fill once the file is compared.
  ///
  /// - Parameters:
  ///   - patch: The copy of the patch whose files `collection` holds, if it holds the files of a
  ///     patch; it goes with the window.
  ///   - sideLabels: The names given to the sides of the two folders that `collection` compares,
  ///     which the headers show in place of the names of the folders.
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the headers of the first file
  ///   can be made.
  public convenience init(
    collection: FileCollection, undoManager: UndoManager, settings: UserSettings,
    patch: PatchCopy? = nil, sideLabels: SideLabels = SideLabels()
  ) async throws(SessionLoadingError) {
    let start = ContinuousClock.now
    let opening = try await Self.opening(
      collection, settings: settings, patch: patch, sideLabels: sideLabels)
    self.init(
      session: opening.session,
      content: .collection(opening.navigator, firstFile: opening.comparison),
      context: opening.context, undoManager: undoManager, settings: settings,
      environment: .standard)
    await fillIfReady(
      opening, within: Self.comparisonWait - (ContinuousClock.now - start) / .seconds(1))
  }

  /// What a window of `collection` opens with: the headers of its first file that the list
  /// shows, and the comparison of that file in the comparison mode and with the ignore rules of
  /// `settings` begun away from the main actor; or the empty comparison of its two folders while
  /// no such file is known; the headers show `sideLabels` in place of the names of the folders.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the headers can be made.
  static func opening(
    _ collection: FileCollection, settings: UserSettings, patch: PatchCopy? = nil,
    sideLabels: SideLabels = SideLabels()
  ) async throws(SessionLoadingError) -> CollectionOpening {
    let navigator = CollectionNavigator(
      collection: collection, showsIdenticalFiles: settings.showsIdenticalFiles)
    navigator.listFiles()
    guard let file = navigator.listedIndices.first.map({ collection.files[$0] }) else {
      guard let folders = collection.folders else {
        // A window opens for the calls of an origin once its first file came, and for two
        // folders before any; the collection is told apart only at run time.
        preconditionFailure("A window of a collection needs a file to show")
      }
      return CollectionOpening(
        session: try await emptySession(of: folders, labels: sideLabels),
        context: SessionContext(folders: folders, sideLabels: sideLabels), navigator: navigator)
    }
    let options = ReadingOptions(mode: settings.comparisonMode, ignoreRules: settings.ignoreRules)
    // The comparison runs while the window is made, as that of a window of one comparison does.
    // The engine runs to its end even once the window shows another file or closed, since it
    // cannot stop midway; the window keeps what it finds, or drops it once closed. A comparison
    // of bytes ends then.
    let comparison = PendingFile { report in
      do {
        return try await CollectedComparison(
          old: file.old, new: file.new, at: file.path, options: options, reporting: report)
      } catch is CancellationError {
        return nil
      } catch {
        Self.logger.error("Cannot show \(file.path, privacy: .public): \(error, privacy: .public)")
        return nil
      }
    }
    var difftool = file.difftool
    difftool.filePosition = FilePosition(
      number: 1, count: max(collection.expectedCount ?? 0, navigator.listedIndices.count))
    return CollectionOpening(
      session: try await emptySession(
        of: Session.Inputs(a: file.old, b: file.new), kind: .diff, mode: options.mode),
      context: SessionContext(
        difftool: difftool, folders: collection.namingFolders, sideLabels: sideLabels,
        patch: patch, previousPath: file.previousPath),
      comparison: comparison, navigator: navigator)
  }

  /// Fills the window, which waits for the comparison of the first file of `opening`, before it
  /// shows if the comparison is there within `wait` seconds.
  func fillIfReady(_ opening: CollectionOpening, within wait: TimeInterval) async {
    guard let comparison = opening.comparison, wait > 0,
      await Self.outcome(of: comparison.task, within: wait) != nil
    else { return }
    await phase.filling?.value
  }

  /// Shows the file after the one in view in the list.
  @objc func showNextFile(_ sender: Any?) {
    guard canPerform(.nextFile), let index = collectionNavigator?.neighborIndex(forward: true)
    else { return }
    showFile(at: index)
  }

  /// Shows the file before the one in view in the list.
  @objc func showPreviousFile(_ sender: Any?) {
    guard canPerform(.previousFile),
      let index = collectionNavigator?.neighborIndex(forward: false)
    else { return }
    showFile(at: index)
  }

  /// The file of the list that `jump` goes on to: the one after or before the file in view, once
  /// no change lies after or before the current one; `nil` for any other jump, and while the window
  /// does not know the changes of the file in view yet.
  func fileIndex(beyond jump: BlockNavigation.Jump) -> Int? {
    guard let collectionNavigator, !collectionNavigator.goesToAnotherFile,
      navigation.target(of: jump) == nil
    else { return nil }
    switch phase {
    case .loading, .placeholder: return nil
    case .images(let images) where images.outcome == .comparing: return nil
    case .ready where comparisonSwitcher.bringingBack != nil: return nil
    case .ready, .images, .hex, .unavailable: break
    }
    return switch jump {
    case .nextChange: collectionNavigator.neighborIndex(forward: true)
    case .previousChange: collectionNavigator.neighborIndex(forward: false)
    case .nextOpenConflict, .previousOpenConflict, .firstChange, .lastChange: nil
    }
  }

  /// Lists the files of two folders that hold the same bytes as well, or leaves them out, and
  /// remembers the choice for the next such window.
  @objc func toggleIdenticalFiles(_ sender: Any?) {
    guard canPerform(.toggleIdenticalFiles), let collectionNavigator else { return }
    collectionSearch.cancel()
    collectionNavigator.changeFilter { $0.showsIdenticalFiles.toggle() }
    settings.showsIdenticalFiles = collectionNavigator.filter.showsIdenticalFiles
    showList(scrolling: true)
    announceOutcome(of: .toggleIdenticalFiles)
  }

  /// Puts the focus into the field that filters the list, and shows the list if it is hidden.
  @objc func filterFiles(_ sender: Any?) {
    guard canPerform(.filterFiles), let collectionLayout else { return }
    if collectionLayout.sidebarItem.isCollapsed {
      collectionLayout.toggleSidebar(sender)
    }
    window?.makeFirstResponder(collectionLayout.fileList.filterField)
  }

  /// Shows the file at `index` of the collection, once it is read, where the window left it, or
  /// at its first change; the focus stays where it is.
  ///
  /// The list selects the file at once. While a copy, undo, a reload or another comparison mode is
  /// under way in the file in view, the window goes on only once that shows; of several files
  /// chosen meanwhile, it goes to the last.
  ///
  /// With `landing`, the file shows the change that this names instead.
  ///
  /// A search through the files under way ends.
  func showFile(at index: Int, landingOn landing: BlockNavigation.Jump? = nil) {
    guard let collectionNavigator, collectionNavigator.canGo(toFileAt: index) else { return }
    collectionSearch.cancel()
    firstFileWait.cancel()
    collectionLayout?.fileList.select(index)
    go(toFileAt: index, landingOn: landing)
  }

  /// Puts the file in view away and reads the file at `index`, or the file in view anew, once the
  /// work under way in it has ended.
  ///
  /// Files without lines have no change to lose; the window leaves them at once.
  private func go(toFileAt index: Int, landingOn landing: BlockNavigation.Jump? = nil) {
    guard let collectionNavigator else { return }
    guard !(isChangingComparison && phase.holdsLines) else {
      collectionNavigator.choose(fileAt: index, landingOn: landing)
      stateDidChange()
      return
    }
    endReadingAnew()
    keepShownFile()
    let file = collectionNavigator.go(toFileAt: index, landingOn: landing)
    markChangedFilesInTheList()
    load(file)
  }

  /// Goes on to the file chosen while work was under way, now that it has ended, if there is one,
  /// and tells whether there was.
  func goToChosenFile() -> Bool {
    guard let collectionNavigator, let chosen = collectionNavigator.chosenFile else { return false }
    go(toFileAt: chosen.index, landingOn: chosen.landing)
    // The sides of the file left may have become other files while the window waited.
    if collectionNavigator.forgetChangesOfFilesNoLongerCompared() {
      markChangedFilesInTheList()
    }
    return true
  }

  /// Reads `file`, the file the window is about to show, or waits for its `comparison` that
  /// runs already, makes its panes away from the main actor and shows it.
  ///
  /// A file that is not ready within ``fileWait`` shows its headers and empty panes
  /// meanwhile, as a window of one comparison that opens does; one with a `comparison` does so
  /// at once, since the window opened with them. Another file to show, or closing the window,
  /// cancels the reading: the comparison of lines under way runs to its end, but neither shows nor
  /// is made ready for the panes; a comparison of bytes ends.
  private func load(_ file: CollectedFile, comparing comparison: PendingFile? = nil) {
    fileLoad?.cancel()
    let ready = readying(file, comparing: comparison)
    let filling = comparison.map { _ in fill(from: ready, of: file) }
    fileLoad = Task { [weak self] in
      await withTaskCancellationHandler {
        if let filling {
          await filling.value
        } else {
          await self?.show(from: ready, of: file)
        }
      } onCancel: {
        ready.cancel()
        comparison?.cancel()
      }
      guard !Task.isCancelled else { return }
      await self?.readAhead(after: file)
    }
    if let filling {
      beginWaiting(filling: filling, following: comparison?.percents)
    }
  }

  /// Reads `file`, or waits for its `comparison`, and makes its panes away from the main actor;
  /// `nil` if it cannot even be shown as a file that cannot be compared, or the reading was
  /// cancelled.
  private func readying(
    _ file: CollectedFile, comparing comparison: PendingFile?
  ) -> RunningComparison<ReadyFile?> {
    let generation = collectionNavigator?.diskGeneration
    return RunningComparison { @MainActor [weak self] report in
      let collected: CollectedComparison?
      if let comparison {
        collected = await comparison.value
        if let collected, let generation, let self, !hasFinished {
          collectionNavigator?.keep(collected, of: file, readIn: generation)
        }
      } else {
        collected = await self?.collectedComparison(of: file, reporting: report)
      }
      guard let self, let collected, !Task.isCancelled, !hasFinished else { return nil }
      return ReadyFile(
        collected: collected, prepared: await presentation.prepareLoaded(collected.session))
    }
  }

  /// Shows `file` once `ready` has it: at once if that is within ``fileWait``, otherwise after
  /// waiting for it with the headers of the file and empty panes; a file that cannot be shown
  /// says so below its headers either way.
  private func show(from ready: RunningComparison<ReadyFile?>, of file: CollectedFile) async {
    if fileWait > 0, let outcome = await Self.outcome(of: ready.task, within: fileWait),
      let made = outcome
    {
      await show(made, of: file, from: ready)
      return
    }
    guard await showWithoutLines(file), !ready.isCancelled else { return }
    let filling = fill(from: ready, of: file)
    beginWaiting(filling: filling, following: ready.percents)
    await filling.value
  }

  /// Fills the panes, which wait with the headers of `file`, once `ready` has it.
  private func fill(
    from ready: RunningComparison<ReadyFile?>, of file: CollectedFile
  ) -> Task<Void, Never> {
    Task { [weak self] in
      await self?.show(await ready.value, of: file, from: ready)
    }
  }

  /// Shows `outcome`, which `ready` had for `file`, with its panes made for the setup they have
  /// now, which may have changed since, as the headers of the file showed meanwhile; shows
  /// nothing once the window shows another file or closed.
  private func show(
    _ outcome: ReadyFile?, of file: CollectedFile, from ready: RunningComparison<ReadyFile?>
  ) async {
    var outcome = outcome
    if let made = outcome, made.prepared.setup != presentation.setup {
      outcome = ReadyFile(
        collected: made.collected,
        prepared: await presentation.prepareLoaded(made.collected.session))
    }
    guard !ready.isCancelled, collectionNavigator?.shows(file) == true, !hasFinished else {
      return
    }
    show(outcome, of: file)
  }

  /// Shows the headers of `file` above empty panes in place of the file in view, while it is
  /// read; tells whether it did, which it does not once the window shows another file or closed.
  private func showWithoutLines(_ file: CollectedFile) async -> Bool {
    let empty: Session
    do {
      empty = try await Self.emptySession(
        of: Session.Inputs(a: file.old, b: file.new), kind: .diff, mode: comparisonOptions.mode)
    } catch {
      // Empty files compare without fail; should they not, the window keeps what it shows, as
      // when the user went on to another file meanwhile.
      Self.logger.fault(
        "Cannot compare empty files for \(file.path, privacy: .public): \(error, privacy: .public)")
      return false
    }
    let prepared = await presentation.prepareLoaded(empty)
    guard !Task.isCancelled, collectionNavigator?.shows(file) == true, !hasFinished else {
      return false
    }
    show(
      CollectedComparison(session: empty, unavailable: nil), prepared: prepared, of: file,
      withoutLines: true)
    return true
  }

  /// Shows `ready`, the file in view ready to show, or, for `nil`, that it cannot be shown below
  /// its headers, which the window shows by then; a window that waited for it lets the lines
  /// fade in, does what it put off meanwhile, and tells VoiceOver once it shows.
  private func show(_ ready: ReadyFile?, of file: CollectedFile) {
    let waited = waitsForComparison
    if waited {
      endWaiting()
    }
    guard let ready else {
      collectionNavigator?.arrive()
      _ = collectionSearch.takeMatchToFind(inFileAt: file.path)
      // The headers of the file stand above empty panes; they say why they stay empty.
      let comparison = UnavailableComparison(
        old: file.old, new: file.new, reason: .comparisonFailed)
      phase = .unavailable(comparison)
      layout.showInPlaceOfTheLines(
        UnavailableComparisonView(
          title: comparison.title, message: comparison.message(in: SessionContext())))
      sessionDidChange()
      stateDidChange()
      return
    }
    if waited {
      fadeInTheLines()
    }
    show(ready.collected, prepared: ready.prepared, of: file)
    diskWatch.lookAgainIfAsked()
    followIgnoreRules()
    if findMatchOfTheSearch(in: file) || landOnChange(in: file) {
      return
    }
    guard waited, window?.isVisible == true else { return }
    presentation.announce(phase.unavailable?.title ?? comparedAnnouncement)
  }

  /// Goes to the change of `file`, which shows now, that a jump through the changes went on to, and
  /// tells whether there was such a jump; images whose pixels are still compared show it once they
  /// are.
  func landOnChange(in file: CollectedFile) -> Bool {
    if phase.images?.outcome == .comparing {
      return collectionNavigator?.landing != nil
    }
    guard let landing = collectionNavigator?.takeLanding() else { return false }
    land(on: landing, in: file)
    return true
  }

  /// Goes to the change that `landing` names in the file that the window went on to by a jump,
  /// and tells VoiceOver which file it is and where in it the jump landed.
  private func land(on landing: BlockNavigation.Jump, in file: CollectedFile) {
    var place = phase.unavailable?.title ?? comparedAnnouncement
    if let index = navigation.target(of: landing) {
      let name: String?
      if let images = phase.images {
        images.showChange(index, focused: focusedImageSide?.view, glides: false)
        name = images.changes?.spokenName(of: index)
      } else if let hex = phase.hex {
        hex.showChange(index, motion: .cut)
        name = hex.name(ofChange: index)
      } else {
        presentation.setCurrentBlock(index)
        presentation.showCurrentBlock()
        name = presentation.spokenPlace(ofBlock: index)
      }
      place = name ?? place
      stateDidChange()
    }
    presentation.announce(
      String(
        localized: "\((file.path as NSString).lastPathComponent). \(place)", bundle: .module,
        comment:
          "VoiceOver after Next Change went on to the next file, such as main.swift. Change 1 of 3, Line 14."
      ))
  }

  /// Sets up the list of the files and follows the collection as it receives more; the window
  /// shows the file whose `comparison` runs once it is there.
  func setUpCollection(comparingFirstFile comparison: PendingFile?) {
    guard let collectionNavigator, let collectionLayout else { return }
    let collection = collectionNavigator.collection
    // Files may have come while the window was made, some of them before the first.
    if let path = context.difftool?.path,
      let index = collection.files.firstIndex(where: { $0.path == path })
    {
      let file = collectionNavigator.go(toFileAt: index)
      // The window opened with the headers of the file.
      collectionNavigator.arrive()
      if let comparison {
        load(file, comparing: comparison)
      } else {
        collectionNavigator.keep(
          CollectedComparison(
            session: presentation.changes.session, unavailable: phase.unavailable),
          of: file, readIn: collectionNavigator.diskGeneration)
      }
    } else {
      // Files only come; the one whose comparison the window opened with is among them.
      assert(comparison == nil, "The first file of a collection stays in it")
    }
    collectionLayout.fileList.delegate = self
    collectionLayout.sidebarDidChange = { [weak self] in self?.updateMinimumSize() }
    collection.onChange = { [weak self] change in self?.collectionDidChange(change) }
    listFiles(scrolling: true)
    showStatus()
  }

  private func collectionDidChange(_ change: FileCollection.Change) {
    guard let collectionNavigator else { return }
    let collection = collectionNavigator.collection
    switch change {
    case .inserted(let index):
      collectionNavigator.fileWasInserted(at: index)
    case .updated:
      if !collection.isReceiving {
        // The window watches the file in view itself.
        collectionNavigator.filesChangedOnDisk()
      }
      followShownFile()
    case .complete:
      firstFileWait.cancel()
    }
    if collectionNavigator.forgetChangesOfFilesNoLongerCompared() {
      markChangedFilesInTheList()
    }
    listFiles(scrolling: false)
    showStatus()
    if case .complete = change {
      announceComplete(collection)
    }
  }

  /// Tells VoiceOver that all files of `collection` came, or how many of two folders differ,
  /// after the file that the window may show with the last of them.
  private func announceComplete(_ collection: FileCollection) {
    if let summary = differingSummary {
      presentation.announce(summary)
    } else if collection.files.count > 1 {
      presentation.announce(FileListViewController.receivedText(collection.files.count))
    }
  }

  /// Finds the file in view again after the files of folders changed: reads it anew if its sides
  /// changed or it became readable or unreadable, and shows the next file of the list in its
  /// place if it went; a window that is to go to another file does only that.
  private func followShownFile() {
    guard let collectionNavigator else { return }
    switch collectionNavigator.followShownFile() {
    case .stays:
      return
    case .readsAnew:
      guard collectionNavigator.selectedIndex == collectionNavigator.fileIndex else { return }
      // Changes kept of sides that are other files now go as the window looks at the changes
      // of the folders next.
      go(toFileAt: collectionNavigator.fileIndex)
    case .went(let next):
      guard collectionNavigator.selectedIndex == nil else { return }
      // The next file in the order takes its place. The list in view follows after it, as for
      // every change of the files: shown with no file in view, it would show its first.
      collectionNavigator.listFiles()
      if let index = collectionNavigator.listedIndex(from: next) {
        showFile(at: index)
      }
    }
  }

  /// Lists the files that the filter lets through as the collection holds them now, and shows
  /// the list; with `scrolling`, the selected row comes into view.
  private func listFiles(scrolling: Bool) {
    collectionNavigator?.listFiles()
    showList(scrolling: scrolling)
  }

  /// Shows the files that the navigator lists, keeps the file chosen last selected if the list
  /// shows it, and shows the first file of two folders once the list has one and it is certain
  /// or ``firstFileWait`` is over; with `scrolling`, the selected row comes into view.
  private func showList(scrolling: Bool) {
    guard let collectionNavigator, let collectionLayout else { return }
    let collection = collectionNavigator.collection
    collectionLayout.fileList.show(
      collectionNavigator.listedGroups, of: collection.files,
      selecting: collectionNavigator.selectedIndex,
      scrolling: scrolling)
    let hasList = collection.folders != nil || collection.files.count > 1
    collectionLayout.hasList = hasList
    toolbar.showsSidebarButton(hasList)
    if collectionNavigator.selectedIndex == nil, let first = collectionNavigator.listedIndices.first
    {
      if collection.folders != nil, collection.isReceiving, !firstFileWait.isOver {
        firstFileWait.begin { [weak self] in self?.showList(scrolling: scrolling) }
      } else {
        showFile(at: first)
        presentation.announce(
          collection.files[first].change.presentation.toolTip(
            for: collection.files[first].path))
      }
    }
    showPlaceholderIfNeeded()
    context.difftool?.filePosition = collectionNavigator.filePosition
    sessionDidChange()
    stateDidChange()
  }

  /// Says in place of the lines why no file of two folders is shown, while none is.
  private func showPlaceholderIfNeeded() {
    guard let collectionNavigator, collectionNavigator.selectedIndex == nil else { return }
    let collection = collectionNavigator.collection
    let placeholder: CollectionPlaceholder =
      if collection.isReceiving {
        .comparing
      } else if collection.files.allSatisfy({ $0.change == .identical }) {
        .sameFiles
      } else {
        .noFile
      }
    guard placeholder != phase.placeholder else { return }
    if waitsForComparison {
      // The file the window waited for went from the folders; there is nothing left to wait for.
      endWaiting()
    }
    phase = .placeholder(placeholder)
    layout.showInPlaceOfTheLines(
      UnavailableComparisonView(title: placeholder.title, message: placeholder.message))
  }

  /// Shows below the list how far a search through the files is once it takes a while, how many
  /// files have come while more come, how far the comparison of two folders is, or what it found.
  func showStatus() {
    guard let collection, let fileList = collectionLayout?.fileList else { return }
    if let progress = collectionSearch.shownProgress {
      fileList.showStatus(
        CollectionSearch.progressText(progress.file, of: progress.count), isBusy: true)
    } else if collection.folders != nil {
      fileList.showStatus(
        differingSummary
          ?? FileListViewController.comparingText(
            collection.comparedCount, of: collection.pairedCount),
        isBusy: collection.isReceiving)
    } else {
      fileList.showStatus(
        collection.isReceiving
          ? FileListViewController.receivingText(
            collection.files.count, of: collection.expectedCount) : nil,
        isBusy: true)
    }
  }

  /// How many files of two compared folders differ, once they are compared.
  private var differingSummary: String? {
    guard let collection, collection.folders != nil, !collection.isReceiving else { return nil }
    let differing = collection.files.count { file in
      [.modified, .added, .deleted].contains(file.change) || file.previousPath != nil
    }
    return FileListViewController.differingText(differing, of: collection.files.count)
  }

  /// Shows `collected`, the comparison of `file` whose panes show `prepared`, in place of the file
  /// in view, where the window left the file, or at its first change; `withoutLines`, only the
  /// headers of the file above empty panes, until the window waits for its lines.
  private func show(
    _ collected: CollectedComparison, prepared: PreparedSession, of file: CollectedFile,
    withoutLines: Bool = false
  ) {
    guard let collectionNavigator else { return }
    collectionNavigator.arrive()
    var difftool = file.difftool
    difftool.filePosition = collectionNavigator.filePosition
    context = SessionContext(
      difftool: difftool, folders: collectionNavigator.collection.namingFolders,
      sideLabels: context.sideLabels, patch: context.patch, previousPath: file.previousPath)
    let session = collected.session
    let hadFocusInPlaceOfTheLines = focusedHexSide != nil
    phase =
      withoutLines ? .loading(nil) : collected.unavailable.map(SessionPhase.unavailable) ?? .ready
    if !withoutLines {
      takeFiles(of: collected)
    }
    imageDisplay.drawing?.cancel()
    if let unavailable = collected.unavailable {
      layout.showInPlaceOfTheLines(
        UnavailableComparisonView(
          title: unavailable.title, message: unavailable.message(in: SessionContext())))
    } else if !withoutLines, let images = collected.images {
      showImages(images, compared: collected.imageComparison)
    } else if !withoutLines, let hex = collected.hex {
      showHex(hex, at: collectionNavigator.hexPlace(of: file))
    } else {
      layout.showLinesAgain()
      restoreLineArrangement()
      if hadFocusInPlaceOfTheLines, let pane = presentation.leadingPane {
        window?.makeFirstResponder(pane.documentView)
      }
    }
    resultUndo.endTypingRun()
    presentation.showOtherFiles(prepared)
    presentation.show(SideHeader.headers(of: session, context: context))
    detectedLanguage = SessionSyntax.language(of: session, context: SessionContext())
    syntaxPath = SessionSyntax.path(of: session, context: SessionContext())
    presentation.colorSyntax(as: syntaxLanguage)
    sessionUndoManager.removeAllActions()
    comparisonSwitcher.forgetShownBefore()
    sessionDidChange()
    watchFiles()
    if let readSince = collected.readSince {
      diskWatch.lookIfModified(since: readSince)
    }
    if !withoutLines, collected.hex?.holdsLines ?? true {
      restorePlace(of: file)
    }
    window?.representedURL = editableFileURL
    if !withoutLines, imageDisplay.showsDrawingsAsImages {
      drawShownFiles()
    }
    if collected.unavailable != nil, let window,
      layout.sourcePanes.contains(where: { window.firstResponder === $0.pane.documentView })
    {
      // The panes are hidden; the list is the closest place for the focus to stay.
      window.makeFirstResponder(collectionLayout?.fileList.tableView)
    }
    stateDidChange()
  }

  /// Keeps the place in the file in view and its copied changes, as the window is about to show
  /// another file or to read it anew; from then on, the navigator alone holds the changes.
  ///
  /// A window that waits for the file has neither yet, and the navigator still keeps the changes it
  /// waits to show; one that has put a file away already has nothing more to keep.
  private func keepShownFile() {
    guard let collectionNavigator, collectionNavigator.heldFile != nil else { return }
    defer { changedSides.clearEditedSides() }
    switch phase {
    case .loading:
      return
    case .ready:
      collectionNavigator.keepPlace(currentPlace)
      collectionNavigator.keepChanges(changedSides.shownChanges)
    case .images:
      collectionNavigator.keepPlace(currentPlace)
      collectionNavigator.keepChanges(changedSides.shownChanges)
    case .hex(let hex):
      if let place = hex.place {
        collectionNavigator.keepPlace(place)
      }
      if holdsLines {
        collectionNavigator.keepPlace(currentPlace)
        collectionNavigator.keepChanges(changedSides.shownChanges)
      }
    case .unavailable, .placeholder:
      collectionNavigator.keepPlace(currentPlace)
    }
  }

  /// Takes the files of `collected`, the file in view about to show: its copied changes, which
  /// the window holds itself from now on; else the files as read, whose bytes on disk the window
  /// need not keep until a copy changes them, nor of the files it showed before.
  private func takeFiles(of collected: CollectedComparison) {
    guard let collectionNavigator, let shown = collectionNavigator.shownFile else { return }
    if collectionNavigator.changedFiles[shown.path] != nil {
      collectionNavigator.takeChangesOfShownFile()
      // Another app may have written the files meanwhile, which the window did not watch.
      diskWatch.filesMayHaveChanged()
    } else {
      takeAsOnDisk(collected.session.inputs.values)
    }
  }

  /// The place the window shows now: the current block and the row at the reading line.
  private var currentPlace: FilePlace {
    let place = presentation.leadingPane?.rowAtReadingLine ?? (row: 0, fraction: 0)
    return FilePlace(
      currentBlock: presentation.currentBlock, row: place.row, fraction: place.fraction,
      lineArrangement: presentation.lineArrangement)
  }

  /// Shows `file` where the window left it, or from its top at its first change.
  ///
  /// The file may have fewer changes than when the window left it, as after another comparison
  /// mode; the current change is then its last.
  private func restorePlace(of file: CollectedFile) {
    guard let pane = presentation.leadingPane ?? layout.sourcePanes.first?.pane else { return }
    guard let place = collectionNavigator?.place(of: file) else {
      presentation.setCurrentBlock(presentation.navigation.firstChange)
      presentation.showCurrentBlock()
      return
    }
    let lastBlock = presentation.changes.blocks.indices.last
    presentation.setCurrentBlock(
      place.currentBlock.flatMap { block in lastBlock.map { min(block, $0) } })
    guard place.lineArrangement == presentation.lineArrangement else {
      // The row counts otherwise since the arrangement changed; the current block stays in view.
      presentation.showCurrentBlock()
      return
    }
    pane.scroll(toPlaceRowAtReadingLine: place.row, fraction: place.fraction, motion: .cut)
  }

  /// The comparison of `file` as the window compares its files, from those read already or read
  /// now; `nil` if it cannot even be shown as a file that cannot be compared.
  ///
  /// `report` hears the percents of the work that is done, as far as they can be told.
  private func collectedComparison(
    of file: CollectedFile, reporting report: @escaping @Sendable (Int) -> Void
  ) async -> CollectedComparison? {
    guard let collectionNavigator else { return nil }
    return await readFile(collectionNavigator, file, readingOptions, report)
  }

  /// Reads the file after `file` in the list ahead as the window compares its files.
  private func readAhead(after file: CollectedFile) async {
    await collectionNavigator?.readAhead(after: file, options: readingOptions)
  }

  /// The empty comparison of `folders`, which gives the window its headers before it shows a
  /// file of them: the names in `labels`, else those of the folders.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if even that fails.
  private static func emptySession(
    of folders: FolderPair, labels: SideLabels
  ) async throws(SessionLoadingError) -> Session {
    let distinct = folders.distinctNames
    let names = (
      left: labels.label(ofLeft: true) ?? distinct.left,
      right: labels.label(ofLeft: false) ?? distinct.right
    )
    do {
      return try await Session.diff(
        old: SourceFile(bytes: Data(), label: names.left),
        new: SourceFile(bytes: Data(), label: names.right),
        mode: .windowDefault)
    } catch {
      throw .comparisonFailed
    }
  }
}

extension SessionWindowController: FileListDelegate {
  func fileList(_ fileList: FileListViewController, didSelectFileAt index: Int) {
    showFile(at: index)
  }

  func fileList(_ fileList: FileListViewController, didChangeFilter text: String) {
    collectionSearch.cancel()
    collectionNavigator?.changeFilter { $0.text = text }
    showList(scrolling: true)
  }
}
