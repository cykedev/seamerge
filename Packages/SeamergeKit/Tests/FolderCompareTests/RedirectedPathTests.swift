import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare

/// Files whose paths another program redirects with a link after the helper checked them: the
/// app, which may read more than that program, puts none of them into a cache, while the links
/// of macOS and of Git still lead to their files.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct RedirectedPathTests {
  /// The bytes that must not reach a cache.
  private static let secret = "only the app may read this\n"

  @Test func fileBehindALinkInItsPathIsNotKept() async throws {
    let folders = try SampleFolders()
    try folders.write("checked/a.txt", left: "old\n", right: "new\n")
    let cache = CollectionCache(folder: folders.folder.appending(path: "cache"))
    let file = CollectedFile(
      old: SessionFile(url: folders.left.appending(path: "checked/a.txt"), label: "a.txt"),
      new: SessionFile(url: URL(filePath: "/dev/null"), label: "a.txt"),
      difftool: DifftoolContext(path: "a.txt"))
    let kept = try await cache.keep(file, in: cache.makeFolder(), workingTree: folders.right)
    #expect(try String(contentsOf: kept.old.url, encoding: .utf8) == "old\n")
    cache.removeAll()

    try Self.redirect(folders.left.appending(path: "checked"), in: folders, name: "a.txt")

    await #expect(throws: CollectionCacheError.notARegularFile(file.old.url)) {
      try await cache.keep(file, in: cache.makeFolder(), workingTree: folders.right)
    }
    #expect(try Self.files(in: cache.folder).isEmpty)
  }

  /// A pipe, which would hold up the app until someone writes to it, is refused at once.
  @Test func pipeIsNotKept() async throws {
    let folders = try SampleFolders()
    let pipe = folders.left.appending(path: "pipe")
    try #require(mkfifo(pipe.path, 0o600) == 0)
    let cache = CollectionCache(folder: folders.folder.appending(path: "cache"))
    let file = CollectedFile(
      old: SessionFile(url: pipe, label: "pipe"),
      new: SessionFile(url: URL(filePath: "/dev/null"), label: "pipe"),
      difftool: DifftoolContext(path: "pipe"))

    await #expect(throws: CollectionCacheError.notARegularFile(pipe)) {
      try await cache.keep(file, in: cache.makeFolder(), workingTree: folders.right)
    }
  }

  /// A file with another name may be one that the program could not read itself, linked to where
  /// it can name it.
  @Test func fileWithAnotherNameIsNotKept() async throws {
    let folders = try SampleFolders()
    try folders.write("a.txt", left: "old\n", right: nil)
    let url = folders.left.appending(path: "a.txt")
    try FileManager.default.linkItem(at: url, to: folders.folder.appending(path: "other.txt"))
    let cache = CollectionCache(folder: folders.folder.appending(path: "cache"))
    let file = CollectedFile(
      old: SessionFile(url: url, label: "a.txt"),
      new: SessionFile(url: URL(filePath: "/dev/null"), label: "a.txt"),
      difftool: DifftoolContext(path: "a.txt"))

    await #expect(throws: CollectionCacheError.hasOtherNames(url)) {
      try await cache.keep(file, in: cache.makeFolder(), workingTree: folders.right)
    }
    #expect(try Self.files(in: cache.folder).isEmpty)
  }

  @Test func fileBehindALinkInItsPathIsNotPlacedForGit() throws {
    let folders = try SampleFolders()
    try folders.write("checked/lost.txt", left: "old\n", right: nil)
    try folders.write("found.txt", left: nil, right: Self.secret + "one more line\n")
    let (deleted, added) = (
      Self.candidate(folders.left, "checked/lost.txt"), Self.candidate(folders.right, "found.txt")
    )
    let checked = CheckedFiles([deleted.url, added.url])
    try Self.redirect(folders.left.appending(path: "checked"), in: folders, name: "lost.txt")

    let outcome = GitRenames(git: Git(timeout: .seconds(30)), checkedFiles: checked).search(
      deleted: [deleted], added: [added],
      scratchFolder: folders.folder.appending(path: "scratch"))

    #expect(outcome.askedGit)
    #expect(outcome.renames.isEmpty, "Git saw the file the link leads to")
  }

  /// The folder of a directory diff itself makes way for a link to another folder before the
  /// app looks at it.
  @Test func folderOfGitThatBecameALinkGivesNoFileToGit() async throws {
    let folders = try SampleFolders()
    try folders.write("lost.txt", left: "old\n", right: nil)
    try folders.write("found.txt", left: nil, right: Self.secret + "one more line\n")
    let tree = folders.folder.appending(path: "tree", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
    let checked = [
      folders.left.appending(path: "lost.txt"), folders.right.appending(path: "found.txt"),
    ]
    try Self.redirect(folders.left, in: folders, name: "lost.txt")

    let collection = FileCollection(
      comparing: folders.pair, linkFolder: folders.folder.appending(path: "links"),
      workingTree: tree, checkedFiles: checked)
    collection.startComparing()
    await collection.waitUntilCompared()

    #expect(collection.files.map(\.path) == ["found.txt", "lost.txt"])
    #expect(collection.files.allSatisfy { $0.previousPath == nil })
  }

  /// A file behind a link that comes after the helper checked the folders is not copied for Git.
  ///
  /// It is still shown, but may lie anywhere, as a repository chooses its working tree. The same
  /// link among those the helper checked gives the rename.
  @Test(arguments: [false, true])
  func fileBehindALinkGoesToGitOnlyIfTheHelperCheckedIt(isChecked: Bool) throws {
    let folders = try SampleFolders()
    let tree = folders.folder.appending(path: "tree", directoryHint: .isDirectory)
    let file = tree.appending(path: "secret.txt")
    try folders.write(Self.secret + "one more line\n", to: file)
    try folders.write("lost.txt", left: Self.secret, right: nil)
    let lost = folders.left.appending(path: "lost.txt")
    let comparer = Self.comparer(of: folders, in: tree, checked: isChecked ? [lost, file] : [lost])
    let before = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
    try #require(before.map(\.change) == [.deleted])

    try FileManager.default.createSymbolicLink(
      at: folders.right.appending(path: "found.txt"), withDestinationURL: file)
    let after = FolderComparisonRun.files(
      afterChangesAt: ["found.txt"], to: before, with: comparer)

    let found = try #require(after.first { $0.path == "found.txt" })
    #expect(found.difftool.rightRole == .workingCopy)
    #expect(found.previousPath == (isChecked ? "lost.txt" : nil))
  }

  /// The helper opens no file that both folders have, since none of these moved.
  ///
  /// Once the file at the same place in the other folder goes, the one left is an added file that
  /// nobody checked, and Git gets no copy of it.
  @Test(arguments: [false, true])
  func fileWhoseCounterpartWentGoesToGitOnlyIfTheHelperCheckedIt(isChecked: Bool) throws {
    let folders = try SampleFolders()
    try folders.write("lost.txt", left: Self.secret, right: nil)
    try folders.write("found.txt", left: "cover\n", right: Self.secret + "one more line\n")
    let (lost, found) = (
      folders.left.appending(path: "lost.txt"), folders.right.appending(path: "found.txt")
    )
    let comparer = Self.comparer(
      of: folders, in: folders.folder.appending(path: "tree"),
      checked: isChecked ? [lost, found] : [lost])
    let before = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
    try #require(before.map(\.change) == [.modified, .deleted])

    try FileManager.default.removeItem(at: folders.left.appending(path: "found.txt"))
    let after = FolderComparisonRun.files(
      afterChangesAt: ["found.txt"], to: before, with: comparer)

    let left = try #require(after.first { $0.path == "found.txt" })
    #expect(left.previousPath == (isChecked ? "lost.txt" : nil))
  }

  /// A hard link that takes the place of a file the helper checked gives the path another file,
  /// which the program that put it there may not be able to read.
  @Test(arguments: [true, false])
  func hardLinkInPlaceOfACheckedFileIsNotCopiedForGit(isLinked: Bool) throws {
    let folders = try SampleFolders()
    let elsewhere = folders.folder.appending(path: "elsewhere/secret.txt")
    try folders.write(Self.secret + "one more line\n", to: elsewhere)
    try folders.write("lost.txt", left: Self.secret, right: nil)
    try folders.write("found.txt", left: nil, right: "nothing alike\n")
    let (lost, found) = (
      folders.left.appending(path: "lost.txt"), folders.right.appending(path: "found.txt")
    )
    let comparer = Self.comparer(
      of: folders, in: folders.folder.appending(path: "tree"), checked: [lost, found])
    let before = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
    try #require(before.map(\.change) == [.added, .deleted])

    try FileManager.default.removeItem(at: found)
    if isLinked {
      try FileManager.default.linkItem(at: elsewhere, to: found)
    } else {
      try FileManager.default.moveItem(at: elsewhere, to: found)
    }
    let after = FolderComparisonRun.files(
      afterChangesAt: ["found.txt"], to: before, with: comparer)

    #expect(
      after.first { $0.path == "found.txt" }?.previousPath == (isLinked ? nil : "lost.txt"))
  }

  /// Working copies with another name, as some package managers and backups leave them, are
  /// compared as any other; only one that moved and changed counts as deleted and added.
  @Test func workingCopiesWithAnotherNameAreComparedAsAnyOther() throws {
    let folders = try SampleFolders()
    let tree = folders.folder.appending(path: "tree", directoryHint: .isDirectory)
    let lines = (1...20).map { "line \($0)\n" }.joined()
    try folders.write("modified.txt", left: "before\n", right: nil)
    try folders.write("old-changed.txt", left: lines, right: nil)
    try folders.write("old-same.txt", left: "same bytes\n", right: nil)
    for (name, text) in [
      ("modified.txt", "after\n"), ("new-changed.txt", lines + "one more\n"),
      ("new-same.txt", "same bytes\n"),
    ] {
      let file = tree.appending(path: name)
      try folders.write(text, to: file)
      try FileManager.default.linkItem(
        at: file, to: folders.folder.appending(path: "store-\(name)"))
      try FileManager.default.createSymbolicLink(
        at: folders.right.appending(path: name), withDestinationURL: file)
    }
    let checked =
      ["old-changed.txt", "old-same.txt"].map { folders.left.appending(path: $0) }
      + ["new-changed.txt", "new-same.txt"].map { tree.appending(path: $0) }

    let files = FolderComparisonRun.files(
      afterChangesAt: [""], to: [], with: Self.comparer(of: folders, in: tree, checked: checked))

    #expect(
      Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0.change) }) == [
        "modified.txt": .modified, "new-changed.txt": .added, "old-changed.txt": .deleted,
        "new-same.txt": .renamed(from: "old-same.txt"),
      ])
  }

  /// The user goes on working while the window is open: a file of the working tree that is saved
  /// anew, as editors do by putting another file in its place, is still found as moved.
  @Test func fileSavedAnewIsStillFoundAsMoved() throws {
    let folders = try SampleFolders()
    let tree = folders.folder.appending(path: "tree", directoryHint: .isDirectory)
    let file = tree.appending(path: "new.txt")
    let lines = (1...20).map { "line \($0)\n" }.joined()
    try folders.write(lines + "first change\n", to: file)
    try folders.write("old.txt", left: lines, right: nil)
    try FileManager.default.createSymbolicLink(
      at: folders.right.appending(path: "new.txt"), withDestinationURL: file)
    let comparer = Self.comparer(
      of: folders, in: tree, checked: [folders.left.appending(path: "old.txt"), file])
    let before = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
    try #require(before.map(\.change) == [.renamed(from: "old.txt")])

    try Data((lines + "second change\n").utf8).write(to: file, options: .atomic)
    let after = FolderComparisonRun.files(afterChangesAt: ["new.txt"], to: before, with: comparer)

    #expect(after.map(\.change) == [.renamed(from: "old.txt")])
  }

  /// A file is known by where it lies, not by how its path is spelled.
  @Test func checkedFileIsFoundByAnyPathThatLeadsToIt() throws {
    let folders = try SampleFolders()
    let file = folders.folder.appending(path: "tree/a.txt")
    try folders.write("text\n", to: file)
    try folders.write("text\n", to: folders.folder.appending(path: "tree/b.txt"))
    let alias = folders.folder.appending(path: "alias")
    try FileManager.default.createSymbolicLink(
      atPath: alias.path, withDestinationPath: "tree")
    let checked = CheckedFiles([file])

    #expect(checked.place(of: alias.appending(path: "a.txt")) == file.resolvingSystemLinks)
    #expect(checked.place(of: alias.appending(path: "b.txt")) == nil)
  }

  /// `git difftool --dir-diff` in a working tree reached through a link: its links still stand
  /// for the files of the working tree, and a file that moved with a change is still found.
  @Test func workingTreeBehindALinkStillGivesItsFiles() async throws {
    let repository = try ScenarioRepository("diff-rename")
    let alias = repository.folder.appending(path: "alias", directoryHint: .isDirectory)
    try FileManager.default.createSymbolicLink(
      at: alias, withDestinationURL: repository.repository)
    let call = try #require(
      try repository.difftool(["--dir-diff", "HEAD~1", "HEAD"], in: alias).first)
    let link = call.right.appending(path: "Sources/Checkout/Orders/OrderService.swift")
    try #require(try link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)

    let collection = FileCollection(
      comparing: FolderPair(left: call.left, right: call.right),
      linkFolder: repository.folder.appending(path: "links"),
      workingTree: repository.git.topLevel(of: alias),
      checkedFiles: try call.checkedFiles(), git: repository.git)
    collection.startComparing()
    await collection.waitUntilCompared()

    let moved = try #require(
      collection.files.first { $0.path == "Sources/Checkout/Orders/OrderService.swift" })
    #expect(moved.change == .renamed(from: "Sources/Orders/OrderService.swift"))
    #expect(moved.difftool.rightRole == .workingCopy)
  }

  /// The folders behind /tmp and /var are reached through links that only macOS can change.
  @Test func fileBelowTheTemporaryFoldersOfTheSystemIsKept() async throws {
    let name = "RedirectedPathTests-\(UUID().uuidString).txt"
    let file = URL(filePath: "/tmp").appending(path: name)
    try Data("temporary\n".utf8).write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }
    let folders = try SampleFolders()
    let cache = CollectionCache(folder: folders.folder.appending(path: "cache"))

    let kept = try await cache.keep(
      CollectedFile(
        old: SessionFile(url: file, label: name),
        new: SessionFile(url: URL(filePath: "/dev/null"), label: name),
        difftool: DifftoolContext(path: name)),
      in: cache.makeFolder(), workingTree: folders.right)

    #expect(kept.old.url != file)
    #expect(try String(contentsOf: kept.old.url, encoding: .utf8) == "temporary\n")
    #expect(kept.new.url.path == "/dev/null")
  }

  /// Replaces the folder `checked` by a link to a folder that holds the secret under `name`.
  private static func redirect(
    _ checked: URL, in folders: borrowing SampleFolders, name: String
  ) throws {
    let elsewhere = folders.folder.appending(path: "elsewhere", directoryHint: .isDirectory)
    try folders.write(secret, to: elsewhere.appending(path: name))
    try FileManager.default.removeItem(at: checked)
    try FileManager.default.createSymbolicLink(
      atPath: checked.path, withDestinationPath: elsewhere.path)
  }

  /// A comparer of `folders`, those of a directory diff in the working tree `tree`, in which the
  /// helper checked the files `checked`.
  private static func comparer(
    of folders: borrowing SampleFolders, in tree: URL, checked: [URL]
  ) -> FolderComparer {
    FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"),
      workingTree: tree,
      renameSearch: GitRenames(
        git: Git(timeout: .seconds(30)), checkedFiles: CheckedFiles(checked)))
  }

  private static func candidate(_ root: URL, _ path: String) -> RenameSearchCandidate {
    RenameSearchCandidate(path: path, url: root.appending(path: path))
  }

  /// The paths of the files below `folder`.
  private static func files(in folder: URL) throws -> [String] {
    guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
    return try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { path in
      let type = try FileManager.default.attributesOfItem(
        atPath: folder.appending(path: path).path)[.type]
      return type as? FileAttributeType != .typeDirectory
    }
  }
}
