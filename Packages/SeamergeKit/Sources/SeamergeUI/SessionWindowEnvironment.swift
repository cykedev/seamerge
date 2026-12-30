import AppKit
import MergeModel

/// What a session window works with besides its session: the accessibility settings it draws
/// with, the pasteboard, the workspace and the prompts it uses, the style of its button that
/// saves and closes, the languages chosen for files, the window it lays itself out in, the
/// clock, how it waits for changed files to be at rest, how a switch of the comparison compares
/// anew, how a file of a collection is read before it shows and how the files of a collection
/// are searched.
///
/// Every window of the app opens in ``standard``; the tests and the pictures for review open
/// windows in one of their own.
@MainActor
struct SessionWindowEnvironment {
  /// Where the accessibility settings a window draws with come from.
  enum Accessibility {
    /// The settings of the system, which the window follows as they change.
    case system

    /// The settings given, whatever those of the system are.
    case fixed(DisplayOptions)
  }

  /// Where the accessibility settings the window draws with come from.
  var accessibility: Accessibility

  /// The pasteboard that Copy and Copy Path write to.
  var pasteboard: NSPasteboard

  /// The workspace that opens files and shows them in the Finder.
  var workspace: any Workspace

  /// What the window asks or tells in sheets and alerts.
  var prompts: any SessionPrompts

  /// How the button that saves and closes a merge shows itself.
  var doneStyle: SessionToolbar.DoneStyle

  /// The languages chosen for files, which windows that share them find in each other.
  var syntaxChoices: SyntaxChoices

  /// The window that the controller lays out.
  var window: SessionWindow

  /// Tells the time, which ends a run of typing after a pause.
  var now: () -> ContinuousClock.Instant

  /// Waits from one look at whether the changed files of the window are at rest to the next.
  var pauseBetweenLooks: DiskWatch.Pause = DiskWatch.standardPause

  /// The view in which the window first shows images in place of the one Settings choose, or
  /// `nil` for that one; where the view cannot show the images, the window falls back to another.
  var imageView: ImageView?

  /// Compares the files anew when the comparison mode or the merge strategy is switched.
  var recompute: ComparisonSwitcher.Recomputing = { session, options throws(MergeModelError) in
    try await session.recomputed(options: options)
  }

  /// Gets the comparison of a file of a collection that the window is about to show from the
  /// navigator of the collection, which has read the file already or reads it now.
  var readFile: CollectionNavigator.Reading = { navigator, file, options, report in
    await navigator.comparison(of: file, options: options, reporting: report)
  }

  /// Tells whether a file of a collection holds a match, as the search through the files of the
  /// window reads it.
  var searchFile: CollectionSearch.Searching = { pattern, file in
    await CollectionSearch.search(pattern, in: file)
  }

  /// Compares the bytes of files anew that changed on disk while the window shows them.
  var compareBytes: HexSides.Comparing = HexSides.standardComparing

  /// An environment that draws with the settings of `accessibility`, copies to `pasteboard`,
  /// opens files with `workspace`, asks with `prompts`, shows the button that saves and closes
  /// in `doneStyle`, keeps the languages chosen for files in `syntaxChoices`, lays the window out
  /// in `window` and tells the time with `now`.
  init(
    accessibility: Accessibility, pasteboard: NSPasteboard, workspace: any Workspace,
    prompts: any SessionPrompts, doneStyle: SessionToolbar.DoneStyle = .standard,
    syntaxChoices: SyntaxChoices = SyntaxChoices(), window: SessionWindow = SessionWindow(),
    now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }
  ) {
    self.accessibility = accessibility
    self.pasteboard = pasteboard
    self.workspace = workspace
    self.prompts = prompts
    self.doneStyle = doneStyle
    self.syntaxChoices = syntaxChoices
    self.window = window
    self.now = now
  }

  /// The environment of a window of the app: the settings of the system, the general pasteboard,
  /// the shared workspace, sheets, the languages chosen while the app runs, a new window and the
  /// continuous clock.
  static var standard: SessionWindowEnvironment {
    SessionWindowEnvironment(
      accessibility: .system, pasteboard: .general, workspace: NSWorkspace.shared,
      prompts: SessionSheets(), syntaxChoices: .shared)
  }
}
