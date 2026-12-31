import AppKit
import FolderCompare
import MergeModel
import PaneKit
import SessionStorage
import Testing

@testable import SeamergeUI

/// Opens session windows for the tests, laid out at their standard size without a screen.
@MainActor
enum Windows {
  /// The controller of a window for `session` that shows `content`, laid out, with movement
  /// reduced unless `options` say otherwise, so that every jump lands at once; for an
  /// unavailable comparison, `session` is its empty session; for a pending comparison, `session`
  /// names the files without their lines.
  ///
  /// Windows that share `syntaxChoices` find the languages chosen in each other. A switch of the
  /// comparison compares anew with `recompute`, if given, else as the app does. The window waits
  /// with `pauseBetweenLooks` for changed files to be at rest, which by default takes no time, and
  /// compares changed files that are not text anew with `compareBytes`.
  static func controller(
    for session: Session, content: SessionWindowContent = .lines(keepingWorkIn: nil),
    context: SessionContext = SessionContext(),
    options: DisplayOptions = DisplayOptions(reducesMotion: true),
    workspace: WorkspaceRecorder = WorkspaceRecorder(), prompts: PromptRecorder = PromptRecorder(),
    undoManager: UndoManager = UndoManager(), settings: UserSettings = .private(),
    syntaxChoices: SyntaxChoices = SyntaxChoices(),
    recompute: ComparisonSwitcher.Recomputing? = nil,
    compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing,
    pauseBetweenLooks: @escaping DiskWatch.Pause = {}, window: SessionWindow = SessionWindow()
  ) throws -> SessionWindowController {
    WindowAnimations.turnOff()
    TransparentWindows.turnOn()
    var environment = SessionWindowEnvironment.recording(
      options: options, workspace: workspace, prompts: prompts, syntaxChoices: syntaxChoices,
      window: window)
    environment.compareBytes = compareBytes
    if let recompute {
      environment.recompute = recompute
    }
    environment.pauseBetweenLooks = pauseBetweenLooks
    let controller = SessionWindowController(
      session: session, content: content, context: context, undoManager: undoManager,
      settings: settings, environment: environment)
    let window = try #require(controller.window)
    window.contentView?.layoutSubtreeIfNeeded()
    return controller
  }

  /// Draws the window of `session` that shows `content` at `size`, or at its least size for
  /// `nil`, after `prepare`.
  ///
  /// With `actsAsKey`, the window acts as the key
  /// window, so that the focus shows in the accent color.
  static func picture(
    _ session: Session, context: SessionContext, look: Look,
    options: DisplayOptions = DisplayOptions(), doneStyle: SessionToolbar.DoneStyle = .standard,
    settings: UserSettings = .private(), actsAsKey: Bool = false,
    size: CGSize? = WindowMetrics.defaultContentSize, named name: String,
    content: SessionWindowContent = .lines(keepingWorkIn: nil),
    prepare: (SessionWindowController) -> Void = { _ in }
  ) throws {
    let controller = SessionWindowController(
      session: session, content: content, context: context, undoManager: UndoManager(),
      settings: settings,
      environment: .recording(
        options: options, doneStyle: doneStyle,
        window: actsAsKey ? KeySessionWindow() : SessionWindow()))
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    prepare(controller)
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }

  /// Every pane of the window: A, Base and B as far as they take part, then the result, if
  /// there is one.
  static func panes(of controller: SessionWindowController) -> [PaneView] {
    controller.layout.sourcePanes.map(\.pane) + [controller.layout.resultPane].compactMap(\.self)
  }

  /// The point in `pane` at the middle of the first row of `block`, a little into the text.
  static func point(inBlock block: Int, of pane: PaneView) -> CGPoint {
    let rows = pane.content.blocks[block].rows
    let row = rows.lowerBound
    let y = pane.verticalSpan(ofRows: row..<row + 1).lowerBound + pane.theme.rowHeight / 2
    return pane.convert(CGPoint(x: 8, y: y), from: pane.documentView)
  }

