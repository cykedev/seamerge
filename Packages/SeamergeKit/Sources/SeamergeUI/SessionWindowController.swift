public import AppKit
import ByteCompare
public import FolderCompare
public import MergeModel
import PaneKit
import SessionStorage
import SyntaxKit

/// How a session window ended, which the Git command that waits for it takes as success or
/// failure.
public enum SessionOutcome: Sendable {
  /// The result of a merge was saved, or a comparison was closed after it was seen.
  case saved

  /// A merge closed without saving, or a comparison was closed with the files after it skipped.
  case cancelled
}

/// The window of a session: the inputs side by side, a title that names the file and sums up the
/// changes, and a toolbar that counts the open conflicts or the changes.
///
/// One window shows both kinds of session, put together from the same parts. A merge shows A,
/// Base and B above its result, with the decision column beside it. A comparison of two files
/// shows the older file on the left and the newer one on the right, both read-only, and nothing
/// below them.
///
/// The controller carries out the commands of the window, ``SessionCommand``, which reach it
/// along the responder chain from the main menu, the context menus, the toolbar and the single
/// keys of block mode, and validates them.
@MainActor
public final class SessionWindowController: NSWindowController {
  /// Called exactly once, when the window closes for good, with how the session ended.
  public var onFinish: ((SessionOutcome) -> Void)?

  let layout: SessionSplitViewController
  let presentation: SessionPresentation

  /// The panes and the footer below them.
  let content: SessionContentController

  /// The settings of the app: how the code is drawn, and how the window starts.
  let settings: UserSettings

  /// Whether the window colors its code by its syntax.
  var highlightsSyntax: Bool

  /// The language of the files as the window recognized it.
  var detectedLanguage: LanguageDescription

  /// The languages chosen for files, by their paths, while the app runs.
  let syntaxChoices: SyntaxChoices

  /// The path of the file whose language the window recognized, under which it keeps the
  /// language chosen for it.
  var syntaxPath: String

  /// Where the result goes, what Git is doing, and who waits for the session; in a window that
  /// compares several files, what Git says about the file it shows.
  public internal(set) var context: SessionContext

  /// The pasteboard that Copy and Copy Path write to.
  let pasteboard: NSPasteboard

  /// The workspace that opens files and shows them in the Finder.
  let workspace: any Workspace

  /// What the window asks or tells while it switches to another comparison.
  let prompts: any SessionPrompts

  /// The undo manager of the window, which belongs to this session alone.
  let sessionUndoManager: UndoManager

  private(set) var summary: SessionSummary

  /// Whether the window has reported how the session ended.
  private(set) var hasFinished = false

  /// What the window writes as its result, which makes it save and close as its kind of window.
  var writtenResult: WrittenResult

  /// The file of the result as it was before the window read the files of its merge, until the
  /// window fills and knows it by ``saving``.
  var foundResultFile: FoundResultFile?

  /// Whether the window still looks, once it shows, at whether another app changed the file of
  /// the result while the window opened.
  var looksAtResultFileOnceShown = false

  /// What the window knows about the file of the result of a merge of text; `nil` for any other
  /// window, and while a merge waits for its comparison.
  ///
  /// - Precondition: Only a merge of text gets a result to save.
  var saving: ResultSaving? {
    get {
      if case .text(let saving) = writtenResult { saving } else { nil }
    }
    set {
      if case .text = writtenResult {
        writtenResult = .text(newValue)
      } else {
        precondition(newValue == nil, "Only a merge of text saves a result")
      }
    }
  }

  /// The merge of a binary file whose window asks in a sheet which side to take, or `nil`.
  var sheetMerge: BinaryMerge? {
    if case .sideAskedInSheet(let merge) = writtenResult { merge } else { nil }
  }

  /// The merge of images, whose window shows them and takes the one the user chooses, or `nil`.
  ///
  /// - Precondition: Only a merge of images holds a choice, which it keeps.
  var imageMerge: ImageMergeChoice? {
    get {
      if case .chosenImage(let choice) = writtenResult { choice } else { nil }
    }
    set {
      guard case .chosenImage = writtenResult, let newValue else {
        // The property writes into one case of the result, in place, as its callers change
        // the choice; it never makes a window a merge of images.
        preconditionFailure("Only a merge of images holds a choice")
      }
      writtenResult = .chosenImage(newValue)
    }
  }

  /// The watch of the files of the session and of the result on disk, which has the window
  /// reload them once they change.
  let diskWatch: DiskWatch

  /// The saves of the result or of the files with copied changes, one after another, which a
  /// reload and closing wait for, and the questions about saving and closing, one at a time.
  let saves = SaveSequence()

  /// The sheet of Change Files while it is open.
  var changeFilesSheet: CompareFilesWindowController?

  /// What the window shows of the lines of its files: the lines, the headers of the files above
  /// empty panes while it waits for the lines, their images, or why it shows none.
  ///
  /// Images that the window no longer shows stop comparing and decoding, and files that it reads
  /// anew for what it no longer shows stop being read.
  var phase = SessionPhase.ready {
    didSet {
      if let images = oldValue.images, images !== phase.images {
        images.close()
      }
      if let hex = oldValue.hex, hex !== phase.hex {
        comparisonProgress.end()
      }
      endReadingAnew()
    }
  }

  /// The reading of files that are not text anew, while it runs, as after one of them changed on
  /// disk.
  var readingAnew: RunningComparison<CollectedComparison?>?

  /// How the bytes of the files of the window line up that show them.
  var byteAlignment = ByteAlignment.insertedBytes

  /// The views that the user chose with Show As, by the path of the file; kept while the window is
  /// open.
  var chosenViews: [String: FileView] = [:]

  /// How the window shows the SVG files among its files.
  var imageDisplay = ImageDisplay()

  /// Which file of its collection a window that compares several files shows, and what it has
  /// read of them; `nil` for a window of one session.
  let collectionNavigator: CollectionNavigator?

