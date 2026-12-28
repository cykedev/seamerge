import AppKit
import FolderCompare
import Integration
import MergeModel
import SeamergeUI
import SessionService
import SessionStorage
import os

/// The delegate of the app: builds the main menu, starts the coordinator of the sessions, and
/// shows the welcome window where nothing else is to be done.
///
/// The welcome window appears when the app starts without a task and when the Dock icon is
/// clicked while no window is open; with File > Compare Files…, Compare Folders… and Merge
/// Files…, and with files or folders dropped on the Dock icon, it appears with the sheet of
/// files, and with File > Resolve Conflicts in File… with the open panel. It does not appear
/// when the helper starts the app, nor after the helper's last window; then the app hides, so
/// that the terminal is in front again. The service Compare with Seamerge and the Dock show it
/// only for what they do not open at once.
@MainActor
final class AppDelegate: NSObject {
  /// Opens a window for each session.
  let coordinator: SessionCoordinator

  /// The menu bar.
  let mainMenu: MainMenu

  /// The comparisons opened last from the welcome window.
  let recentComparisons: RecentComparisons

  /// File > Open Recent.
  let recentComparisonsMenu: RecentComparisonsMenu

  /// The settings of the app, which every session window draws and starts with.
  let settings: UserSettings

  /// Finds and installs new versions of the app.
  let updater: Updater

  /// The welcome window, once it has appeared.
  private(set) var welcomeWindowController: WelcomeWindowController?

  /// The window Settings, once it has appeared.
  private(set) var settingsWindowController: SettingsWindowController?

  /// The window Keyboard Shortcuts, once it has appeared.
  private(set) var shortcutOverviewWindowController: ShortcutOverviewWindowController?

  /// Whether the helper started the app to hand over a session.
  private let isLaunchedForSession: Bool

  /// Whether the service or files to open handed the app something to do, which shows what it
  /// needs instead of the welcome window alone after the launch.
  var hasReceivedTask = false

  /// The welcome window appearing after the launch, until it has.
  private(set) var startWindowTask: Task<Void, Never>?

  /// The removal of expired work of merges after the launch.
  private(set) var clearingWork: Task<Void, Never>?

  /// The removal of the copies of pasted text and of patches that an earlier run left behind,
  /// after the launch.
  private(set) var clearingCopies: Task<Void, Never>?

  /// Shows alerts, hides the app and brings it to the front.
  let presenter: any AppPresenter

  /// The bundle of the running copy, which registers the service only from a folder of
  /// applications.
  let bundle: URL

  /// Has the system read the services of the apps again.
  let updateServices: @MainActor () -> Void

  /// The settings of Git and Tower that the welcome window reads and writes.
  private let integrationStore: SystemIntegrationStore

  /// The folder that keeps the work of unfinished merges.
  private let workStore: MergeWorkStore

  /// The clipboard that Paste reads in the welcome window and its sheets.
  private let pasteboard: NSPasteboard

  /// The folder that keeps the copies of text pasted from the clipboard.
  private let pastedTextCache: PastedTextCache

  /// The folder that keeps the copies of patches that windows show.
  private let patchCache: PatchCache

  /// The folder where version 1.2.0 kept the sides of files with conflict markers, whose
  /// leftovers the app clears out.
  private let conflictCache: ConflictCache

  /// The seamerge command in Terminal, whose sheet the welcome window shows.
  private let commandLineTool: CommandLineTool

  private static let logger = Logger(category: "App")

