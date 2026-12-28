public import AppKit
public import FolderCompare
public import GitSupport
public import MergeModel
public import SeamergeUI
public import SessionIPC
public import SessionStorage
import os

/// Learns when session windows open and close.
@MainActor
public protocol SessionCoordinatorDelegate: AnyObject {
  /// A session window opened or closed; ``SessionCoordinator/windowControllers`` holds the open
  /// ones.
  func sessionCoordinatorDidChangeWindows(_ coordinator: SessionCoordinator)
}

/// Opens a window for each session: those the helper hands over through the socket, and those
/// the welcome window puts together.
///
/// Every session, a merge or a comparison of two files, gets a window of its own with an undo
/// manager of its own, built in the comparison mode of the window; a merge keeps its work in the
/// store of work of the app, and answers only once the work is written. For the helper, the
/// coordinator answers `opened` once the window shows, and the outcome once it closes; if the
/// helper goes away first, it tells the window, which stays open.
///
/// A patch gets a window of its own, which shows its copy and nothing can change; the coordinator
/// answers `opened` once it shows, and the outcome once it closes only where the helper waits for
/// it.
///
/// A file with conflict markers gets a merge of the sides the markers set apart, which lie in
/// memory alone; the window saves into the file, and the coordinator answers as for a merge. A
/// file without markers opens nothing and ends the session as saved, since there is nothing to
/// resolve.
///
/// A comparison that comes with its origin joins the window of the other comparisons of that
/// origin while their collection receives files, or starts a collection with a window of its own.
/// The coordinator keeps a copy of each of its files and answers `accepted` at once, so that Git
/// goes on to the next file without waiting for the window. Once that window has closed, the
/// comparisons of the collection that still come are cancelled without a window. The two folders
/// of a directory diff become a collection of their own, whose window Git waits for.
///
/// While the app quits, the coordinator refuses every new session as `quitting`, so that the
/// helper opens the app again once this copy has gone, instead of ending without a window.
@MainActor
public final class SessionCoordinator {
  /// Keeps a copy of each side of a file of a collection that is not in the working tree in a
  /// folder of the cache, as ``CollectionCache/keep(_:in:workingTree:)`` does.
  public typealias Keeping =
    @MainActor (CollectionCache, CollectedFile, _ collectionFolder: URL, _ workingTree: URL)
    async throws(CollectionCacheError) -> CollectedFile

  /// Learns when windows open and close; the coordinator does not retain it.
  public weak var delegate: (any SessionCoordinatorDelegate)?

  /// The open session windows, oldest first.
  public private(set) var windowControllers: [SessionWindowController] = []

  private let socketURL: URL
  private let clientRequirement: String
  private let app: SeamergeCopy?
  private let cache: CollectionCache
  private let keepFile: Keeping
  private let patchCache: PatchCache
  private let settings: UserSettings
  private let workStore: MergeWorkStore
  private let findGit: @Sendable () -> Git?
  private let contextTimeLimit: Duration
  private let presentError: (any Error) -> Void
  private var collections: [OpenCollection] = []
  private var kinds: [ObjectIdentifier: Session.Kind] = [:]
  private var server: SessionServer?
  private var serverTask: Task<Void, Never>?
  private var isFinishing = false
  private var servingCount = 0
  private var idleWaiters: [CheckedContinuation<Void, Never>] = []
  private var closedWaiters: [CheckedContinuation<Void, Never>] = []

  private static let logger = Logger(category: "SessionService")

  /// Creates a coordinator that listens for the helper at `socketURL` once it starts and serves
  /// only programs whose code meets `clientRequirement`, keeps the copies of the files of
  /// collections in `cache` with `keepFile` and those of patches in `patchCache`, opens windows
  /// as `settings` say, keeps the work of merges in `workStore`, and shows what keeps a session
  /// from opening with `presentError`.
  ///
  /// Every answer to the helper names `app`, the copy of Seamerge that runs. For a file with
  /// conflict markers that no helper hands over, the app asks the `git` that `findGit` finds,
  /// away from the main actor, about the repository the file lies in, for `contextTimeLimit` at
  /// most.
  public init(
    socketURL: URL, clientRequirement: String, cache: CollectionCache = .standard,
    keepFile: @escaping Keeping = { cache, file, collectionFolder, workingTree in
      try await cache.keep(file, in: collectionFolder, workingTree: workingTree)
    },
    patchCache: PatchCache, settings: UserSettings, workStore: MergeWorkStore,
    app: SeamergeCopy? = SeamergeCopy(appIn: .main),
    findGit: @escaping @Sendable () -> Git? = { Git.installed() },
    contextTimeLimit: Duration = .seconds(2), presentError: @escaping (any Error) -> Void
  ) {
    self.socketURL = socketURL
    self.app = app
    self.clientRequirement = clientRequirement
    self.cache = cache
    self.keepFile = keepFile
    self.patchCache = patchCache
    self.settings = settings
    self.workStore = workStore
    self.findGit = findGit
    self.contextTimeLimit = contextTimeLimit
    self.presentError = presentError
  }