  /// The files of a window that compares several, or `nil` for a window of one session.
  public var collection: FileCollection? {
    collectionNavigator?.collection
  }

  /// The sidebar with the list of the files and the panes beside it, if the window compares
  /// several files.
  let collectionLayout: CollectionSplitViewController?

  /// The reading of the file the window is about to show, while it runs.
  var fileLoad: Task<Void, Never>?

  /// How long the window waits for another file of its collection to be ready before it shows
  /// the headers of the file above empty panes meanwhile, in seconds; for none, it shows them at
  /// once.
  var fileWait = SessionWindowController.comparisonWait

  /// Gets the comparison of a file of the collection that the window is about to show.
  ///
  /// It comes with the environment, so that a window can be made that reads its files its own
  /// way, as one that holds a reading while it is under way.
  let readFile: CollectionNavigator.Reading

  /// Compares the bytes of files that changed on disk while the window shows them.
  ///
  /// It comes with the environment, so that a window can be made whose files go on changing.
  let compareBytes: HexSides.Comparing

  /// The wait before a window of two folders shows a file that the user did not choose.
  let firstFileWait = FirstFileWait()

  /// The search through the other files of the collection once Find Next or Find Previous has
  /// reached the end of the file in view.
  let collectionSearch = CollectionSearch()

  /// Tells whether a file of the collection holds a match, as the search through the files reads
  /// it.
  ///
  /// It comes with the environment, so that a window can be made that searches its files its own
  /// way, as one that holds a search while it is under way.
  let searchFile: CollectionSearch.Searching

  /// The comparison of the files anew, one at a time, and the return to an earlier one that undo
  /// or redo brings back.
  let comparisonSwitcher: ComparisonSwitcher

  /// What waits until a comparison or a reload under way has ended.
  var changeWaiters: [CheckedContinuation<Void, Never>] = []

  /// Whether a comparison of two files leaves out the text that the ignore rules of Settings
  /// match; every window starts with it, since whoever writes rules wants them.
  var usesIgnoreRules = true

  /// Whether the comparison of two files in view has a patch, worked out once for each
  /// comparison shown rather than whenever a menu asks, since it compares the files byte for
  /// byte.
  var comparisonHasPatch = false

  /// Whether the toolbar says that the files are being compared, once the comparison has taken
  /// a moment.
  let comparisonProgress = ComparisonProgress()

  /// Whether the toolbar says now that the files are being compared.
  var showsComparisonProgress: Bool {
    comparisonProgress.isShown
  }

  /// The toolbar of the window.
  let toolbar: SessionToolbar

  /// The files of the comparisons with copied changes that are not saved: which may be written,
  /// which are changed, and writing them.
  let changedSides: ChangedSides

  /// The pane above the result that had the focus last, which gets it back when text mode ends.
  private(set) weak var lastSourcePane: PaneView?

  /// The steps of undo of the result, among them the runs of typing.
  let resultUndo: ResultUndo

  /// What keeps the work of a merge on disk while the window is open; `nil` for a comparison and
  /// for a merge whose work is not kept.
  let workKeeper: MergeWorkKeeper?

  /// What the window says about the earlier work it put back as it opened.
  var restoredWorkNote = RestoredWorkNote()

  /// Whether the window draws with the accessibility settings of the system and follows them,
  /// rather than with settings of its own.
  private let followsSystemDisplayOptions: Bool

  /// Learns when VoiceOver starts or stops, of which the system posts no notification.
  private var voiceOverObservation: NSKeyValueObservation?

  /// The accessibility settings the window draws with.
  var displayOptions: DisplayOptions {
    didSet {
      guard displayOptions != oldValue else { return }
      presentation.displayOptions = displayOptions
      changeFilesSheet?.displayOptions = displayOptions
      applyTheme()
    }
  }

  /// The size of the code in the settings when the window last took it over, which tells a
  /// change of the size from a change of the font.
  var settingsFontSize: CGFloat

  /// The size of the code, in points: the size of the settings until the user zooms.
  var fontSize: CGFloat {
    didSet {
      guard fontSize != oldValue else { return }
      presentation.keepingTheLineOfBInPlace { applyTheme() }
      updateMinimumSize()
    }
  }

  /// Opens a window for `session`.
  ///
  /// The window shows a merge as loaded: every conflict open, every other change taken as the
  /// merge takes it.
  ///
  /// - Parameters:
  ///   - session: A merge or a comparison of two files.
  ///   - context: Where the result goes and what Git is doing.
  ///   - undoManager: The undo manager of the window, which belongs to this session alone.
  ///   - settings: How the code is drawn and how the window starts.
  public convenience init(
    session: Session, context: SessionContext = SessionContext(), undoManager: UndoManager,
    settings: UserSettings
  ) {
    self.init(
      session: session, content: .lines(keepingWorkIn: nil), context: context,
      undoManager: undoManager, settings: settings, environment: .standard)
  }

  /// Opens a window for `comparison`, whose files cannot be compared, neither as text nor, as
  /// ``openDiff(old:new:mode:ignoring:context:undoManager:settings:)`` found out before, as
  /// images or bytes.
  ///
  /// It names the files in its headers and says why in place of their lines; every command but
  /// Skip Remaining Files is invalid. Closing it lets Git go on to the next
  /// file, as for any comparison.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the headers can be made.
  public convenience init(
    unavailable comparison: UnavailableComparison, context: SessionContext,
    undoManager: UndoManager, settings: UserSettings
  ) async throws(SessionLoadingError) {
    self.init(
      session: try await comparison.emptySession(), content: .unavailable(comparison),
      context: context, undoManager: undoManager, settings: settings, environment: .standard)
  }

