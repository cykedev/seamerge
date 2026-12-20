import Foundation
import SeamergeCLI
import SessionIPC
import Testing

/// `seamerge resolve`: which files it hands to the app, what it ends with, and what it reads
/// before the app opens.
@Suite("Resolve", .timeLimit(.minutes(1)))
struct ResolveCommandTests {
  /// A file with one conflict, as Git writes it in its default style outside a repository.
  static let conflicted = "u\n<<<<<<< ours\nb\n=======\na\n>>>>>>> theirs\nv\n"

  @Test func fileWithConflictMarkersGoesToTheAppWithItsAbsolutePathAndNames() async throws {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))
      let file = try sandbox.makeFile("folder/Login.swift", text: Self.conflicted)

      let result = await sandbox.run(
        ["resolve", "Login.swift"], in: file.deletingLastPathComponent())

      #expect(result == CommandResult(exitStatus: 0))
      let resolve = try #require(try await app.nextRequest().resolve)
      #expect(resolve.file.path == file.standardizedFileURL.path)
      #expect(resolve.context.local.name == .reference("ours"))
      #expect(resolve.context.remote.name == .reference("theirs"))
      #expect(resolve.context.operation == nil)
      await app.stop()
    }
  }

  @Test func fileWhoseNameStartsWithADashIsNamedAfterTheEndOfTheOptions() async throws {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))
      try sandbox.makeFile("-merged.txt", text: Self.conflicted)

      #expect(await sandbox.run(["resolve", "--", "-merged.txt"]) == CommandResult(exitStatus: 0))
      #expect(try await app.nextRequest().resolve?.file.lastPathComponent == "-merged.txt")
      await app.stop()
    }
  }

  @Test(arguments: [
    (["resolve"], "seamerge: Name a file with conflict markers. See 'seamerge --help'.\n"),
    (
      ["resolve", "a.txt", "b.txt"],
      "seamerge: Unexpected argument 'b.txt'. See 'seamerge --help'.\n"
    ),
    (
      ["resolve", "--wait", "a.txt"],
      "seamerge: Unknown option '--wait'. Put '--' before a file whose name starts with '-', "
        + "or see 'seamerge --help'.\n"
    ),
  ])
  func invocationWithoutExactlyOneFileEndsWithTwo(
    arguments: [String], message: String
  ) async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt", text: Self.conflicted)
      let launcher = CountingLauncher()

      let result = await sandbox.run(arguments, command: sandbox.command(launcher: launcher))

      #expect(result == CommandResult(exitStatus: 2, errorOutput: message))
      #expect(launcher.count == 0)
    }
  }

  @Test func fileThatDoesNotExistEndsWithTwo() async throws {
    try await withSandbox { sandbox in
      let result = await sandbox.run(["resolve", "missing.txt"])

      #expect(result.exitStatus == 2)
      #expect(result.errorOutput.hasPrefix("seamerge: Cannot find '"))
    }
  }

  @Test(arguments: ["Title\n=======\n", "", "\u{0}\u{1}<<<<<<< x\n"])
  func fileWithoutConflictMarkersEndsWithZeroWithoutOpeningTheApp(text: String) async throws {
    try await withSandbox { sandbox in
      let file = try sandbox.makeFile("plain.txt", text: text)
      let launcher = CountingLauncher()

      let result = await sandbox.run(
        ["resolve", "plain.txt"], command: sandbox.command(launcher: launcher))

      #expect(
        result
          == CommandResult(
            exitStatus: 0,
            errorOutput:
              "seamerge: '\(file.standardizedFileURL.path)' has no conflict markers. "
              + "Nothing to resolve.\n"))
      #expect(launcher.count == 0)
    }
  }

  @Test func brokenMarkersEndWithTwoAndTheirLineWithoutOpeningTheApp() async throws {
    try await withSandbox { sandbox in
      let file = try sandbox.makeFile("broken.txt", text: "u\n<<<<<<< ours\nb\n>>>>>>> theirs\n")
      let launcher = CountingLauncher()

      let result = await sandbox.run(
        ["resolve", "broken.txt"], command: sandbox.command(launcher: launcher))

      #expect(
        result
          == CommandResult(
            exitStatus: 2,
            errorOutput:
              "seamerge: Cannot read the conflict markers in '\(file.standardizedFileURL.path)': "
              + "line 4 closes a conflict that has no line =======. "
              + "Fix the markers in an editor, then try again.\n"))
      #expect(launcher.count == 0)
    }
  }

  @Test(arguments: [(SessionOutcome.saved, Int32(0)), (.cancelled, 1)])
  func outcomeOfTheWindowIsTheExitStatus(outcome: SessionOutcome, status: Int32) async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt", text: Self.conflicted)
      let app = try ScriptedApp(at: sandbox.socketURL, ending: .close(outcome))

      #expect(await sandbox.run(["resolve", "a.txt"]) == CommandResult(exitStatus: status))
      await app.stop()
    }
  }

  @Test func appThatCannotOpenTheMergeEndsWithOneAndSaysSo() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt", text: Self.conflicted)
      let app = try ScriptedApp(at: sandbox.socketURL, ending: .reject(.unsupportedRequest))

      let result = await sandbox.run(["resolve", "a.txt"])

      #expect(result.exitStatus == 1)
      #expect(result.errorOutput.contains("cannot open this merge"))
      await app.stop()
    }
  }

  /// An app before `resolve` finds no kind of request it knows and refuses it as unreadable.
  @Test func appThatDoesNotKnowTheRequestEndsWithThreeAndSaysItMayBeAnotherVersion() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt", text: Self.conflicted)
      let app = try OlderApp(
        at: sandbox.socketURL,
        answering: #"{"event":"rejected","reason":"malformedRequest","version":2}"#)

      #expect(
        await sandbox.run(["resolve", "a.txt"])
          == CommandResult(
            exitStatus: 3,
            errorOutput: "seamerge: Seamerge cannot read the request; it may be another version. "
              + "Quit Seamerge, then try again.\n"))
      await app.stop()
    }
  }

  @Test func appThatCannotBeReachedEndsWithThree() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("a.txt", text: Self.conflicted)

      let result = await sandbox.run(
        ["resolve", "a.txt"], command: sandbox.command(connectionTimeout: .zero))

      #expect(result.exitStatus == 3)
    }
  }

  @Test func fileOfARebaseNamesTheOperationItsRolesAndItsProgress() async throws {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))
      let repository = try sandbox.makeRepository("rebase")

      #expect(await sandbox.run(["resolve", "notes.txt"], in: repository).exitStatus == 0)

      let context = try #require(try await app.nextRequest().resolve).context
      #expect(context.operation == .rebase)
      #expect(context.local.role == .rebaseTarget)
      #expect(context.remote.role == .yourCommit)
      #expect(context.rebaseProgress?.commitNumber == 2)
      #expect(context.rebaseProgress?.commitCount == 3)
      await app.stop()
    }
  }
}
