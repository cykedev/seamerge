import AppKit
import FolderCompare
import GitSupport
import MergeModel
import SeamergeUI
import SessionIPC
import SessionService
import Testing

/// Requests whose paths lead elsewhere once the app opens them, or that come from a helper that
/// checked less: the app puts no file into its caches that the helper did not check.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RedirectedRequestTests {
  private static let secret = "only the app may read this\n"

  /// A link takes the place of a folder in the path of a side after the helper checked it and
  /// before the app copies it: the side is not copied.
  @Test func linkPutIntoThePathBeforeTheCopyLeavesNoCopy() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let hold = KeepingHold()
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      cache: sandbox.collectionCache, keepFile: hold.keepFile, patchCache: sandbox.patchCache,
      conflictCache: sandbox.conflictCache, settings: sandbox.settings,
      workStore: sandbox.workStore, presentError: sandbox.presentError)
    coordinator.delegate = recorder
    try coordinator.start()
    let request = try sandbox.collected("a.txt", number: 1)
    guard case .diff(let diff) = request else { return }
    hold.holdNext()
    defer { hold.release() }
    let reply = perform(request, at: sandbox.socketURL)
    await hold.untilHeld()

    try Self.redirect(diff.left.deletingLastPathComponent(), in: sandbox, name: "a.txt")
    hold.release()

    #expect(try await reply.value == .accepted)
    let controller = await recorder.nextOpened()
    #expect(controller.collection?.files.map(\.old.url) == [diff.left])
    #expect(try sandbox.keptCollectionCopies.isEmpty)
    await coordinator.finish()
  }

  /// The same for a file with conflict markers, whose sides the app copies.
  @Test func linkInThePathOfAFileToResolveLeavesNoCopy() async throws {
    let sandbox = try ServiceSandbox()
    let coordinator = try sandbox.startCoordinator(recorder: WindowRecorder())
    let checked = sandbox.folder.appending(path: "checked", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: checked, withIntermediateDirectories: true)
    try Self.redirect(
      checked, in: sandbox, name: "a.txt", text: "<<<<<<< a\nmine\n=======\ntheirs\n>>>>>>> b\n")

    let reply = perform(
      .resolve(SessionRequest.Resolve(file: checked.appending(path: "a.txt"))),
      at: sandbox.socketURL)
    // A window that opens after all would keep the helper waiting for good.
    while sandbox.presentedErrors.isEmpty, coordinator.windowControllers.isEmpty {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(coordinator.windowControllers.isEmpty)
    #expect(try sandbox.keptConflictCopies.isEmpty)
    for controller in coordinator.windowControllers {
      controller.close()
    }
    #expect(try await reply.value == .closed(.cancelled))
    await coordinator.finish()
  }

  /// A file that the user chooses in the app opens wherever its path leads.
  @Test func fileChosenInTheAppOpensBehindALink() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let folder = sandbox.folder.appending(path: "chosen", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Self.redirect(
      folder, in: sandbox, name: "a.txt", text: "<<<<<<< a\nmine\n=======\ntheirs\n>>>>>>> b\n")

    try await coordinator.open(
      FileComparison(resolvingConflictsIn: folder.appending(path: "a.txt")))

    #expect(try sandbox.keptConflictCopies.count == 1)
    await recorder.nextOpened().close()
    await coordinator.finish()
  }

  /// Git is asked which files moved where the helper names those it opened; for one
  /// that does not, as up to 1.1.0, no file is copied for Git, and only files of the same bytes
  /// pair.
  @Test(arguments: [true, false])
  func filesOfTheFoldersGoToGitOnlyWhereTheHelperCheckedThem(isChecked: Bool) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let folder = { (name: String) in
      sandbox.folder.appending(path: name, directoryHint: .isDirectory)
    }
    let lines = (1...20).map { "line \($0)\n" }
    for (name, text) in [
      ("left/old.txt", lines.joined()), ("tree/new.txt", lines.joined() + "one more\n"),
      ("left/same-old.txt", "same bytes\n"), ("tree/same-new.txt", "same bytes\n"),
    ] {
      let url = sandbox.folder.appending(path: name)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url)
    }
    try FileManager.default.createDirectory(at: folder("right"), withIntermediateDirectories: true)
    for name in ["new.txt", "same-new.txt"] {
      try FileManager.default.createSymbolicLink(
        at: folder("right").appending(path: name),
        withDestinationURL: folder("tree").appending(path: name))
    }
    let request = SessionRequest.folders(
      .init(
        left: folder("left"), right: folder("right"), repository: folder("tree"), isFromGit: true,
        checkedFiles: isChecked
          ? ["left/old.txt", "left/same-old.txt", "tree/new.txt", "tree/same-new.txt"].map {
            sandbox.folder.appending(path: $0)
          } : nil))
    let reply = perform(request, at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    let collection = try #require(controller.collection)
    while collection.isReceiving {
      try await Task.sleep(for: .milliseconds(10))
    }

    let previousPaths = Dictionary(
      uniqueKeysWithValues: collection.files.compactMap { file in
        file.previousPath.map { (file.path, $0) }
      })
    #expect(
      previousPaths
        == (isChecked
          ? ["new.txt": "old.txt", "same-new.txt": "same-old.txt"]
          : ["same-new.txt": "same-old.txt"]))
    controller.close()
    #expect(try await reply.value == .closed(.saved))
    await coordinator.finish()
  }

  /// A link that comes once the window is open leaves no copy of its file for Git.
  ///
  /// A repository may name any folder as its working tree, so the link may lead to any file; the
  /// window shows it, as the user may see it.
  @Test func linkAddedLaterIntoAForeignWorkingTreeIsNotCopiedForGit() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let folder = { (name: String) in
      sandbox.folder.appending(path: name, directoryHint: .isDirectory)
    }
    for name in ["left", "right", "repository", "foreign"] {
      try FileManager.default.createDirectory(at: folder(name), withIntermediateDirectories: true)
    }
    try sandbox.file("foreign/secret.txt", Self.secret + "one more line\n")
    try sandbox.file("left/lost.txt", Self.secret)
    let git = Git(
      environment: [
        "PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
      ], timeout: .seconds(30))
    _ = try git.run(["init", "--quiet"], in: folder("repository"))
    _ = try git.run(["config", "core.worktree", folder("foreign").path], in: folder("repository"))
    let tree = try #require(git.topLevel(of: folder("repository")))
    try #require(tree.lastPathComponent == "foreign")
    let reply = perform(
      .folders(
        .init(
          left: folder("left"), right: folder("right"), repository: tree, isFromGit: true,
          checkedFiles: [folder("left").appending(path: "lost.txt")])),
      at: sandbox.socketURL)
    let controller = await recorder.nextOpened()
    let collection = try #require(controller.collection)
    while collection.isReceiving {
      try await Task.sleep(for: .milliseconds(10))
    }

    try FileManager.default.createSymbolicLink(
      at: folder("right").appending(path: "found.txt"),
      withDestinationURL: folder("foreign").appending(path: "secret.txt"))
    while !collection.files.contains(where: { $0.path == "found.txt" }) {
      try await Task.sleep(for: .milliseconds(10))
    }

    let found = try #require(collection.files.first { $0.path == "found.txt" })
    #expect(found.difftool.rightRole == .workingCopy)
    #expect(found.previousPath == nil, "Git saw a copy of the file")
    controller.close()
    #expect(try await reply.value == .closed(.saved))
    await coordinator.finish()
  }

  /// A link names the window, and stays a link: the result goes into the file it leads to, which
  /// the helper read.
  @Test func fileNamedByALinkKeepsItsNameAndTheLink() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let file = try sandbox.file(
      "temporary.4711", "<<<<<<< a\nmine\n=======\ntheirs\n>>>>>>> b\n")
    let link = sandbox.folder.appending(path: "Login.swift")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    let reply = perform(
      .resolve(SessionRequest.Resolve(file: link, checkedFile: file)), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    let item = NSMenuItem(
      title: "", action: SessionCommand.resolveAllWithA.action, keyEquivalent: "")
    while !controller.validateUserInterfaceItem(item) {
      await Task.yield()
    }
    #expect(controller.window?.title == "Login.swift")
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)

    #expect(try await reply.value == .closed(.saved))
    #expect(try String(contentsOf: file, encoding: .utf8) == "theirs\n")
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == file.path)
    await coordinator.finish()
  }

  /// Replaces the folder `checked` by a link to a folder that holds `text` under `name`.
  private static func redirect(
    _ checked: URL, in sandbox: ServiceSandbox, name: String, text: String = secret
  ) throws {
    let elsewhere = sandbox.folder.appending(path: "elsewhere", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: elsewhere.appending(path: name))
    try FileManager.default.removeItem(at: checked)
    try FileManager.default.createSymbolicLink(
      atPath: checked.path, withDestinationPath: elsewhere.path)
  }
}