  /// Opens a window that shows `images`, the files of `comparison`, which are no text; it compares
  /// them in `mode` should they become text.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the headers can be made.
  convenience init(
    images: ImageSides, comparison: UnavailableComparison, mode: ComparisonMode,
    context: SessionContext, undoManager: UndoManager, settings: UserSettings
  ) async throws(SessionLoadingError) {
    self.init(
      session: try await comparison.emptySession(keepingLocations: true, mode: mode),
      content: .images(images), context: context, undoManager: undoManager, settings: settings,
      environment: .standard)
  }

  /// Opens a window for `merge`, whose files are not text.
  ///
  /// If the files are images, the window shows them side by side, the base between them, and
  /// takes the one the user chooses as a whole. Otherwise it names the sides in its headers,
  /// says why it shows no lines, and asks in a sheet which side to take as a whole, once it
  /// shows.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the headers can be made.
  public convenience init(
    binaryMerge merge: BinaryMerge, context: SessionContext, undoManager: UndoManager,
    settings: UserSettings
  ) async throws(SessionLoadingError) {
    if let images = await ImageSides.read(merge) {
      self.init(
        session: try await merge.emptyMerge(), content: .imageMerge(merge, images),
        context: context, undoManager: undoManager, settings: settings, environment: .standard)
    } else {
      self.init(
        session: try await merge.emptySession(), content: .binaryMerge(merge), context: context,
        undoManager: undoManager, settings: settings, environment: .standard)
    }
  }

