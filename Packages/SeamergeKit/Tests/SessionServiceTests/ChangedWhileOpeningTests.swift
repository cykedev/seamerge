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
    let window = try #require(controller.window)
    while window.attachedSheet == nil {
      try await Task.sleep(for: .milliseconds(5))
    }
    let sheet = try #require(window.attachedSheet)
    #expect(texts(in: sheet).contains("“story.txt” was changed by another app."))
    window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
  }

  /// The texts that `window` shows.
  private static func texts(in window: NSWindow) -> [String] {
    func texts(in view: NSView) -> [String] {
      ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(texts)
    }
    return window.contentView.map(texts) ?? []
  }
}