  /// Creates the delegate of an app started with `arguments`, which keeps its settings and
  /// recent comparisons in `defaults`, listens at `socketURL` for the helper, which must meet
  /// `clientRequirement`, keeps the copies of collected files in `collectionCache`, the work of
  /// unfinished merges in `workStore`, the copies of text pasted from `pasteboard` in
  /// `pastedTextCache` and those of patches in `patchCache`, clears out what version 1.2.0
  /// left in `conflictCache`, shows alerts, hides and comes to the front with `presenter`, sets
  /// up Git and Tower in `integrationStore`, installs the seamerge command with
  /// `commandLineTool`, updates itself with the updater that `makeSoftwareUpdater` makes, if it
  /// makes one, and registers its service with `updateServices` when `bundle` is in a folder of
  /// applications.
  init(
    arguments: [String], defaults: UserDefaults, socketURL: URL, clientRequirement: String,
    collectionCache: CollectionCache = .standard, workStore: MergeWorkStore,
    pasteboard: NSPasteboard, pastedTextCache: PastedTextCache, patchCache: PatchCache,
    conflictCache: ConflictCache, presenter: any AppPresenter,
    integrationStore: SystemIntegrationStore, commandLineTool: CommandLineTool,
    makeSoftwareUpdater: @MainActor (Updater) -> (any SoftwareUpdater)? = Updater.sparkle,
    bundle: URL, updateServices: @escaping @MainActor () -> Void
  ) {
    isLaunchedForSession = arguments.contains(HelperLaunch.argument)
    self.presenter = presenter
    self.bundle = bundle
    self.updateServices = updateServices
    self.integrationStore = integrationStore
    self.commandLineTool = commandLineTool
    self.workStore = workStore
    self.pasteboard = pasteboard
    self.pastedTextCache = pastedTextCache
    self.patchCache = patchCache
    self.conflictCache = conflictCache
    settings = UserSettings(defaults: defaults)
    recentComparisons = RecentComparisons(defaults: defaults)
    recentComparisonsMenu = RecentComparisonsMenu(recentComparisons: recentComparisons)
    mainMenu = MainMenu(
      openRecentMenu: recentComparisonsMenu.menu,
      userGuide: UserGuide { NSWorkspace.shared.open($0) })
    coordinator = SessionCoordinator(
      socketURL: socketURL, clientRequirement: clientRequirement, cache: collectionCache,
      patchCache: patchCache, settings: settings, workStore: workStore
    ) {
      [weak presenter] error in
      presenter?.present(error)
    }
    updater = Updater(helpers: coordinator, makeSoftwareUpdater: makeSoftwareUpdater)
    super.init()
    coordinator.delegate = self
    recentComparisonsMenu.onOpen = { [weak self] in self?.open($0) }
    NotificationCenter.default.addObserver(
      self, selector: #selector(windowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification,
      object: nil)
  }

  /// Shows the welcome window in front.
  func showWelcome() {
    welcome().showWindow(nil)
  }

  /// Shows the welcome window in front with the sheet Compare Files.
  @objc func showCompareFiles(_ sender: Any?) {
    welcome().showCompareFiles(sender)
  }

  /// Shows the welcome window in front with the sheet Compare Files, empty, and the open panel
  /// for the left folder.
  @objc func showCompareFolders(_ sender: Any?) {
    welcome().showCompareFolders(sender)
  }

  /// Shows the welcome window in front with the sheet Merge Files.
  @objc func showMergeFiles(_ sender: Any?) {
    welcome().showMergeFiles(sender)
  }

  /// Shows the welcome window in front with the open panel for a file with conflict markers,
  /// whose sides then open as a merge that saves into the file.
  @objc func showResolveConflicts(_ sender: Any?) {
    welcome().showResolveConflicts(sender)
  }

  /// Shows the window Settings in front, made the first time it is needed, with the setting of
  /// updates unless the app does not update itself.
  @objc func showSettings(_ sender: Any?) {
    let controller =
      settingsWindowController
      ?? SettingsWindowController(settings: settings, updates: updateSetting)
    settingsWindowController = controller
    controller.showWindow(sender)
  }

  /// The setting of updates that the window Settings shows, none if the app does not update
  /// itself.
  var updateSetting: (any AutomaticUpdateSetting)? {
    updater.updatesItself ? updater : nil
  }

  /// Looks for a new version at once and shows the result.
  @objc func checkForUpdates(_ sender: Any?) {
    updater.checkForUpdates()
  }

