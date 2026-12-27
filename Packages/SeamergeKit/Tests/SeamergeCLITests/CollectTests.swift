import Foundation
import GitSupport
import SessionIPC
import Testing

@testable import SeamergeCLI

/// `seamerge diff --collect`: the origin goes with a comparison that may join others, the
/// command ends once the app has the files, and two folders are a directory diff.
@Suite(.timeLimit(.minutes(1)))
struct CollectTests {
  @Test func collectedComparisonEndsWithSuccessOnceTheAppHasTheFiles() async throws {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .accept)
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      var environment = sandbox.environment
      environment["GIT_DIFF_PATH_COUNTER"] = "2"
      environment["GIT_DIFF_PATH_TOTAL"] = "3"

      let result = await sandbox.command().run(
        ["diff", "--collect", "--path", "new.txt", "old.txt", "new.txt"],
        standardInput: StandardInput(.nullDevice), workingDirectory: sandbox.directory,
        environment: environment)

      #expect(result.exitStatus == 0, "\(result)")
      let diff = try #require(try await app.nextRequest().diff)
      let origin = try #require(diff.origin)
      #expect(
        origin.repository == sandbox.directory.standardizedFileURL.path(percentEncoded: false))
      #expect(
        origin.run
          == ProcessRun.difftoolRun().map {
            SessionRequest.Run(processID: $0.processID, startTime: $0.startTime)
          })
      #expect(diff.context.filePosition == SessionRequest.FilePosition(number: 2, count: 3))
      await app.stop()
    }
  }

  /// A run of one file, and calls that Git does not number, as from a shell that runs many.
  @Test(arguments: [
    (["diff", "old.txt", "new.txt"], "3"), (["diff", "--collect", "old.txt", "new.txt"], "1"),
    (["diff", "--collect", "old.txt", "new.txt"], nil),
  ])
  func comparisonThatCannotJoinOthersWaitsAsBefore(arguments: [String], total: String?)
    async throws
  {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.cancelled))
      try sandbox.makeFile("old.txt")
      try sandbox.makeFile("new.txt")
      var environment = sandbox.environment
      if let total {
        environment["GIT_DIFF_PATH_COUNTER"] = "1"
        environment["GIT_DIFF_PATH_TOTAL"] = total
      }

      let result = await sandbox.command().run(
        arguments, standardInput: StandardInput(.nullDevice), workingDirectory: sandbox.directory,
        environment: environment)

      #expect(result.exitStatus == 1)
      #expect(try #require(try await app.nextRequest().diff).origin == nil)
      await app.stop()
    }
  }

  /// Git passes the folders of its directory diff with `--collect` and an empty path, Tower
  /// with `--collect` alone, a setup made before `--collect` with `--path`; two folders named
  /// without either are the user's.
  @Test(arguments: [
    (["diff", "--collect", "--path", "", "--", "left", "right"], true),
    (["diff", "--collect", "--", "left", "right"], true),
    (["diff", "--path", "", "--", "left", "right"], true),
    (["diff", "--", "left", "right"], false), (["left", "right"], false),
  ])
  func twoFoldersAreADirectoryDiff(arguments: [String], isFromGit: Bool) async throws {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))
      try sandbox.makeFile("left/a.txt")
      try sandbox.makeFile("right/a.txt")

      let result = await sandbox.run(arguments)

      #expect(result.exitStatus == 0, "\(result)")
      guard case .folders(let folders) = try await app.nextRequest() else {
        Issue.record("The folders were not sent as a directory diff")
        return
      }
      #expect(folders.left.lastPathComponent == "left")
      #expect(folders.right.lastPathComponent == "right")
      #expect(folders.isFromGit == isFromGit)
      #expect(folders.leftLabel == nil)
      #expect(folders.rightLabel == nil)
      await app.stop()
    }
  }

  /// Mercurial passes two folders with the names of their sides, as its `diffargs` give them;
  /// the names go along as given, and a name left out stays unset.
  @Test(arguments: [
    (
      ["diff", "--label-left", "Last release", "--label-right", "Working copy"],
      "Last release" as String?, "Working copy" as String?
    ),
    (["diff", "--label-right", "after"], nil, "after"),
  ])
  func namesOfTheSidesOfTwoFoldersGoToTheApp(
    options: [String], left: String?, right: String?
  ) async throws {
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))
      try sandbox.makeFile("left/a.txt")
      try sandbox.makeFile("right/a.txt")

      let result = await sandbox.run(options + ["left", "right"])

      #expect(result.exitStatus == 0, "\(result)")
      guard case .folders(let folders) = try await app.nextRequest() else {
        Issue.record("The folders were not sent as a directory diff")
        return
      }
      #expect(folders.leftLabel == left)
      #expect(folders.rightLabel == right)
      #expect(!folders.isFromGit)
      await app.stop()
    }
  }

  /// A folder that the command cannot read, which the app might read in its place, ends the
  /// command before the app hears of it, whether Git or the user names it.
  @Test(arguments: [["diff", "--collect", "--"], ["diff", "--"]])
  func folderThatCannotBeReadEndsWithTwo(options: [String]) async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("left/a.txt")
      try sandbox.makeFile("closed/a.txt")
      let closed = sandbox.directory.appending(path: "closed")

      let result = try await Self.withoutPermissions(at: closed) {
        await sandbox.run(options + ["left", "closed"], command: Self.commandWithoutApp(sandbox))
      }

      #expect(result.exitStatus == 2, "\(result)")
      #expect(result.errorOutput.contains("Cannot read '"))
      #expect(result.errorOutput.contains("/closed'. Check its permissions."))
    }
  }

  /// The folders of a directory diff hold files that Git just wrote; one that the command cannot
  /// read, at any depth, is none of them.
  @Test(arguments: ["right/sub", "right/sub/a.txt"])
  func directoryDiffWithAnEntryThatCannotBeReadEndsWithTwo(path: String) async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("left/a.txt")
      try sandbox.makeFile("right/sub/a.txt")

      let result = try await Self.withoutPermissions(at: sandbox.directory.appending(path: path)) {
        await sandbox.run(
          ["diff", "--collect", "--", "left", "right"], command: Self.commandWithoutApp(sandbox))
      }

      #expect(result.exitStatus == 2, "\(result)")
      #expect(result.errorOutput.contains("/\(path)'. Check its permissions."))
    }
  }

  /// A repository may name any folder as its working tree, so a link into it counts only where
  /// the command can read the file it leads to.
  @Test func directoryDiffWithALinkToAFileThatCannotBeReadEndsWithTwo() async throws {
    try await withSandbox { sandbox in
      let repository = sandbox.directory.appending(path: "repository")
      try sandbox.makeFile("repository/readme.txt")
      let secret = try sandbox.makeFile("elsewhere/secret.txt")
      _ = try sandbox.git.run(["init", "--quiet"], in: repository)
      _ = try sandbox.git.run(
        ["config", "core.worktree", sandbox.directory.appending(path: "elsewhere").path],
        in: repository)
      try sandbox.makeFile("left/a.txt")
      try sandbox.makeFile("right/a.txt")
      try FileManager.default.createSymbolicLink(
        at: sandbox.directory.appending(path: "right/secret.txt"), withDestinationURL: secret)
      let folders = ["left", "right"].map { sandbox.directory.appending(path: $0).path }

      let result = try await Self.withoutPermissions(at: secret) {
        await sandbox.run(
          ["diff", "--collect", "--"] + folders, in: repository,
          command: Self.commandWithoutApp(sandbox))
      }

      #expect(result.exitStatus == 2, "\(result)")
      #expect(result.errorOutput.contains("/elsewhere/secret.txt'. Check its permissions."))
    }
  }

  /// The paths the app opens for its caches hold no link, since it follows none in them.
  ///
  /// A link that leads nowhere, as Git leaves for a file that is gone, does not matter.
  @Test func pathsForTheCachesOfTheAppHoldNoLink() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("real/left/a.txt")
      try sandbox.makeFile("real/right/a.txt")
      try FileManager.default.createSymbolicLink(
        atPath: sandbox.directory.appending(path: "real/right/gone.txt").path,
        withDestinationPath: "nowhere")
      try FileManager.default.createSymbolicLink(
        atPath: sandbox.directory.appending(path: "alias").path, withDestinationPath: "real")
      let real = try #require(realpath(sandbox.directory.appending(path: "real").path, nil))
      defer { free(real) }
      let top = URL(filePath: String(cString: real)).standardizedFileURL.path
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))

      let ofFolders = await sandbox.run(["diff", "--collect", "--", "alias/left", "alias/right"])

      #expect(ofFolders.exitStatus == 0, "\(ofFolders)")
      guard case .folders(let folders) = try await app.nextRequest() else {
        Issue.record("The folders were not sent as a directory diff")
        return
      }
      #expect(Self.path(of: folders.left) == top + "/left")
      #expect(Self.path(of: folders.right) == top + "/right")

      var environment = sandbox.environment
      environment["GIT_DIFF_PATH_COUNTER"] = "1"
      environment["GIT_DIFF_PATH_TOTAL"] = "2"
      _ = await sandbox.command().run(
        ["diff", "--collect", "--path", "a.txt", "alias/left/a.txt", "alias/right/a.txt"],
        standardInput: StandardInput(.nullDevice), workingDirectory: sandbox.directory,
        environment: environment)

      let diff = try #require(try await app.nextRequest().diff)
      #expect(Self.path(of: diff.left) == top + "/left/a.txt")
      #expect(Self.path(of: diff.right) == top + "/right/a.txt")
      await app.stop()
    }
  }

  /// The app asks Git which files moved only among those it is told of: the files that only one
  /// folder has, itself or behind a link, up to as many as Git is asked about.
  @Test(arguments: [2, FileCheck.checkedFileLimit])
  func filesThatMayHaveMovedGoAlongUpToALimit(linkCount: Int) async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("left/changed.txt")
      try sandbox.makeFile("left/gone.txt")
      try sandbox.makeFile("right/plain.txt")
      let names = (1...linkCount).map { "new-\($0).txt" }
      for name in names + ["changed.txt"] {
        try FileManager.default.createSymbolicLink(
          at: sandbox.directory.appending(path: "right/\(name)"),
          withDestinationURL: try sandbox.makeFile("tree/\(name)"))
      }
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))

      let result = await sandbox.run(["diff", "--collect", "--", "left", "right"])

      #expect(result.exitStatus == 0, "\(result)")
      guard case .folders(let folders) = try await app.nextRequest() else {
        Issue.record("The folders were not sent as a directory diff")
        return
      }
      let expected = (["left/gone.txt", "right/plain.txt"] + names.map { "tree/\($0)" }).map {
        sandbox.directory.appending(path: $0).standardizedFileURL.path
      }
      // The right folder has one file besides those behind links.
      #expect(
        folders.checkedFiles.map { Set($0.map(\.path)) }
          == (linkCount < FileCheck.checkedFileLimit ? Set(expected) : nil))
      await app.stop()
    }
  }

  /// A file that both folders have did not move, so the command neither opens it, which takes
  /// time on a slow volume, nor names it; the app shows it and copies it nowhere.
  @Test(arguments: ["right/both.txt", "tree/linked.txt"])
  func fileThatBothFoldersHaveIsNeitherOpenedNorNamed(path: String) async throws {
    try await withSandbox { sandbox in
      for name in ["left/both.txt", "right/both.txt", "left/linked.txt", "tree/linked.txt"] {
        try sandbox.makeFile(name)
      }
      try FileManager.default.createSymbolicLink(
        at: sandbox.directory.appending(path: "right/linked.txt"),
        withDestinationURL: sandbox.directory.appending(path: "tree/linked.txt"))
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))

      let result = try await Self.withoutPermissions(at: sandbox.directory.appending(path: path)) {
        await sandbox.run(["diff", "--collect", "--", "left", "right"])
      }

      try #require(result.exitStatus == 0, "\(result)")
      guard case .folders(let folders) = try await app.nextRequest() else {
        Issue.record("The folders were not sent as a directory diff")
        return
      }
      #expect(folders.checkedFiles == [])
      await app.stop()
    }
  }

  /// The check opens the file at the path it hands over, after resolving the links in it: were a
  /// link redirected since the first look at the file, this is what tells.
  @Test func pathWithoutLinksIsHandedOverOnlyForAFileThatCanBeOpened() async throws {
    try await withSandbox { sandbox in
      let file = try sandbox.makeFile("secret.txt")
      let link = sandbox.directory.appending(path: "link.txt")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
      #expect(try FileCheck.linkFreeFile(link).path == file.standardizedFileURL.path)

      try await Self.withoutPermissions(at: file) {
        _ = #expect(throws: CommandError.self) { try FileCheck.linkFreeFile(link) }
      }
    }
  }

  @Test func folderBesideAFileEndsWithTwo() async throws {
    try await withSandbox { sandbox in
      try sandbox.makeFile("left/a.txt")
      try sandbox.makeFile("a.txt")

      let result = await sandbox.run(["diff", "--collect", "left", "a.txt"])

      #expect(result.exitStatus == 2)
    }
  }

  @Test func runOfTheToolIsTheClosestProcessThatIsNotAShell() throws {
    let shell = Process()
    shell.executableURL = URL(filePath: "/bin/sh")
    let pipe = Pipe()
    shell.standardInput = pipe
    try shell.run()
    defer {
      shell.terminate()
      shell.waitUntilExit()
    }

    let run = try #require(ProcessRun.difftoolRun(above: shell.processIdentifier))

    #expect(run.processID == getpid())
    #expect(run.isRunning)
    #expect(ProcessRun(processID: run.processID, startTime: run.startTime - 1).isRunning == false)
  }

  /// A command that finds no app soon, for calls that end before they need one.
  private static func commandWithoutApp(_ sandbox: Sandbox) -> SeamergeCommand {
    sandbox.command(connectionTimeout: .zero)
  }

  /// Runs `body` while no one may read the item at `url`.
  private static func withoutPermissions<Result>(
    at url: URL, _ body: () async throws -> Result
  ) async throws -> Result {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let permissions = try #require(attributes[.posixPermissions])
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
    defer {
      #expect(throws: Never.self) {
        try FileManager.default.setAttributes(
          [.posixPermissions: permissions], ofItemAtPath: url.path)
      }
    }
    return try await body()
  }

  /// The path of `url` as it was sent, without the trailing slash of a folder.
  private static func path(of url: URL) -> String {
    let path = url.path(percentEncoded: false)
    return path.hasSuffix("/") ? String(path.dropLast()) : path
  }
}
