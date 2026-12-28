import AppKit
import SeamergeUI
import SessionIPC
import SessionService
import Testing

/// The file that a merge saves into, changed by another app after the merge has read its files
/// and before its window shows them: the window asks about the change instead of taking it as
/// known, and saving would write over it only with that answer.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ChangedWhileOpeningTests {
  /// How a merge comes to the app.
  enum Way: CaseIterable {
    /// A file with conflict markers opened in the app.
    case app

    /// A file with conflict markers, by `seamerge resolve`.
    case resolve

    /// Three files and the file of their result, by `seamerge merge` or `git mergetool`.
    case merge
  }

  nonisolated private static let changed = "written by another app\n"

  @Test(arguments: Way.allCases)
  func changeWhileTheWindowOpensIsAskedAbout(way: Way) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let hold = try await OpeningHold(in: sandbox)
    defer { hold.release() }
    sandbox.workStore = hold.store
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let opening = try Self.opening(way, in: sandbox)
    let answer = Task { () -> SessionReply? in
      guard let request = opening.request else {
        try await coordinator.open(FileComparison(resolvingConflictsIn: opening.file))
        return nil
      }
      return try await perform(request, at: sandbox.socketURL).value
    }

    // The window shows once its files are read, and has no lines while it is held.
    let controller = await recorder.nextOpened()
    try #require(!Self.isFilled(controller))
    try Data(Self.changed.utf8).write(to: opening.file)
    hold.release()

    try await Self.keepVersionOfTheWindow(controller)
    #expect(try String(contentsOf: opening.file, encoding: .utf8) == Self.changed)

    controller.close()
    await coordinator.finish()
    _ = try await answer.value
  }

  /// The window of a file with conflict markers waits for what Git says about its repository
  /// after the sides are read; a change meanwhile is asked about as well.
  @Test func changeWhileGitIsAskedIsAskedAbout() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let file = try sandbox.file("story.txt", ResolveFileTests.conflicted)
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache, settings: sandbox.settings, workStore: sandbox.workStore,
      findGit: {
        #expect(throws: Never.self) { try Data(Self.changed.utf8).write(to: file) }
        return nil
      }, contextTimeLimit: .seconds(30), presentError: sandbox.presentError)
    coordinator.delegate = recorder

    try await coordinator.open(FileComparison(resolvingConflictsIn: file))

    let controller = await recorder.nextOpened()
    try await Self.keepVersionOfTheWindow(controller)
    #expect(try String(contentsOf: file, encoding: .utf8) == Self.changed)
    controller.close()
    await coordinator.finish()
  }

  /// What the window knows of the file that a merge saves into is read before the sides, so that
  /// no change since then goes unseen; for text as for a file that is none.
  ///
  /// The first reading of a file since it was written dates its last access.
  @Test(arguments: [false, true])
  func fileOfTheResultIsReadBeforeTheSides(isBinary: Bool) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let zero = isBinary ? "\0" : ""
    let output = try sandbox.file("story.txt", "<<<<<<< HEAD\n")
    let base = try sandbox.file("base.txt", "one\n" + zero)
    let local = try sandbox.file("local.txt", "mine\n" + zero)
    let remote = try sandbox.file("remote.txt", "theirs\n" + zero)
    let unread = Date(timeIntervalSince1970: 1_000_000)
    for file in [output, base, local, remote] {
      try Self.setLastAccess(unread, of: file)
    }
    let reply = perform(
      .merge(
        SessionRequest.Merge(
          base: base, local: local, remote: remote, output: output, context: .init())),
      at: sandbox.socketURL)
    // Opening the window moves the date on, so the first one is noted as soon as it is there.
    while try Self.lastAccess(of: output) == unread {
      await Task.yield()
    }
    let read = try Self.lastAccess(of: output)
    let controller = await recorder.nextOpened()

    let sides = try [base, local, remote].map(Self.lastAccess).filter { $0 != unread }
    #expect(!sides.isEmpty && sides.allSatisfy { read < $0 })

    controller.close()
    _ = try await reply.value
    await coordinator.finish()
  }

  /// A file whose sides are no text: a change between reading it and opening the window is asked
  /// about once the user takes a side, whether the sides lie in files of their own or in the very
  /// file.
  @Test(arguments: [Way.merge, .resolve])
  func changeBehindABinaryMergeIsAskedAboutBeforeASideIsWritten(way: Way) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let output = try sandbox.file(
      "story.txt", way == .resolve ? ResolveFileTests.withBinarySides : "own\0")
    let request =
      way == .resolve
      ? SessionRequest.resolve(SessionRequest.Resolve(file: output))
      : .merge(
        SessionRequest.Merge(
          base: nil, local: try sandbox.file("local", "own\0"),
          remote: try sandbox.file("remote", "other\0"), output: output, context: .init()))
    let unread = Date(timeIntervalSince1970: 1_000_000)
    try Self.setLastAccess(unread, of: output)
    let reply = perform(request, at: sandbox.socketURL)
    while try Self.lastAccess(of: output) == unread {
      await Task.yield()
    }
    // A new file in its place, so that a reader of the old one is not disturbed.
    try Data(Self.changed.utf8).write(to: output, options: .atomic)

    let controller = await recorder.nextOpened()
    try await Self.answer(
      controller, showing: "“story.txt” is a binary file.", with: .alertFirstButtonReturn)
    try await Self.answer(
      controller, showing: "“story.txt” was changed by another app.",
      with: .alertSecondButtonReturn)
    try await Self.answer(
      controller, showing: "“story.txt” is a binary file.", with: .alertThirdButtonReturn)

    #expect(try await reply.value == .closed(.cancelled))
    #expect(try String(contentsOf: output, encoding: .utf8) == Self.changed)
    await coordinator.finish()
  }

  /// A file with conflict markers whose text changes right after its sides were read, before
  /// anything else happens.
  @Test func changeRightAfterTheSidesWereReadIsAskedAbout() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    // Setting the sides apart takes long enough for the change to come before it ends.
    let file = try sandbox.file(
      "story.txt", String(repeating: "line\n", count: 20_000) + ResolveFileTests.conflicted)
    let unread = Date(timeIntervalSince1970: 1_000_000)
    try Self.setLastAccess(unread, of: file)
    let reply = perform(.resolve(SessionRequest.Resolve(file: file)), at: sandbox.socketURL)
    while try Self.lastAccess(of: file) == unread {
      await Task.yield()
    }
    try Data(Self.changed.utf8).write(to: file, options: .atomic)

    let controller = await recorder.nextOpened()
    try await Self.keepVersionOfTheWindow(controller)

    #expect(try String(contentsOf: file, encoding: .utf8) == Self.changed)
    controller.close()
    _ = try await reply.value
    await coordinator.finish()
  }

  /// Dates the last access of `file` as `date`, before its last change.
  private static func setLastAccess(_ date: Date, of file: URL) throws {
    var file = file
    var values = URLResourceValues()
    values.contentAccessDate = date
    try file.setResourceValues(values)
  }

  private static func lastAccess(of file: URL) throws -> Date {
    var file = file
    file.removeAllCachedResourceValues()
    return try #require(
      file.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate)
  }

  /// A file that no one changed is not asked about.
  @Test(arguments: Way.allCases)
  func fileThatStaysAsItWasIsNotAskedAbout(way: Way) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let opening = try Self.opening(way, in: sandbox)
    let answer = Task { () -> SessionReply? in
      guard let request = opening.request else {
        try await coordinator.open(FileComparison(resolvingConflictsIn: opening.file))
        return nil
      }
      return try await perform(request, at: sandbox.socketURL).value
    }

    let controller = await recorder.nextOpened()
    while !Self.isFilled(controller) {
      await Task.yield()
    }
    NSApplication.shared.sendAction(
      SessionCommand.resolveAllWithA.action, to: controller, from: nil)
    NSApplication.shared.sendAction(SessionCommand.saveAndClose.action, to: controller, from: nil)
    while !coordinator.windowControllers.isEmpty {
      #expect(controller.window?.attachedSheet == nil)
      await Task.yield()
    }

    #expect(try String(contentsOf: opening.file, encoding: .utf8).contains("theirs\n"))
    await coordinator.finish()
    _ = try await answer.value
  }

  /// A merge that opens in `way`: the file it saves into, and the request of the helper, if one
  /// asks for it.
  private static func opening(
    _ way: Way, in sandbox: ServiceSandbox
  ) throws -> (file: URL, request: SessionRequest?) {
    if way == .merge {
      let request = try sandbox.mergeRequest()
      return (sandbox.folder.appending(path: "story.txt"), request)
    }
    let file = try sandbox.file("story.txt", ResolveFileTests.conflicted)
    return (file, way == .resolve ? .resolve(SessionRequest.Resolve(file: file)) : nil)
  }

  /// Whether the merge window of `controller` shows its lines and takes the commands of its
  /// conflicts.
  private static func isFilled(_ controller: SessionWindowController) -> Bool {
    controller.validateUserInterfaceItem(
      NSMenuItem(title: "", action: SessionCommand.resolveAllWithA.action, keyEquivalent: ""))
  }

  /// Waits until the window of `controller` asks about the file that another app changed, and
  /// answers to keep the version of the window.
  private static func keepVersionOfTheWindow(
    _ controller: SessionWindowController
  ) async throws {
    try await answer(
      controller, showing: "“story.txt” was changed by another app.",
      with: .alertFirstButtonReturn)
  }

  /// Waits until the window of `controller` shows a sheet that says `text`, and answers it with
  /// `answer`.
  private static func answer(
    _ controller: SessionWindowController, showing text: String,
    with answer: NSApplication.ModalResponse
  ) async throws {
    let window = try #require(controller.window)
    while window.attachedSheet.map({ !texts(in: $0).contains(text) }) ?? true {
      try await Task.sleep(for: .milliseconds(5))
    }
    window.endSheet(try #require(window.attachedSheet), returnCode: answer)
  }

  /// The texts that `window` shows.
  private static func texts(in window: NSWindow) -> [String] {
    func texts(in view: NSView) -> [String] {
      ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(texts)
    }
    return window.contentView.map(texts) ?? []
  }
}