  /// Draws anew whenever the accessibility settings of the system change, and takes the keys
  /// anew whenever VoiceOver starts or stops.
  private func observeDisplayOptions() {
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(accessibilityDisplayOptionsDidChange(_:)),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    voiceOverObservation = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
      Task { @MainActor in
        self?.displayOptions = .current(in: .shared)
      }
    }
  }

  /// Opens a window for `session` that shows `content`, with `context`, whose steps of undo go to
  /// `undoManager`, which draws and starts as `settings` say, and works in `environment`.
  ///
  /// In the ``SessionWindowEnvironment/standard`` environment, the window draws with the
  /// accessibility settings of the system and follows them as they change.
  init(
    session: Session, content: SessionWindowContent, context: SessionContext,
    undoManager: UndoManager, settings: UserSettings, environment: SessionWindowEnvironment
  ) {
    let collectionNavigator = content.collectionNavigator
    let unavailable = content.unavailable
    let imageSides = content.images
    let workKeeper = content.workKeeper
    let isPending = if case .pending = content { true } else { false }
    followsSystemDisplayOptions =
      if case .system = environment.accessibility { true } else { false }
    let displayOptions =
      switch environment.accessibility {
      case .system: DisplayOptions.current(in: .shared)
      case .fixed(let options): options
      }
    let syntaxChoices = environment.syntaxChoices
    let window = environment.window
    let collection = collectionNavigator?.collection
    let theme = displayOptions.theme(settings: settings, fontSize: settings.fontSize)
    let arrangement = PaneArrangement(
      session: session, takesASideAsAWhole: content.imageMerge != nil)
    let headers = SideHeader.headers(of: session, context: context)
    let resultHeader =
      arrangement.showsResult ? ResultHeader(session: session, context: context) : nil
    let layout = SessionSplitViewController(
      headers: arrangement.sourceRoles.compactMap { headers[$0] }, resultHeader: resultHeader,
      offersSingleColumn: arrangement.offersSingleColumn, theme: theme)
    self.layout = layout
    let search = PaneSearch()
    let contentController = SessionContentController(
      layout: layout, findBar: search.findBar,
      footer: SessionFooterView(
        toggles: FooterToggle.allCases.filter {
          $0 != .base || arrangement.sourceRoles.contains(.base)
        }))
    self.content = contentController
    contentController.footer.theme = theme
    contentController.footer.quietTextColor = CompareFilesColors(displayOptions).quietText
    self.settings = settings
    highlightsSyntax = settings.highlightsSyntax
    fontSize = settings.fontSize
    settingsFontSize = settings.fontSize
    self.syntaxChoices = syntaxChoices
    let detectedLanguage = SessionSyntax.language(of: session, context: context)
    self.detectedLanguage = detectedLanguage
    syntaxPath = SessionSyntax.path(of: session, context: context)
    self.context = context
    pasteboard = environment.pasteboard
    workspace = environment.workspace
    prompts = environment.prompts
    imageDisplay.view = environment.imageView ?? settings.imageView
    imageDisplay.showsSpotlight = settings.showsImageSpotlight
    imageDisplay.tolerance = settings.imageTolerance
    toolbar = SessionToolbar(
      kind: session.kind, doneStyle: environment.doneStyle, hasSidebar: collection != nil)
    self.collectionNavigator = collectionNavigator
    readFile = environment.readFile
    compareBytes = environment.compareBytes
    searchFile = environment.searchFile
    diskWatch = DiskWatch(pause: environment.pauseBetweenLooks)
    collectionLayout = collection.map { _ in
      CollectionSplitViewController(
        fileList: FileListViewController(
          theme: theme, folderColor: CompareFilesColors(displayOptions).quietText),
        content: contentController, settings: settings)
    }
    sessionUndoManager = undoManager
    self.displayOptions = displayOptions
    presentation = SessionPresentation(
      session: session, arrangement: arrangement, layout: layout, headers: headers,
      resultHeader: resultHeader, displayOptions: displayOptions,
      language: settings.highlightsSyntax
        ? syntaxChoices[syntaxPath].language(detected: detectedLanguage) : nil,
      alignsLines: settings.alignsLines, search: search)
    let resultUndo = ResultUndo(
      undoManager: undoManager, presentation: presentation, now: environment.now)
    self.resultUndo = resultUndo
    comparisonSwitcher = ComparisonSwitcher(
      undoManager: undoManager, presentation: presentation, resultUndo: resultUndo,
      recompute: environment.recompute)
    changedSides = ChangedSides(collectionNavigator: collectionNavigator, diskWatch: diskWatch) {
      [presentation] in presentation.changes.session
    }
    self.workKeeper = workKeeper
    presentation.wrapsLines = settings.wrapsLines
    for pane in presentation.allPanes {
      pane.showsInvisibles = settings.showsInvisibles
    }
    summary = SessionSummary(
      changes: presentation.changes, context: context, arrangement: arrangement,
      startMode: settings.comparisonMode, ignoredDifferences: presentation.ignoredDifferences)
    // A result comes with the comparison the window waits for.
    writtenResult =
      if let merge = content.binaryMerge {
        .sideAskedInSheet(merge)
      } else if let merge = content.imageMerge {
        .chosenImage(ImageMergeChoice(merge: merge))
      } else if session.kind == .merge {
        .text(
          isPending
            ? nil
            : presentation.result.map {
              ResultSaving(result: $0, session: session, url: context.resultURL)
            })
      } else {
        .none
      }
    let isCoupled = presentation.scrollSync.isEnabled
    let imageColors = ImageColors(settings: settings, options: displayOptions)
    let images = imageSides.map {
      ImagePanes(
        sides: $0, colors: imageColors, isCoupled: isCoupled,
        shownInColumn: arrangement.trailingRole, tolerance: settings.imageTolerance)
    }
    phase =
      if let images {
        .images(images)
      } else {
        unavailable.map(SessionPhase.unavailable) ?? .ready
      }
    if let images {
      // A new window shows the images in the view its environment starts with, Swipe or, where
      // Swipe cannot show them, Side by Side.
      layout.showInPlaceOfThePanes(
        images.panes, column: images.columnImages, divider: images.divider)
    } else if let unavailable {
      layout.showInPlaceOfTheLines(
        UnavailableComparisonView(
          title: unavailable.title,
          message: unavailable.message(in: collection == nil ? context : SessionContext())))
    } else if let merge = content.binaryMerge {
      layout.showInPlaceOfTheLines(
        UnavailableComparisonView(title: merge.title, message: BinaryMerge.message))
    }

    window.tabbingMode = .disallowed
    window.isReleasedWhenClosed = false
    window.toolbarStyle = .unified
    if collection != nil {
      // The sidebar reaches up under the toolbar.
      window.styleMask.insert(.fullSizeContentView)
    }
    super.init(window: window)
    diskWatch.delegate = self
    workKeeper?.snapshot = { [weak self] in self?.workSnapshot }
    if !isPending {
      workKeeper?.keepWork(of: session.inputs)
    }
    comparisonSwitcher.delegate = self
    comparisonProgress.percentDidChange = { [weak self] in self?.stateDidChange() }
    changedSides.delegate = self
    // The delegate comes first: the window asks it for its undo manager once and keeps the
    // answer.
    window.delegate = self
    window.contentViewController = collectionLayout ?? contentController
    contentController.showsFooter = settings.showsFooter
    window.toolbar = toolbar.toolbar
    toolbar.countDidResize = { [weak self] in self?.fitSubtitleAfterLayout() }
    collectionLayout?.contentDidResize = { [weak self] in self?.fitSubtitleAfterLayout() }
    toolbar.insertArrangementOnce(rememberingIn: settings)
    toolbar.insertImageViewChoiceOnce(rememberingIn: settings)
    window.setContentSize(WindowMetrics.defaultContentSize)
    window.contentMinSize = minimumContentSize
    window.title = summary.title
    window.representedURL = context.resultURL
    layout.updateMinimumWidths()
    takeLastPlace()
    layout.placeDividers()
    if arrangement.sourceRoles.contains(.base), !settings.showsBase {
      layout.showsBase = false
      presentation.showSourcesAgain()
    }
    if settings.showsSingleColumn, presentation.canShowSingleColumn {
      presentation.setShowsSingleColumn(true)
      updateMinimumSize()
    }
    sessionDidChange()
    presentation.showCurrentBlock()
    presentation.delegate = self
    layout.delegate = self
    layout.seamDelegate = self
    layout.chooseResultFormat = { [weak self] choice in self?.choose(choice) }
    layout.chooseSide = { [weak self] role in self?.perform(.use(role)) }
    layout.showColumnImages = { [weak self] images in self?.showColumnImages(images) }
    window.keyHandler = self
    if let images {
      // The images take the view every window starts with.
      placeImages(images)
      takeImages(images)
    } else if unavailable == nil, sheetMerge == nil,
      let first = presentation.leadingPane?.documentView
    {
      window.initialFirstResponder = first
      window.makeFirstResponder(first)
    }
    observeFooterVisibility()
    observeTextSettings()
    observeIgnoreRules()
    observeImageLook()
    if case .system = environment.accessibility {
      observeDisplayOptions()
    }
    switch content {
    case .pending(let comparison, _): wait(for: comparison)
    case .hex(let comparison, let files): wait(for: comparison, of: files)
    case .collection(_, let firstFile):
      setUpCollection(comparingFirstFile: firstFile)
      collectionSearch.progressDidChange = { [weak self] in self?.showStatus() }
      collectionSearch.progressDidAppear = { [weak self] progress in
        self?.presentation.announce(
          CollectionSearch.progressText(progress.file, of: progress.count))
      }
    case .lines, .unavailable, .images, .binaryMerge, .imageMerge: break
    }
    stateDidChange()
    watchFiles()
  }

  /// Shows in the toolbar what changed: the open conflicts or the current change, the arrows
  /// that lead anywhere, a comparison under way, and whether the window can save and close.
  func stateDidChange() {
    updateCopyControls()
    toolbar.update(
      count: toolbarCount, isComparing: showsComparisonProgress,
      percent: comparisonProgress.percent,
      lineArrangement: presentation.lineArrangement, showsImages: phase.images != nil,
      showsBytes: showsOrAwaitsBytes,
      canShow: canShow, imageView: shownImageView,
      isValid: canPerform)
    window?.isDocumentEdited = isResultEdited || changedSides.hasChangedFiles
    updateFooter()
    updateSubtitle()
  }

  /// What the toolbar counts: the open conflicts of a merge, or the current change of a
  /// comparison, which has no conflicts.
  var toolbarCount: SessionToolbar.Count {
    if let imageMerge {
      // A merge of images has one conflict, also where it cannot show them.
      return .wholeFile(isResolved: imageMerge.chosen != nil)
    }
    switch phase {
    case .loading: return .waiting
    case .unavailable, .placeholder: return .nothing
    case .images(let images): return Self.count(of: images)
    case .hex(let hex):
      return .changes(current: hex.current, total: hex.changeCount)
    case .ready: break
    }
    let changes = presentation.changes
    switch changes.session.kind {
    case .merge:
      return .conflicts(
        open: presentation.navigation.openConflictCount,
        hadAny: changes.blocks.contains { $0.kind == .conflict })
    case .diff where sheetMerge != nil:
      return .nothing
    case .diff:
      return .changes(current: presentation.currentBlock, total: changes.blocks.count)
    }
  }

  /// Whether Undo can act now on the step it would take back.
  var allowsUndo: Bool {
    allowsStep(
      bringingBackAComparison:
        sessionUndoManager.undoActionUserInfoValue(forKey: ComparisonSwitcher.bringsBackComparison)
        != nil)
  }

  /// Whether Redo can act now on the step it would carry out again.
  var allowsRedo: Bool {
    allowsStep(
      bringingBackAComparison:
        sessionUndoManager.redoActionUserInfoValue(forKey: ComparisonSwitcher.bringsBackComparison)
        != nil)
  }

  /// Remembers which pane above the result has the focus, which gets it back when text mode
  /// ends.
  func windowDidChangeFirstResponder(_ window: NSWindow) {
    let focused = presentation.allPanes.first {
      $0 !== layout.resultPane && window.firstResponder === $0.documentView
    }
    if let focused {
      lastSourcePane = focused
    }
    presentation.updateResultExpandedRuns()
    markLinesThatUseSelectedLinesTakes()
    showFocus()
  }

  /// Shows which pane has the keyboard focus, while the window is key.
  func showFocus() {
    let pane =
      window?.isKeyWindow == true
      ? presentation.allPanes.first { $0.isShown && $0.holdsFocus } ?? focusedImageSide?.pane
        ?? focusedHexSide?.pane
      : nil
    layout.showFocus(in: pane)
  }

  /// Session windows are never archived.
  public required init?(coder: NSCoder) {
    nil
  }

  /// Tells the window that the Git command that asked for the session no longer waits, so that a
  /// merge says so below the result header.
  public func callerDisconnected() {
    layout.showCallerIsGone()
  }

  /// Shows the window in front: for the merge of a file that is not text with the sheet that
  /// asks which side to take, and for a merge that put back earlier work before it showed with
  /// word of it for VoiceOver.
  public override func showWindow(_ sender: Any?) {
    super.showWindow(sender)
    askWhichSideToTakeAsItShows()
    announceRestoredWorkOnce()
    lookAtResultFileOnceShown()
  }

  /// Draws the window with the theme of its display options, settings and font size.
  func applyTheme() {
    let theme = displayOptions.theme(settings: settings, fontSize: fontSize)
    layout.apply(theme)
    presentation.apply(theme)
    content.footer.theme = theme
    content.footer.quietTextColor = CompareFilesColors(displayOptions).quietText
    phase.images?.take(imageColors)
    phase.hex?.apply(theme)
  }

  /// Titles the window after the session it shows now.
  func sessionDidChange() {
    updateEditedFiles()
    comparisonHasPatch = shownComparisonHasPatch
    // The subtitle counts the changes only where the toolbar counts lines.
    let countsChanges =
      switch toolbarCount {
      case .conflicts, .wholeFile, .changes, .changesWithinTolerance: true
      case .nothing, .waiting: false
      }
    showFileInfoInHeaders()
    summary = SessionSummary(
      changes: presentation.changes, context: context, arrangement: presentation.arrangement,
      startMode: settings.comparisonMode, ignoredDifferences: presentation.ignoredDifferences,
      countsChanges: countsChanges, restoredWorkNote: restoredWorkSubtitle,
      otherChanges: phase.images?.subtitle(isRenamed: context.previousPath != nil)
        ?? phase.hex?.sides.subtitle(isRenamed: context.previousPath != nil)
        ?? (imageMerge == nil ? nil : ""))
    window?.title = summary.title
    window?.setAccessibilityTitle(summary.accessibilityTitle)
    updateSubtitle()
  }

  /// Shows as much of the subtitle as the room before the count in the middle of the toolbar
  /// allows; the rest stays in the title that VoiceOver reads.
  ///
  /// Until the toolbar is laid out, its middle stands for the start of the number; the subtitle
  /// is fitted again once the number has its place.
  private func updateSubtitle() {
    guard let window else { return }
    let end = toolbar.countMinX ?? window.frame.width / 2
    let width = end - titleMinX - WindowMetrics.toolbarSpacing
    window.subtitle = summary.subtitle(
      fittingWidth: width, font: .preferredFont(forTextStyle: .subheadline))
  }

  /// The left edge of the title and the subtitle in the coordinates of the window: after the
  /// buttons of the window and the button of the sidebar, or beside the sidebar in view.
  private var titleMinX: CGFloat {
    guard let collectionLayout, collectionLayout.hasList else {
      return WindowMetrics.titlebarControlsWidth
    }
    return max(
      WindowMetrics.titlebarControlsWidth + WindowMetrics.sidebarButtonWidth,
      collectionLayout.contentMinX + WindowMetrics.titleInset)
  }

  /// Fits the subtitle once the layout under way has given the title and the number their places.
  func fitSubtitleAfterLayout() {
    Task { [weak self] in self?.updateSubtitle() }
  }

  @objc private func accessibilityDisplayOptionsDidChange(_ notification: Notification) {
    displayOptions = .current(in: .shared)
  }
}

