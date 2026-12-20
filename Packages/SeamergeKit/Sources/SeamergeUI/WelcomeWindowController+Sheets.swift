public import AppKit
import MergeModel
import os

/// The sheets Compare Files and Merge Files on the welcome window, and what the window does with
/// files from the Dock, the service Compare with Seamerge and a drop.
///
/// A single file with a whole conflict, however it comes, opens at once as the merge of the
/// sides its markers set apart, unless a sheet of files is shown; any other single file goes
/// into the sheet as before.
extension WelcomeWindowController {
  private static let logger = Logger(category: "SeamergeUI")

  /// Shows the window and on it the sheet Compare Files.
  @objc public func showCompareFiles(_ sender: Any?) {
    showFilesSheet(.compare)
  }

  /// Shows the window and on it the sheet Merge Files.
  @objc public func showMergeFiles(_ sender: Any?) {
    showFilesSheet(.merge)
  }

  /// Shows the window and on it the sheet Compare Files with the open panel for the left folder.
  ///
  /// What the sheet already holds stays until the user chooses the folder, which takes the place
  /// of the left field only.
  @objc public func showCompareFolders(_ sender: Any?) {
    showFilesSheet(.compare) { sheet in sheet.choose(.folder, for: .left) }
  }

  /// Puts `urls` in the fields of a sheet, as if they were dropped on it, and shows the window
  /// with it: up to two files or folders in Compare Files, three files in Merge Files; tells
  /// whether the window takes them.
  ///
  /// A single file with a whole conflict opens as a merge instead.
  @discardableResult
  public func fill(with urls: [URL]) -> Bool {
    let entries = Self.entries(urls)
    guard let purpose = Self.purpose(for: entries) else { return false }
    takeSingleFile(of: entries) { [weak self] in
      self?.showFilesSheet(purpose) { sheet in sheet.fill(with: entries) }
    }
    return true
  }

  /// Shows the window with the sheet Compare Files and `entry`, a file or a folder, in Left in
  /// place of what was there, with the focus on Right, for the user to choose what to compare it
  /// with; a file with a whole conflict opens as a merge instead.
  ///
  /// Returns once the file has gone its way, after the files handed over before it.
  public func compare(with entry: URL) async {
    takeSingleFile(of: [entry]) { [weak self] in
      self?.showFilesSheet(.compare) { sheet in
        sheet.selection = FileSelection(kind: .diff)
        sheet.fill(with: [entry])
        sheet.window?.makeFirstResponder(sheet.fields[.right])
      }
    }
    await conflictCheck?.value
  }

  /// Shows the window with `urls` in the fields of a sheet in place of what was there, as
  /// ``fill(with:)`` does; if the window takes none of them, it says what Seamerge compares
  /// instead.
  public func show(replacingFilesWith urls: [URL]) {
    let entries = Self.entries(urls)
    guard let purpose = Self.purpose(for: entries) else {
      showUnsupportedSelection()
      return
    }
    showFilesSheet(purpose) { sheet in
      sheet.selection = FileSelection(kind: purpose.kind)
      sheet.fill(with: entries)
    }
  }

  /// Shows the window with the sheet for what the clipboard holds: Compare Files with the text in
  /// Left and the focus on Right, or the sheet that takes the files, as if they were dropped on
  /// the Dock icon.
  ///
  /// The clipboard is read now, also if the sheet has to wait for another one to end.
  @objc func paste(_ sender: Any?) {
    switch ClipboardContent.available(on: pasteboard) {
    case .files(let urls):
      if !fill(with: urls) {
        NSSound.beep()
      }
    case .text:
      guard let text = ClipboardContent.text(on: pasteboard) else {
        NSSound.beep()
        return
      }
      showFilesSheet(.compare) { sheet in sheet.paste(text: text) }
    case nil:
      NSSound.beep()
    }
  }

  /// Whether Paste shows a sheet: no other sheet hangs on the window, and the clipboard holds
  /// text, or files that a sheet takes.
  var canPaste: Bool {
    guard window?.attachedSheet == nil else { return false }
    switch ClipboardContent.available(on: pasteboard) {
    case .files(let urls): return Self.purpose(for: Self.entries(urls)) != nil
    case .text: return true
    case nil: return false
    }
  }

  /// Shows the window with the sheet Compare Files, empty, with the sentence that says what
  /// Seamerge compares, until the fields change.
  public func showUnsupportedSelection() {
    showFilesSheet(.compare) { [announce] sheet in
      sheet.showUnsupportedSelection()
      announce(CompareFilesWindowController.unsupportedSelectionMessage)
    }
  }

