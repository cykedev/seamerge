import Foundation
import GitSupport
import Testing

/// Which files of one folder Git takes for moved to another path in a second folder, as
/// `git diff --no-index -M` finds them, without running any program that a configuration, the
/// attributes of a folder or the environment names.
struct GitRenamesTests {
  @Test func renamesAreThoseOfGitWithTheirPathsInEachFolder() throws {
    try withSandbox { sandbox in
      let (old, new) = try Self.makeFolders(in: sandbox.directory.appending(path: "compare"))

      let renames = try sandbox.git().renames(from: old, to: new)

      #expect(Set(renames) == Self.expectedRenames)
    }
  }

  @Test func foldersWithoutRenamesHaveNone() throws {
    try withSandbox { sandbox in
      let folder = sandbox.directory.appending(path: "compare")
      try Self.write("one\n", to: folder.appending(path: "old/gone.txt"))
      try Self.write("two\n", to: folder.appending(path: "new/new.txt"))

      let renames = try sandbox.git().renames(
        from: folder.appending(path: "old"), to: folder.appending(path: "new"))

      #expect(renames.isEmpty)
    }
  }

  /// Finding renames runs none of the programs that configurations name.
  ///
  /// The folders lie inside a repository, among files whose attributes name a filter and a text
  /// conversion; a global configuration, a configuration of the repository and variables of Git
  /// in the environment name programs at every place Git might run one. Each program leaves a
  /// file behind.
  @Test func findingRenamesRunsNoProgramOfAnyConfiguration() throws {
    try withSandbox { sandbox in
      let repository = try sandbox.makeRepository("diff-rename")
      let traces = sandbox.directory.appending(path: "traces", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: traces, withIntermediateDirectories: true)
      var programs: [String: URL] = [:]
      for name in ["filter", "diff", "textconv", "fsmonitor", "pager", "environment-diff"] {
        programs[name] = try sandbox.makeExecutable(
          name, script: "touch '\(traces.appending(path: name).path)'; cat")
      }
      let attributes = sandbox.directory.appending(path: "attributes")
      try Self.write("* filter=probe diff=probe\n", to: attributes)
      let configuration = [
        ("filter.probe.clean", "filter"), ("diff.external", "diff"),
        ("diff.probe.textconv", "textconv"), ("core.fsmonitor", "fsmonitor"),
        ("core.pager", "pager"),
      ]
      let git = sandbox.git()
      for (key, name) in configuration {
        let program = try #require(programs[name]).path
        _ = try git.run(["config", "--global", key, program])
        _ = try git.run(["config", key, program], in: repository)
      }
      _ = try git.run(["config", "--global", "core.attributesFile", attributes.path])
      let folder = repository.appending(path: "compare", directoryHint: .isDirectory)
      let (old, new) = try Self.makeFolders(in: folder)
      for side in [old, new] {
        try Self.write("* filter=probe diff=probe\n", to: side.appending(path: ".gitattributes"))
      }
      let environment = [
        "GIT_EXTERNAL_DIFF": try #require(programs["environment-diff"]).path,
        "GIT_DIR": repository.appending(path: ".git").path,
        "GIT_WORK_TREE": repository.path,
        "GIT_CONFIG_PARAMETERS": "'diff.external'='\(try #require(programs["diff"]).path)'",
      ]

      let renames = try sandbox.git(adding: environment).renames(from: old, to: new)

      #expect(Set(renames) == Self.expectedRenames)
      #expect(try FileManager.default.contentsOfDirectory(atPath: traces.path) == [])
      let unguarded = try runProcess(
        git.executableURL, arguments: ["diff", "--no-index", "old", "new"],
        environment: sandbox.environment, in: folder)
      #expect(unguarded.status == 1, "\(unguarded.output)")
      #expect(
        FileManager.default.fileExists(atPath: traces.appending(path: "diff").path),
        "git diff --no-index without the guards runs the external diff, so the test can tell")
    }
  }

  private static let expectedRenames: Set<Git.Rename> = [
    Git.Rename(oldPath: "pure.txt", newPath: "sub/pure.txt"),
    Git.Rename(
      oldPath: "Sources/Orders/OrderService.swift",
      newPath: "Sources/Checkout/Orders/OrderService.swift"),
    Git.Rename(oldPath: "docs/old-name.md", newPath: "docs/new-name.md"),
    Git.Rename(oldPath: "twins/first.txt", newPath: "pair/first.txt"),
    Git.Rename(oldPath: "twins/second.txt", newPath: "pair/second.txt"),
  ]

  /// Fills the folders `old` and `new` in `folder` as the scenario `diff-rename` of
  /// `Scripts/make-test-repo.sh` changes its files: a file moved with one line changed, one
  /// moved unchanged, one renamed in its folder, two of the same bytes moved, and a file that is
  /// new.
  private static func makeFolders(in folder: URL) throws -> (old: URL, new: URL) {
    let old = folder.appending(path: "old", directoryHint: .isDirectory)
    let new = folder.appending(path: "new", directoryHint: .isDirectory)
    let lines = (1...20).map { "line \($0)\n" }
    var changed = lines
    changed[6] = "changed\n"
    try write(lines.joined(), to: old.appending(path: "Sources/Orders/OrderService.swift"))
    try write(
      changed.joined(), to: new.appending(path: "Sources/Checkout/Orders/OrderService.swift"))
    try write(lines.prefix(8).joined(), to: old.appending(path: "pure.txt"))
    try write(lines.prefix(8).joined(), to: new.appending(path: "sub/pure.txt"))
    try write(lines.prefix(12).joined(), to: old.appending(path: "docs/old-name.md"))
    try write(lines.prefix(12).joined(), to: new.appending(path: "docs/new-name.md"))
    for name in ["first", "second"] {
      try write("the same bytes\n", to: old.appending(path: "twins/\(name).txt"))
      try write("the same bytes\n", to: new.appending(path: "pair/\(name).txt"))
    }
    try write("brand new\n", to: new.appending(path: "brand-new.txt"))
    return (old, new)
  }

  private static func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }
}
