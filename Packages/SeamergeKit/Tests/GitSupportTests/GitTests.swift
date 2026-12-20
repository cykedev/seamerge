import Foundation
import GitSupport
import Testing

@Suite(.timeLimit(.minutes(1)))
struct GitTests {
  /// The arguments follow those that turn off the file system monitor and every transport, and
  /// fetching the objects a partial clone lacks is turned off as well.
  @Test func argumentsReachTheProcessUnchangedAfterTheGuards() throws {
    try withSandbox { sandbox in
      let bin = try sandbox.makeExecutable(
        "git", script: #"printf '%s\n' "$@" "lazy fetch $GIT_NO_LAZY_FETCH""#
      )
      .deletingLastPathComponent()
      let git = Git(
        environment: sandbox.environment.merging(["PATH": bin.path]) { $1 }, timeout: .seconds(10))
      let arguments = ["$HOME", "a b", "it's", #""quoted""#, "; exit 3", "`id`", "*"]

      let output = try git.run(arguments)

      #expect(
        String(decoding: output, as: UTF8.self)
          == (["-c", "core.fsmonitor=false", "-c", "protocol.allow=never"] + arguments
          + ["lazy fetch 1"]).joined(separator: "\n") + "\n")
    }
  }

  /// The configuration of a repository may name any program as its file system monitor, which
  /// Git runs for the commands that look at the working tree; none runs.
  @Test func fileSystemMonitorOfTheRepositoryDoesNotRun() throws {
    try withSandbox { sandbox in
      let repository = try sandbox.makeRepository("diff")
      let ran = sandbox.directory.appending(path: "monitor-ran")
      let monitor = try sandbox.makeExecutable("monitor", script: "touch '\(ran.path)'; exit 1")
      let git = sandbox.git()
      _ = try git.run(["config", "core.fsmonitor", monitor.path], in: repository)

      _ = try git.run(["diff", "--name-only"], in: repository)
      _ = try git.run(["ls-files", "--unmerged"], in: repository)

      #expect(!FileManager.default.fileExists(atPath: ran.path))
    }
  }

  @Test func commandRunsInTheGivenDirectory() throws {
    try withSandbox { sandbox in
      let repository = try sandbox.makeRepository("diff")

      let output = try sandbox.git().run(["rev-parse", "--show-toplevel"], in: repository)

      let top = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines)
      #expect(
        URL(filePath: top).resolvingSymlinksInPath().path
          == repository.resolvingSymlinksInPath().path)
    }
  }

  @Test func failureReportsTheStatusAndTheMessage() throws {
    try withSandbox { sandbox in
      #expect {
        try sandbox.git().run(["rev-parse", "--absolute-git-dir"], in: sandbox.directory)
      } throws: { error in
        guard case .failed(let arguments, let status, let message) = error as? GitError else {
          return false
        }
        return arguments == ["rev-parse", "--absolute-git-dir"] && status == 128
          && !message.isEmpty && !message.hasSuffix("\n")
      }
    }
  }

  @Test func outputLargerThanAPipeIsReadCompletely() throws {
    try withSandbox { sandbox in
      let bin = try sandbox.makeExecutable("git", script: "exec /usr/bin/head -c 1000000 /dev/zero")
        .deletingLastPathComponent()
      let git = Git(
        environment: sandbox.environment.merging(["PATH": bin.path]) { $1 }, timeout: .seconds(10))

      #expect(try git.run([]).count == 1_000_000)
    }
  }

  @Test func commandThatExceedsTheTimeLimitIsStopped() throws {
    try withSandbox { sandbox in
      let bin = try sandbox.makeExecutable("git", script: "exec /bin/sleep 30")
        .deletingLastPathComponent()
      let environment = sandbox.environment.merging(["PATH": bin.path]) { $1 }
      let git = Git(environment: environment, timeout: .milliseconds(200))
      let start = ContinuousClock.now

      #expect(throws: GitError.timedOut(arguments: ["status"])) { try git.run(["status"]) }
      #expect(ContinuousClock.now - start < .seconds(5))
    }
  }

  @Test func commandThatIgnoresTerminationIsKilled() async throws {
    var pid: pid_t = 0
    try withSandbox { sandbox in
      let pidFile = sandbox.directory.appending(path: "pid")
      // The script ignores SIGTERM before it reports its pid, and the time limit leaves it
      // enough time to get there under load; otherwise SIGTERM could end it early. It would
      // sleep past the time limit of the suite, so only SIGKILL ends it in time.
      let bin = try sandbox.makeExecutable(
        "git", script: "trap '' TERM; echo $$ > '\(pidFile.path)'; exec /bin/sleep 120"
      ).deletingLastPathComponent()
      let environment = sandbox.environment.merging(["PATH": bin.path]) { $1 }
      let git = Git(environment: environment, timeout: .seconds(3))
      let start = ContinuousClock.now

      #expect(throws: GitError.timedOut(arguments: ["status"])) { try git.run(["status"]) }

      #expect(ContinuousClock.now - start < .seconds(7))
      let pidText = try String(contentsOf: pidFile, encoding: .utf8)
      pid = try #require(Int32(pidText.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
    // The killed script is gone once the system has reaped it, which may take a moment longer
    // than `Git` waits; one that stays keeps the test here until the time limit of the suite.
    while kill(pid, 0) != -1 || errno != ESRCH {
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  @Test func firstGitOnTheSearchPathRuns() throws {
    try withSandbox { sandbox in
      let empty = sandbox.directory.appending(path: "empty", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
      let first = try sandbox.makeExecutable("git", in: "first", script: "echo first")
      _ = try sandbox.makeExecutable("git", in: "second", script: "echo second")
      let second = sandbox.directory.appending(path: "second")
      let searchPath = [empty.path, first.deletingLastPathComponent().path, second.path]

      let git = Git(environment: ["PATH": searchPath.joined(separator: ":")])

      #expect(git.executableURL == first)
    }
  }

  /// A relative folder on the search path, which the working directory would decide, is passed
  /// over, however it is written.
  @Test func gitInARelativeFolderOfTheSearchPathDoesNotRun() throws {
    try withSandbox { sandbox in
      let planted = try sandbox.makeExecutable("git", in: "repository", script: "echo planted")
      let absolute = try sandbox.makeExecutable("git", in: "tools", script: "echo tools")
      let folders = FileManager.default.currentDirectoryPath.split(separator: "/")
      let relative =
        String(repeating: "../", count: folders.count)
        + planted.deletingLastPathComponent().path(percentEncoded: false).dropFirst()

      let git = Git(environment: [
        "PATH": [".", relative, absolute.deletingLastPathComponent().path].joined(separator: ":")
      ])

      #expect(FileManager.default.isExecutableFile(atPath: relative + "/git"))
      #expect(git.executableURL == absolute)
    }
  }

  @Test func withoutGitOnTheSearchPathTheSystemGitRuns() {
    #expect(
      Git(environment: ["PATH": "/nonexistent"]).executableURL == URL(filePath: "/usr/bin/git"))
    #expect(Git(environment: [:]).executableURL == URL(filePath: "/usr/bin/git"))
  }
}