  /// The top of the visible part of the text of `pane`.
  static func scrollOffset(of pane: PaneView) -> CGFloat {
    pane.documentView.visibleRect.minY
  }
}

extension SessionWindowEnvironment {
  /// The environment of a window in a test: `options` in place of the settings of the system, a
  /// pasteboard of its own, and `workspace` and `prompts`, which record what the window asks of
  /// them.
  static func recording(
    options: DisplayOptions = DisplayOptions(), workspace: WorkspaceRecorder = WorkspaceRecorder(),
    prompts: PromptRecorder = PromptRecorder(), doneStyle: SessionToolbar.DoneStyle = .standard,
    syntaxChoices: SyntaxChoices = SyntaxChoices(), window: SessionWindow = SessionWindow(),
    now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
    imageView: ImageView? = nil
  ) -> SessionWindowEnvironment {
    var environment = SessionWindowEnvironment(
      accessibility: .fixed(options), pasteboard: .withUniqueName(), workspace: workspace,
      prompts: prompts, doneStyle: doneStyle, syntaxChoices: syntaxChoices, window: window,
      now: now)
    environment.imageView = imageView
    environment.pauseBetweenLooks = {}
    return environment
  }
}

extension UserSettings {
  /// Settings in user defaults of their own, which no other test and no setting of the user
  /// sees.
  static func `private`() -> UserSettings {
    UserSettings(defaults: .privateSuite())
  }

  /// Settings of their own whose new windows compare the pixels of images exactly, as the tests
  /// of how images differ expect; others set the tolerance they test.
  static func exactImages() -> UserSettings {
    let settings = UserSettings.private()
    settings.imageTolerance = 0
    return settings
  }
}

extension UserDefaults {
  /// User defaults of their own, which no other test and no setting of the user sees, and which
  /// leave nothing behind once they are let go.
  static func privateSuite() -> PrivateUserDefaults {
    let folder = PrivateUserDefaults.processFolder.appending(
      path: UUID().uuidString, directoryHint: .isDirectory)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    } catch {
      preconditionFailure("The folder of the user defaults of a test cannot be made: \(error)")
    }
    guard let defaults = PrivateUserDefaults(folder: folder) else {
      preconditionFailure("The user defaults in \(folder.path) cannot be made")
    }
    return defaults
  }
}

/// User defaults in a folder of their own, which they remove once they are let go; the folders
/// of those that a test never lets go go with the folder of the process, as it ends.
///
/// The system keeps a domain of user defaults in a file, and writes it on its own schedule: a
/// domain among the preferences of the user would be written again after it was removed, and
/// such files would pile up run after run. A domain named by a path is kept at that path, and
/// once its folder is gone, nothing can be written there any more.
final class PrivateUserDefaults: UserDefaults {
  /// The folder that holds the folders of the user defaults of this process, which goes as the
  /// process ends.
  static let processFolder: URL = {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "SeamergeUITests-\(UUID().uuidString)", directoryHint: .isDirectory)
    atexit { PrivateUserDefaults.removeProcessFolder() }
    return folder
  }()

  /// Removes the folder of the process with whatever is left in it.
  private static func removeProcessFolder() {
    do {
      try FileManager.default.removeItem(at: processFolder)
    } catch CocoaError.fileNoSuchFile {
      // No test of the process wrote user defaults.
    } catch {
      FileHandle.standardError.write(
        Data("The user defaults of the tests stay in \(processFolder.path): \(error)\n".utf8))
    }
  }

  /// The name of the domain: the path of its file, without the extension.
  let name: String

  /// The folder that holds the file of the domain.
  let folder: URL

  /// Creates the user defaults of a domain in `folder`, which exists and which they own.
  init?(folder: URL) {
    self.folder = folder
    name = folder.appending(path: "Defaults").path(percentEncoded: false)
    super.init(suiteName: name)
  }

  deinit {
    removePersistentDomain(forName: name)
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      Issue.record(error, "The user defaults of a test stay in \(folder.path)")
    }
  }
}

