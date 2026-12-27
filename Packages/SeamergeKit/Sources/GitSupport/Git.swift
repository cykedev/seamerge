import Dispatch
public import Foundation
import os

/// Runs the `git` command-line tool.
///
/// Arguments are passed to the process as a list and never through a shell, so paths and names
/// need no quoting. Each command has a time limit; a command that exceeds it gets `SIGTERM`, and
/// `SIGKILL` if it has not ended half a second later.
public struct Git: Sendable {
  private static let logger = Logger(category: "GitSupport")

  /// The `git` executable.
  public let executableURL: URL

  private let environment: [String: String]
  private var timeout: Duration

  /// Creates a runner for the first `git` in an absolute folder of the search path of
  /// `environment`.
  ///
  /// - Parameters:
  ///   - environment: The environment the commands run in, by default the one of the app. Its
  ///     `PATH` decides which `git` runs; relative folders on it do not count, and without a
  ///     `git` on it, `/usr/bin/git` runs.
  ///   - timeout: How long a single command may take.
  public init(
    environment: [String: String] = Git.appEnvironment,
    timeout: Duration = .seconds(2)
  ) {
    self.executableURL = Self.executable(onSearchPath: environment["PATH"])
    self.environment = environment
    self.timeout = timeout
  }

  /// The runner with `timeout` as the time limit of each command.
  public func limited(to timeout: Duration) -> Git {
    var git = self
    git.timeout = timeout
    return git
  }

  /// Runs `git` with the given arguments and returns what it wrote to its standard output.
  ///
  /// The command runs without a terminal: it cannot prompt or start a pager, and it does not
  /// take the optional locks of the repository, so that it never blocks a Git command the user
  /// is running. It runs no file system monitor either, and it neither reaches a remote nor
  /// fetches objects that a partial clone lacks, which would start the transport programs of the
  /// configuration, such as `core.sshCommand`: the configuration of a repository can name any
  /// program, and a repository need not be the user's own.
  ///
  /// - Parameters:
  ///   - arguments: The arguments after `git`.
  ///   - directory: The directory the command runs in, or `nil` for the current directory.
  /// - Throws: ``GitError`` if `git` cannot be started, exceeds the time limit or ends with a
  ///   status other than zero.
  public func run(_ arguments: [String], in directory: URL? = nil) throws(GitError) -> Data {
    try run(
      arguments, in: directory,
      environment: environment.merging(Self.guardingEnvironment, uniquingKeysWith: { $1 }),
      succeedingWith: [0])
  }

  /// The variables that keep a command from blocking on the user, from taking the optional locks
  /// of a repository and from fetching what a partial clone lacks.
  static let guardingEnvironment = [
    "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "GIT_NO_LAZY_FETCH": "1",
  ]

  /// The environment of the runner without any variable of Git, so that neither a repository,
  /// a configuration nor options that an environment hands down reach a command.
  var environmentWithoutGit: [String: String] {
    environment.filter { name, _ in !Self.isVariable(name) }
  }

  /// Runs `git` with `arguments` in `directory` and `environment`, guarded as ``run(_:in:)``
  /// describes, and returns its standard output if it ends with one of `statuses`.
  ///
  /// - Throws: ``GitError`` as ``run(_:in:)`` does, for any other status.
  func run(
    _ arguments: [String], in directory: URL?, environment: [String: String],
    succeedingWith statuses: Set<Int32>
  ) throws(GitError) -> Data {
    let process = Process()
    process.executableURL = executableURL
    process.arguments =
      ["-c", "core.fsmonitor=false", "-c", "protocol.allow=never"] + arguments
    process.currentDirectoryURL = directory
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    let output = PipeReader()
    let errors = PipeReader()
    process.standardOutput = output.pipe
    process.standardError = errors.pipe

    let finished = DispatchGroup()
    let ended = DispatchSemaphore(value: 0)
    finished.enter()
    process.terminationHandler = { _ in
      ended.signal()
      finished.leave()
    }
    do {
      try process.run()
    } catch {
      finished.leave()
      throw .launchFailed(executable: executableURL.path, reason: error.localizedDescription)
    }
    output.readToEnd(in: finished)
    errors.readToEnd(in: finished)

    // The time limit covers reading the output to its end, because children of the process can
    // hold the pipes open after it ended.
    if finished.wait(timeout: .now() + timeout.dispatchInterval) == .timedOut {
      Self.stop(process, ended: ended)
      Self.logger.error(
        "git \(arguments.joined(separator: " ")) timed out after \(String(describing: timeout))")
      throw .timedOut(arguments: arguments)
    }
    guard statuses.contains(process.terminationStatus) else {
      let message = String(decoding: errors.data, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw .failed(arguments: arguments, status: process.terminationStatus, message: message)
    }
    return output.data
  }

  /// Runs `git` and returns its standard output as text without the final line break.
  ///
  /// - Throws: ``GitError`` as ``run(_:in:)`` does.
  func text(_ arguments: [String], in directory: URL? = nil) throws(GitError) -> String {
    var text = String(decoding: try run(arguments, in: directory), as: UTF8.self)
    if text.hasSuffix("\n") { text.removeLast() }
    return text
  }

  /// Stops a process: politely first, so that Git can remove its lock files, and by force if it
  /// has not ended after a short grace period.
  private static func stop(_ process: Process, ended: DispatchSemaphore) {
    let gracePeriod = DispatchTimeInterval.milliseconds(500)
    process.terminate()
    guard ended.wait(timeout: .now() + gracePeriod) == .timedOut else { return }
    kill(process.processIdentifier, SIGKILL)
    if ended.wait(timeout: .now() + gracePeriod) == .timedOut {
      logger.error("git \(process.processIdentifier) did not end after SIGKILL")
    }
  }

  private static func executable(onSearchPath searchPath: String?) -> URL {
    let directories = (searchPath ?? "").split(separator: ":").map(String.init)
    // A relative folder would be looked up from the working directory, which may be the very
    // repository the command looks at, so only absolute folders count.
    for directory in directories where directory.hasPrefix("/") {
      let candidate = URL(filePath: directory, directoryHint: .isDirectory).appending(path: "git")
      if FileManager.default.isExecutableFile(atPath: candidate.path) {
        return candidate
      }
    }
    return URL(filePath: "/usr/bin/git")
  }
}

extension Duration {
  /// The duration as an interval for Dispatch.
  fileprivate var dispatchInterval: DispatchTimeInterval {
    let (seconds, attoseconds) = components
    return .nanoseconds(Int(seconds) * 1_000_000_000 + Int(attoseconds / 1_000_000_000))
  }
}
