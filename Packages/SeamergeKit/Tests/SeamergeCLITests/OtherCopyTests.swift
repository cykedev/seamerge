import Foundation
import SeamergeCLI
import SessionIPC
import Testing

/// The command says in one line on standard error when a copy of Seamerge other than its own
/// answers, and the session goes on there; for its own copy it says nothing.
@Suite(.timeLimit(.minutes(1)))
struct OtherCopyTests {
  private static let tool = SeamergeCopy(
    version: "1.2.0+dev", buildNumber: "16", app: URL(filePath: "/Users/me/clone/Seamerge.app"))
  private static let diff = ["diff", "old.txt", "new.txt"]

  /// Another version names both copies with their paths, and the window still opens.
  @Test func otherVersionIsNamedWithBothPathsAndTheComparisonOpens() async throws {
    let app = SeamergeCopy(
      version: "1.1.0", buildNumber: "15", app: URL(filePath: "/Applications/Seamerge.app"))
    let notices = try await run(answeredBy: app, ending: .close(.saved), expecting: 0)
    #expect(
      notices.lines == [
        "seamerge: The running Seamerge is 1.1.0 (15) at /Applications/Seamerge.app, not the "
          + "one this command belongs to, 1.2.0+dev (16) at /Users/me/clone/Seamerge.app. Quit "
          + "it to use this one.\n"
      ])
  }

  /// The same version of another app, such as a build of another clone, is another copy too.
  @Test func sameVersionOfAnotherAppIsNamed() async throws {
    var app = Self.tool
    app.appPath = "/Users/me/other-clone/Seamerge.app"
    let notices = try await run(answeredBy: app, ending: .close(.saved), expecting: 0)
    #expect(notices.lines.count == 1)
    #expect(
      notices.lines.first?.contains("is 1.2.0+dev (16) at /Users/me/other-clone/Seamerge.app,")
        == true)
  }

  /// The command's own copy answers without a word, and so does any app to a command that
  /// names no copy of its own.
  @Test func ownCopySaysNothing() async throws {
    #expect(try await run(answeredBy: Self.tool, ending: .close(.saved), expecting: 0).lines == [])
    try await withSandbox { sandbox in
      let app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      let notices = Notices()
      let result = await sandbox.run(Self.diff, command: sandbox.command(notices: notices))
      #expect(result == CommandResult(exitStatus: 0))
      #expect(notices.lines == [])
      await app.stop()
    }
  }

  /// An app of an earlier version names no copy; the command says only that it does not tell,
  /// not which version it is, and goes on.
  @Test func appThatNamesNoCopyIsSaidNotToTellItsVersion() async throws {
    let notices = try await run(answeredBy: nil, ending: .close(.cancelled), expecting: 1)
    #expect(
      notices.lines == [
        "seamerge: The running Seamerge does not tell its version and is not the one this "
          + "command belongs to, 1.2.0+dev (16) at /Users/me/clone/Seamerge.app. Quit it to use "
          + "this one.\n"
      ])
  }

  /// The line comes as soon as the app answers, not when the window closes, which may be hours
  /// later.
  @Test func lineComesWhileTheWindowIsOpen() async throws {
    try await withSandbox { sandbox in
      var other = Self.tool
      other.buildNumber = "17"
      let app = try ScriptedApp(at: sandbox.socketURL, app: other, ending: .open)
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      let notices = Notices()
      let command = sandbox.command(tool: Self.tool, notices: notices)
      let running = Task { await sandbox.run(Self.diff, command: command) }

      #expect(try await notices.first().contains("is 1.2.0+dev (17) at"))
      running.cancel()
      _ = await running.value
      await app.stop()
    }
  }

  /// A copy that refuses the command is named before the reason, so that the reason makes sense.
  @Test func refusingCopyIsNamedBeforeTheReason() async throws {
    try await withSandbox { sandbox in
      let other = SeamergeCopy(
        version: "1.1.0", buildNumber: "15", app: URL(filePath: "/Applications/Seamerge.app"))
      let app = try ScriptedApp(
        at: sandbox.socketURL,
        clientRequirement: #"identifier "app.eiden.seamerge.tool" and anchor apple generic"#,
        app: other, ending: .close(.saved))
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      let notices = Notices()

      let result = await sandbox.run(
        Self.diff, command: sandbox.command(tool: Self.tool, notices: notices))

      #expect(result.exitStatus == 3)
      #expect(result.errorOutput.contains("takes requests only from the seamerge command"))
      #expect(notices.lines.count == 1)
      #expect(notices.lines.first?.contains("is 1.1.0 (15) at /Applications/Seamerge.app,") == true)
      await app.stop()
    }
  }

  /// Whatever listens at the socket can name itself as it likes: a version or build that is no
  /// short printable name counts as none, and the path holds no control characters on the
  /// terminal.
  @Test(arguments: ["9\u{1B}]0;title\u{07}", "1.0 run this", String(repeating: "9", count: 33)])
  func implausibleVersionOfAnotherCopyCountsAsNone(version: String) async throws {
    var app = Self.tool
    app.version = version
    let notices = try await run(answeredBy: app, ending: .close(.saved), expecting: 0)
    #expect(
      notices.lines.first?.hasPrefix("seamerge: The running Seamerge does not tell its version")
        == true)
    #expect(notices.lines.first?.contains("earlier") == false)
  }

  @Test func controlCharactersOfAPathNeverReachTheTerminal() async throws {
    var app = Self.tool
    app.appPath = "/x\u{1B}[2J\n/Seamerge\u{202E}.app"
    let notices = try await run(answeredBy: app, ending: .close(.saved), expecting: 0)
    let line = try #require(notices.lines.first)
    #expect(line.contains("is 1.2.0+dev (16) at /x?[2J?/Seamerge?.app,"))
    #expect(
      !line.dropLast().unicodeScalars.contains {
        [.control, .format].contains($0.properties.generalCategory)
      })
  }

  /// A long path loses its beginning, so that the line stays short and keeps the app's name.
  @Test func longPathIsShortenedAtItsBeginning() async throws {
    var app = Self.tool
    app.appPath = "/" + String(repeating: "deep/", count: 200) + "Seamerge.app"
    let notices = try await run(answeredBy: app, ending: .close(.saved), expecting: 0)
    let line = try #require(notices.lines.first)
    #expect(line.hasPrefix("seamerge: The running Seamerge is 1.2.0+dev (16) at …/deep/deep/"))
    #expect(line.contains("/deep/Seamerge.app, not the one"))
    let shown = try #require(
      line.split(separator: " at ").dropFirst().first?.split(separator: ", not").first)
    #expect(shown.count <= 120)
  }

  /// A character of the path that becomes many question marks, such as a letter with many
  /// joiners, still leaves the line short.
  @Test func pathIsShortenedAfterItsCharactersAreReplaced() async throws {
    var app = Self.tool
    app.appPath = "/Apps/a" + String(repeating: "\u{200D}", count: 300) + "/Seamerge.app"
    let notices = try await run(answeredBy: app, ending: .close(.saved), expecting: 0)
    let line = try #require(notices.lines.first)
    let shown = try #require(
      line.split(separator: " at ").dropFirst().first?.split(separator: ", not").first)
    #expect(shown.count <= 120)
    #expect(shown.hasSuffix("/Seamerge.app"))
  }

  /// A later file of a `git difftool` run joins the window that is open already, which the
  /// command reaches without opening the app; the line comes there too, once.
  @Test func laterFileOfARunNamesAnotherCopyOnce() async throws {
    try await withSandbox { sandbox in
      let other = SeamergeCopy(
        version: "1.1.0", buildNumber: "15", app: URL(filePath: "/Applications/Seamerge.app"))
      let app = try ScriptedApp(at: sandbox.socketURL, app: other, ending: .accept)
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      var environment = sandbox.environment
      environment["GIT_DIFF_PATH_COUNTER"] = "2"
      environment["GIT_DIFF_PATH_TOTAL"] = "3"
      let notices = Notices()
      let launcher = CountingLauncher()

      let result = await sandbox.command(launcher: launcher, tool: Self.tool, notices: notices)
        .run(
          ["diff", "--collect", "--path", "new.txt", "old.txt", "new.txt"],
          standardInput: StandardInput(.nullDevice), workingDirectory: sandbox.directory,
          environment: environment)

      #expect(result == CommandResult(exitStatus: 0))
      #expect(launcher.count == 0)
      #expect(notices.lines.count == 1)
      #expect(notices.lines.first?.contains("is 1.1.0 (15) at /Applications/Seamerge.app,") == true)
      await app.stop()
    }
  }

  /// Runs a comparison of the command of ``tool`` against an app that names `app` and ends the
  /// session with `ending`, checks the exit status, and returns what the command noticed.
  private func run(
    answeredBy app: SeamergeCopy?, ending: ScriptedApp.Ending, expecting exitStatus: Int32
  ) async throws -> Notices {
    let notices = Notices()
    try await withSandbox { sandbox in
      let scripted = try ScriptedApp(at: sandbox.socketURL, app: app, ending: ending)
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      let result = await sandbox.run(
        Self.diff, command: sandbox.command(tool: Self.tool, notices: notices))
      #expect(result.exitStatus == exitStatus, "\(result)")
      await scripted.stop()
    }
    return notices
  }
}