  /// Listens for the helper.
  ///
  /// - Throws: The error of the socket, such as ``SessionError/socketInUse(path:)`` while
  ///   another copy of the app listens.
  public func start() throws(SessionError) {
    let server = try SessionServer(
      socketURL: socketURL, clientRequirement: clientRequirement, app: app)
    self.server = server
    // Only the copy of the app that listens owns the cache; copies left there are from a crash.
    cache.removeAll()
    // The task keeps the coordinator until it stops listening in finish().
    serverTask = Task {
      await server.run { connection in
        await self.serve(connection)
      }
    }
  }

  /// Listens at a new socket file if the file of the socket is gone, so that the helper reaches
  /// the app again.
  ///
  /// Nothing else removes the file while the app runs, but the system may clear its folder. A look
  /// at the file is all it takes while it is there.
  public func listenAgainIfSocketIsGone() {
    do {
      if try server?.listenAgainIfSocketIsGone() == true {
        Self.logger.notice("The socket file was gone; listening at a new one")
      }
    } catch {
      Self.logger.error("Cannot listen at a new socket file: \(String(describing: error))")
    }
  }

  /// Asks for each session window with unsaved changes, of a merge or of files a comparison
  /// copied changes to, whether to save them, as closing it does, and closes it; tells whether
  /// every one closed, which stops at the first that the user keeps open.
  ///
  /// A comparison closed so reports that it was cancelled, as every other one does as the app
  /// quits, so that Git compares no further files.
  public func closeUnsavedWindowsAskingFirst() async -> Bool {
    for controller in windowControllers where controller.hasUnsavedChanges {
      guard await controller.closeAskingFirst(asTheAppQuits: true) else { return false }
    }
    return true
  }

  /// Closes every session window, which tells each waiting helper how its session ended: a merge
  /// whether it is saved, a comparison that it was cancelled, so that Git compares no further
  /// files either; then stops listening, once every merge has written its work.
  ///
  /// Sessions that come meanwhile are refused as `quitting`, except further comparisons of a run
  /// whose window closed, which are cancelled with it.
  public func finish() async {
    isFinishing = true
    for controller in windowControllers {
      controller.closeAsTheAppQuits()
    }
    await waitUntilEveryWindowFinished()
    await waitUntilIdle()
    serverTask?.cancel()
    await serverTask?.value
    serverTask = nil
    server = nil
    cache.removeAll()
  }

  /// Whether a helper is being served: it waits for a window or for its answer.
  public var isServingHelper: Bool {
    servingCount > 0
  }

  /// Waits until no helper is being served: every helper has had its answer or has gone away.
  public func waitUntilIdle() async {
    if servingCount > 0 {
      await withCheckedContinuation { idleWaiters.append($0) }
    }
  }

  /// Waits until every window has reported how its session ended, which a merge does once its
  /// work is written.
  private func waitUntilEveryWindowFinished() async {
    if !windowControllers.isEmpty {
      await withCheckedContinuation { closedWaiters.append($0) }
    }
  }

  /// The kind of session that `window` shows, if it is a session window.
  public func kind(of window: NSWindow) -> Session.Kind? {
    windowControllers.first { $0.window === window }.flatMap { kinds[ObjectIdentifier($0)] }
  }

