import ChildProcessTestSupport
import Darwin
import Foundation
import GitSupport
import Testing

/// Finding `git` without starting the stand-in of the developer tools, and the environment it
/// runs in unless told otherwise.
struct GitInstallationTests {
  @Test func gitOnTheSearchPathIsInstalled() throws {
    try withSandbox { sandbox in
      let git = try sandbox.makeExecutable("git", script: "exit 0")

      let found = Git.installed(environment: ["PATH": git.deletingLastPathComponent().path])

      #expect(found?.executableURL == git)
    }
  }

  @Test func standInWithoutDeveloperToolsIsNotInstalled() throws {
    try withSandbox { sandbox in
      let found = Git.installed(environment: ["PATH": "", "DEVELOPER_DIR": sandbox.directory.path])

      #expect(found == nil)
    }
  }

  @Test func standInWithDeveloperToolsIsInstalled() throws {
    try withSandbox { sandbox in
      _ = try sandbox.makeExecutable("git", in: "Developer/usr/bin", script: "exit 0")
      let developer = sandbox.directory.appending(path: "Developer").path

      let found = Git.installed(environment: ["PATH": "", "DEVELOPER_DIR": developer])

      #expect(found?.executableURL == URL(filePath: "/usr/bin/git"))
    }
  }

  /// The app inherits the variables of the command of Git that started it, which name another
  /// repository than that of a file opened later.
  @Test(.inAChildProcess, .timeLimit(.minutes(1))) func inheritedRepositoryDoesNotCount()
    async throws
  {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "GitSupport-\(UUID().uuidString)", directoryHint: .isDirectory)
    let sandbox = Sandbox(directory: directory)
    try FileManager.default.createDirectory(
      at: directory.appending(path: "home"), withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let rebase = try sandbox.makeRepository("rebase")
    let merge = try sandbox.makeRepository("merge")

    await #expect(processExitsWith: .success) {
      [
        home = directory.appending(path: "home").path as String, rebase = rebase.path as String,
        merge = merge.path as String
      ] in
      setenv("HOME", home, 1)
      setenv("GIT_DIR", merge + "/.git", 1)
      setenv("GIT_WORK_TREE", merge, 1)
      setenv("GIT_INDEX_FILE", merge + "/.git/index", 1)

      let folder = URL(filePath: rebase)
      let context = GitContext.detect(
        workingDirectory: folder, mergedFile: folder.appending(path: "notes.txt"),
        git: Git.installed(timeout: .seconds(10)))

      #expect(context.operation == .rebase)
      #expect(context.local.role == .rebaseTarget)
      #expect(context.rebaseProgress?.commitCount == 3)
    }
  }
}
