import Foundation
import SeamergeCLI
import SessionIPC
import Testing

/// A command that meets a copy of the app on its way out waits for it and gets its window from
/// the next copy, instead of ending without a window and without a word.
@Suite("An app that quits", .timeLimit(.minutes(1)))
struct QuittingAppTests {
  private static let diff = ["a.txt", "a.txt"]

  @Test func comparisonRefusedByAQuittingAppOpensInTheNextCopy() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt")
      let app = try RestartingApp(at: sandbox.socketURL, quitting: true)

      let result = await sandbox.run(Self.diff, command: sandbox.command(launcher: app))

      #expect(result == CommandResult(exitStatus: 0))
      #expect(await app.copiesThatShowedAWindow == 1)
      await app.quit()
    }
  }

  @Test func appThatDoesNotQuitInTimeEndsTheCommandWithThreeAndSaysSo() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt")
      let app = try RestartingApp(at: sandbox.socketURL, quitting: true, hangsWhileQuitting: true)

      let result = await sandbox.run(Self.diff, command: sandbox.command(launcher: app))

      #expect(
        result
          == CommandResult(
            exitStatus: 3,
            errorOutput: "seamerge: Seamerge is still quitting. Wait until it has quit, "
              + "or force it to quit, then try again.\n"))
      await app.quit()
    }
  }

  @Test func comparisonAfterTheAppStoppedListeningOpensInTheNextCopy() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt")
      let app = try RestartingApp(at: sandbox.socketURL, quitting: false)

      let result = await sandbox.run(Self.diff, command: sandbox.command(launcher: app))

      #expect(result == CommandResult(exitStatus: 0))
      #expect(await app.openings == 2)
      #expect(await app.copiesThatShowedAWindow == 1)
      await app.quit()
    }
  }

  @Test func laterFileOfARunRefusedByAQuittingAppOpensInTheNextCopy() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt")
      let app = try RestartingApp(at: sandbox.socketURL, quitting: true)
      var environment = sandbox.environment
      environment["GIT_DIFF_PATH_COUNTER"] = "2"
      environment["GIT_DIFF_PATH_TOTAL"] = "3"

      let result = await sandbox.command(launcher: app).run(
        ["diff", "--collect", "--path", "a.txt", "a.txt", "a.txt"],
        standardInput: StandardInput(.nullDevice), workingDirectory: sandbox.directory,
        environment: environment)

      #expect(result == CommandResult(exitStatus: 0))
      #expect(await app.copiesThatShowedAWindow == 1)
      await app.quit()
    }
  }
}

/// A copy of Seamerge that is on its way out names itself in its refusal; the command names no
/// copy for it, only the one that serves the session, and that at most once.
@Suite("Another copy that quits", .timeLimit(.minutes(1)))
struct QuittingCopyTests {
  private static let tool = SeamergeCopy(
    version: "1.2.0", buildNumber: "16", app: URL(filePath: "/Applications/Seamerge.app"))
  private static let earlier = SeamergeCopy(
    version: "1.1.0", buildNumber: "15", app: URL(filePath: "/Applications/Seamerge.app"))
  private static let elsewhere = SeamergeCopy(
    version: "1.2.0", buildNumber: "16", app: URL(filePath: "/Users/me/Seamerge.app"))

  /// An update that relaunches: the earlier version quits, and the command's own copy opens the
  /// window; nothing to say.
  @Test func quittingEarlierVersionFollowedByTheOwnCopySaysNothing() async throws {
    let notices = try await run(quittingAs: Self.earlier, restartingAs: Self.tool)
    #expect(notices.lines == [])
  }

  /// Another copy follows the one that quits: one line, for the copy that serves the session.
  @Test func quittingCopyFollowedByAnotherIsNamedOnceForTheOneThatServes() async throws {
    let notices = try await run(quittingAs: Self.earlier, restartingAs: Self.elsewhere)
    #expect(notices.lines.count == 1)
    #expect(notices.lines.first?.contains("is 1.2.0 (16) at /Users/me/Seamerge.app,") == true)
  }

  private func run(quittingAs quitting: SeamergeCopy, restartingAs restarting: SeamergeCopy)
    async throws -> Notices
  {
    let notices = Notices()
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt")
      let app = try RestartingApp(
        at: sandbox.socketURL, quitting: true, quittingAs: quitting, restartingAs: restarting)

      let result = await sandbox.run(
        ["a.txt", "a.txt"],
        command: sandbox.command(launcher: app, tool: Self.tool, notices: notices))

      #expect(result == CommandResult(exitStatus: 0))
      #expect(await app.copiesThatShowedAWindow == 1)
      await app.quit()
    }
    return notices
  }
}

/// An app whose copy at hand is on its way out: it refuses sessions as quitting, or it no longer
/// listens at all. The next time the command opens the app after that copy has gone, a new copy
/// starts and closes the window of every session as saved.
private actor RestartingApp: AppLauncher {
  private let socketURL: URL
  private var copy: Task<Void, Never>?
  private var hasQuit = false
  private let hangsWhileQuitting: Bool
  private let restartingAs: SeamergeCopy?

  /// How often the command opened the app.
  private(set) var openings = 0

  /// How many copies started after the one on its way out.
  private(set) var copiesThatShowedAWindow = 0

  /// Creates the app with a copy that refuses sessions as quitting, or with one that no longer
  /// listens and has gone by the second time the command opens the app; the copy that quits
  /// names itself as `quittingAs`, the next one as `restartingAs`.
  init(
    at socketURL: URL, quitting: Bool, hangsWhileQuitting: Bool = false,
    quittingAs: SeamergeCopy? = nil, restartingAs: SeamergeCopy? = nil
  ) throws {
    self.socketURL = socketURL
    self.hangsWhileQuitting = hangsWhileQuitting
    self.restartingAs = restartingAs
    copy =
      quitting
      ? try Self.startCopy(at: socketURL, answering: .rejected(.quitting), as: quittingAs) : nil
  }

  func openApp() async throws {
    openings += 1
    guard copy == nil, hasQuit || openings > 1 else { return }
    copiesThatShowedAWindow += 1
    copy = try Self.startCopy(at: socketURL, answering: .closed(.saved), as: restartingAs)
  }

  func waitUntilAppQuits(within timeout: Duration) async -> Bool {
    guard !hangsWhileQuitting else { return false }
    await quit()
    hasQuit = true
    return true
  }

  /// Stops the copy that runs.
  func quit() async {
    copy?.cancel()
    await copy?.value
    copy = nil
  }

  private static func startCopy(
    at url: URL, answering event: SessionEvent, as copy: SeamergeCopy?
  ) throws -> Task<Void, Never> {
    let server = try SessionServer(
      socketURL: url, clientRequirement: try requirementOfTheTestProcess(), app: copy)
    return Task {
      await server.run { connection in
        do {
          if case .closed = event {
            try await connection.send(.opened)
          }
          try await connection.send(event)
        } catch {
          Issue.record(error, "The app in the test could not answer")
        }
      }
    }
  }
}
