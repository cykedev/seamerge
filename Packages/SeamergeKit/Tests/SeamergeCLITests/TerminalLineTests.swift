import Foundation
import SessionIPC
import Testing

@testable import SeamergeCLI

/// Every line on standard error that shows text from elsewhere, such as an argument, a path, the
/// name of a file or the reason the system gives, shows it without the characters that act on the
/// terminal, and otherwise word for word as it always was.
@Suite("Lines on the terminal", .timeLimit(.minutes(1)))
struct TerminalLineTests {
  /// A name a file may well have after an archive was unpacked: escape sequences that set the
  /// title and clear the screen, a bell, a control character of eight bits, marks of the
  /// direction of text, line and paragraph separators, breaks of the line, a tab and a delete.
  static let actingName =
    "x\u{1B}]0;title\u{07}\u{1B}[2J\u{9B}31m\u{202E}\u{200B}\u{2028}\u{2029}\r\n\ty\u{7F}z"

  /// ``actingName`` as the line shows it.
  static let shownActingName = "x?]0;title??[2J?31m???????y?z"

  /// A name without any such character.
  static let plainName = "Plain name.txt"

  /// A line that shows text from elsewhere, with the way to make the command write it.
  enum Line: String, CaseIterable, Sendable {
    case unknownOption, unknownOptionOrFile, unexpectedArgument, fileNotFound,
      folderInsteadOfFile, fileNotReadable, notARegularFile, outputFolderNotFound,
      unreadablePatch, malformedConflictMarkers, noConflictMarkers, socketPathTooLong,
      appNotOpened, resolveHint

