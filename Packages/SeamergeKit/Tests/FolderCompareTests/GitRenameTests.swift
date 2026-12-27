import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare

/// Files that `git difftool` hands over as moved: in the folders of `--dir-diff`, Git tells which
/// deleted file moved to which added one; a single call names the file that moved in the index
/// by its later side in the working tree.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct GitRenameTests {
  /// A file moved with a change, one moved and one renamed without, and two files of the same
  /// bytes moved to two new places: one entry each, at the new path, with the path it had.
  ///
  /// The later side is the working tree, so Git links its files there, which count as the
  /// files they lead to, unless it is told to copy them, as Tower tells it.
  @Test(arguments: [[], ["--no-symlinks"]])
  func directoryDiffListsEachFileThatMovedOnceWithThePathItHad(options: [String]) async throws {
    let repository = try ScenarioRepository("diff-rename")
    let call = try #require(
      try repository.difftool(["--dir-diff"] + options + ["HEAD~1", "HEAD"]).first)

    let collection = try await Self.compared(call, of: repository)

    let expected: [String: CollectedFile.Change] = [
      "README.md": .modified,
      "Sources/Checkout/Orders/OrderService.swift":
        .renamed(from: "Sources/Orders/OrderService.swift"),
      "docs/new-name.md": .renamed(from: "docs/old-name.md"),
      "pair/first.txt": .renamed(from: "twins/first.txt"),
      "pair/second.txt": .renamed(from: "twins/second.txt"),
      "sub/pure.txt": .renamed(from: "pure.txt"),
    ]
    #expect(collection.files.count == expected.count)
    #expect(
      Dictionary(uniqueKeysWithValues: collection.files.map { ($0.path, $0.change) }) == expected)
    let moved = try #require(
      collection.files.first { $0.path == "Sources/Checkout/Orders/OrderService.swift" })
    #expect(moved.old.label == "Sources/Orders/OrderService.swift")
    #expect(moved.new.label == "Sources/Checkout/Orders/OrderService.swift")
    #expect(try String(contentsOf: moved.old.url, encoding: .utf8).contains("line 7\n"))
    #expect(try String(contentsOf: moved.new.url, encoding: .utf8).contains("changed\n"))
  }

  /// Against the working tree, Git links the later side of each file to the file of the working
  /// tree; the file renamed in the index is its working copy at its new path.
  @Test func directoryDiffAgainstTheWorkingTreeFindsTheWorkingCopyThatMoved() async throws {
    let repository = try ScenarioRepository("diff-rename")
    let call = try #require(try repository.difftool(["--dir-diff", "HEAD"]).first)
    let link = call.right.appending(path: "notes/renamed.txt")
    try #require(
      try FileManager.default.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType
        == .typeSymbolicLink)

    let collection = try await Self.compared(call, of: repository)

    let moved = try #require(collection.files.first { $0.path == "notes/renamed.txt" })
    #expect(moved.change == .renamed(from: "notes.txt"))
    #expect(moved.difftool.rightRole == .workingCopy)
    #expect(
      moved.new.url.resolvingSymlinksInPath()
        == repository.repository.appending(path: "notes/renamed.txt").resolvingSymlinksInPath())
    #expect(collection.files.count == 1)
  }

  /// Where Git gives no answer, a file that moved stays deleted and added.
  @Test func withoutAnAnswerFromGitFilesStayDeletedAndAdded() async throws {
    let repository = try ScenarioRepository("diff-rename")
    let call = try #require(try repository.difftool(["--dir-diff", "HEAD~1", "HEAD"]).first)
    let bin = repository.folder.appending(path: "bin", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let failing = bin.appending(path: "git")
    try Data("#!/bin/sh\nexit 128\n".utf8).write(to: failing)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: failing.path)

    let collection = FileCollection(
      comparing: FolderPair(left: call.left, right: call.right),
      linkFolder: repository.folder.appending(path: "links"),
      workingTree: call.workingDirectory, checkedFiles: try call.checkedFiles(),
      git: Git(environment: ["PATH": bin.path]))
    collection.startComparing()
    await collection.waitUntilCompared()

    #expect(collection.files.allSatisfy { $0.previousPath == nil })
    #expect(collection.files.count == 11)
  }

  /// `git difftool --cached` names a file renamed in the index by the path it had, and hands
  /// over its later side as the file of the working tree: kept, it is the working copy, renamed.
  @Test func fileRenamedInTheIndexIsTheWorkingCopyAtItsNewPath() async throws {
    let repository = try ScenarioRepository("diff-rename")
    let call = try #require(try repository.difftool(["--cached"]).first)
    try #require(call.path == "notes.txt")
    try #require(call.rightAsPassed == "notes/renamed.txt")
    let right = call.workingDirectory.appending(path: call.rightAsPassed)

    let kept = try await Self.kept(call, of: repository)

    #expect(kept.change == .renamed(from: "notes.txt"))
    #expect(kept.path == "notes/renamed.txt")
    #expect(kept.difftool.rightRole == .workingCopy)
    #expect(kept.old.label == "notes.txt")
    #expect(kept.new.label == "notes/renamed.txt")
    #expect(kept.new.url == right)
    #expect(kept.old.url != call.left, "the earlier side is a copy that outlives the call")
  }

  /// `git difftool --no-index` between two folders of the working tree names each file by its
  /// path in the first folder and hands over the file of the second: the first is still there,
  /// so nothing moved.
  @Test func filesOfTwoFoldersOfTheWorkingTreeAreNoRenames() async throws {
    let repository = try ScenarioRepository("diff-rename")
    for (folder, text) in [("first", "one\n"), ("second", "two\n")] {
      let url = repository.repository.appending(path: "\(folder)/text.txt")
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url)
    }
    let call = try #require(
      try repository.difftool(["--no-index", "first", "second"], endingWith: 1).first)
    try #require(call.path == "first/text.txt")
    try #require(call.rightAsPassed == "second/text.txt")

    let kept = try await Self.kept(call, of: repository)

    #expect(kept.change == .modified)
    #expect(kept.path == "first/text.txt")
  }

  /// A copy in the index is handed over as a file renamed in the index is, but the file it was
  /// copied from is still there, so it did not move.
  @Test func copyInTheIndexIsNoRename() async throws {
    let repository = try ScenarioRepository("diff-rename")
    try FileManager.default.copyItem(
      at: repository.repository.appending(path: "README.md"),
      to: repository.repository.appending(path: "README-copy.md"))
    _ = try repository.git.run(["add", "README-copy.md"], in: repository.repository)
    let calls = try repository.difftool(["--cached", "--find-copies-harder"])
    let copy = try #require(calls.first { $0.rightAsPassed == "README-copy.md" })
    try #require(copy.path == "README.md")
    let renamed = try #require(calls.first { $0.rightAsPassed == "notes/renamed.txt" })

    #expect(try await Self.kept(copy, of: repository).change == .modified)
    #expect(try await Self.kept(renamed, of: repository).change == .renamed(from: "notes.txt"))
  }

  /// A later side in a folder that is not the top of a repository names no path.
  @Test func laterSideOutsideARepositoryIsNoRename() async throws {
    let folders = try SampleFolders()
    try folders.write("text.txt", left: "one\n", right: "two\n")
    let file = CollectedFile(
      old: SessionFile(url: folders.left.appending(path: "text.txt"), label: "other.txt"),
      new: SessionFile(url: folders.right.appending(path: "text.txt"), label: "other.txt"),
      difftool: DifftoolContext(path: "other.txt"))
    let cache = CollectionCache(folder: folders.folder.appending(path: "cache"))

    let kept = try await cache.keep(file, in: cache.makeFolder(), workingTree: folders.right)

    #expect(kept.change == .modified)
    #expect(kept.path == "other.txt")
  }

  /// Git gets the files as clones, which copy no byte and leave the files as they are, and the
  /// folder of them goes; beyond the limit of files, the search without Git finds only the file
  /// that kept its bytes.
  @Test(.enabled(if: temporaryFolderMakesClones, "The temporary folder makes no clones"))
  func gitGetsClonesThatLeaveTheFilesAsTheyAreAndBeyondItsLimitTheSameBytesStillPair() throws {
    let folders = try SampleFolders()
    let (deleted, added) = try Self.candidates(in: folders)
    let before = try (deleted + added).map { try Self.inode(of: $0.url) }
    let scratch = folders.folder.appending(path: "scratch", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    let git = Git(timeout: .seconds(30))
    let checked = CheckedFiles((deleted + added).map(\.url))

    let asked = GitRenames(git: git, checkedFiles: checked).search(
      deleted: deleted, added: added, scratchFolder: scratch)
    var limits = GitRenames.Limits()
    limits.fileCount = 1
    let beyond = GitRenames(git: git, checkedFiles: checked, limits: limits).search(
      deleted: deleted, added: added, scratchFolder: scratch)

    #expect(asked.askedGit)
    #expect(Set(asked.renames) == Self.renames)
    #expect(asked.copiedBytes == 0)
    #expect(try (deleted + added).map { try Self.inode(of: $0.url) } == before)
    #expect(!beyond.askedGit)
    #expect(beyond.renames == [RenamePairing.Rename(from: "pure.txt", to: "sub/pure.txt")])
    #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.path) == [])
  }

  /// A link that leads out of the folders and a folder in place of a file are not placed for
  /// Git: neither the file the link leads to nor the files in the folder pair.
  @Test func linksAndFoldersAreNotPlacedForGit() throws {
    let folders = try SampleFolders()
    let outside = folders.folder.appending(path: "outside.txt")
    try folders.write("bytes from outside\n", to: outside)
    try FileManager.default.createSymbolicLink(
      at: folders.left.appending(path: "link.txt"), withDestinationURL: outside)
    try folders.write("found.txt", left: nil, right: "bytes from outside\n")
    try folders.write("lost.txt", left: "bytes in a folder\n", right: nil)
    try folders.write("box/lost.txt", left: nil, right: "bytes in a folder\n")
    let candidate = { (root: URL, path: String) in
      RenameSearchCandidate(path: path, url: root.appending(path: path))
    }
    let before = try Self.inode(of: outside)

    let deleted = [candidate(folders.left, "link.txt"), candidate(folders.left, "lost.txt")]
    let added = [candidate(folders.right, "found.txt"), candidate(folders.right, "box")]
    let outcome = GitRenames(
      git: Git(timeout: .seconds(30)), checkedFiles: CheckedFiles((deleted + added).map(\.url))
    ).search(
      deleted: deleted, added: added,
      scratchFolder: folders.folder.appending(path: "scratch"))

    #expect(outcome.renames.isEmpty)
    #expect(outcome.copiedBytes == 0)
    #expect(try Self.inode(of: outside) == before)
  }

  /// `git mv Readme.md README.md` on a file system that tells no names apart by case: the old
  /// path leads to the file itself, which moved all the same.
  @Test(
    .enabled(
      if: !temporaryFolderTellsCaseApart, "The temporary folder tells names apart by case"))
  func renameInCaseAloneIsARename() async throws {
    let repository = try ScenarioRepository("diff-rename")
    _ = try repository.git.run(["mv", "README.md", "Readme.md"], in: repository.repository)
    let calls = try repository.difftool(["--cached"])
    let call = try #require(calls.first { $0.rightAsPassed == "Readme.md" })
    try #require(call.path == "README.md")

    let kept = try await Self.kept(call, of: repository)

    #expect(kept.change == .renamed(from: "README.md"))
    #expect(kept.path == "Readme.md")
  }

  /// A search that is cancelled, or out of time, places no file and asks Git nothing.
  @Test(arguments: [true, false])
  func cancelledOrLateSearchPlacesNothingAndAsksNoGit(isCancelled: Bool) async throws {
    let folders = try SampleFolders()
    let (deleted, added) = try Self.candidates(in: folders)
    let scratch = folders.folder.appending(path: "scratch", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    var limits = GitRenames.Limits()
    if !isCancelled {
      limits.duration = .zero
    }
    let search = GitRenames(
      git: Git(timeout: .seconds(30)),
      checkedFiles: CheckedFiles((deleted + added).map(\.url)), limits: limits)
    let (start, go) = AsyncStream.makeStream(of: Void.self)

    let task = Task.detached {
      // Waits for the test, so that the search starts only once the task is cancelled.
      for await _ in start { break }
      return search.search(deleted: deleted, added: added, scratchFolder: scratch)
    }
    if isCancelled {
      task.cancel()
    }
    go.yield()
    go.finish()
    let outcome = await task.value

    #expect(!outcome.askedGit)
    #expect(outcome.renames.isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.path) == [])
  }

  /// Whether the file system of the temporary folder tells names apart by case.
  private nonisolated static var temporaryFolderTellsCaseApart: Bool {
    do {
      return try FileManager.default.temporaryDirectory
        .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        .volumeSupportsCaseSensitiveNames ?? true
    } catch {
      return true
    }
  }

  /// Whether the temporary folder makes clones, as APFS does.
  private nonisolated static var temporaryFolderMakesClones: Bool {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "CloneProbe-\(UUID().uuidString)", directoryHint: .isDirectory)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { _ = removefile(folder.path, nil, removefile_flags_t(REMOVEFILE_RECURSIVE)) }
      let source = folder.appending(path: "source")
      try Data("probe".utf8).write(to: source)
      return clonefile(source.path, folder.appending(path: "clone").path, 0) == 0
    } catch {
      return false
    }
  }

  /// What the file system keeps of a file that a change of it, or of its links, would touch:
  /// its count of links and the times of the last change of its contents and of its inode.
  private static func inode(of url: URL) throws -> [Int] {
    var status = stat()
    try #require(stat(url.path, &status) == 0, "stat \(url.path)")
    return [
      Int(status.st_nlink), status.st_mtimespec.tv_sec, status.st_mtimespec.tv_nsec,
      status.st_ctimespec.tv_sec, status.st_ctimespec.tv_nsec,
    ]
  }

  private static let renames: Set<RenamePairing.Rename> = [
    RenamePairing.Rename(from: "pure.txt", to: "sub/pure.txt"),
    RenamePairing.Rename(from: "Orders/Order.swift", to: "Checkout/Order.swift"),
  ]

  /// Deleted and added files in `folders`: one moved with its bytes, one moved with a line
  /// changed.
  private static func candidates(
    in folders: borrowing SampleFolders
  ) throws -> (deleted: [RenameSearchCandidate], added: [RenameSearchCandidate]) {
    let lines = (1...20).map { "line \($0)\n" }
    var changed = lines
    changed[6] = "changed\n"
    try folders.write("pure.txt", left: "only here\n", right: nil)
    try folders.write("sub/pure.txt", left: nil, right: "only here\n")
    try folders.write("Orders/Order.swift", left: lines.joined(), right: nil)
    try folders.write("Checkout/Order.swift", left: nil, right: changed.joined())
    let candidate = { (root: URL, path: String) in
      RenameSearchCandidate(path: path, url: root.appending(path: path))
    }
    return (
      [candidate(folders.left, "pure.txt"), candidate(folders.left, "Orders/Order.swift")],
      [candidate(folders.right, "sub/pure.txt"), candidate(folders.right, "Checkout/Order.swift")]
    )
  }

  /// The file of `call`, named as the app names a file of a run of Git, as the cache keeps it.
  private static func kept(
    _ call: ScenarioRepository.Call, of repository: ScenarioRepository
  ) async throws -> CollectedFile {
    let right = call.workingDirectory.appending(path: call.rightAsPassed)
    let file = CollectedFile(
      old: SessionFile(url: call.left, label: call.path),
      new: SessionFile(url: right, label: call.path),
      difftool: DifftoolContext.detect(
        path: call.path, leftFile: call.left, rightFile: right,
        workingDirectory: call.workingDirectory, environment: [:]))
    let cache = CollectionCache(folder: repository.folder.appending(path: "cache"))
    return try await cache.keep(file, in: cache.makeFolder(), workingTree: call.workingDirectory)
  }

  private static func compared(
    _ call: ScenarioRepository.Call, of repository: ScenarioRepository
  ) async throws -> FileCollection {
    let collection = FileCollection(
      comparing: FolderPair(left: call.left, right: call.right),
      linkFolder: repository.folder.appending(path: "links"),
      workingTree: call.workingDirectory, checkedFiles: try call.checkedFiles(),
      git: repository.git)
    collection.startComparing()
    await collection.waitUntilCompared()
    return collection
  }
}