/// A workspace that records what the window asks of it instead of opening anything.
@MainActor
final class WorkspaceRecorder: Workspace {
  private(set) var openedURLs: [URL] = []
  private(set) var revealedURLs: [URL] = []

  func open(_ url: URL) -> Bool {
    openedURLs.append(url)
    return true
  }

  func activateFileViewerSelecting(_ fileURLs: [URL]) {
    revealedURLs += fileURLs
  }
}

/// Prompts that answer as told and record what the window asked.
@MainActor
final class PromptRecorder: SessionPrompts {
  /// Whether to switch when asked about discarded decisions.
  var switchesAnyway = false

  /// Whether to reset when asked about discarded handwriting.
  var resetsAnyway = false

  private(set) var discardedCounts: [Int] = []
  private(set) var discardedHandwritingCounts: [Int] = []
  private(set) var failureCount = 0

  /// What happens while the window asks whether to switch although decisions would be lost.
  var whileAskingToDiscard: @MainActor () async -> Void = {}

  func confirmDiscarding(_ count: Int, in window: NSWindow) async -> Bool {
    discardedCounts.append(count)
    await whileAskingToDiscard()
    return switchesAnyway
  }

  func confirmResettingAll(discardingHandwritingIn count: Int, in window: NSWindow) async -> Bool {
    discardedHandwritingCounts.append(count)
    return resetsAnyway
  }

  func reportFailedComparison(in window: NSWindow) async {
    failureCount += 1
  }

  /// The answer to the sheet before saving with open conflicts.
  var openConflictsChoice = OpenConflictsChoice.cancel

  /// The answer to the sheet before closing with unsaved changes.
  var unsavedChangesChoice = UnsavedChangesChoice.cancel

  /// Whether to save in UTF-8 when the encoding cannot hold the result.
  var savesAsUTF8 = false

  /// Where to save when asked, or `nil` to cancel.
  var destination: URL?

  /// Whether to reload a result file that another app changed.
  var reloadsChangedResult = false

  /// Whether to reload changed files although decisions would be lost.
  var reloadsAnyway = false

  /// What the window asked, in order, in short words.
  private(set) var questions: [String] = []

  /// What happens while the window asks whether to save with open conflicts.
  var whileAskingToSaveWithOpenConflicts: @MainActor () async -> Void = {}

  func confirmSavingWithOpenConflicts(
    _ count: Int, gitTakesItAsResolved: Bool, readsBackAsWritten: Bool, in window: NSWindow
  ) async -> OpenConflictsChoice {
    questions.append(
      "save with \(count) open conflicts\(gitTakesItAsResolved ? ", Git" : "")"
        + (readsBackAsWritten ? "" : ", reads back otherwise"))
    await whileAskingToSaveWithOpenConflicts()
    return openConflictsChoice
  }

  func confirmClosing(
    _ name: String, openConflictCount: Int, caller: WaitingCaller?, in window: NSWindow
  ) async -> UnsavedChangesChoice {
    let callerName =
      switch caller {
      case .git: ", Git"
      case .commandLine: ", command line"
      case nil: ""
      }
    questions.append("close \(name), \(openConflictCount) open\(callerName)")
    return unsavedChangesChoice
  }

  func confirmClosing(imageMerge name: String, caller: WaitingCaller?, in window: NSWindow) async
    -> UnsavedChangesChoice
  {
    questions.append("close image merge \(name)")
    return unsavedChangesChoice
  }

  /// Whether to leave a merge of images unresolved when asked.
  var leavesUnresolved = false

  func confirmLeavingUnresolved(
    imageMerge name: String, discardingChoice: Bool, caller: WaitingCaller?, in window: NSWindow
  ) async -> Bool {
    questions.append(
      "leave image merge \(name) unresolved\(discardingChoice ? ", discarding the choice" : "")")
    return leavesUnresolved
  }

  /// Who waited for the merge each time the window asked whether to save over a changed file.
  private(set) var overwritingCallers: [WaitingCaller?] = []