    /// Runs the command in `sandbox` so that it writes this line about `name`, and returns what
    /// it ends with, and the line it is to write, made with `shown` in place of `name`.
    func run(
      naming name: String, shownAs shown: String, in sandbox: Sandbox
    ) async throws -> (result: CommandResult, expected: CommandResult) {
      let directory = sandbox.directory.path
      try sandbox.makeFile("a.txt")
      let merge = ["merge", "--local", "a.txt", "--remote", "a.txt", "--output"]
      func failure(_ message: String) -> CommandResult {
        CommandResult(exitStatus: 2, errorOutput: "seamerge: \(message)\n")
      }
      switch self {
      case .unknownOption:
        return (
          await sandbox.run(["merge", "-" + name]),
          failure("Unknown option '-\(shown)'. See 'seamerge --help'.")
        )
      case .unknownOptionOrFile:
        return (
          await sandbox.run(["diff", "-" + name, "a.txt", "a.txt"]),
          failure(
            "Unknown option '-\(shown)'. Put '--' before a file whose name starts with '-', "
              + "or see 'seamerge --help'.")
        )
      case .unexpectedArgument:
        return (
          await sandbox.run(["a.txt", "a.txt", name]),
          failure("Unexpected argument '\(shown)'. See 'seamerge --help'.")
        )
      case .fileNotFound:
        return (
          await sandbox.run(["a.txt", name]),
          failure("Cannot find '\(directory)/\(shown)'. Check the path.")
        )
      case .folderInsteadOfFile:
        try FileManager.default.createDirectory(
          at: sandbox.directory.appending(path: name, directoryHint: .isDirectory),
          withIntermediateDirectories: false)
        return (
          await sandbox.run(["a.txt", name]),
          failure("'\(directory)/\(shown)' is a folder. Name a file instead.")
        )
      case .fileNotReadable:
        let file = try sandbox.makeFile(name)
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: file.path)
        return (
          await sandbox.run(["a.txt", name]),
          failure("Cannot read '\(directory)/\(shown)'. Check its permissions.")
        )
      case .notARegularFile:
        try #require(mkfifo(sandbox.directory.appending(path: name).path, 0o600) == 0)
        return (
          await sandbox.run(["a.txt", name]),
          failure(
            "'\(directory)/\(shown)' is not a file Seamerge can open, such as a pipe or a device. "
              + "Write its content to a file, then name that file.")
        )
      case .outputFolderNotFound:
        return (
          await sandbox.run(merge + [name + "/result.txt"]),
          failure(
            "Cannot find the folder to save '\(directory)/\(shown)/result.txt' in. Check the path.")
        )
      case .unreadablePatch:
        try sandbox.makeFile(name, text: "diff --combined x\n")
        let command = sandbox.command(launcher: AppThatCannotStart(), connectionTimeout: .zero)
        return (
          await sandbox.run(["patch", name], command: command),
          failure(
            "Cannot read '\(shown)': line 1 starts a combined diff of a merge, which Seamerge "
              + "cannot show. Compare with one parent instead, such as with 'git diff HEAD^1'.")
        )
      case .malformedConflictMarkers:
        try sandbox.makeFile(name, text: "u\n<<<<<<< ours\nb\n>>>>>>> theirs\n")
        return (
          await sandbox.run(["resolve", name], command: sandbox.command(launcher: Unopened())),
          failure(
            "Cannot read the conflict markers in '\(directory)/\(shown)': line 4 closes a "
              + "conflict that has no line =======. Fix the markers in an editor, then try again.")
        )
      case .noConflictMarkers:
        try sandbox.makeFile(name, text: "plain\n")
        return (
          await sandbox.run(["resolve", name], command: sandbox.command(launcher: Unopened())),
          CommandResult(
            exitStatus: 0,
            errorOutput:
              "seamerge: '\(directory)/\(shown)' has no conflict markers. Nothing to resolve.\n")
        )
      case .socketPathTooLong:
        let socket = String(repeating: "s", count: 100) + name
        let command = SeamergeCommand(
          version: "1.2.3", appLauncher: AppAlreadyRunning(),
          client: SessionClient(socketURL: URL(filePath: "/tmp/" + socket)))
        return (
          await sandbox.run(merge + ["a.txt"], command: command),
          CommandResult(
            exitStatus: 3,
            errorOutput: "seamerge: Cannot connect to Seamerge: the path of its socket, '/tmp/"
              + String(repeating: "s", count: 100) + shown + "', is longer than macOS allows. "
              + "This is a bug in Seamerge; please report it.\n")
        )
      case .resolveHint:
        try sandbox.makeFile(name, text: "u\n<<<<<<< ours\nb\n=======\na\n>>>>>>> theirs\n")
        // The hint names the file as a word for the shell, which a question mark is not.
        let hint =
          name == shown
          ? " '\(name)' has conflict markers; to resolve them, run: seamerge resolve '\(name)'"
          : " See 'seamerge --help'."
        return (
          await sandbox.run([name], command: sandbox.command(launcher: Unopened())),
          failure("Name a second file to compare." + hint)
        )
      case .appNotOpened:
        let launcher = AppThatCannotStart(reason: "The application \(name) is damaged.")
        let command = sandbox.command(launcher: launcher)
        return (
          await sandbox.run(["a.txt", "a.txt"], command: command),
          CommandResult(
            exitStatus: 3,
            errorOutput: "seamerge: Cannot open Seamerge (The application \(shown) is damaged). "
              + "Open it once from the Finder, then try again.\n")
        )
      }
    }
  }

  /// Without a character that acts on the terminal, the line is word for word what it was.
  @Test(arguments: Line.allCases)
  func lineShowsPlainTextAsItIs(line: Line) async throws {
    try await withSandbox { sandbox in
      let (result, expected) = try await line.run(
        naming: Self.plainName, shownAs: Self.plainName, in: sandbox)
      #expect(result == expected)
    }
  }

  /// Every character that acts on the terminal becomes a question mark; the line ends with its
  /// break and holds no other, and the exit status stays.
  @Test(arguments: Line.allCases)
  func charactersThatActOnTheTerminalNeverReachIt(line: Line) async throws {
    try await withSandbox { sandbox in
      let (result, expected) = try await line.run(
        naming: Self.actingName, shownAs: Self.shownActingName, in: sandbox)
      #expect(result == expected)
      #expect(result.errorOutput.hasSuffix("\n"))
      #expect(!result.errorOutput.dropLast().unicodeScalars.contains(where: Self.actsOnTheTerminal))
    }
  }

  /// The lines whose text from elsewhere no call of the command can set from outside: the reason
  /// the system gives for standard input, and the paths of the socket that only the app makes.
  @Test(arguments: [
    CommandError.standardInputNotReadable(reason: TerminalLineTests.actingName),
    .connectionNotPossible(reason: TerminalLineTests.actingName),
    .socketFolderNotPrivate(path: "/tmp/" + TerminalLineTests.actingName),
  ])
  func linesOfTheSystemAndTheSocketShowNoCharacterThatActsOnTheTerminal(error: CommandError) {
    let line = CommandResult.errorLine(error.message)
    #expect(line.contains(Self.shownActingName))
    #expect(!line.dropLast().unicodeScalars.contains(where: Self.actsOnTheTerminal))
  }

  /// The rule of the command, restated: control and format characters, and line and paragraph
  /// separators.
  private static func actsOnTheTerminal(_ scalar: Unicode.Scalar) -> Bool {
    [.control, .format, .lineSeparator, .paragraphSeparator].contains(
      scalar.properties.generalCategory)
  }
}

/// A launcher that records an issue if the command opens the app.
private struct Unopened: AppLauncher {
  func openApp() async throws {
    Issue.record("The command opened the app")
  }

  func waitUntilAppQuits(within timeout: Duration) async -> Bool { true }
}
