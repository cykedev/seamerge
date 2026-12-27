import Foundation
import MergeModel
import Testing

@testable import SessionStorage

/// The cache of the sides of files with conflict markers on its own: where it keeps them, what
/// it refuses, and which copies it clears out.
@Suite(.timeLimit(.minutes(1)))
struct ConflictCacheTests {
  /// A cache and a file in a folder of their own for each test, removed when the test lets go of
  /// them.
  private final class Fixture: Sendable {
    let folder: URL
    let cache: ConflictCache

    init() throws {
      folder = FileManager.default.temporaryDirectory.appending(
        path: "ConflictCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      cache = ConflictCache(
        folder: folder.appending(path: "Conflicts", directoryHint: .isDirectory))
    }

    deinit {
      #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) }
    }

    /// Writes `text` into the file `name` of the folder and returns where it is.
    func file(_ name: String, _ text: String) throws -> URL {
      let url = folder.appending(path: name)
      try Data(text.utf8).write(to: url)
      return url
    }

    /// The names of the copies the cache holds, each a folder.
    var copies: [String] {
      get throws {
        let path = cache.folder.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: path)
      }
    }
  }

  static func text(at url: URL) throws -> String {
    String(decoding: try Data(contentsOf: url), as: UTF8.self)
  }

  @Test func eachSideIsKeptUnderTheNameOfTheFileInAFolderOfItsOwn() async throws {
    let fixture = try Fixture()
    let file = try fixture.file(
      "Login.swift", "u\n<<<<<<< HEAD\nb\n||||||| o\nx\n=======\na\n>>>>>>> f\nv\n")

    let copy = try await fixture.cache.keep(sidesOf: file)

    #expect(copy.file == file)
    #expect(try Self.text(at: copy.a) == "u\na\nv\n")
    #expect(try Self.text(at: try #require(copy.base)) == "u\nx\nv\n")
    #expect(try Self.text(at: copy.b) == "u\nb\nv\n")
    #expect([copy.a, copy.b].allSatisfy { $0.lastPathComponent == "Login.swift" })
    #expect(Set([copy.a, copy.b].map { $0.deletingLastPathComponent() }).count == 2)
    #expect(copy.holds(copy.a) && !copy.holds(file))
    #expect(copy.conflictCount == 1)
    copy.remove()
    #expect(try fixture.copies.isEmpty)
  }

  @Test func fileWithoutConflictsOrWithBrokenMarkersLeavesNoCopy() async throws {
    let fixture = try Fixture()
    let plain = try fixture.file("plain.txt", "Title\n=======\n")
    let broken = try fixture.file("broken.txt", "<<<<<<< HEAD\nb\n")

    await #expect(throws: ConflictCacheError.unreadable(.noConflictMarkers)) {
      try await fixture.cache.keep(sidesOf: plain)
    }
    await #expect(throws: ConflictCacheError.self) {
      try await fixture.cache.keep(sidesOf: broken)
    }
    #expect(try fixture.copies.isEmpty)
  }

  /// Another program may put a link into the path of a file after the helper checked it, which
  /// is then not read; only a file that the user chose in the app may lie behind one.
  @Test func fileBehindALinkGivesItsSidesOnlyWhereTheUserChoseIt() async throws {
    let fixture = try Fixture()
    let conflict = "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> f\n"
    let elsewhere = fixture.folder.appending(path: "elsewhere", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    _ = try fixture.file("elsewhere/story.txt", conflict)
    let checked = fixture.folder.appending(path: "checked")
    try FileManager.default.createSymbolicLink(
      atPath: checked.path, withDestinationPath: elsewhere.path)
    let file = checked.appending(path: "story.txt")

    await #expect(throws: ConflictCacheError.self) {
      try await fixture.cache.keep(sidesOf: file, checkedAt: file)
    }
    #expect(try fixture.copies.isEmpty)

    let copy = try await fixture.cache.keep(sidesOf: file)
    #expect(copy.file == file)
    #expect(try Self.text(at: copy.a) == "a\n")
  }

  /// The helper read the file itself, whatever other names it has, so its sides are kept.
  @Test func fileWithAnotherNameGivesItsSides() async throws {
    let fixture = try Fixture()
    let file = try fixture.file("story.txt", "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> f\n")
    try FileManager.default.linkItem(at: file, to: fixture.folder.appending(path: "other.txt"))

    let copy = try await fixture.cache.keep(sidesOf: file, checkedAt: file)

    #expect(try Self.text(at: copy.a) == "a\n")
  }

  @Test func newSidesTakeThePlacesOfTheOldOnesAndABaseComesAndGoes() async throws {
    let fixture = try Fixture()
    let file = try fixture.file("story.txt", "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> f\n")
    let copy = try await fixture.cache.keep(sidesOf: file)

    let withBase = try await copy.replacingSides(
      with: ConflictFile(bytes: Data("<<<<<<< H\nb2\n||||||| o\nx\n=======\na2\n>>>>>>> f\n".utf8)))
    let base = try #require(withBase.base)
    #expect(withBase.a == copy.a && withBase.b == copy.b)
    #expect(try Self.text(at: withBase.a) == "a2\n" && Self.text(at: base) == "x\n")

    let withoutBase = try await withBase.replacingSides(
      with: ConflictFile(bytes: Data("<<<<<<< H\nb3\n=======\na3\n>>>>>>> f\n".utf8)))
    #expect(withoutBase.base == nil)
    #expect(!FileManager.default.fileExists(atPath: base.path(percentEncoded: false)))
    #expect(try Self.text(at: withoutBase.b) == "b3\n")
    #expect(try fixture.copies.count == 1)
  }

  /// The copies of a file of 50 000 lines with 40 conflicts, as in the test repository `big`, take
  /// no more than the file three times over; the sizes are printed with the test.
  @Test func copiesOfALargeFileTakeAtMostThreeTimesItsSize() async throws {
    let fixture = try Fixture()
    var text = ""
    for line in 1...50_000 {
      text +=
        line % 1250 == 0
        ? "<<<<<<< HEAD\nline \(line) from main\n=======\nline \(line) from feature\n"
          + ">>>>>>> feature\n"
        : "line \(line)\n"
    }
    let file = try fixture.file("big.txt", text)

    let copy = try await fixture.cache.keep(sidesOf: file)

    let sizes = try [copy.a, copy.b].map {
      try #require(try $0.resourceValues(forKeys: [.fileSizeKey]).fileSize)
    }
    let fileSize = text.utf8.count
    print("big.txt: \(fileSize) bytes, copies \(sizes) bytes, \(copy.conflictCount) conflicts")
    #expect(copy.conflictCount == 40)
    #expect(sizes.allSatisfy { $0 < fileSize })
    #expect(sizes.reduce(0, +) <= 3 * fileSize)
  }

  @Test func leftoversMadeBeforeADateGoAndLaterOnesStay() async throws {
    let fixture = try Fixture()
    let file = try fixture.file("a.txt", "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> f\n")
    let current = try await fixture.cache.keep(sidesOf: file)
    let date = Date.now.addingTimeInterval(1)
    try FileManager.default.setAttributes(
      [.creationDate: date.addingTimeInterval(60)], ofItemAtPath: current.folder.path)
    let leftover = try await fixture.cache.keep(sidesOf: file)
    try FileManager.default.setAttributes(
      [.creationDate: date.addingTimeInterval(-60)], ofItemAtPath: leftover.folder.path)

    await fixture.cache.removeLeftovers(madeBefore: date)

    #expect(try fixture.copies == [current.folder.lastPathComponent])
  }
}