extension SessionWindowController: NSWindowDelegate {
  /// Reads the settings of the system again, among them Keyboard Navigation, which tells no
  /// one when it changes; the user changes it in another window.
  ///
  /// A window with settings of its own keeps them.
  public func windowDidBecomeKey(_ notification: Notification) {
    if followsSystemDisplayOptions {
      displayOptions = .current(in: .shared)
    }
    showFocus()
  }

  /// Shows no pane with the focus while another window takes the keys.
  public func windowDidResignKey(_ notification: Notification) {
    showFocus()
  }

  /// The undo manager of the session, which no other window shares.
  public func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
    sessionUndoManager
  }

  /// Fits the subtitle to the new width.
  public func windowDidResize(_ notification: Notification) {
    updateSubtitle()
  }

  /// Asks whether to save first while the result of a merge or a file of a comparison has
  /// unsaved changes, and closes once the answer allows it; a window that saves closes once it
  /// has saved, asking only if something is still unsaved then.
  public func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard hasUnsavedChanges || saves.state == .writing, !hasFinished else { return true }
    Task { await closeAskingFirst() }
    return false
  }

  /// Ends a search through the files of the collection under way as a sheet opens on the window:
  /// whatever the sheet asks, the window shows no other file underneath it.
  public func windowWillBeginSheet(_ notification: Notification) {
    collectionSearch.cancel()
  }

  /// Ends the search and the lexing, remembers the place of the window for the next of its kind,
  /// reports the end of the session, once, ends the sheets, which no one answers any more, and has
  /// the panes let go of their texts.
  ///
  /// A merge counts as saved if what the window shows was written to its file, and closing a
  /// comparison means it was seen, so that Git goes on to the next file.
  public func windowWillClose(_ notification: Notification) {
    comparisonSwitcher.stopBringingBack()
    phase.images?.close()
    endReadingAnew()
    phase.filling?.cancel()
    imageDisplay.drawing?.cancel()
    fileLoad?.cancel()
    collectionSearch.cancel()
    firstFileWait.cancel()
    presentation.closeSearch()
    presentation.syntax.stopLexing()
    // The steps of undo keep the comparisons they bring back. The find bar's field editor may
    // keep the undo manager of the window once it has closed; without its steps, it is small.
    sessionUndoManager.removeAllActions()
    rememberPlace()
    diskWatch.stop()
    finish(isResultSaved ? .saved : .cancelled)
    window?.cancelSheets()
    // AppKit may keep the text and the layout of a text view past the window.
    for pane in presentation.allPanes {
      pane.close()
    }
  }
}

