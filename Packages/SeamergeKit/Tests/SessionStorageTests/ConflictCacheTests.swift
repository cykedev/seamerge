import Foundation
import Testing

@testable import SessionStorage

/// The copies that version 1.2.0 left of the sides of files with conflict markers: which of
/// them go, and that nothing else does.
@Suite(.timeLimit(.minutes(1)))
struct ConflictCacheTests {
  /// The folder of the app in a folder of its own for each test, removed when the test lets go
  /// of it.
  private final class Fixture: Sendable {
    let root: URL
    let app: URL
    let cache: ConflictCache

    init() throws {
      root = FileManager.default.temporaryDirectory.appending(
        path: "ConflictCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      app = root.appending(path: "Seamerge", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
      cache = ConflictCache(folder: app.appending(path: "Conflicts", directoryHint: .isDirectory))
    }

    deinit {
      #expect(throws: Never.self) { try FileManager.default.removeItem(at: root) }
    }

    /// Makes a copy as version 1.2.0 did, `<name>/a/story.txt`, in `folder`, `age` seconds
    /// before now.
    func copy(_ name: String, in folder: URL, age: TimeInterval) throws -> URL {
      let copy = folder.appending(path: name, directoryHint: .isDirectory)
      let side = copy.appending(path: "a", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: side, withIntermediateDirectories: true)
      try Data("theirs\n".utf8).write(to: side.appending(path: "story.txt"))
      try FileManager.default.setAttributes(
        [.creationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: copy.path)
      return copy
    }
  }

  /// A copy made since the app started belongs to a window of version 1.2.0 that runs
  /// beside this one.
  @Test func leftoversMadeBeforeADateGoAndLaterOnesStay() async throws {
    let fixture = try Fixture()
    let leftover = try fixture.copy("leftover", in: fixture.cache.folder, age: 3600)
    let current = try fixture.copy("current", in: fixture.cache.folder, age: -3600)
    let other = try fixture.copy("Patches", in: fixture.app, age: 3600)

    await fixture.cache.removeLeftovers(madeBefore: .now)

    #expect(!FileManager.default.fileExists(atPath: leftover.path))
    #expect(FileManager.default.fileExists(atPath: current.path))
    #expect(FileManager.default.fileExists(atPath: other.path))
  }

  @Test func folderThatIsNotThereHasNothingToRemove() async throws {
    let fixture = try Fixture()

    await fixture.cache.removeLeftovers(madeBefore: .now)

    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.app.path).isEmpty)
  }

  /// A link in place of the folder of the copies, or of the folder of the app around it, leads to
  /// files that are not the app's, which stay.
  @Test(arguments: ["Conflicts", "Seamerge"])
  func nothingBehindALinkInPlaceOfAFolderOfTheAppGoes(linked: String) async throws {
    let fixture = try Fixture()
    let elsewhere = fixture.root.appending(path: "elsewhere", directoryHint: .isDirectory)
    let holder = linked == "Conflicts" ? elsewhere : elsewhere.appending(path: "Conflicts")
    let document = try fixture.copy("document", in: holder, age: 3600)
    let place = linked == "Conflicts" ? fixture.cache.folder : fixture.app
    if linked == "Seamerge" {
      try FileManager.default.removeItem(at: fixture.app)
    }
    try FileManager.default.createSymbolicLink(
      atPath: place.path, withDestinationPath: elsewhere.path)

    await fixture.cache.removeLeftovers(madeBefore: .now)

    #expect(FileManager.default.fileExists(atPath: document.appending(path: "a/story.txt").path))
  }

  /// A link among the copies goes, and what it leads to stays.
  @Test func linkAmongTheCopiesGoesWithoutWhatItLeadsTo() async throws {
    let fixture = try Fixture()
    let elsewhere = fixture.root.appending(path: "elsewhere", directoryHint: .isDirectory)
    let document = try fixture.copy("document", in: elsewhere, age: 3600)
    let leftover = try fixture.copy("leftover", in: fixture.cache.folder, age: 3600)
    let links = [
      fixture.cache.folder.appending(path: "link"), leftover.appending(path: "b"),
    ]
    for link in links {
      try FileManager.default.createSymbolicLink(
        atPath: link.path, withDestinationPath: elsewhere.path)
    }

    await fixture.cache.removeLeftovers(madeBefore: .now.addingTimeInterval(1))

    #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.cache.folder.path) == [])
    #expect(FileManager.default.fileExists(atPath: document.appending(path: "a/story.txt").path))
  }
}
