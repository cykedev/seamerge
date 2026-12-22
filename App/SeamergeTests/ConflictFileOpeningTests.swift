import AppKit
import GitSupport
import SeamergeUI
import SessionService
import Testing

/// A file with conflict markers that the app opens itself, with no helper waiting: the merge of
/// its sides, which saves into the file, and the names of the sides from the markers and the
/// repository.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ConflictFileOpeningTests {
  static let conflicted = """
    one
    <<<<<<< main
    mine
    =======
    theirs
    >>>>>>> feature
    two

    """

  @Test func fileWithConflictMarkersOpensAsAMergeThatSavesIntoTheFile() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let file = try sandbox.file("story.txt", Self.conflicted)

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))

    let controller = await recorder.nextOpened()
    await Self.waitUntilFilled(controller)
    let window = try #require(controller.window)
    #expect(window.title == "story.txt")
    #expect(window.representedURL == file)
    #expect(controller.context.waitingCaller == nil)
    #expect(coordinator.kind(of: window) == .merge)
    #expect(try sandbox.keptConflictCopies.count == 1)
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)
    while !coordinator.windowControllers.isEmpty {
      await Task.yield()
    }

    #expect(try String(contentsOf: file, encoding: .utf8) == "one\ntheirs\ntwo\n")
    #expect(try sandbox.keptConflictCopies.isEmpty)
  }

  /// Outside a repository, the sides are named by the labels of the markers, as the helper names
  /// them.
  @Test func sidesOutsideARepositoryAreNamedByTheMarkers() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let file = try sandbox.file("story.txt", Self.conflicted)

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))

    let controller = await recorder.nextOpened()
    let git = try #require(controller.context.git)
    #expect(git.operation == nil)
    #expect(git.local.name == .reference("main"))
    #expect(git.remote.name == .reference("feature"))
    #expect(!git.hasCommonAncestor)
    controller.close()
  }

  /// Without `git`, which would ask to install the developer tools, the app asks nothing about
  /// the repository, and the labels of the markers still name the sides.
  @Test func contextOfTheRepositoryIsSkippedWithoutGit() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder) { nil }
    let file = try sandbox.file("story.txt", Self.conflicted)

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))

    let controller = await recorder.nextOpened()
    #expect(
      controller.context.git
        == GitContext(
          remote: MergeSide(name: .reference("feature")),
          local: MergeSide(name: .reference("main")), hasCommonAncestor: false))
    controller.close()
  }

  /// A `git` that does not answer keeps the window waiting no longer than the time limit of the
  /// context, after which the labels of the markers name the sides.
  @Test func gitThatDoesNotAnswerLeavesTheLabelsOfTheMarkers() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let bin = sandbox.folder.appending(path: "bin", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let script = bin.appending(path: "git")
    try Data("#!/bin/sh\nsleep 5\n".utf8).write(to: script)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    let coordinator = Self.coordinator(
      in: sandbox, recorder: recorder, findGit: { Git(environment: ["PATH": bin.path]) },
      contextTimeLimit: .zero)
    let file = try sandbox.file("story.txt", Self.conflicted)

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))

    let controller = await recorder.nextOpened()
    #expect(controller.context.git?.remote.name == .reference("feature"))
    #expect(controller.context.git?.operation == nil)
    controller.close()
  }

  /// While the app quits, a file opens nothing and does not count as opened.
  @Test func fileOpensNothingWhileTheAppQuits() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let file = try sandbox.file("story.txt", Self.conflicted)
    await coordinator.finish()

    await #expect(throws: SessionLoadingError.comparisonFailed) {
      try await coordinator.open(FileComparison(resolvingConflictsIn: file))
    }
    #expect(coordinator.windowControllers.isEmpty)
  }

  /// In a rebase, the window knows the operation and how far it has come, as through the helper.
  @Test func fileOfARebaseKnowsTheRebase() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let repository = sandbox.folder.appending(path: "rebase", directoryHint: .isDirectory)
    try #require(try Self.run(Self.makeTestRepo, [repository.path, "rebase"]) == 0)

    try await coordinator.open(
      FileComparison(resolvingConflictsIn: repository.appending(path: "notes.txt")))

    let controller = await recorder.nextOpened()
    let git = try #require(controller.context.git)
    #expect(git.operation == .rebase)
    #expect(git.remote.role == .yourCommit)
    #expect(git.local.role == .rebaseTarget)
    #expect(git.rebaseProgress != nil)
    controller.close()
  }

  @Test func fileThatGivesNoSidesOpensNothingAndSaysWhy() async throws {
    let sandbox = try AppSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let plain = try sandbox.file("plain.txt", "Title\n=======\n")
    let broken = try sandbox.file("broken.txt", "one\n<<<<<<< main\nmine\n")

    await #expect(throws: SessionLoadingError.noConflictMarkers(plain)) {
      try await coordinator.open(FileComparison(resolvingConflictsIn: plain))
    }
    await #expect(throws: SessionLoadingError.self) {
      try await coordinator.open(FileComparison(resolvingConflictsIn: broken))
    }
    #expect(coordinator.windowControllers.isEmpty)
    #expect(try sandbox.keptConflictCopies.isEmpty)
  }

  /// File > Resolve Conflicts in File… stands below Merge Files…, has a name for VoiceOver, and
  /// works while the welcome window can show its panel: also over a sheet of files, which gives
  /// way, but not over another sheet.
  @Test func menuCommandWorksWhileTheWelcomeWindowCanShowItsPanel() throws {
    let sandbox = try AppSandbox()
    let delegate = Self.delegate(in: sandbox)
    let fileMenu = try #require(delegate.mainMenu.menu.items[1].submenu)
    let titles = fileMenu.items.map(\.title)
    let index = try #require(titles.firstIndex(of: "Resolve Conflicts in File…"))
    #expect(titles[index - 1] == "Merge Files…")
    let item = fileMenu.items[index]
    #expect(item.action == #selector(AppDelegate.showResolveConflicts(_:)))
    #expect(delegate.validateMenuItem(item))

    delegate.showMergeFiles(nil)
    #expect(delegate.validateMenuItem(item))
    delegate.welcomeWindowController?.close()

    let other = Self.delegate(in: try AppSandbox())
    other.showCommandLineTool(nil)
    #expect(!other.validateMenuItem(item))
    other.welcomeWindowController?.close()
  }

  /// The delegate of an app started by the helper in `sandbox`.
  private static func delegate(in sandbox: AppSandbox) -> AppDelegate {
    AppDelegate(
      arguments: ["Seamerge", HelperLaunch.argument], defaults: sandbox.defaults,
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      collectionCache: sandbox.collectionCache, workStore: sandbox.workStore,
      pasteboard: sandbox.pasteboard, pastedTextCache: sandbox.pastedTextCache,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      presenter: sandbox.presenter, integrationStore: sandbox.integrationStore,
      commandLineTool: sandbox.commandLineTool,
      makeSoftwareUpdater: { _ in SoftwareUpdaterDouble() }, bundle: sandbox.bundle,
      updateServices: {})
  }

  /// A coordinator in `sandbox` that tells `recorder` about its windows and asks the `git` that
  /// `findGit` finds, by default one that reads no configuration of the user, for at most
  /// `contextTimeLimit`, by default long enough for any repository of a test.
  private static func coordinator(
    in sandbox: AppSandbox, recorder: WindowRecorder,
    findGit: @escaping @Sendable () -> Git? = { Git.installed(environment: isolated) },
    contextTimeLimit: Duration = .seconds(30)
  ) -> SessionCoordinator {
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      settings: sandbox.settings, workStore: sandbox.workStore, findGit: findGit,
      contextTimeLimit: contextTimeLimit, presentError: sandbox.presentError)
    coordinator.delegate = recorder
    return coordinator
  }

  /// The environment of the tests without the configuration of Git of the user and the system.
  nonisolated private static let isolated: [String: String] = {
    var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
    environment["GIT_CONFIG_NOSYSTEM"] = "1"
    environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
    return environment
  }()

  /// Waits until the merge window of `controller` takes the commands of its conflicts.
  private static func waitUntilFilled(_ controller: SessionWindowController) async {
    let item = NSMenuItem(
      title: "", action: SessionCommand.resolveAllWithA.action, keyEquivalent: "")
    while !controller.validateUserInterfaceItem(item) {
      await Task.yield()
    }
  }

  private static let makeTestRepo: URL = {
    var directory = URL(filePath: #filePath).deletingLastPathComponent()
    while !FileManager.default.fileExists(
      atPath: directory.appending(path: "Scripts/make-test-repo.sh").path)
    {
      precondition(directory.path != "/", "Scripts/make-test-repo.sh not found above the tests")
      directory.deleteLastPathComponent()
    }
    return directory.appending(path: "Scripts/make-test-repo.sh")
  }()

  /// Runs `executable` with `arguments` to its end, with the configuration of Git of the user and
  /// of the system out of reach, and returns its exit status.
  private static func run(_ executable: URL, _ arguments: [String]) throws -> Int32 {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = isolated
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
  }
}