  /// Opens a window for the files of `comparison` in their roles and returns once it shows: a
  /// merge with a base, a comparison without one, the files of two folders, or the merge of the
  /// sides of a file with conflict markers.
  ///
  /// Such a session has no Git behind it, and but for a file with conflict markers, no file to
  /// save to. A side of text pasted from the clipboard is named Clipboard, and its window removes
  /// the copy as it closes. A comparison that takes a moment shows the headers of its files until
  /// it is ready. While the app quits, nothing opens.
  ///
  /// - Throws: Why the files cannot be opened.
  public func open(_ comparison: FileComparison) async throws(SessionLoadingError) {
    if let folders = comparison.folders {
      try await open(folders)
      return
    }
    if let file = comparison.conflictFile {
      try await openConflicts(in: file)
      return
    }
    let file = comparison.sessionFile(at:)
    let controller =
      if let base = comparison.base {
        try await SessionWindowController.openMerge(
          base: file(base), a: file(comparison.left), b: file(comparison.right),
          mode: settings.comparisonMode, context: SessionContext(), resultFile: nil,
          undoManager: UndoManager(), settings: settings, workStore: workStore)
      } else {
        try await SessionWindowController.openDiff(
          old: file(comparison.left), new: file(comparison.right), mode: settings.comparisonMode,
          ignoring: settings.ignoreRules,
          context: SessionContext(pastedTexts: comparison.pastedTexts),
          undoManager: UndoManager(), settings: settings)
      }
    guard !isFinishing else { return }
    show(controller, kind: comparison.base == nil ? .diff : .merge) { _ in }
  }

  /// Opens a window that compares the files of `folders` and returns once it shows, while the
  /// comparison goes on; the targets of links that it writes go when the window closes.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the window can be made.
  private func open(_ folders: FolderPair) async throws(SessionLoadingError) {
    let linkFolder = cache.makeFolder()
    let collection = FileCollection(comparing: folders, linkFolder: linkFolder)
    let end = { [cache] in
      collection.dismiss()
      cache.remove(linkFolder)
    }
    let controller: SessionWindowController
    do {
      controller = try await SessionWindowController(
        collection: collection, undoManager: UndoManager(), settings: settings)
    } catch {
      end()
      throw error
    }
    guard !isFinishing else {
      end()
      return
    }
    show(controller, kind: .diff) { _ in end() }
    collection.startComparing()
  }

  /// Reads the sides of the file with conflict markers at `file` and merges them in a window that
  /// saves into the file, as `seamerge resolve` does, but with no one waiting for it; returns
  /// once the window shows.
  ///
  /// The sides are named as the helper names them: by the labels of the markers, completed by
  /// the state of the repository the file lies in, which `git` tells away from the main actor
  /// within the time limit of the context; without `git`, by the labels alone.
  ///
  /// - Throws: Why the file gives no sides: it cannot be read, has no conflict markers, or its
  ///   markers are broken; ``SessionLoadingError/comparisonFailed`` while the app quits, so that
  ///   the file is not remembered as opened.
  private func openConflicts(in file: URL) async throws(SessionLoadingError) {
    guard !isFinishing else { throw .comparisonFailed }
    let (sides, bytes) = try await Self.sides(of: file)
    var git = await GitContext.detect(
      forConflictsIn: file, findGit: findGit, within: contextTimeLimit)
    git.hasCommonAncestor = sides.base != nil
    let controller = try await SessionWindowController.openMerge(
      base: sides.base, a: sides.a, b: sides.b, mode: settings.comparisonMode,
      context: SessionContext(resultURL: file, git: git, conflictFile: file),
      resultFile: FoundResultFile(bytes: bytes), undoManager: UndoManager(), settings: settings,
      workStore: workStore)
    guard !isFinishing else {
      controller.cancel()
      throw .comparisonFailed
    }
    show(controller, kind: .merge) { _ in }
  }

  /// The sides of the file with conflict markers at `file`, read at `checkedFile` if the helper
  /// read it there, each with its bytes and named after the file, with the bytes of the file they
  /// were read from.
  ///
  /// - Throws: Why the file gives no sides.
  private static func sides(
    of file: URL, checkedAt checkedFile: URL? = nil
  ) async throws(SessionLoadingError) -> (files: Session.Inputs<SessionFile>, bytes: Data) {
    let conflicts: ConflictFile
    do {
      conflicts = try await ConflictFile.read(file, checkedAt: checkedFile)
    } catch {
      throw SessionLoadingError(error, file: file)
    }
    let side = { (bytes: Data) in
      SessionFile(url: file, label: file.lastPathComponent, contents: bytes)
    }
    return (
      Session.Inputs(base: conflicts.base.map(side), a: side(conflicts.a), b: side(conflicts.b)),
      conflicts.bytes
    )
  }