extension SessionWindowController {
  /// Closes a comparison that `git difftool` started and tells Git to compare no further files,
  /// after asking whether to save the files with copied changes first.
  @objc func skipRemainingFiles(_ sender: Any?) {
    guard canPerform(.skipRemainingFiles) else { return }
    guard hasUnsavedChanges || saves.state == .writing else {
      cancel()
      return
    }
    Task { await skipRemainingFilesAskingFirst() }
  }

  /// Closes the window and tells Git to compare no further files, once files with copied
  /// changes are saved or the user lets them go; tells whether it closed.
  @discardableResult
  func skipRemainingFilesAskingFirst() async -> Bool {
    guard await saveChangedFilesAskingFirst() else { return hasFinished }
    cancel()
    return true
  }

  /// Closes the window as the app quits, without asking: a merge reports whether what it shows
  /// is saved, as closing it does, and a comparison reports that it was cancelled, so that Git
  /// compares no further files.
  public func closeAsTheAppQuits() {
    guard !hasFinished else { return }
    switch writtenResult {
    case .text(.some), .chosenImage: close()
    case .none, .text(.none), .sideAskedInSheet: cancel()
    }
  }

  /// Whether what the window shows as its result is written to its file, which closing reports
  /// as saved: a comparison counts as seen, a merge without a result yet was not saved, and the
  /// side a sheet takes reports itself.
  var isResultSaved: Bool {
    switch writtenResult {
    case .none: true
    case .text(let saving):
      saving.map { $0.url != nil && $0.saved != nil && !isResultEdited } ?? false
    case .sideAskedInSheet: false
    case .chosenImage(let choice): !choice.isEdited
    }
  }

  /// Whether the result of a merge, or a file of a comparison, has changes that are not saved, or
  /// may have once the change under way has ended, which closing waits for and asks about.
  public var hasUnsavedChanges: Bool {
    isResultEdited || changedSides.hasChangedFiles || isChangingComparison
  }

  /// Closes the window and reports that the session was cancelled: Git leaves a merge unresolved
  /// and compares no further files.
  public func cancel() {
    finish(.cancelled)
    close()
  }

  /// Reports that the session ended with `outcome`, unless it was reported already, and removes
  /// the copies of text pasted from the clipboard and of a patch that the window compares.
  ///
  /// A merge whose work the window keeps reports it only once the work is written, or removed
  /// if the merge is finished, so that whoever waits for the window never goes on before; with
  /// nothing to write, it reports at once.
  func finish(_ outcome: SessionOutcome) {
    guard !hasFinished else { return }
    hasFinished = true
    for text in context.pastedTexts.values {
      text.remove()
    }
    context.patch?.remove()
    let keeping = finishesMerge(outcome) ? workKeeper?.removeWork() : workKeeper?.keepNow()
    guard let keeping else {
      onFinish?(outcome)
      return
    }
    Task {
      await keeping.value
      onFinish?(outcome)
    }
  }
}