  /// Shows the window with the files or folders of `comparison` in the fields of its sheet and
  /// why they could not be opened, as if the button of the sheet had failed to open them.
  public func showFailure(_ error: any Error, opening comparison: FileComparison) {
    showFilesSheet(comparison.kind == .merge ? .merge : .compare) { [panels] sheet in
      sheet.selection = FileSelection(kind: comparison.kind)
      sheet.fill(comparison)
      guard let sheetWindow = sheet.window else { return }
      Task { await panels.showFailure(error, in: sheetWindow) }
    }
  }

  /// Shows the window in front and on it the sheet for `purpose`, then does `prepare` with it.
  ///
  /// A sheet of files for another purpose gives way; while another sheet hangs on the window,
  /// such as Set Up Git Integration, the sheet of files waits until it has ended.
  func showFilesSheet(
    _ purpose: CompareFilesWindowController.Purpose,
    then prepare: @escaping (CompareFilesWindowController) -> Void = { _ in }
  ) {
    guard let window else { return }
    // In front even while it is open behind a session window, so that the command shows its
    // sheet where the user sees it.
    showWindow(nil)
    if let filesSheet, filesSheet.purpose == purpose {
      prepare(filesSheet)
      return
    }
    if let sheetWindow = filesSheet?.window {
      window.endSheet(sheetWindow)
    }
    guard window.attachedSheet == nil else {
      pendingFilesSheet = { [weak self] in self?.showFilesSheet(purpose, then: prepare) }
      return
    }
    let sheet = CompareFilesWindowController(
      purpose: purpose, displayOptions: displayOptions, panels: panels, pasteboard: pasteboard,
      pastedTextCache: pastedTextCache, window: CompareFilesWindow(), announce: announce)
    sheet.onOpen = { [weak self] comparison in try await self?.openFromSheet(comparison) }
    guard let sheetWindow = sheet.window else { return }
    filesSheet = sheet
    window.beginSheet(sheetWindow) { [weak self, weak sheet] _ in
      sheet?.didEnd()
      guard let self, filesSheet === sheet else { return }
      filesSheet = nil
    }
    prepare(sheet)
    sheet.focusFirstEmptyField()
  }

  /// Opens the merge of the sides of the file `entries` hold, as
  /// ``resolveConflicts(inSingleFileOf:)`` does, in a task that ``conflictCheck`` keeps while it
  /// lasts; does `otherwise`, the way any other entries go, if it does not.
  ///
  /// Entries that come while a file is looked at wait for it, so that they land in the order
  /// they came; others go their way at once.
  private func takeSingleFile(of entries: [URL], otherwise: @escaping () -> Void) {
    let previous = conflictCheck
    guard previous != nil || Self.singleFile(of: entries) != nil && hasNoSheet else {
      otherwise()
      return
    }
    let check = Task {
      await previous?.value
      if await !resolveConflicts(inSingleFileOf: entries) {
        otherwise()
      }
    }
    conflictCheck = check
    Task {
      await check.value
      if conflictCheck == check {
        conflictCheck = nil
      }
    }
  }

  /// Whether no sheet hangs on the window and none waits to.
  private var hasNoSheet: Bool {
    window?.attachedSheet == nil && filesSheet == nil && pendingFilesSheet == nil
  }

  /// The file of `entries` if they are a single file, which may hold conflict markers.
  private static func singleFile(of entries: [URL]) -> URL? {
    guard entries.count == 1, let file = entries.first, !file.hasDirectoryPath else { return nil }
    return file
  }

  /// Opens the merge of the sides of the file `entries` hold if they hold a single file with a
  /// whole conflict, remembers it once its window shows, and tells whether it did; not while a
  /// sheet hangs on the window, such as one of files, where a file adds to the files the user
  /// puts together, nor if the merge cannot be opened, such as for markers that break after the
  /// first conflict.
  ///
  /// The file is looked at away from the main actor; meanwhile, the window opens nothing else.
  ///
  /// What the user does meanwhile counts: a sheet shown while the file is looked at takes the
  /// file instead, and one shown while the merge opens stays, with the window behind it.
  func resolveConflicts(inSingleFileOf entries: [URL]) async -> Bool {
    guard let file = Self.singleFile(of: entries), hasNoSheet, !isOpening, let delegate
    else { return false }
    isOpening = true
    defer { isOpening = false }
    guard let comparison = await FileComparison.resolvingConflicts(inFileAt: file), hasNoSheet
    else { return false }
    do {
      try await delegate.welcomeWindowController(self, open: comparison)
    } catch {
      Self.logger.notice(
        "Taking a file with conflict markers as any file: \(error, privacy: .public)")
      return false
    }
    if hasNoSheet {
      didOpen(comparison)
    } else {
      recentComparisons.add(comparison)
    }
    return true
  }