  /// Whether to save the chosen image over a file that another app changed.
  var overwritesChangedFile = false

  /// What happens while the window asks whether to save over a file that another app changed.
  var whileAskingToOverwriteChangedFile: @MainActor () async -> Void = {}

  func confirmOverwritingChangedFile(
    _ name: String, caller: WaitingCaller?, in window: NSWindow
  ) async -> Bool {
    questions.append("overwrite changed \(name)")
    overwritingCallers.append(caller)
    await whileAskingToOverwriteChangedFile()
    return overwritesChangedFile
  }

  /// What happens while the window offers UTF-8.
  var whileOfferingUTF8: @MainActor () async -> Void = {}

  func offerUTF8(saving name: String, in encoding: FileEncoding, in window: NSWindow) async -> Bool
  {
    questions.append("save \(name) as UTF-8 instead of \(encoding.name)")
    await whileOfferingUTF8()
    return savesAsUTF8
  }

  func reportFailedSaving(_ name: String, reason: String, in window: NSWindow) async {
    questions.append("failed saving \(name)")
  }

  /// What happens while the window asks where to save, such as a change on disk.
  var whileAskingWhereToSave: @MainActor () async -> Void = {}

  func chooseDestination(suggesting name: String, in window: NSWindow) async -> URL? {
    questions.append("where to save \(name)")
    await whileAskingWhereToSave()
    return destination
  }

  /// What happens while the window asks whether to reload a file that another app changed.
  var whileAskingToReloadChangedFile: @MainActor () async -> Void = {}

  func confirmReloadingChangedFile(
    _ name: String, consequence: ReloadConsequence, in window: NSWindow
  ) async -> Bool {
    let warning =
      switch consequence {
      case .undoable: ""
      case .discardsDecisions(let count): ", \(count) decisions"
      case .discardsChangesForGood: ", no undo"
      }
    questions.append("reload changed \(name)\(warning)")
    await whileAskingToReloadChangedFile()
    return reloadsChangedResult
  }

  /// Whether to keep the window's version over a file with conflict markers when asked before
  /// saving.
  var keepsVersionOverMarkers = true

  func keepVersion(
    overMarkersIn name: String, line: Int, beforeSaving: Bool, caller: WaitingCaller?,
    in window: NSWindow
  ) async -> Bool {
    questions.append("markers in line \(line) of changed \(name)\(beforeSaving ? ", saving" : "")")
    return !beforeSaving || keepsVersionOverMarkers
  }

  /// What happens while the window asks whether to save copied changes.
  var whileAskingToSaveChanges: @MainActor () async -> Void = {}

  func confirmSavingChanges(to names: [String], in window: NSWindow) async -> UnsavedChangesChoice {
    questions.append("save changes to \(names.joined(separator: ", "))")
    await whileAskingToSaveChanges()
    return unsavedChangesChoice
  }

  /// What happens while the window asks whether to reload although decisions would be lost.
  var whileAskingToReload: @MainActor () async -> Void = {}

  func reportFailedReading(_ error: SessionLoadingError, in window: NSWindow) async {
    questions.append("failed reading: \(error.errorDescription ?? "")")
  }

  func confirmReloading(_ name: String?, discarding count: Int, in window: NSWindow) async -> Bool {
    questions.append("reload \(name ?? "files"), \(count) decisions")
    await whileAskingToReload()
    return reloadsAnyway
  }

  /// Whether to change the files although decisions would be lost.
  var changesAnyway = false

  func confirmChangingFiles(discarding count: Int, in window: NSWindow) async -> Bool {
    questions.append("change files, \(count) decisions")
    return changesAnyway
  }

  /// The answers to the sheet of a binary file, one per question: a side, or `nil` to leave the
  /// file unresolved.
  var binaryChoices: [Side?] = []

  /// What happens while the window asks which side of a binary file to take.
  var whileChoosingSide: @MainActor () async -> Void = {}

  func chooseSide(ofBinaryFile name: String, a: String, b: String, in window: NSWindow) async
    -> Side?
  {
    questions.append("binary \(name): use \(b) or \(a)")
    await whileChoosingSide()
    return binaryChoices.isEmpty ? nil : binaryChoices.removeFirst()
  }

