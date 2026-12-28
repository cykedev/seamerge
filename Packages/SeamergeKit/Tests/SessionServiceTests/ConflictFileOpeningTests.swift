import AppKit
import GitSupport
import MergeModel
import SeamergeUI
import SessionService
import SessionStorage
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
    let sandbox = try ServiceSandbox()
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
    #expect(controller.context.conflictFile == file)
    #expect(coordinator.kind(of: window) == .merge)
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)
    while !coordinator.windowControllers.isEmpty {
      await Task.yield()
    }

    #expect(try String(contentsOf: file, encoding: .utf8) == "one\ntheirs\ntwo\n")
  }

  /// The app may read files that the program which opens one with it may not, so while the window
  /// shows, no text of the file lies in another file of the app or in the temporary folder.
  ///
  /// Closing the window without a decision leaves none behind either. A copy in the caches folder
  /// of the user itself, rather than in that of the sandbox, would go unseen.
  @Test func openingAFileLeavesItsTextInNoOtherFile() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let (mine, theirs) = ("mine \(UUID().uuidString)", "theirs \(UUID().uuidString)")
    let file = try sandbox.file(
      "story.txt", "one\n<<<<<<< main\n\(mine)\n=======\n\(theirs)\n>>>>>>> feature\n")

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))
    let controller = await recorder.nextOpened()
    await Self.waitUntilFilled(controller)

    for text in [mine, theirs] {
      #expect(try sandbox.files(containing: text) == ["story.txt"])
      #expect(try sandbox.temporaryFiles(containing: text) == [])
    }
    controller.close()
    await coordinator.finish()
    for text in [mine, theirs] {
      #expect(try sandbox.files(containing: text) == ["story.txt"])
      #expect(try sandbox.temporaryFiles(containing: text) == [])
    }
  }

  /// A merge begun in version 1.2.0 goes on after the update, also once the copies of its sides
  /// are gone.
  ///
  /// The kept work names the merge by the bytes of its sides alone. It is as that version wrote
  /// it, with the first conflict decided for B.
  @Test func mergeBegunInAnEarlierVersionGoesOnWithoutItsCopies() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let file = try sandbox.file("story.txt", ResolveFileTests.conflicted)
    let work = """
      {"blocks":"76186216302c2b8c636e47077cd295f37dd08808146e65944ec97f4a4cfc9d47",\
      "byteOrderMark":false,"currentBlock":{"bytes":[[0,0],[15,26],[13,22]],"index":3},\
      "encoding":"utf8","formatVersion":1,\
      "key":"8fe65e58c5ed3781859a811d7b80c9fd87a8319120a692eaecdfa6b6c6938842",\
      "lineEnding":"lf","mode":"ignoreWhitespaceAmount","savedAt":820139920.200275,\
      "segments":[{"length":4},\
      {"bytes":[[0,0],[4,11],[4,9]],"length":5,"sources":["b"],"state":"chosen"},\
      {"length":4},{},{"length":6}],"text":"one\\nmine\\ntwo\\nthree\\n"}
      """
    let merges = sandbox.folder.appending(path: "Merges", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: merges, withIntermediateDirectories: true)
    try Data(work.utf8).write(
      to: merges.appending(
        path: "8fe65e58c5ed3781859a811d7b80c9fd87a8319120a692eaecdfa6b6c6938842.json"))
    let cache = ConflictCache(
      folder: sandbox.folder.appending(path: "Conflicts", directoryHint: .isDirectory))
    let copy = sandbox.folder.appending(path: "Conflicts/1/a", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
    try Data("one\ntheirs\ntwo\ntheirs too\nthree\n".utf8)
      .write(to: copy.appending(path: "story.txt"))
    await cache.removeLeftovers(madeBefore: .now.addingTimeInterval(1))
    try #require(try sandbox.files(containing: "theirs") == ["story.txt"])

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))
    let controller = await recorder.nextOpened()
    await Self.waitUntilFilled(controller)

    #expect(try #require(controller.window).subtitle.contains("Earlier work restored"))
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)
    while !coordinator.windowControllers.isEmpty {
      await Task.yield()
    }
    #expect(
      try String(contentsOf: file, encoding: .utf8) == "one\nmine\ntwo\ntheirs too\nthree\n")
    #expect(try sandbox.keptWorkFiles.isEmpty)
  }

  /// A side counts as binary where the file does not, if leaving out the other side brings a NUL
  /// byte to its front; the app says so of the file.
  @Test func fileWithABinarySideOpensNothingAndSaysWhy() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = Self.coordinator(in: sandbox, recorder: recorder)
    let file = try sandbox.file("story.txt", ResolveFileTests.withBinarySides)

    await #expect(throws: SessionLoadingError.binaryFile(file)) {
      try await coordinator.open(FileComparison(resolvingConflictsIn: file))
    }
    #expect(coordinator.windowControllers.isEmpty)
  }

  /// Outside a repository, the sides are named by the labels of the markers, as the helper names
  /// them.
  @Test func sidesOutsideARepositoryAreNamedByTheMarkers() async throws {
    let sandbox = try ServiceSandbox()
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
    let sandbox = try ServiceSandbox()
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
    let sandbox = try ServiceSandbox()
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
    let sandbox = try ServiceSandbox()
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
    let sandbox = try ServiceSandbox()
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
    let sandbox = try ServiceSandbox()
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
  }

  /// A coordinator in `sandbox` that tells `recorder` about its windows and asks the `git` that
  /// `findGit` finds, by default one that reads no configuration of the user, for at most
  /// `contextTimeLimit`, by default long enough for any repository of a test.
  private static func coordinator(
    in sandbox: ServiceSandbox, recorder: WindowRecorder,
    findGit: @escaping @Sendable () -> Git? = { Git.installed(environment: isolated) },
    contextTimeLimit: Duration = .seconds(30)
  ) -> SessionCoordinator {
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache,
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