  /// Shows the window Keyboard Shortcuts in front, made the first time it is needed with the
  /// shortcuts of the kind of session window in front.
  @objc func showKeyboardShortcuts(_ sender: Any?) {
    let controller =
      shortcutOverviewWindowController
      ?? ShortcutOverviewWindowController(
        kind: NSApp.mainWindow.flatMap { coordinator.kind(of: $0) } ?? .merge)
    shortcutOverviewWindowController = controller
    controller.showWindow(sender)
  }

  /// Shows the welcome window and on it the sheet Set Up Git Integration.
  @objc func showGitIntegration(_ sender: Any?) {
    welcome().showGitIntegration(sender)
  }

  /// Shows the welcome window and on it the sheet that installs, updates or removes the
  /// seamerge command.
  @objc func showCommandLineTool(_ sender: Any?) {
    welcome().showCommandLineTool(commandLineTool)
  }

  /// Puts `urls` in the fields of a sheet of the welcome window and shows it, and tells whether
  /// the window took them; the window shows without a sheet if it did not.
  @discardableResult
  func openFiles(_ urls: [URL]) -> Bool {
    let took = welcome().fill(with: urls)
    if !took {
      showWelcome()
    }
    return took
  }

  /// Shows the welcome window after the launch, unless the app was handed something to do or a
  /// session window shows.
  private func showWelcomeUnlessBusy() {
    guard !hasReceivedTask, coordinator.windowControllers.isEmpty else { return }
    showWelcome()
  }

  /// The welcome window, made the first time it is needed.
  func welcome() -> WelcomeWindowController {
    if let welcomeWindowController {
      return welcomeWindowController
    }
    let controller = WelcomeWindowController(
      recentComparisons: recentComparisons, integrationStore: integrationStore,
      pasteboard: pasteboard, pastedTextCache: pastedTextCache)
    controller.delegate = self
    welcomeWindowController = controller
    return controller
  }

  /// Opens a session for `comparison` from File > Open Recent and puts it first among the recent
  /// comparisons once its window shows; otherwise says why.
  private func open(_ comparison: FileComparison) {
    Task {
      do {
        try await coordinator.open(comparison)
        recentComparisons.add(comparison)
      } catch {
        presenter.present(error)
      }
    }
  }

  /// Gives the commands the keys and names of the kind of window in front, and tells the updater
  /// whether a session window is in front.
  ///
  /// A sheet or a child window that becomes key belongs to the window it hangs on.
  @objc private func windowDidBecomeKey(_ notification: Notification) {
    guard var window = notification.object as? NSWindow else { return }
    while let owner = window.sheetParent ?? window.parent {
      window = owner
    }
    let kind = coordinator.kind(of: window)
    mainMenu.update(for: kind ?? .merge)
    updater.windowDidBecomeKey(showsSession: kind != nil)
  }

  /// The bundle identifier of the app that sent the request to quit that is being handled, if
  /// another app sent it.
  private var senderOfQuitRequest: String? {
    guard let event = NSAppleEventManager.shared().currentAppleEvent,
      let sender = event.attributeDescriptor(forKeyword: keySenderPIDAttr)
    else { return nil }
    return NSRunningApplication(processIdentifier: sender.int32Value)?.bundleIdentifier
  }
}

extension AppDelegate: NSApplicationDelegate {
  func applicationWillFinishLaunching(_ notification: Notification) {
    let application = NSApplication.shared
    application.mainMenu = mainMenu.menu
    application.windowsMenu = mainMenu.windowsMenu
    application.helpMenu = mainMenu.helpMenu
    application.servicesMenu = mainMenu.servicesMenu
  }