extension SessionWindowController: NSUserInterfaceValidations {
  /// Whether the command of `item` can have an effect now.
  ///
  /// A menu item of a comparison mode, Synchronize Scrolling and a source toggle show a
  /// checkmark while they are in effect; a command that switches something on and off takes the
  /// name that says what it does now, such as Show Base while the base is hidden.
  public func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
    if let menuItem = item as? NSMenuItem, let choice = ResultFormatChoice(item: menuItem) {
      return validate(choice, item: menuItem)
    }
    if let menuItem = item as? NSMenuItem, let choice = SyntaxChoice(item: menuItem) {
      return validate(choice, item: menuItem)
    }
    if let isValid = validityBesideBytes(of: item.action) {
      return isValid
    }
    guard let command = SessionCommand(action: item.action) else { return false }
    if let menuItem = item as? NSMenuItem {
      if let mode = command.comparisonMode {
        menuItem.state = mode == comparisonOptions.mode ? .on : .off
      } else if let alignment = command.byteAlignment {
        menuItem.state = alignment == shownByteAlignment ? .on : .off
      } else if let view = FileView(command: command) {
        menuItem.state = view == shownView ? .on : .off
      } else if let arrangement = command.lineArrangement {
        menuItem.state = arrangement == presentation.lineArrangement ? .on : .off
      } else if [
        .toggleScrollSynchronization, .toggleSyntaxHighlighting, .toggleLineWrapping,
        .toggleIdenticalFiles, .compareExactPixels, .toggleChangeSpotlight,
      ].contains(command) || ImageView(command: command) != nil
        || ImageAlignment(command: command) != nil
      {
        // The window's own state, also while the command can have no effect, as Synchronize
        // Scrolling in a single column, which the panes side by side keep for their return.
        menuItem.state = isSwitchedOn(command) ? .on : .off
      }
      if command == .toggleIgnoreRules {
        // The window's own state, as with every checked item, also while the command can have
        // no effect; a merge never uses the rules.
        menuItem.state =
          usesIgnoreRules && presentation.changes.session.kind == .diff ? .on : .off
        menuItem.toolTip = ignoreRulesHelp
      }
      if let alternateTitle = command.alternateTitle {
        menuItem.title = isSwitchedOn(command) ? alternateTitle : command.title
      }
      if let role = command.toggledRole {
        menuItem.state = isSourceOn(role) ? .on : .off
      }
      if command.chosenRoles != nil {
        menuItem.state = command == currentChoice ? .on : .off
      }
    }
    return canPerform(command)
  }

  /// Whether what `command` switches is on: the base hidden, the result maximized, the
  /// invisible characters shown, the footer hidden.
  func isSwitchedOn(_ command: SessionCommand) -> Bool {
    switch command {
    case .toggleFooter: !settings.showsFooter
    case .goToLine: phase.hex != nil
    case .toggleBase: !layout.showsBase
    case .toggleResultMaximized: layout.maximizesResult
    case .toggleInvisibles: presentation.allPanes.contains(where: \.showsInvisibles)
    case .toggleIgnoredChanges: presentation.showsIgnoredChanges
    case .toggleScrollSynchronization: presentation.scrollSync.isEnabled
    case .toggleSyntaxHighlighting: highlightsSyntax
    case .toggleLineWrapping: presentation.wrapsLines
    case .toggleIdenticalFiles: collectionNavigator?.filter.showsIdenticalFiles ?? false
    case .useSelectedLines: selectedLines?.removes ?? false
    case .showSideBySide, .showHighlight, .showSwipe, .showToggle:
      ImageView(command: command) == shownImageView
    case .toggleChangeSpotlight: imageDisplay.showsSpotlight
    case .compareExactPixels: imageDisplay.tolerance == 0
    case .alignTopLeftCorners, .alignCenters:
      ImageAlignment(command: command) == imageDisplay.alignment
    default: false
    }
  }

  /// Whether `command` can have an effect now; while the window cannot show the lines of its
  /// files, or makes ready the comparison that undo or redo brings back, only skipping the
  /// remaining files, the commands of the list, showing the files as something else, and in a
  /// window of several files the patch of all of them and saving the changes of the others can, and
  /// while it shows images or bytes those that act on them.
  func canPerform(_ command: SessionCommand) -> Bool {
    if case .jumpTarget(let jump) = command.requirement, fileIndex(beyond: jump) != nil {
      return true
    }
    let takesCommandsOfTheLines =
      if case .ready = phase { comparisonSwitcher.bringingBack == nil } else { false }
    if imageMerge != nil {
      if let validity = validityInImageMerge(of: command) {
        return validity
      }
    } else if !takesCommandsOfTheLines,
      ![
        .skipRemainingFiles, .toggleFooter, .nextFile, .previousFile, .filterFiles,
        .toggleIdenticalFiles, .copyPatch, .exportPatch, .save, .saveAndClose, .showAsText,
        .showAsImage, .showAsHex,
      ].contains(command),
      commandsInPlaceOfTheLines?.contains(command) != true
    {
      return false
    }
    if sheetMerge != nil {
      return command == .leaveUnresolved || command == .toggleFooter
    }
    return switch command.requirement {
    case .jumpTarget(let jump):
      navigation.target(of: jump) != nil
    case .moveEnd:
      presentation.otherEndOfMove != nil
    case .anotherPane:
      focusableViews.count > 1
    case .anotherFile(let forward):
      collectionNavigator?.neighborIndex(forward: forward) != nil
    case .comparedFolders:
      collection?.folders != nil
    case .fileList:
      collectionLayout?.hasList == true
    case .search(let action):
      presentation.search.validate(action)
    case .replacing:
      presentation.search.showsReplaceField && presentation.search.hasFoundMatches
    case .noComparisonUnderWay:
      allowsComparingAnew
    case .bytes:
      phase.hex != nil && allowsComparingAnew
    case .alignableBytes:
      phase.hex.map { !$0.sides.areTooLargeToAlign } ?? false && allowsComparingAnew
    case .ignoreRules:
      presentation.changes.session.kind == .diff && hasEffectiveIgnoreRule && allowsComparingAnew
    case .basePane:
      presentation.changes.hasBase && !layout.maximizesResult
    case .panesSideBySide:
      presentation.lineArrangement != .singleColumn
    case .singleColumn:
      presentation.canShowSingleColumn
    case .collapsedRows:
      phase.hex?.canExpandRuns ?? presentation.canShowAllRows
    case .ignoredChanges:
      presentation.hasPlacesOfIgnoredChanges
    case .collapsibleRows:
      phase.hex?.canCollapseRuns
        ?? presentation.canCollapseUnchangedRows(caretLine: caretLineInTextMode)
    case .largerSize:
      phase.images.map { $0.zoomedIn(focused: focusedImageSide?.view) != nil }
        ?? (fontSize < Self.fontSizes[Self.fontSizes.count - 1])
    case .smallerSize:
      phase.images.map { $0.zoomedOut(focused: focusedImageSide?.view) != nil }
        ?? (fontSize > Self.fontSizes[0])
    case .otherSize:
      phase.images.map { $0.canShowActualSize(focused: focusedImageSide?.view) }
        ?? (fontSize != settings.fontSize)
    case .zoomedImages:
      phase.images?.canFit ?? false
    case .imageInSingleColumn:
      shownImageView == .toggle
    case .imageView(let view):
      canShow(view)
    case .comparedImages:
      showsComparedImages
    case .divider:
      shownImageView == .swipe && phase.images?.divider != nil
    case .imagesOfDifferentSizes:
      phase.images.map { $0.haveDifferentSizes && $0.zoomsTogether } ?? false
    case .tolerance(let command):
      canChangeTolerance(by: command)
    case .fileView(let view):
      offeredViews.contains(view)
    case .fileOnDisk:
      editableFileURL != nil
    case .sideWithFocus:
      sideWithFocus != nil
    case .blockText:
      hasBlockText(at: CopiedPlace(pane: focusedPane, block: presentation.currentBlock))
    case .lineOrOffset:
      hasBytesToGoTo ?? true
    case .selectedBytes:
      focusedBytes.map { $0.hex.copiedOffset(of: $0.side) != nil } ?? false
    case .patch:
      hasPatch
    case .resultPane:
      layout.resultPane != nil
    case .swappableSides:
      presentation.arrangement.canSwapSides
    case .remainingFiles:
      collection == nil && context.difftool?.hasFilesAfterThisOne ?? false
    case .choice(let roles):
      decisionPlan(choosing: roles).map { !$0.isEmpty } ?? false
    case .toggle(let role):
      decisionPlan(toggling: role).map { !$0.isEmpty } ?? false
    case .selectedLines:
      selectedLines?.hasEffect ?? false
    case .currentResultBlock:
      currentResultBlock != nil && layout.resultPane?.isShown == true
    case .resettableBlock:
      currentResultBlock.map { presentation.result?.document.canReset($0) ?? false } ?? false
    case .resettableConflicts:
      presentation.result?.document.canResetConflicts ?? false
    case .resettableBlocks:
      presentation.result?.document.canResetAll ?? false
    case .openConflicts:
      (presentation.result?.document.openConflictCount ?? 0) > 0
    case .result:
      saving != nil && !comparisonSwitcher.isComparing && saves.state != .asking
    case .changes:
      (saving != nil || changedSides.hasChangedFiles) && !comparisonSwitcher.isComparing
        && saves.state != .asking && !diskWatch.isReloading
    case .waitingCaller:
      saving != nil && (context.waitingCaller != nil || context.conflictFile != nil)
        && saves.state == .idle
    case .ownFiles:
      context.waitingCaller == nil && context.difftool == nil && context.conflictFile == nil
        && allowsComparingAnew
    case .copy(let direction, let allChanges):
      canCopy(direction, allChanges: allChanges)
    case .nothing:
      true
    }
  }
}

