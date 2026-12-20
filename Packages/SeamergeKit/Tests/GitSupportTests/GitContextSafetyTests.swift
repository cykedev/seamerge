import Foundation
import GitSupport
import Testing

/// What Git is doing is found out without running the programs that the configuration of the
/// repository names for filters, diffs, text conversion, the file system monitor, the pager and
/// the transport of a remote, so that a file from a repository of someone else can be dropped on
/// the app.
struct GitContextSafetyTests {
  /// A repository in the middle of a merge runs none of the programs that its configuration names.
  ///
  /// It names one at every place that Git might run one while it reads: a clean filter for every
  /// file, an external diff, a text conversion, a file system monitor and a pager. Each program
  /// leaves a file behind.
  @Test func findingOutWhatGitIsDoingRunsNoProgramOfTheRepository() throws {
    try withSandbox { sandbox in
      let repository = try sandbox.makeRepository("many")
      let traces = sandbox.directory.appending(path: "traces", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: traces, withIntermediateDirectories: true)
      let git = sandbox.git()
      for name in ["filter", "diff", "textconv", "fsmonitor", "pager"] {
        let program = try sandbox.makeExecutable(
          name, script: "touch '\(traces.appending(path: name).path)'; cat")
        let key =
          switch name {
          case "filter": "filter.probe.clean"
          case "diff": "diff.external"
          case "textconv": "diff.probe.textconv"
          case "fsmonitor": "core.fsmonitor"
          default: "core.pager"
          }
        _ = try git.run(["config", key, program.path], in: repository)
      }
      try Data("* filter=probe diff=probe\n".utf8).write(
        to: repository.appending(path: ".git/info/attributes"))
      // The files of the working tree changed after the index saw them, so that refreshing the
      // index would run the clean filter on each.
      for name in try FileManager.default.contentsOfDirectory(atPath: repository.path)
      where name != ".git" {
        try FileManager.default.setAttributes(
          [.modificationDate: Date(timeIntervalSinceNow: 60)],
          ofItemAtPath: repository.appending(path: name).path)
      }

      let context = GitContext.detect(
        workingDirectory: repository, mergedFile: repository.appending(path: "file-07.txt"),
        git: git)

      #expect(context.operation == .merge)
      #expect(context.remainingConflictedFileCount == 11)
      #expect(try FileManager.default.contentsOfDirectory(atPath: traces.path) == [])
      _ = try git.run(["diff", "--name-only", "--diff-filter=U"], in: repository)
      #expect(
        FileManager.default.fileExists(atPath: traces.appending(path: "filter").path),
        "git diff runs the filter, so the test can tell")
    }
  }

  /// A partial clone fetches the objects it lacks through the transport of its remote, whose
  /// command the configuration names; finding out what Git is doing fetches nothing.
  @Test func objectsThatAPartialCloneLacksAreNotFetched() throws {
    try withSandbox { sandbox in
      let repository = try sandbox.makeRepository("merge")
      let trace = sandbox.directory.appending(path: "ssh-ran")
      let ssh = try sandbox.makeExecutable("ssh", script: "touch '\(trace.path)'; exit 1")
      let git = sandbox.git()
      let incoming = try git.output(["rev-parse", "MERGE_HEAD"], in: repository)
      for (key, value) in [
        ("core.repositoryformatversion", "1"), ("extensions.partialClone", "origin"),
        ("remote.origin.url", "ssh://example.invalid/repository.git"),
        ("remote.origin.promisor", "true"), ("core.sshCommand", ssh.path),
      ] {
        _ = try git.run(["config", key, value], in: repository)
      }
      let object = repository.appending(
        path: ".git/objects/\(incoming.prefix(2))/\(incoming.dropFirst(2))")
      try #require(FileManager.default.fileExists(atPath: object.path))
      try FileManager.default.removeItem(at: object)

      let context = GitContext.detect(
        workingDirectory: repository, mergedFile: repository.appending(path: "story.txt"),
        git: git)

      #expect(context.operation == .merge)
      #expect(context.remote.commit == nil)
      #expect(!FileManager.default.fileExists(atPath: trace.path))
      let unguarded = try runProcess(
        git.executableURL, arguments: ["show", "--no-patch", incoming],
        environment: sandbox.environment, in: repository)
      #expect(unguarded.status != 0)
      #expect(
        FileManager.default.fileExists(atPath: trace.path),
        "git without the guards runs the transport, so the test can tell")
    }
  }
}
