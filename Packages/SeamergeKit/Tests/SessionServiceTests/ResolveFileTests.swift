import AppKit
import SeamergeUI
import SessionIPC
import SessionService
import Testing

/// A file with conflict markers that the helper hands to the app through a real socket: the
/// merge of its sides, where the result goes, and when the helper hears back.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ResolveFileTests {
  static let conflicted = """
    one
    <<<<<<< main
    mine
    =======
    theirs
    >>>>>>> feature
    two
    <<<<<<< main
    mine too
    =======
    theirs too
    >>>>>>> feature
    three

    """

  /// A file that is text, since the first NUL byte lies after its first 8 KiB, while both of its
  /// sides are binary, since it lies in theirs.
  static let withBinarySides =
    "\(String(repeating: "one\n", count: 1000))<<<<<<< main\n"
    + "\(String(repeating: "mine\n", count: 600))=======\n"
    + "\(String(repeating: "yours\n", count: 500))>>>>>>> feature\n\0\n"

  @Test func resolvedFileIsSavedInPlaceAndTheHelperHearsItWasSaved() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let file = try sandbox.file("story.txt", Self.conflicted)
    let reply = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    await Self.waitUntilFilled(controller)
    let window = try #require(controller.window)
    #expect(window.title == "story.txt")
    #expect(window.representedURL == file)
    #expect(controller.context.waitingCaller == .commandLine)
    #expect(controller.context.conflictFile == file)
    #expect(try sandbox.files(containing: "theirs") == ["story.txt"])
    #expect(try sandbox.files(containing: "mine") == ["story.txt"])
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)

    #expect(try await reply.value == .closed(.saved))
    #expect(
      try String(contentsOf: file, encoding: .utf8) == "one\ntheirs\ntwo\ntheirs too\nthree\n")
    await coordinator.finish()
  }

  @Test func leavingTheFileUnresolvedKeepsItsMarkersAndItsWork() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let file = try sandbox.file("story.txt", Self.conflicted)
    let first = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)
    let left = await recorder.nextOpened()
    await Self.waitUntilFilled(left)
    NSApplication.shared.sendAction(SessionCommand.useB.action, to: left, from: nil)
    NSApplication.shared.sendAction(SessionCommand.leaveUnresolved.action, to: left, from: nil)

    #expect(try await first.value == .closed(.cancelled))
    #expect(try String(contentsOf: file, encoding: .utf8) == Self.conflicted)

    let second = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)
    let restored = await recorder.nextOpened()
    await Self.waitUntilFilled(restored)
    #expect(try #require(restored.window).subtitle.contains("Earlier work restored"))
    restored.close()
    #expect(try await second.value == .closed(.cancelled))
    await coordinator.finish()
  }

  @Test func fileWithoutConflictMarkersOpensNothingAndCountsAsSaved() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let file = try sandbox.file("plain.txt", "Title\n=======\n")

    let reply = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)

    #expect(try await reply.value == .closed(.saved))
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  @Test func fileWithBrokenMarkersShowsWhyAndCountsAsNotSaved() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let file = try sandbox.file("broken.txt", "one\n<<<<<<< main\nmine\n")

    let reply = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)

    #expect(try await reply.value == .closed(.cancelled))
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  /// Sides that are binary give a window that takes one of them as a whole, which none of its
  /// files on disk hold.
  @Test func fileWithBinarySidesOpensAndLeavesThemInNoOtherFile() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let file = try sandbox.file("story.txt", Self.withBinarySides)
    let reply = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    #expect(controller.window?.title == "story.txt")
    #expect(try sandbox.files(containing: "yours") == ["story.txt"])
    controller.close()

    #expect(try await reply.value == .closed(.cancelled))
    #expect(try String(contentsOf: file, encoding: .utf8) == Self.withBinarySides)
    await coordinator.finish()
  }

  /// Bedienfall from the terminal: a rebase stops with a conflict, the file is resolved in its
  /// window, and Git goes on with the rebase once the file is added.
  @Test func rebaseGoesOnAfterTheFileIsResolvedAndAdded() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let repository = sandbox.folder.appending(path: "rebase", directoryHint: .isDirectory)
    try #require(try Self.run(Self.makeTestRepo, [repository.path, "rebase"]) == 0)
    let file = repository.appending(path: "notes.txt")
    let reply = perform(
      .resolve(
        SessionRequest.Resolve(
          file: file,
          context: .init(
            operation: .rebase, remote: .init(role: .yourCommit),
            local: .init(role: .rebaseTarget)))),
      at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    await Self.waitUntilFilled(controller)
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)

    #expect(try await reply.value == .closed(.saved))
    #expect(try String(contentsOf: file, encoding: .utf8).contains("line 5 from feature\n"))
    #expect(try Self.run(Self.git, ["add", "notes.txt"], in: repository) == 0)
    #expect(try Self.run(Self.git, ["rebase", "--continue"], in: repository) == 0)
    let rebaseState = repository.appending(path: ".git/rebase-merge")
    #expect(!FileManager.default.fileExists(atPath: rebaseState.path(percentEncoded: false)))
    await coordinator.finish()
  }

  /// Waits until the merge window of `controller` takes the commands of its conflicts, as it
  /// does once the comparison of its sides is ready and shown; a merge without a base has no base
  /// to show, which the wait of the other tests looks for.
  private static func waitUntilFilled(_ controller: SessionWindowController) async {
    let item = NSMenuItem(
      title: "", action: SessionCommand.resolveAllWithA.action, keyEquivalent: "")
    while !controller.validateUserInterfaceItem(item) {
      await Task.yield()
    }
  }

  private static let git = URL(filePath: "/usr/bin/git")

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

  /// Runs `executable` with `arguments` in `directory` to its end, with the configuration of Git
  /// of the user and of the system out of reach and no editor, and returns its exit status.
  private static func run(
    _ executable: URL, _ arguments: [String], in directory: URL? = nil
  ) throws -> Int32 {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = directory
    var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
    environment["GIT_CONFIG_NOSYSTEM"] = "1"
    environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
    environment["GIT_EDITOR"] = "true"
    process.environment = environment
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
  }
}