  /// Where to export a patch, or `nil` to cancel.
  var patchDestination: URL?

  /// The number of files that each choice of the place of a patch named, `nil` for one file.
  private(set) var patchFileCounts: [Int?] = []

  func choosePatchDestination(
    suggesting name: String, fileCount: Int?, in window: NSWindow
  ) async -> URL? {
    questions.append("where to export \(name)")
    patchFileCounts.append(fileCount)
    return patchDestination
  }

  func reportFailedPatch(_ error: PatchError, exporting name: String?, in window: NSWindow) async {
    questions.append("failed patch \(name ?? "copy"): \(error.localizedDescription)")
  }
}

extension SessionWindowController {
  /// The result pane of a merge window.
  var mergeResult: PaneView {
    get throws { try #require(layout.resultPane, "A merge window has a result pane") }
  }
}

extension SessionPresentation {
  /// The result of a merge as it stands.
  var mergeResult: ResultState {
    get throws { try #require(result, "A merge has a result") }
  }

  /// The overview bar beside the result of a merge.
  var mergeResultOverviewBar: OverviewBar {
    get throws { try #require(resultOverviewBar, "A merge has a result") }
  }

  /// The decision column beside the result of a merge.
  var mergeDecisionColumn: DecisionColumnView {
    get throws { try #require(decisionColumn, "A merge has a result") }
  }
}

extension Windows {
  /// A window for `collection`, laid out without a screen, that asks `prompts`, reads the files
  /// it is about to show with `readFile`, searches its files with `searchFile` and compares them in
  /// another mode with `recompute`, or each as the app does for `nil`; with `fillsFirstFile`, once
  /// it shows its first file, otherwise while it may wait for it.
  static func controller(
    for collection: FileCollection, options: DisplayOptions = DisplayOptions(reducesMotion: true),
    settings: UserSettings = .private(), window: SessionWindow = SessionWindow(),
    prompts: PromptRecorder = PromptRecorder(), fillsFirstFile: Bool = true,
    patch: PatchCopy? = nil, sideLabels: SideLabels = SideLabels(),
    readFile: CollectionNavigator.Reading? = nil, searchFile: CollectionSearch.Searching? = nil,
    recompute: ComparisonSwitcher.Recomputing? = nil,
    compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing
  ) async throws -> SessionWindowController {
    WindowAnimations.turnOff()
    TransparentWindows.turnOn()
    let opening = try await SessionWindowController.opening(
      collection, settings: settings, patch: patch, sideLabels: sideLabels)
    var environment = SessionWindowEnvironment.recording(
      options: options, prompts: prompts, window: window)
    environment.compareBytes = compareBytes
    if let readFile {
      environment.readFile = readFile
    }
    if let searchFile {
      environment.searchFile = searchFile
    }
    if let recompute {
      environment.recompute = recompute
    }
    let controller = SessionWindowController(
      session: opening.session,
      content: .collection(opening.navigator, firstFile: opening.comparison),
      context: opening.context, undoManager: UndoManager(), settings: settings,
      environment: environment)
    if fillsFirstFile {
      await controller.phase.filling?.value
    }
    controller.window?.contentView?.layoutSubtreeIfNeeded()
    return controller
  }

  /// Draws the window of `collection` in `look` at `size`, after `prepare`.
  static func picture(
    _ collection: FileCollection, look: Look, options: DisplayOptions = DisplayOptions(),
    settings: UserSettings = .private(), size: CGSize? = WindowMetrics.defaultContentSize,
    named name: String, patch: PatchCopy? = nil, sideLabels: SideLabels = SideLabels(),
    prepare: @MainActor (SessionWindowController) async throws -> Void = { _ in }
  ) async throws {
    let controller = try await controller(
      for: collection, options: options, settings: settings, patch: patch,
      sideLabels: sideLabels)
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    try await prepare(controller)
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }
}