  /// Opens `comparison` from the sheet of files; once its window shows, remembers it and closes
  /// the sheet and the window.
  ///
  /// - Throws: Why the files cannot be opened; the sheet shows it and keeps them.
  private func openFromSheet(_ comparison: FileComparison) async throws {
    guard let delegate else { return }
    try await delegate.welcomeWindowController(self, open: comparison)
    didOpen(comparison)
  }

  /// `urls` as the window takes them: a folder as a directory path; whatever cannot be looked at
  /// counts as a file, which opening then reports.
  private static func entries(_ urls: [URL]) -> [URL] {
    urls.map { FileDrop.entry(at: $0) ?? $0 }
  }

  /// The sheet that takes `entries`: Compare Files for one or two files or folders, Merge Files
  /// for three files; `nil` for anything else.
  static func purpose(for entries: [URL]) -> CompareFilesWindowController.Purpose? {
    switch entries.count {
    case 1, 2: .compare
    case 3 where !entries.contains(where: \.hasDirectoryPath): .merge
    default: nil
    }
  }
}

/// Files dropped anywhere on the welcome window.
extension WelcomeWindowController: FileDropDelegate {
  /// What a drop of `entries` on the window does.
  enum Drop: Equatable {
    /// Opens the comparison of two files or two folders at once.
    case open(FileComparison)

    /// Puts the files in the fields of the sheet for the purpose, for the user to go on there.
    case fill(CompareFilesWindowController.Purpose)
  }

  /// What a drop of `entries` does: two files open at once with the older on the left, as the
  /// service Compare with Seamerge opens them, and two different folders in the order dropped;
  /// one file or folder, or two that do not go together, fill the sheet Compare Files, and three
  /// files the sheet Merge Files; `nil` for anything else.
  ///
  /// One file with a whole conflict, which only reading it tells, opens as a merge instead of
  /// filling the sheet.
  static func drop(of entries: [URL]) -> Drop? {
    guard let purpose = purpose(for: entries) else { return nil }
    if entries.count == 2 {
      var selection = FileSelection(kind: .diff)
      selection.fill([.left: entries[0], .right: entries[1]])
      if let comparison = selection.comparison {
        return .open(
          comparison.comparesFolders
            ? comparison : FileComparison(olderOf: entries[0], and: entries[1]))
      }
    }
    return .fill(purpose)
  }

  func operation(forDrag info: any NSDraggingInfo, onto slot: FileSlot?) -> NSDragOperation {
    guard
      window?.attachedSheet == nil, !isOpening,
      let entries = FileDrop.files(on: info.draggingPasteboard), let drop = Self.drop(of: entries)
    else {
      sidebar.dropArea.dropAction = nil
      return []
    }
    sidebar.dropArea.dropAction = Self.action(of: drop, count: entries.count)
    return .copy
  }

  func acceptDrop(_ info: any NSDraggingInfo, onto slot: FileSlot?) -> Bool {
    defer { sidebar.dropArea.dropAction = nil }
    guard
      window?.attachedSheet == nil, !isOpening,
      let entries = FileDrop.files(on: info.draggingPasteboard), let drop = Self.drop(of: entries)
    else { return false }
    switch drop {
    case .open(let comparison):
      open(comparison)
    case .fill(let purpose):
      takeSingleFile(of: entries) { [weak self] in
        self?.showFilesSheet(purpose) { sheet in sheet.fill(with: entries) }
      }
    }
    return true
  }

  func dragDidEnd() {
    sidebar.dropArea.dropAction = nil
  }

  /// The words of the place to drop files while `drop` of `count` files or folders would be
  /// taken.
  ///
  /// A single file or folder is never compared alone: it opens as a merge if it holds conflict
  /// markers, which only reading it tells, and otherwise opens the sheet Compare Files. The words
  /// say what is true of both, without reading the file while it is dragged.
  static func action(of drop: Drop, count: Int) -> String {
    if count == 1 {
      return String(
        localized: "Drop to Open", bundle: .module,
        comment:
          "Welcome window: the place to drop files while one file or folder is dragged, which opens as a merge or in the sheet Compare Files."
      )
    }
    return switch drop {
    case .open, .fill(.compare), .fill(.change):
      String(
        localized: "Drop to Compare", bundle: .module,
        comment: "Welcome window: the place to drop files while a drop would compare them.")
    case .fill(.merge):
      String(
        localized: "Drop to Merge", bundle: .module,
        comment: "Welcome window: the place to drop files while a drop would merge them.")
    }
  }
}