  /// Listens for the helper, serves the service and shows the welcome window, unless the helper,
  /// the service or files to open started the app, which show what they need; clears out expired
  /// work of merges in the background, and the copies of pasted text, of patches and, from version
  /// 1.2.0, of the sides of files with conflict markers that a crash left behind.
  ///
  /// The service hands over its selection only once the run loop turns after the launch, so the
  /// window waits that long, and does not stand empty behind what the service opens. Only the
  /// copy of the app that listens owns the copies of pasted text, of patches and of the sides of
  /// files with conflict markers, as it owns those of collections.
  func applicationDidFinishLaunching(_ notification: Notification) {
    do {
      try coordinator.start()
      let launch = Date.now
      clearingCopies = Task(priority: .utility) { [pastedTextCache, patchCache, conflictCache] in
        await pastedTextCache.removeLeftovers(madeBefore: launch)
        await patchCache.removeLeftovers(madeBefore: launch)
        await conflictCache.removeLeftovers(madeBefore: launch)
      }
    } catch {
      Self.logger.error("Cannot listen for the helper: \(String(describing: error))")
      presenter.present(ListeningError(error))
    }
    NSApplication.shared.servicesProvider = self
    registerServiceIfInstalled()
    if !isLaunchedForSession {
      startWindowTask = Task { showWelcomeUnlessBusy() }
    }
    updater.start()
    clearingWork = Task(priority: .utility) { [workStore] in await workStore.removeExpired() }
  }

  /// Makes sure the helper can reach the app, which it brings to the front before each attempt
  /// to connect.
  func applicationDidBecomeActive(_ notification: Notification) {
    coordinator.listenAgainIfSocketIsGone()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows {
      showWelcome()
    }
    return true
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    hasReceivedTask = true
    if !openFiles(urls) {
      Self.logger.notice("The welcome window takes up to three files or two folders")
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }

  /// Asks for each window with unsaved changes whether to save them, then closes every session
  /// window, which tells each waiting helper how its session ended, before the app quits; a
  /// window the user keeps open keeps the app running.
  ///
  /// Sparkle's request to quit for installing is refused while a helper waits.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if updater.refusesQuit(requestedBy: senderOfQuitRequest) {
      return .terminateCancel
    }
    Task {
      guard await coordinator.closeUnsavedWindowsAskingFirst() else {
        sender.reply(toApplicationShouldTerminate: false)
        return
      }
      await coordinator.finish()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}

extension AppDelegate: NSMenuItemValidation {
  /// Set Up Git Integration… works while Git is not known to be missing and its sheet is not
  /// shown, Resolve Conflicts in File… while the welcome window can show its panel, Install
  /// Command Line Tool… while no sheet hangs on the welcome window, and is called Remove
  /// Command Line Tool… once the command of this copy is installed; Check for Updates… works
  /// while no check runs, and never in a development build; the other commands of the app always
  /// work.
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(showGitIntegration(_:)), #selector(showResolveConflicts(_:)):
      welcomeWindowController?.validateUserInterfaceItem(menuItem) ?? true
    case #selector(showCommandLineTool(_:)):
      validateCommandLineTool(menuItem)
    case #selector(checkForUpdates(_:)):
      updater.canCheckForUpdates
    default:
      true
    }
  }
}

extension AppDelegate {
  /// Names the item of the seamerge command by what it offers, and tells whether it works.
  private func validateCommandLineTool(_ menuItem: NSMenuItem) -> Bool {
    menuItem.title =
      commandLineTool.isInstalled
      ? MainMenu.Titles.removeCommandLineTool : MainMenu.Titles.installCommandLineTool
    return welcomeWindowController?.canShowCommandLineTool(commandLineTool) ?? true
  }
}

extension AppDelegate: SessionCoordinatorDelegate {
  /// Hides the app after its last session window has closed, unless the welcome window is open,
  /// so that the terminal that waited is in front again.
  func sessionCoordinatorDidChangeWindows(_ coordinator: SessionCoordinator) {
    let welcomes = welcomeWindowController?.window?.isVisible == true
    if coordinator.windowControllers.isEmpty, !welcomes {
      presenter.hide()
    }
  }
}

extension AppDelegate: WelcomeWindowControllerDelegate {
  func welcomeWindowController(
    _ controller: WelcomeWindowController, open comparison: FileComparison
  ) async throws {
    try await coordinator.open(comparison)
  }
}