extension SessionWindowController: SessionPresentationDelegate {
  func presentationDidChangeCurrentBlock(_ presentation: SessionPresentation) {
    stateDidChange()
  }

  func presentationDidChangeResult(_ presentation: SessionPresentation) {
    workDidChange()
    stateDidChange()
  }

  func presentation(
    _ presentation: SessionPresentation, didMoveInsertionPointTo selection: NSRange
  ) {
    resultUndo.endTypingRun(unlessContinuedAt: selection)
    updateFooter()
  }

  func presentationDidChangeCollapsedRows(_ presentation: SessionPresentation) {
    updateFooter()
  }

  func presentationDidTakeOverUnannouncedChange(_ presentation: SessionPresentation) {
    resultUndo.endTypingRun()
    sessionUndoManager.removeAllActions()
    workDidChange()
  }

  func presentation(
    _ presentation: SessionPresentation, didType step: UndoStep, at range: Range<Int>, caret: Int
  ) {
    resultUndo.recordTyping(step, at: range, caret: caret)
  }

  func presentationWillReplaceMatches(_ presentation: SessionPresentation) {
    resultUndo.beginReplacement()
  }

  func presentation(
    _ presentation: SessionPresentation, didReplaceAllMatches replacesAll: Bool
  ) {
    resultUndo.endReplacement(named: PaneSearch.undoActionName(replacingAll: replacesAll))
  }

  func presentation(
    _ presentation: SessionPresentation, didAskToSwitchToggle toggle: Int, ofBlock block: Int
  ) {
    guard let result = presentation.result else { return }
    let changedBlock = presentation.changes.blocks[block]
    let toggles = result.document.toggles(in: changedBlock)
    guard toggles.indices.contains(toggle), let role = toggles[toggle].roles.first else { return }
    presentation.setCurrentBlock(block)
    perform(.toggle(role))
  }

  func presentation(_ presentation: SessionPresentation, didAskToResetBlock block: Int) {
    presentation.setCurrentBlock(block)
    perform(.resetChange)
  }

  func presentation(
    _ presentation: SessionPresentation, menuFor hit: PaneHit, in pane: PaneView
  ) -> NSMenu {
    contextMenu(for: hit, in: pane)
  }
}

extension SessionWindowController: SessionLayoutDelegate {
  func layout(_ layout: SessionSplitViewController, menuForHeaderOf role: Role?) -> NSMenu? {
    headerMenu(for: role)
  }
}
