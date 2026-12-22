import AppKit
import GitSupport
import MergeModel
import SeamergeUI
import SessionIPC
import Testing

@testable import SessionService

/// The coordinator of the sessions, driven through a real socket by a client in the test, as the
/// helper drives it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SessionCoordinatorTests {
  @Test func requestOpensAWindowAndClosingItReportsCancelled() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    let window = try #require(controller.window)
    #expect(window.isVisible)
    #expect(window.title == "story.txt")
    #expect(window.representedURL == sandbox.folder.appending(path: "story.txt"))
    window.close()

    #expect(try await outcome.value == .closed(.cancelled))
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  /// Every answer names the copy of Seamerge that runs, so that the helper of another copy can
  /// say where its window went.
  @Test func answerNamesTheCopyOfTheApp() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let app = SeamergeCopy(
      version: "1.2.0+dev", buildNumber: "16", app: URL(filePath: "/Users/me/Seamerge.app"))
    let coordinator = try sandbox.startCoordinator(recorder: recorder, app: app)
    let request = try sandbox.mergeRequest()
    let answered = Task.detached { () async throws -> SeamergeCopy? in
      var copy: SeamergeCopy?
      _ = try await SessionClient(socketURL: sandbox.socketURL).perform(request) { copy = $0 }
      return copy
    }

    let controller = await recorder.nextOpened()
    try #require(controller.window).close()

    #expect(try await answered.value == app)
    await coordinator.finish()
  }

  /// The file the helper got with `--remote` is A, on the left, and the one with `--local` is B,
  /// on the right, as the help says.
  @Test func mergeShowsTheRemoteFileOnTheLeftAndTheLocalFileOnTheRight() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    await waitUntilFilled(controller)
    let window = try #require(controller.window)
    window.layoutIfNeeded()
    let remote = try #require(paneCenter(showing: "theirs", without: "mine", in: window))
    let local = try #require(paneCenter(showing: "mine", without: "theirs", in: window))
    #expect(remote < local)
    window.close()

    _ = try await outcome.value
    await coordinator.finish()
  }

  /// Where in `window`, from its left edge, the pane lies whose text holds `text` but not `other`.
  private func paneCenter(showing text: String, without other: String, in window: NSWindow)
    -> CGFloat?
  {
    func textViews(in view: NSView) -> [NSTextView] {
      view.subviews.flatMap { [$0 as? NSTextView].compactMap(\.self) + textViews(in: $0) }
    }
    let panes = textViews(in: window.contentView ?? NSView()).filter {
      $0.string.contains(text) && !$0.string.contains(other)
    }
    guard panes.count == 1, let pane = panes.first else { return nil }
    return pane.convert(pane.bounds, to: nil).midX
  }

  @Test(arguments: [false, true])
  func mergeWaitsForGitOnlyWhereTheRequestSaysSo(isRunByGit: Bool) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    guard case .merge(var merge) = try sandbox.mergeRequest() else {
      Issue.record("The sandbox asks for a merge")
      return
    }
    merge.isRunByGit = isRunByGit
    let outcome = perform(.merge(merge), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    #expect(controller.context.waitingCaller == (isRunByGit ? .git : .commandLine))
    controller.window?.close()

    #expect(try await outcome.value == .closed(.cancelled))
    await coordinator.finish()
  }

  @Test func everySessionIsComparedInTheModeOfTheWindow() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()

    #expect(controller.comparisonOptions.mode == .windowDefault)
    #expect(controller.window?.subtitle.contains("exactly") == false)
    controller.close()
    _ = try await outcome.value
    await coordinator.finish()
  }

  @Test func helperThatGoesAwayIsToldToTheWindow() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)
    let controller = await recorder.nextOpened()
    let window = try #require(controller.window)
    let heightWhileGitWaits = try #require(resultHeaderHeight(in: window))

    outcome.cancel()
    await coordinator.waitUntilIdle()

    window.contentView?.layoutSubtreeIfNeeded()
    let heightAfterwards = try #require(resultHeaderHeight(in: window))
    #expect(heightAfterwards > heightWhileGitWaits)
    #expect(window.isVisible)
    #expect(coordinator.windowControllers.count == 1)
    window.close()
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  @Test func twelveSessionsInARowAreServedByTheSameApp() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    var windows: [SessionWindowController] = []

    for _ in 1...12 {
      let outcome = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)
      let controller = await recorder.nextOpened()
      windows.append(controller)
      controller.close()
      #expect(try await outcome.value == .closed(.cancelled))
    }

    #expect(Set(windows.map(ObjectIdentifier.init)).count == 12)
    #expect(recorder.changeCount == 24)
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  @Test func everyWindowHasAnUndoManagerOfItsOwn() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcomes = [
      perform(try sandbox.mergeRequest(), at: sandbox.socketURL),
      perform(try sandbox.mergeRequest(), at: sandbox.socketURL),
    ]

    let first = await recorder.nextOpened()
    let second = await recorder.nextOpened()

    let undoManagers = [first, second].compactMap { $0.window?.undoManager }
    #expect(undoManagers.count == 2)
    #expect(undoManagers[0] !== undoManagers[1])
    await coordinator.finish()
    for outcome in outcomes {
      #expect(try await outcome.value == .closed(.cancelled))
    }
  }

  @Test func quittingClosesEveryWindowAndTellsEachHelperThatItWasCancelled() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    // A comparison that closes reports success, which would let Git go on to the next file.
    let outcomes = [
      perform(try sandbox.mergeRequest(), at: sandbox.socketURL),
      perform(try sandbox.comparisonRequest(), at: sandbox.socketURL),
    ]
    let windows = [await recorder.nextOpened(), await recorder.nextOpened()]

    await coordinator.finish()

    for outcome in outcomes {
      #expect(try await outcome.value == .closed(.cancelled))
    }
    #expect(windows.allSatisfy { $0.window?.isVisible == false })
    #expect(coordinator.windowControllers.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: sandbox.socketURL.path(percentEncoded: false)))
  }

  @Test func helperHearsOfTheEndOnlyOnceTheWorkOfTheMergeIsKept() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)
    let controller = await recorder.nextOpened()
    await waitUntilFilled(controller)

    NSApplication.shared.sendAction(SessionCommand.useB.action, to: controller, from: nil)
    NSApplication.shared.sendAction(
      SessionCommand.leaveUnresolved.action, to: controller, from: nil)

    #expect(try await outcome.value == .closed(.cancelled))
    #expect(try sandbox.keptWorkFiles.count == 1)
    await coordinator.finish()
  }

  @Test func sameMergeFromGitAgainOpensWithItsWork() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let first = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)
    let left = await recorder.nextOpened()
    await waitUntilFilled(left)
    NSApplication.shared.sendAction(SessionCommand.useB.action, to: left, from: nil)
    NSApplication.shared.sendAction(SessionCommand.leaveUnresolved.action, to: left, from: nil)
    _ = try await first.value

    let second = perform(try sandbox.mergeRequest(), at: sandbox.socketURL)
    let restored = await recorder.nextOpened()
    await waitUntilFilled(restored)

    let window = try #require(restored.window)
    #expect(window.subtitle.contains("Earlier work restored"))
    #expect(window.isDocumentEdited)
    #expect(window.undoManager?.undoActionName == "Restore Earlier Work")
    restored.close()
    #expect(try await second.value == .closed(.cancelled))
    await coordinator.finish()
  }

  @Test func quittingKeepsTheWorkOfEveryMergeBeforeTheAppEnds() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    try await coordinator.open(
      FileComparison(
        left: try sandbox.file("theirs.txt", "a\nb\n"), base: try sandbox.file("base.txt", "a\n"),
        right: try sandbox.file("mine.txt", "a\nc\n")))
    let controller = await recorder.nextOpened()
    await waitUntilFilled(controller)
    NSApplication.shared.sendAction(SessionCommand.useB.action, to: controller, from: nil)

    await coordinator.finish()

    #expect(coordinator.windowControllers.isEmpty)
    #expect(try sandbox.keptWorkFiles.count == 1)
  }

  /// A comparison from the command line while another one waits for its window, of images or
  /// of SVG text, opens a window of its own and waits for it in turn; neither ends the other.
  @Test func comparisonWhileAnotherWaitsOpensAWindowOfItsOwn() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    func png(_ name: String, gray: CGFloat) throws -> URL {
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      let context = try #require(
        CGContext(
          data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(CGColor(gray: gray, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
      let image = try #require(context.makeImage())
      let data = try #require(
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
      let url = sandbox.folder.appending(path: name)
      try data.write(to: url)
      return url
    }
    let images = perform(
      .diff(
        SessionRequest.Diff(
          left: try png("before.png", gray: 0.2), right: try png("after.png", gray: 0.8))),
      at: sandbox.socketURL)
    let first = await recorder.nextOpened()

    let svg = { (fill: String) in
      "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"20\" height=\"20\"><rect width=\"20\" height=\"20\" fill=\"\(fill)\"/></svg>\n"
    }
    let drawings = perform(
      .diff(
        SessionRequest.Diff(
          left: try sandbox.file("before.svg", svg("#1a66d9")),
          right: try sandbox.file("after.svg", svg("#e24b4a")))),
      at: sandbox.socketURL)
    let second = await recorder.nextOpened()

    #expect(second !== first)
    #expect(try #require(second.window).isVisible && first.window?.isVisible == true)
    #expect(second.window?.title == "before.svg ↔ after.svg")
    #expect(coordinator.windowControllers.count == 2)
    second.window?.close()
    #expect(try await drawings.value == .closed(.saved))
    #expect(first.window?.isVisible == true)
    first.window?.close()
    #expect(try await images.value == .closed(.saved))
    await coordinator.finish()
  }

  @Test func comparisonFromGitOpensAWindowAndClosingItReportsSaved() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.comparisonRequest(), at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    let window = try #require(controller.window)
    #expect(window.isVisible)
    #expect(window.title == "src/story.txt")
    #expect(window.subtitle == "1 change · File 2 of 3")
    #expect(coordinator.kind(of: window) == .diff)
    window.close()

    #expect(try await outcome.value == .closed(.saved))
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  @Test func skippingTheRemainingFilesReportsCancelled() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let outcome = perform(try sandbox.comparisonRequest(), at: sandbox.socketURL)
    let controller = await recorder.nextOpened()

    NSApplication.shared.sendAction(
      SessionCommand.skipRemainingFiles.action, to: controller, from: nil)

    #expect(try await outcome.value == .closed(.cancelled))
    #expect(controller.window?.isVisible == false)
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  @Test func mergeOfAFileThatIsNotTextOpensAWindowThatCanLeaveItUnresolved() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let binary = try sandbox.file("image.png", "\u{0}\u{1}\u{2}PNG\u{0}")
    let request = SessionRequest.merge(
      .init(
        base: nil, local: try sandbox.file("local.txt"), remote: binary,
        output: try sandbox.file("out.txt")))
    let outcome = perform(request, at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    NSApplication.shared.sendAction(
      SessionCommand.leaveUnresolved.action, to: controller, from: nil)

    #expect(try await outcome.value == .closed(.cancelled))
    #expect(sandbox.presentedErrors.isEmpty)
    #expect(coordinator.windowControllers.isEmpty)
    await coordinator.finish()
  }

  @Test(arguments: [true, false])
  func comparisonThatCannotBeShownStillOpensAWindowAndLetsGitGoOn(isBinary: Bool) async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = try sandbox.startCoordinator(recorder: recorder)
    let right =
      isBinary
      ? try sandbox.file("logo_REMOTE.png", "\u{0}\u{1}\u{2}PNG\u{0}")
      : sandbox.folder.appending(path: "missing.txt")
    let request = SessionRequest.diff(
      SessionRequest.Diff(
        left: try sandbox.file("logo_LOCAL.png", "a\n"), right: right, displayPath: "logo.png",
        context: SessionRequest.DiffContext(
          filePosition: SessionRequest.FilePosition(number: 1, count: 2))))
    let outcome = perform(request, at: sandbox.socketURL)

    let controller = await recorder.nextOpened()
    let window = try #require(controller.window)
    #expect(window.title == "logo.png")
    #expect(sandbox.presentedErrors.isEmpty)
    #expect(!controller.validateUserInterfaceItem(menuItem(for: .nextChange)))
    #expect(controller.validateUserInterfaceItem(menuItem(for: .skipRemainingFiles)))
    window.close()

    #expect(try await outcome.value == .closed(.saved))
    await coordinator.finish()
  }

  /// An item of the main menu that sends the action of `command`.
  private func menuItem(for command: SessionCommand) -> NSMenuItem {
    NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
  }

  @Test func filesFromTheWelcomeWindowOpenAMergeInTheirRoles() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      settings: sandbox.settings, workStore: sandbox.workStore,
      presentError: sandbox.presentError)
    coordinator.delegate = recorder
    let merge = FileComparison(
      left: try sandbox.file("theirs.txt", "a\nb\n"), base: try sandbox.file("base.txt", "a\n"),
      right: try sandbox.file("mine.txt", "a\nc\n"))

    try await coordinator.open(merge)

    let controller = await recorder.nextOpened()
    #expect(controller.window?.title == "mine.txt")
    #expect(controller.window?.representedURL == nil)
    #expect(controller.comparisonOptions.mode == .windowDefault)
    #expect(coordinator.kind(of: try #require(controller.window)) == .merge)
    controller.close()
  }

  @Test func twoFilesFromTheWelcomeWindowOpenAComparisonInTheirRoles() async throws {
    let sandbox = try ServiceSandbox()
    let recorder = WindowRecorder()
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      settings: sandbox.settings, workStore: sandbox.workStore,
      presentError: sandbox.presentError)
    coordinator.delegate = recorder
    let comparison = FileComparison(
      left: try sandbox.file("old.txt", "a\nb\n"), right: try sandbox.file("new.txt", "a\nc\n"))

    try await coordinator.open(comparison)

    let controller = await recorder.nextOpened()
    let window = try #require(controller.window)
    #expect(window.title == "old.txt ↔ new.txt")
    #expect(controller.comparisonOptions.mode == .windowDefault)
    #expect(coordinator.kind(of: window) == .diff)
    controller.close()
  }

  @Test func filesOpenInTheComparisonModeOfTheSettings() async throws {
    let sandbox = try ServiceSandbox()
    sandbox.settings.comparisonMode = .exact
    let recorder = WindowRecorder()
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      settings: sandbox.settings, workStore: sandbox.workStore,
      presentError: sandbox.presentError)
    coordinator.delegate = recorder

    try await coordinator.open(
      FileComparison(
        left: try sandbox.file("theirs.txt", "a\nb\n"), base: try sandbox.file("base.txt", "a\n"),
        right: try sandbox.file("mine.txt", "a \nc\n")))

    let controller = await recorder.nextOpened()
    #expect(controller.comparisonOptions.mode == .exact)
    controller.close()
  }

  @Test func filesFromTheWindowThatCannotBeOpenedThrowWithTheFile() async throws {
    let sandbox = try ServiceSandbox()
    let coordinator = SessionCoordinator(
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      settings: sandbox.settings, workStore: sandbox.workStore,
      presentError: sandbox.presentError)
    let binary = try sandbox.file("image.png", "\u{0}\u{1}PNG\u{0}")
    let merge = FileComparison(
      left: binary, base: try sandbox.file("base.txt"), right: try sandbox.file("mine.txt"))

    await #expect(throws: SessionLoadingError.binaryFile(binary)) {
      try await coordinator.open(merge)
    }
    #expect(coordinator.windowControllers.isEmpty)
    #expect(sandbox.presentedErrors.isEmpty)
  }

  @Test func namesFromGitReachTheWindowAsTheHelperSentThem() throws {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let request = SessionRequest.MergeContext(
      operation: .rebase,
      remote: .init(
        name: .commit(abbreviatedHash: "1a2b3c4", subject: "Fix it", branch: "feature"),
        role: .yourCommit,
        commit: .init(
          hash: "1a2b3c4d5e", abbreviatedHash: "1a2b3c4", subject: "Fix it", authorName: "Ada",
          authorDate: date)),
      local: .init(name: .reference("main"), role: .rebaseTarget),
      base: .init(name: .stash),
      rebaseProgress: .init(targetName: .reference("main"), commitNumber: 2, commitCount: 3),
      remainingConflictedFileCount: 4)

    let context = GitContext(request, hasCommonAncestor: false)

    #expect(context.operation == .rebase)
    #expect(
      context.remote.name
        == .commit(abbreviatedHash: "1a2b3c4", subject: "Fix it", branch: "feature"))
    #expect(context.remote.role == .yourCommit)
    #expect(
      context.remote.commit
        == CommitDetails(
          hash: "1a2b3c4d5e", abbreviatedHash: "1a2b3c4", authorName: "Ada", authorDate: date,
          subject: "Fix it"))
    #expect(context.local == MergeSide(name: .reference("main"), role: .rebaseTarget))
    #expect(context.base == MergeSide(name: .stash))
    #expect(!context.hasCommonAncestor)
    #expect(
      context.rebaseProgress
        == RebaseProgress(targetName: .reference("main"), commitNumber: 2, commitCount: 3))
    #expect(context.remainingConflictedFileCount == 4)
  }
}