  /// Serves the request of one helper until its window closes or the helper goes away.
  private func serve(_ connection: SessionConnection) async {
    if connection.tool != app {
      // The helper says it on its side; the log tells it when someone asks why a window went
      // to this copy.
      let tool = connection.tool?.description ?? "one that does not tell its version"
      Self.logger.notice("Serving the helper of another copy: \(tool, privacy: .public)")
    }
    servingCount += 1
    defer {
      servingCount -= 1
      if servingCount == 0 {
        for waiter in idleWaiters {
          waiter.resume()
        }
        idleWaiters = []
      }
    }
    let request: WindowRequest
    switch connection.request {
    case .diff(let diff) where diff.origin != nil:
      await serveCollected(diff, on: connection)
      return
    case .folders(let folders):
      await serveFolders(folders, on: connection)
      return
    case .patch(let patch):
      await servePatch(patch, on: connection)
      return
    case .resolve(let resolve):
      await serveResolve(resolve, on: connection)
      return
    case .merge(let merge):
      request = .merge(merge)
    case .diff(let diff):
      request = .diff(diff)
    }
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }
    let controller: SessionWindowController
    do {
      controller = try await Self.makeWindow(
        for: request, settings: settings, workStore: workStore)
    } catch {
      presentError(error)
      await send(.closed(.cancelled), on: connection)
      return
    }
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }

    await serveWindow(controller, kind: request.kind, on: connection) {
      SessionIPC.SessionOutcome($0)
    }
  }

  /// Shows `controller` for the helper of `connection`, calls `afterShowing`, answers `opened`,
  /// and once the window closes, the outcome that `outcome` makes of how it closed; if the helper
  /// goes away first, tells the window.
  private func serveWindow(
    _ controller: SessionWindowController, kind: Session.Kind, on connection: SessionConnection,
    afterShowing: () -> Void = {},
    outcome: @escaping (SeamergeUI.SessionOutcome) -> SessionIPC.SessionOutcome
  ) async {
    let (endings, ending) = AsyncStream.makeStream(of: SessionEnding.self)
    show(controller, kind: kind) { outcome in
      ending.yield(.closed(outcome))
    }
    afterShowing()
    do {
      try await connection.send(.opened)
    } catch {
      Self.logger.notice("The helper went away before its window opened")
      controller.callerDisconnected()
      return
    }
    let disconnection = Task {
      await connection.waitUntilDisconnected()
      ending.yield(.disconnected)
    }
    defer { disconnection.cancel() }
    var iterator = endings.makeAsyncIterator()
    switch await iterator.next() {
    case .closed(let closing):
      await send(.closed(outcome(closing)), on: connection)
    case .disconnected, nil:
      Self.logger.notice("The helper no longer waits for its window")
      controller.callerDisconnected()
    }
  }

  /// Adds the comparison of `diff` to the collection of its origin, or starts one with a window of
  /// its own, and answers `accepted` once its files are kept; answers that it was cancelled if
  /// the window of the collection has closed.
  private func serveCollected(_ diff: SessionRequest.Diff, on connection: SessionConnection) async {
    guard let requestOrigin = diff.origin else {
      await send(.closed(.cancelled), on: connection)
      return
    }
    let origin = CollectionOrigin(requestOrigin)
    collections.removeAll { !$0.files.isReceiving }
    if let joined = collections.first(where: { $0.files.accepts(origin) }) {
      // While the app quits, this is the run whose window just closed, which cancels the rest.
      await add(CollectedFile(diff), to: joined, on: connection)
      return
    }
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }
    let collection = OpenCollection(
      files: FileCollection(origin: origin, expectedCount: diff.context.filePosition?.count),
      folder: cache.makeFolder(),
      workingTree: URL(filePath: origin.repository, directoryHint: .isDirectory))
    collections.append(collection)
    guard await keep(CollectedFile(diff), in: collection) else {
      await send(.closed(.cancelled), on: connection)
      return
    }
    let controller: SessionWindowController
    do {
      controller = try await SessionWindowController(
        collection: collection.files, undoManager: UndoManager(), settings: settings)
    } catch {
      presentError(error)
      end(collection)
      await send(.closed(.cancelled), on: connection)
      return
    }
    guard !isFinishing else {
      end(collection)
      await send(.rejected(.quitting), on: connection)
      return
    }
    show(controller, kind: .diff) { [weak self] _ in self?.end(collection) }
    await send(.accepted, on: connection)
  }

  /// Adds `file` to `collection` once it is kept, and answers `accepted`, or that it was
  /// cancelled if the window of the collection has closed.
  private func add(
    _ file: CollectedFile, to collection: OpenCollection, on connection: SessionConnection
  ) async {
    let isAdded = await keep(file, in: collection)
    await send(isAdded ? .accepted : .closed(.cancelled), on: connection)
  }

  /// Keeps a copy of each side of `file` that is not in the working tree and adds it to
  /// `collection`; tells whether it did, which it does not once the window has closed.
  ///
  /// A side that cannot be copied stays where it is, so that the window says it cannot read it
  /// once the file is shown.
  private func keep(_ file: CollectedFile, in collection: OpenCollection) async -> Bool {
    guard !collection.files.isDismissed else { return false }
    var kept = file
    do {
      kept = try await keepFile(cache, file, collection.folder, collection.workingTree)
    } catch {
      Self.logger.error("Cannot keep \(file.path, privacy: .public): \(error, privacy: .public)")
    }
    guard !collection.files.isDismissed else {
      // The window closed while the files were copied, and its copies went with it.
      cache.remove(collection.folder)
      return false
    }
    collection.files.add(kept)
    return true
  }

  /// Ends `collection` as its window closes: further calls of its origin are cancelled while it
  /// would receive them, and its copies go.
  private func end(_ collection: OpenCollection) {
    collection.files.dismiss()
    cache.remove(collection.folder)
  }

  /// Compares the two folders of `folders` in one window, as File > Compare Folders… does, and
  /// answers success once it closes, which Git waits for before it deletes the folders of a
  /// directory diff; the targets of links that the window writes go with it.
  ///
  /// The folders of `git difftool --dir-diff` name their sides as Git does, and a link of Git to
  /// a file of the working tree stands for that file. Git is asked for renames only among files
  /// that the helper opened itself, which one up to 1.1.0 does not tell.
  private func serveFolders(_ folders: SessionRequest.Folders, on connection: SessionConnection)
    async
  {
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }
    let linkFolder = cache.makeFolder()
    let collection = FileCollection(
      comparing: FolderPair(left: folders.left, right: folders.right), linkFolder: linkFolder,
      workingTree: folders.isFromGit ? folders.repository : nil,
      checkedFiles: folders.checkedFiles)
    defer {
      collection.dismiss()
      cache.remove(linkFolder)
    }
    let controller: SessionWindowController
    do {
      controller = try await SessionWindowController(
        collection: collection, undoManager: UndoManager(), settings: settings,
        sideLabels: SideLabels(left: folders.leftLabel, right: folders.rightLabel))
    } catch {
      presentError(error)
      await send(.closed(.saved), on: connection)
      return
    }
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }
    await serveWindow(
      controller, kind: .diff, on: connection, afterShowing: collection.startComparing
    ) { _ in .saved }
  }

  /// Merges the sides of the file with conflict markers that `resolve` names in a window that
  /// saves into the file, as the merge of a request does, and answers as for a merge.
  ///
  /// The helper has read the markers already; should the file have changed since, a file
  /// without conflicts opens nothing and ends the session as saved, and one whose markers cannot
  /// be read shows why and ends it as not saved.
  private func serveResolve(_ resolve: SessionRequest.Resolve, on connection: SessionConnection)
    async
  {
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }
    let controller: SessionWindowController
    do {
      controller = try await Self.makeWindow(
        for: resolve, settings: settings, workStore: workStore)
    } catch .noConflictMarkers {
      Self.logger.notice("The file has no conflict markers by now; nothing to resolve")
      await send(.closed(.saved), on: connection)
      return
    } catch {
      Self.logger.error("Cannot open a file to resolve: \(String(describing: error))")
      presentError(error)
      await send(.closed(.cancelled), on: connection)
      return
    }
    guard !isFinishing else {
      controller.cancel()
      await send(.rejected(.quitting), on: connection)
      return
    }
    await serveWindow(controller, kind: .merge, on: connection) { SessionIPC.SessionOutcome($0) }
  }

  /// Keeps a copy of `patch` and shows it in a window, and answers `opened` once it shows; where
  /// the helper waits for the window, answers once it closes as a comparison does.
  ///
  /// The helper has read the patch and found files in it; should the app find none, it opens
  /// nothing and answers that the session ended. A patch that the app cannot read, or whose
  /// window it cannot open, is refused, so that the helper says why whether it waits or not;
  /// the reason a window failed shows in the app as well.
  private func servePatch(_ patch: SessionRequest.Patch, on connection: SessionConnection) async {
    guard !isFinishing else {
      await send(.rejected(.quitting), on: connection)
      return
    }
    let copy: PatchCopy
    do {
      copy = try await patchCache.keep(patch.text, fileName: patch.fileName)
    } catch .unreadablePatch {
      await send(.rejected(.unreadablePatch), on: connection)
      return
    } catch {
      Self.logger.error("Cannot keep a patch: \(error, privacy: .public)")
      presentError(SessionLoadingError(error))
      await send(.rejected(.windowNotOpened), on: connection)
      return
    }
    guard !copy.isEmpty else {
      copy.remove()
      await send(.closed(.saved), on: connection)
      return
    }
    let controller: SessionWindowController
    do {
      controller = try await SessionWindowController.openPatch(
        copy, undoManager: UndoManager(), settings: settings)
    } catch {
      copy.remove()
      presentError(error)
      await send(.rejected(.windowNotOpened), on: connection)
      return
    }
    guard !isFinishing else {
      controller.cancel()
      await send(.rejected(.quitting), on: connection)
      return
    }
    guard patch.waitsForWindow else {
      show(controller, kind: .diff) { _ in }
      await send(.opened, on: connection)
      return
    }
    await serveWindow(controller, kind: .diff, on: connection) { _ in .saved }
  }

  /// Shows `controller`, which shows a session of `kind`, and keeps it until its window closes;
  /// then `onFinish` learns how the session ended.
  private func show(
    _ controller: SessionWindowController, kind: Session.Kind,
    onFinish: @escaping (SeamergeUI.SessionOutcome) -> Void
  ) {
    controller.onFinish = { [weak self, weak controller] outcome in
      onFinish(outcome)
      guard let self, let controller else { return }
      windowControllers.removeAll { $0 === controller }
      kinds[ObjectIdentifier(controller)] = nil
      delegate?.sessionCoordinatorDidChangeWindows(self)
      if windowControllers.isEmpty {
        for waiter in closedWaiters {
          waiter.resume()
        }
        closedWaiters = []
      }
    }
    windowControllers.append(controller)
    kinds[ObjectIdentifier(controller)] = kind
    controller.showWindow(nil)
    delegate?.sessionCoordinatorDidChangeWindows(self)
  }

  /// Answers the helper of `connection` with `event`, after making sure that the next helper can
  /// reach the app.
  private func send(_ event: SessionEvent, on connection: SessionConnection) async {
    listenAgainIfSocketIsGone()
    do {
      try await connection.send(event)
    } catch {
      Self.logger.notice("The helper went away before the answer: \(String(describing: error))")
    }
  }

  /// Reads the files of `request` and opens a window for their merge or comparison, drawn and
  /// started as `settings` say; a merge keeps its work in `workStore`.
  ///
  /// A merge knows who waits for it: Git where the command line says so, else the command line.
  /// Every side of a merge shows the name of the file it is merged into, since Git hands over
  /// temporary copies; so does every side of a comparison that Git started, unless the command
  /// line names it. Images open as images; a comparison whose files cannot be compared, such as
  /// of a PDF file, still gets a window that says why, so that a run of `git difftool` goes on
  /// past it. A merge or comparison that takes a moment shows the headers of its files until it
  /// is ready.
  ///
  /// - Throws: Why the files of a merge cannot be opened.
  private static func makeWindow(
    for request: WindowRequest, settings: UserSettings, workStore: MergeWorkStore
  ) async throws(SessionLoadingError) -> SessionWindowController {
    switch request {
    case .merge(let merge):
      let label = merge.output.lastPathComponent
      let file = { (url: URL) in SessionFile(url: url, label: label) }
      return try await makeMergeWindow(
        of: Session.Inputs(
          base: merge.base.map(file), a: file(merge.remote), b: file(merge.local)),
        into: merge.output,
        context: SessionContext(
          resultURL: merge.output,
          git: GitContext(merge.context, hasCommonAncestor: merge.base != nil),
          waitingCaller: merge.isRunByGit ? .git : .commandLine),
        resultFile: await .read(at: merge.output), settings: settings, workStore: workStore)
    case .diff(let diff):
      let file = { (url: URL, label: String?) in
        SessionFile(url: url, label: label ?? diff.displayPath ?? url.lastPathComponent)
      }
      let (old, new) = (file(diff.left, diff.leftLabel), file(diff.right, diff.rightLabel))
      let context = SessionContext(difftool: DifftoolContext(diff))
      do {
        return try await SessionWindowController.openDiff(
          old: old, new: new, mode: settings.comparisonMode, ignoring: settings.ignoreRules,
          context: context, undoManager: UndoManager(), settings: settings)
      } catch {
        Self.logger.notice("Showing why the files cannot be compared: \(String(describing: error))")
        return try await SessionWindowController(
          unavailable: UnavailableComparison(old: old, new: new, reason: error), context: context,
          undoManager: UndoManager(), settings: settings)
      }
    }
  }

  /// Reads the sides of the file with conflict markers that `resolve` names and opens a window for
  /// their merge, which the command line waits for.
  ///
  /// - Throws: Why the file gives no sides, or why they cannot be opened.
  private static func makeWindow(
    for resolve: SessionRequest.Resolve, settings: UserSettings, workStore: MergeWorkStore
  ) async throws(SessionLoadingError) -> SessionWindowController {
    let (sides, bytes) = try await sides(
      of: resolve.file, checkedAt: resolve.checkedFile ?? resolve.file)
    return try await makeMergeWindow(
      of: sides, into: resolve.file,
      context: SessionContext(
        resultURL: resolve.file,
        git: GitContext(resolve.context, hasCommonAncestor: sides.base != nil),
        waitingCaller: .commandLine, conflictFile: resolve.file),
      resultFile: FoundResultFile(bytes: bytes), settings: settings, workStore: workStore)
  }

  /// Opens a window for the merge of `files`, which `context` describes, into `output`, which was
  /// as `resultFile` before the files were read or as they were read from it.
  ///
  /// The merge of a file that is not text gets a window that takes one side as a whole: of images
  /// it shows them, else it asks which side.
  ///
  /// - Throws: Why the files cannot be opened.
  private static func makeMergeWindow(
    of files: Session.Inputs<SessionFile>, into output: URL, context: SessionContext,
    resultFile: FoundResultFile, settings: UserSettings, workStore: MergeWorkStore
  ) async throws(SessionLoadingError) -> SessionWindowController {
    do {
      return try await SessionWindowController.openMerge(
        base: files.base, a: files.a, b: files.b, mode: settings.comparisonMode, context: context,
        resultFile: resultFile, undoManager: UndoManager(), settings: settings,
        workStore: workStore)
    } catch .binaryFile {
      logger.notice("Opening the merge of a binary file, which takes a side as a whole")
      return try await SessionWindowController(
        binaryMerge: await BinaryMerge(
          base: files.base, a: files.a, b: files.b, output: output, found: resultFile),
        context: context, undoManager: UndoManager(), settings: settings)
    }
  }
}

/// A request that a window of its own serves: a merge, or a comparison of two files that belongs
/// to no collection.
private enum WindowRequest {
  /// A merge of files.
  case merge(SessionRequest.Merge)

  /// A comparison of two files.
  case diff(SessionRequest.Diff)

  /// Whether the request asks for a merge or a comparison.
  var kind: Session.Kind {
    switch self {
    case .merge: .merge
    case .diff: .diff
    }
  }
}

/// The files of one collection, where their copies go, and the working tree whose files need
/// none.
@MainActor
private final class OpenCollection {
  let files: FileCollection
  let folder: URL
  let workingTree: URL

  init(files: FileCollection, folder: URL, workingTree: URL) {
    self.files = files
    self.folder = folder
    self.workingTree = workingTree
  }
}

/// How a session ended for the helper: its window closed, or the helper went away first.
private enum SessionEnding: Sendable {
  case closed(SeamergeUI.SessionOutcome)
  case disconnected
}

extension SessionIPC.SessionOutcome {
  /// The outcome the helper reports for a window that closed with `outcome`.
  init(_ outcome: SeamergeUI.SessionOutcome) {
    self =
      switch outcome {
      case .saved: .saved
      case .cancelled: .cancelled
      }
  }
}
