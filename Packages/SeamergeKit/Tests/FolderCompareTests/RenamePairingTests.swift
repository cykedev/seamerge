import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import RandomTestSupport
import Synchronization
import Testing

@testable import FolderCompare

/// Files that moved between two folders: a deleted and an added file of the same bytes become
/// one renamed file where no other file shares those bytes, and no file goes in pairing them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct RenamePairingTests {
  @Test func fileMovedOrRenamedWithItsBytesIsOneRenamedFileAtItsNewPath() async throws {
    let folders = try SampleFolders()
    try folders.write("pure.txt", left: "line 1\nline 2\n", right: nil)
    try folders.write("sub/pure.txt", left: nil, right: "line 1\nline 2\n")
    try folders.write("docs/old-name.md", left: "# Title\n", right: nil)
    try folders.write("docs/new-name.md", left: nil, right: "# Title\n")
    try folders.write("kept.txt", left: "one\n", right: "two\n")

    let collection = await FileCollection.compared(folders)

    #expect(collection.files.map(\.path) == ["docs/new-name.md", "kept.txt", "sub/pure.txt"])
    let changes: [CollectedFile.Change] = [
      .renamed(from: "docs/old-name.md"), .modified, .renamed(from: "pure.txt"),
    ]
    #expect(collection.files.map(\.change) == changes)
    let moved = try #require(collection.files.last)
    #expect(moved.previousPath == "pure.txt")
    #expect(moved.old.url.lastPathComponent == "pure.txt")
    #expect(moved.old.label == "pure.txt")
    #expect(moved.new.label == "sub/pure.txt")
    #expect(try String(contentsOf: moved.new.url, encoding: .utf8) == "line 1\nline 2\n")
    #expect(collection.pairedCount == 3)
  }

  @Test func fileMovedWithAChangeStaysDeletedAndAdded() async throws {
    let folders = try SampleFolders()
    try folders.write("Orders/Order.swift", left: "struct Order {}\n", right: nil)
    try folders.write("Checkout/Order.swift", left: nil, right: "struct Order { }\n")

    let collection = await FileCollection.compared(folders)

    #expect(collection.files.map(\.change) == [.added, .deleted])
  }

  /// Two files of the same bytes that move to two new places could each have gone to either,
  /// so neither pairs; nor does a file whose bytes a second added file shares.
  @Test func filesOfTheSameBytesPairOnlyWhereThePairIsTheOnlyOne() async throws {
    let folders = try SampleFolders()
    try folders.write("twins/first.txt", left: "the same bytes\n", right: nil)
    try folders.write("twins/second.txt", left: "the same bytes\n", right: nil)
    try folders.write("pair/first.txt", left: nil, right: "the same bytes\n")
    try folders.write("pair/second.txt", left: nil, right: "the same bytes\n")
    try folders.write("single.txt", left: "once more\n", right: nil)
    try folders.write("copies/a.txt", left: nil, right: "once more\n")
    try folders.write("copies/b.txt", left: nil, right: "once more\n")
    try folders.write("alone.txt", left: "only here\n", right: nil)
    try folders.write("moved/alone.txt", left: nil, right: "only here\n")
    try folders.write("empty.txt", left: "", right: nil)
    try folders.write("moved/empty.txt", left: nil, right: "")

    let collection = await FileCollection.compared(folders)

    let renamed = collection.files.filter { $0.previousPath != nil }
    #expect(renamed.map(\.path) == ["moved/alone.txt"])
    #expect(collection.files.count == 10)
  }

  @Test func fileThatMovedBackOnDiskIsModifiedAgain() async throws {
    let folders = try SampleFolders()
    try folders.write("pure.txt", left: "line 1\n", right: nil)
    try folders.write("sub/pure.txt", left: nil, right: "line 1\n")
    let collection = await FileCollection.compared(folders)
    try #require(collection.files.map(\.change) == [.renamed(from: "pure.txt")])

    try folders.write("line 2\n", to: folders.right.appending(path: "pure.txt"))
    await Self.wait(for: collection) { $0.files.count == 2 }

    #expect(collection.files.map(\.path) == ["pure.txt", "sub/pure.txt"])
    #expect(collection.files.map(\.change) == [.modified, .added])
  }

  /// A change on disk looks for renames anew only where a deleted or an added file came, went
  /// or changed; a file that moved stays renamed meanwhile.
  @Test func changeOnDiskLooksForRenamesOnlyWhereADeletedOrAnAddedFileChanged() async throws {
    let folders = try SampleFolders()
    try folders.write("pure.txt", left: "line 1\n", right: nil)
    try folders.write("sub/pure.txt", left: nil, right: "line 1\n")
    try folders.write("kept.txt", left: "one\n", right: "two\n")
    try folders.write("gone.txt", left: "gone\n", right: nil)
    try folders.write("extra.txt", left: nil, right: "something else\n")
    let search = CountingRenameSearch()
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"),
      renameSearch: search)
    let files = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
    try #require(files.contains { $0.change == .renamed(from: "pure.txt") })
    try #require(search.count == 1)

    try folders.write("one\n", to: folders.right.appending(path: "kept.txt"))
    let afterKept = FolderComparisonRun.files(
      afterChangesAt: ["kept.txt"], to: files, with: comparer)

    // A deleted and an added file that do not pair lie in the list, so a search would run if
    // a change of any file started one.
    #expect(search.count == 1, "A file that neither moved nor is deleted or added")
    #expect(afterKept.first { $0.path == "kept.txt" }?.change == .identical)
    #expect(afterKept.contains { $0.change == .renamed(from: "pure.txt") })

    try folders.write("new\n", to: folders.right.appending(path: "new.txt"))
    let afterNew = FolderComparisonRun.files(
      afterChangesAt: ["new.txt"], to: afterKept, with: comparer)

    #expect(search.count == 2, "An added file")
    #expect(afterNew.contains { $0.path == "new.txt" && $0.change == .added })
    #expect(afterNew.contains { $0.change == .renamed(from: "pure.txt") })

    try folders.write("line 2\n", to: folders.right.appending(path: "sub/pure.txt"))
    let afterMoved = FolderComparisonRun.files(
      afterChangesAt: ["sub/pure.txt"], to: afterNew, with: comparer)

    #expect(search.count == 3, "A side of a file that moved")
    #expect(
      afterMoved.map(\.path).sorted() == [
        "extra.txt", "gone.txt", "kept.txt", "new.txt", "pure.txt", "sub/pure.txt",
      ])
    #expect(!afterMoved.contains { $0.previousPath != nil })
  }

  /// After any sequence of changes on disk, the list is the list a fresh comparison of the
  /// folders makes: a file that moved stays renamed only while its pair is still the only one.
  @Test func listAfterChangesIsTheListOfAFreshComparison() throws {
    let seed = UInt64(0xC0FFEE_99)
    var random = SplitMix64(seed: seed)
    let folders = try SampleFolders()
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let paths = ["a.txt", "b.txt", "one/a.txt", "one/c.txt", "two/b.txt", "two/d.txt"]
    // Few contents, some of the same size, so that files share bytes and sizes often.
    let contents = ["same\n", "same\n", "else\n", "other bytes\n", ""]
    var files = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
    for step in 0..<150 {
      let path = paths.randomElement(using: &random) ?? "a.txt"
      let root = Bool.random(using: &random) ? folders.left : folders.right
      let url = root.appending(path: path)
      if Int.random(in: 0..<3, using: &random) == 0 {
        if FileManager.default.fileExists(atPath: url.path) {
          try FileManager.default.removeItem(at: url)
        }
      } else {
        try folders.write(contents.randomElement(using: &random) ?? "", to: url)
      }

      files = FolderComparisonRun.files(afterChangesAt: [path], to: files, with: comparer)

      let fresh = FolderComparisonRun.files(afterChangesAt: [""], to: [], with: comparer)
      #expect(
        Self.summary(of: files) == Self.summary(of: fresh),
        "seed \(seed), step \(step), \(path) in \(root.lastPathComponent)")
    }
  }

  /// Each file of `files` with what happened to it, in the order of the list.
  private static func summary(of files: [CollectedFile]) -> [String] {
    files.map { "\($0.path) \($0.change)" }
  }

  /// Only files of the same size are read: files of other sizes cost no byte, and files that
  /// share a size are read once each where none of them pair.
  @Test func searchReadsOnlyFilesOfTheSameSize() throws {
    let folders = try SampleFolders()
    var deleted: [RenameSearchCandidate] = []
    var added: [RenameSearchCandidate] = []
    for index in 1...300 {
      let old = folders.left.appending(path: "old\(index).txt")
      let new = folders.right.appending(path: "new\(index).txt")
      try folders.write(String(repeating: "a", count: index), to: old)
      try folders.write(String(repeating: "b", count: 300 + index), to: new)
      deleted.append(RenameSearchCandidate(path: "old\(index).txt", url: old))
      added.append(RenameSearchCandidate(path: "new\(index).txt", url: new))
    }

    let apart = SameBytesRenames().search(deleted: deleted, added: added)
    #expect(apart.renames.isEmpty)
    #expect(apart.bytesRead == 0)

    for (index, letter) in ["x", "y", "z"].enumerated() {
      let old = folders.left.appending(path: "same\(index).txt")
      let new = folders.right.appending(path: "same-new\(index).txt")
      try folders.write(String(repeating: letter, count: 1000), to: old)
      try folders.write(String(repeating: letter.uppercased(), count: 1000), to: new)
      deleted.append(RenameSearchCandidate(path: "same\(index).txt", url: old))
      added.append(RenameSearchCandidate(path: "same-new\(index).txt", url: new))
    }
    let sameSize = SameBytesRenames().search(deleted: deleted, added: added)
    #expect(sameSize.renames.isEmpty)
    #expect(sameSize.bytesRead == 6000)
  }

  /// Pairing random lists with random renames, some of which name no deleted or added file or a
  /// file another rename took, loses no file and keeps the order of the list.
  @Test func pairingKeepsEveryFileInExactlyOneEntry() {
    let seed = UInt64(0x5EA_3E9E)
    var random = SplitMix64(seed: seed)
    for round in 0..<200 {
      let files = Self.randomFiles(using: &random)
      let paths = files.map(\.path)
      let renames = (0..<Int.random(in: 0...12, using: &random)).map { _ in
        RenamePairing.Rename(
          from: paths.randomElement(using: &random) ?? "",
          to: paths.randomElement(using: &random) ?? "")
      }

      let paired = RenamePairing.pairing(renames, in: files, key: { $0 })

      let context = "seed \(seed), round \(round)"
      #expect(Self.sides(of: paired.flatMap(\.unpaired)) == Self.sides(of: files), "\(context)")
      // Each side of a renamed file is the file of its own side and path: the earlier side that
      // of the deleted file, the later side that of the added one.
      for file in paired {
        guard let previousPath = file.previousPath else { continue }
        #expect(file.old.url.path == "/sides/old/\(previousPath)", "\(context)")
        #expect(file.new.url.path == "/sides/new/\(file.path)", "\(context)")
      }
      #expect(paired.isEmpty == files.isEmpty, "\(context)")
      #expect(
        zip(paired, paired.dropFirst()).allSatisfy { !$1.precedes($0) }, "\(context)")
      let renamedCount = paired.count { $0.previousPath != nil }
      #expect(paired.count == files.count - renamedCount, "\(context)")
    }
  }

  /// A list of up to 30 files with distinct paths, in the order of the list, each modified,
  /// deleted, added or identical; each side is a file of its own, named after its side and
  /// path.
  private static func randomFiles(using random: inout SplitMix64) -> [CollectedFile] {
    let count = Int.random(in: 0...30, using: &random)
    let paths = Set((0..<count).map { _ in "f\(Int.random(in: 0..<60, using: &random)).txt" })
    let missing = SessionFile(url: URL(filePath: "/dev/null"), label: "")
    return paths.map { path in
      let old = SessionFile(url: URL(filePath: "/sides/old/\(path)"), label: "")
      let new = SessionFile(url: URL(filePath: "/sides/new/\(path)"), label: "")
      let changes: [CollectedFile.Change] = [.modified, .deleted, .added, .identical]
      let change = changes.randomElement(using: &random) ?? .modified
      return CollectedFile(
        old: change == .added ? missing : old, new: change == .deleted ? missing : new,
        difftool: DifftoolContext(path: path), change: change)
    }.sorted { $0.precedes($1) }
  }

  /// Each side of `files` that is there: which side it is, the path of its file, the file that
  /// holds it and what happened to it.
  private static func sides(of files: [CollectedFile]) -> [String] {
    files.flatMap { file in
      [
        file.change == .added ? nil : "old \(file.path) \(file.old.url.path) \(file.change)",
        file.change == .deleted ? nil : "new \(file.path) \(file.new.url.path) \(file.change)",
      ].compactMap(\.self)
    }.sorted()
  }

  /// Waits until `condition` holds for `collection`, checking at each change it reports.
  private static func wait(
    for collection: FileCollection, until condition: @escaping (FileCollection) -> Bool
  ) async {
    guard !condition(collection) else { return }
    let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
    collection.onChange = { _ in continuation.yield() }
    for await _ in changes where condition(collection) {
      break
    }
    collection.onChange = nil
  }
}

/// The search without Git, counting how often it is asked.
private final class CountingRenameSearch: RenameSearch {
  private let calls = Mutex(0)

  /// How often the search was asked.
  var count: Int { calls.withLock { $0 } }

  func renames(
    deleted: [RenameSearchCandidate], added: [RenameSearchCandidate], scratchFolder: URL
  ) -> [RenamePairing.Rename] {
    calls.withLock { $0 += 1 }
    return SameBytesRenames().renames(deleted: deleted, added: added, scratchFolder: scratchFolder)
  }

  func mayPairOtherwise(
    _ moved: RenameSearchCandidate, given changed: [RenameSearchCandidate]
  ) -> Bool {
    SameBytesRenames().mayPairOtherwise(moved, given: changed)
  }
}
