package import Foundation
package import GitSupport
import Testing

/// A repository in a scenario of `Scripts/make-test-repo.sh`, in a temporary folder of its own
/// that goes with the value, and what `git difftool` hands a tool in it.
///
/// Git reads a configuration of its own and none of the user's.
package final class ScenarioRepository {
  /// What `git difftool` handed the tool in one call: the folder it ran the tool in, the path
  /// it gave, and copies of both sides, which Git deletes once the call ends, along with the
  /// later side as Git named it.
  package struct Call {
    /// The folder Git started the tool in, the top of the working tree.
    package var workingDirectory: URL

    /// The path Git passed as `MERGED`.
    package var path: String

    /// A copy of the earlier side, a file or a folder.
    package var left: URL

    /// A copy of the later side, a file or a folder; links stay links.
    package var right: URL

    /// The later side as Git passed it, relative to the working directory or absolute.
    package var rightAsPassed: String

    /// The files that the helper opens and names: those that only one of the two folders has, or
    /// that a link which only one has leads to.
    package func checkedFiles() throws -> [URL] {
      try [(left, right), (right, left)].flatMap { folder, other in
        try FileManager.default.subpathsOfDirectory(atPath: folder.path)
          .filter { path in
            var status = stat()
            return lstat(other.appending(path: path).path, &status) != 0
          }
          .map { folder.appending(path: $0).resolvingSymlinksInPath() }
      }
    }
  }

  /// The folder that holds the repository and the copies.
  package let folder: URL

  /// The top of the working tree.
  package let repository: URL

  /// Runs Git with the configuration of the folder.
  package let git: Git

  private let environment: [String: String]

  /// Creates the repository of `scenario`.
  package init(_ scenario: String) throws {
    folder = FileManager.default.temporaryDirectory.appending(
      path: "ScenarioRepository-\(UUID().uuidString)", directoryHint: .isDirectory)
    repository = folder.appending(path: "repository", directoryHint: .isDirectory)
    let home = folder.appending(path: "home", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
    environment["HOME"] = home.path
    environment["GIT_CONFIG_NOSYSTEM"] = "1"
    environment["GIT_CONFIG_GLOBAL"] = home.appending(path: ".gitconfig").path
    self.environment = environment
    git = Git(environment: environment, timeout: .seconds(30))
    let result = try Self.run(
      Self.script, arguments: [repository.path, scenario], environment: environment)
    try #require(result.status == 0, "make-test-repo.sh \(scenario): \(result.output)")
  }

  deinit {
    #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) }
  }

  /// Runs `git difftool` with `arguments` in `directory`, by default the top of the working
  /// tree, and a tool that copies what Git hands it, and returns the calls in the order Git made
  /// them; Git ends with `status`, as `--no-index` ends with 1 where the files differ.
  package func difftool(
    _ arguments: [String], in directory: URL? = nil, endingWith status: Int32 = 0
  ) throws -> [Call] {
    let calls = folder.appending(path: "calls-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: calls, withIntermediateDirectories: true)
    let tool = folder.appending(path: "capture.sh")
    try Data(
      """
      #!/bin/sh
      call="\(calls.path)/$(ls "\(calls.path)" | wc -l | tr -d ' ')"
      mkdir -p "$call"
      printf '%s\\n%s\\n%s\\n' "$PWD" "$1" "$3" > "$call/info"
      cp -R "$2" "$call/left"
      cp -R "$3" "$call/right"

      """.utf8
    ).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    _ = try git.run(
      [
        "config", "--global", "difftool.capture.cmd",
        "'\(tool.path)' \"$MERGED\" \"$LOCAL\" \"$REMOTE\"",
      ])
    let result = try Self.run(
      git.executableURL, arguments: ["difftool", "-y", "-t", "capture"] + arguments,
      environment: environment, in: directory ?? repository)
    try #require(result.status == status, "git difftool \(arguments): \(result.output)")
    let names = try FileManager.default.contentsOfDirectory(atPath: calls.path)
    return try names.sorted { Int($0) ?? 0 < Int($1) ?? 0 }.map { name in
      let call = calls.appending(path: name, directoryHint: .isDirectory)
      let info = try String(contentsOf: call.appending(path: "info"), encoding: .utf8)
        .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
      return Call(
        workingDirectory: URL(filePath: info[0], directoryHint: .isDirectory), path: info[1],
        left: call.appending(path: "left"), right: call.appending(path: "right"),
        rightAsPassed: info[2])
    }
  }

  private static func run(
    _ executable: URL, arguments: [String], environment: [String: String], in directory: URL? = nil
  ) throws -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = environment
    process.currentDirectoryURL = directory
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: output, as: UTF8.self))
  }

  private static let script: URL = {
    var directory = URL(filePath: #filePath).deletingLastPathComponent()
    while !FileManager.default.fileExists(
      atPath: directory.appending(path: "Scripts/make-test-repo.sh").path)
    {
      precondition(directory.path != "/", "Scripts/make-test-repo.sh not found above the tests")
      directory.deleteLastPathComponent()
    }
    return directory.appending(path: "Scripts/make-test-repo.sh")
  }()
}
