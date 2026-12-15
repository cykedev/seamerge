import Foundation
import MergeModel
import Testing

@testable import SessionStorage

/// The cache of patches on its own: where it keeps the sides of the files of a patch, what it
/// refuses, and which copies it clears out.
@Suite(.timeLimit(.minutes(1)))
struct PatchCacheTests {
  /// A cache in a folder of its own for each test, removed when the test lets go of it.
  private final class Fixture: Sendable {
    let folder: URL
    let cache: PatchCache

    init() {
      folder = FileManager.default.temporaryDirectory.appending(
        path: "PatchCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      cache = PatchCache(folder: folder.appending(path: "Patch", directoryHint: .isDirectory))
    }

    deinit {
      guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
        return
      }
      #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) }
    }

    /// The names of the copies the cache holds, each a folder.
    var copies: [String] {
      get throws {
        let path = cache.folder.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: path).sorted()
      }
    }
  }

  /// A patch of Git that changes a line of one file and adds another file.
  static let patch = Data(
    """
    diff --git a/Sources/greeting.txt b/Sources/greeting.txt
    --- a/Sources/greeting.txt
    +++ b/Sources/greeting.txt
    @@ -1,2 +1,2 @@
     hello
    -world
    +there
    diff --git a/notes.txt b/notes.txt
    new file mode 100644
    --- /dev/null
    +++ b/notes.txt
    @@ -0,0 +1 @@
    +a note

    """.utf8)

  /// The text of the file at `url`.
  static func text(at url: URL) throws -> String {
    String(decoding: try Data(contentsOf: url), as: UTF8.self)
  }

  @Test func copiesOfTheUserLieInTheirCachesFolder() {
    let path = PatchCache.standard.folder.path(percentEncoded: false)

    #expect(path.hasSuffix("/Library/Caches/Seamerge/Patch"))
  }

  @Test func eachFileOfThePatchIsKeptAsItsTwoSidesInAFolderOfItsOwn() async throws {
    let fixture = Fixture()

    let copy = try await fixture.cache.keep(Self.patch, fileName: "change.patch")

    #expect(try fixture.copies == [copy.folder.lastPathComponent])
    #expect(copy.fileName == "change.patch")
    #expect(!copy.isEmpty)
    #expect(copy.files.map(\.path) == ["Sources/greeting.txt", "notes.txt"])
    let changed = copy.files[0]
    #expect(changed.old.url == copy.folder.appending(path: "1/a/greeting.txt"))
    #expect(changed.new.url == copy.folder.appending(path: "1/b/greeting.txt"))
    #expect(try Self.text(at: changed.old.url).contains("world\n"))
    #expect(try Self.text(at: changed.new.url).contains("there\n"))
    #expect(changed.new.label == "Sources/greeting.txt")
    let added = copy.files[1]
    #expect(added.old.url == URL(filePath: "/dev/null"))
    #expect(try Self.text(at: added.new.url) == "a note\n")
    #expect(copy.holds(changed.old.url))
    #expect(!copy.holds(copy.folder))
  }

  /// A path whose last part names no file, holds a NUL or is too long for a file name still
  /// gives the sides of its file, under a name that can be written, labelled with the path.
  @Test(arguments: [
    ("a/x/..", "b/x/..", "file", "x/.."),
    ("a/.", "b/.", "file", "."),
    ("/", "/", "file", "/"),
    (#""a/x\000y""#, #""b/x\000y""#, "x_y", "x\0y"),
    (
      "a/" + String(repeating: "\u{E9}", count: 200),
      "b/" + String(repeating: "\u{E9}", count: 200),
      String(repeating: "\u{E9}", count: 127), String(repeating: "\u{E9}", count: 200)
    ),
  ])
  func fileWhosePathNamesNoFileIsKeptUnderANameThatDoes(
    old: String, new: String, name: String, label: String
  ) async throws {
    let fixture = Fixture()
    let patch = Data("--- \(old)\n+++ \(new)\n@@ -1 +1 @@\n-old\n+new\n".utf8)

    let copy = try await fixture.cache.keep(patch, fileName: nil)

    let file = try #require(copy.files.first)
    #expect(file.new.url.lastPathComponent == name)
    #expect(file.new.label == label)
    #expect(try Self.text(at: file.old.url) == "old\n")
    #expect(try Self.text(at: file.new.url) == "new\n")
  }

  @Test func copyGoesWithItsFolder() async throws {
    let fixture = Fixture()
    let copy = try await fixture.cache.keep(Self.patch, fileName: nil)
    let other = try await fixture.cache.keep(Self.patch, fileName: nil)

    copy.remove()
    copy.remove()

    #expect(try fixture.copies == [other.folder.lastPathComponent])
  }

  @Test func patchThatCannotBeReadKeepsNothing() async throws {
    let fixture = Fixture()

    await #expect(throws: PatchCacheError.unreadablePatch) {
      try await fixture.cache.keep(Data("--- a\n+++ b\n@@ -1,3 +1 @@\n".utf8), fileName: nil)
    }
    #expect(try fixture.copies.isEmpty)
  }

  @Test func patchThatCannotBeWrittenReportsWhy() async throws {
    let fixture = Fixture()
    try FileManager.default.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
    try Data().write(to: fixture.cache.folder)

    let error = await #expect(throws: PatchCacheError.self) {
      try await fixture.cache.keep(Self.patch, fileName: nil)
    }
    guard case .writingFailed(let reason) = error else {
      Issue.record("The cache reported \(String(describing: error))")
      return
    }
    #expect(!reason.isEmpty)
  }

  @Test func leftoversOfAnEarlierRunGoAndCopiesMadeSinceStay() async throws {
    let fixture = Fixture()
    let leftover = try await fixture.cache.keep(Self.patch, fileName: nil)
    let start = Date.now.addingTimeInterval(1)
    try FileManager.default.setAttributes(
      [.creationDate: start.addingTimeInterval(-60)],
      ofItemAtPath: leftover.folder.path(percentEncoded: false))
    let fresh = try await fixture.cache.keep(Self.patch, fileName: nil)
    try FileManager.default.setAttributes(
      [.creationDate: start.addingTimeInterval(60)],
      ofItemAtPath: fresh.folder.path(percentEncoded: false))

    await fixture.cache.removeLeftovers(madeBefore: start)

    #expect(try fixture.copies == [fresh.folder.lastPathComponent])
  }
}
