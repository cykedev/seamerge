import Foundation
import Testing

@testable import SessionStorage

/// The cache of pasted text on its own: where it keeps a copy, how it counts its lines, what it
/// reports when it cannot keep one, and which copies it clears out.
@Suite(.timeLimit(.minutes(1)))
struct PastedTextCacheTests {
  /// A cache in a folder of its own for each test, removed when the test lets go of it.
  private final class Fixture: Sendable {
    let folder: URL
    let cache: PastedTextCache

    init() {
      folder = FileManager.default.temporaryDirectory.appending(
        path: "PastedTextCacheTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      cache = PastedTextCache(
        folder: folder.appending(path: "Clipboard", directoryHint: .isDirectory))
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

  /// When the tests paste their text.
  static let pastedAt = Date(timeIntervalSinceReferenceDate: 800_000_000)

  @Test func copiesOfTheUserLieInTheirCachesFolder() {
    let path = PastedTextCache.standard.folder.path(percentEncoded: false)

    #expect(path.hasSuffix("/Library/Caches/Seamerge/Clipboard"))
  }

  @Test func textIsKeptInUTF8WithItsLineBreaksInAFolderOfItsOwn() throws {
    let fixture = Fixture()
    let text = "first\r\nsecond\rthird ✓"

    let copy = try fixture.cache.keep(text, pastedAt: Self.pastedAt)
    let other = try fixture.cache.keep(text, pastedAt: Self.pastedAt)

    #expect(try Data(contentsOf: copy.url) == Data(text.utf8))
    #expect(copy.url.lastPathComponent == "Clipboard.txt")
    #expect(copy.lineCount == 3)
    #expect(copy.date == Self.pastedAt)
    #expect(copy != other)
    let folders = [copy, other].map { $0.url.deletingLastPathComponent().lastPathComponent }
    #expect(try fixture.copies == folders.sorted())
  }

  @Test func copyGoesWithItsFolder() throws {
    let fixture = Fixture()
    let copy = try fixture.cache.keep("gone\n", pastedAt: Self.pastedAt)
    let other = try fixture.cache.keep("stays\n", pastedAt: Self.pastedAt)

    copy.remove()
    copy.remove()

    #expect(try fixture.copies == [other.url.deletingLastPathComponent().lastPathComponent])
  }

  @Test func linesAreCountedAsThePanesCountThem() {
    let cases: [(String, Int)] = [
      ("", 0), ("a", 1), ("a\n", 1), ("a\nb", 2), ("a\r\nb\r\n", 2), ("a\rb\r", 2), ("\n\n", 2),
      ("a\r\n\nb", 3),
    ]
    for (text, count) in cases {
      #expect(PastedTextCache.lineCount(of: Data(text.utf8)) == count, "\(text.debugDescription)")
    }
  }

  @Test func textThatCannotBeWrittenReportsWhy() throws {
    let fixture = Fixture()
    try FileManager.default.createDirectory(at: fixture.folder, withIntermediateDirectories: true)
    try Data().write(to: fixture.cache.folder)

    let error = #expect(throws: PastedTextCacheError.self) {
      try fixture.cache.keep("text\n", pastedAt: Self.pastedAt)
    }
    guard case .writingFailed(let reason) = error else {
      Issue.record("The cache reported \(String(describing: error))")
      return
    }
    #expect(!reason.isEmpty)
  }

  @Test func leftoversOfAnEarlierRunGoAndCopiesMadeSinceStay() async throws {
    let fixture = Fixture()
    let leftover = try fixture.cache.keep("old\n", pastedAt: Self.pastedAt)
    let start = Date.now.addingTimeInterval(1)
    try FileManager.default.setAttributes(
      [.creationDate: start.addingTimeInterval(-60)],
      ofItemAtPath: leftover.url.deletingLastPathComponent().path(percentEncoded: false))
    let fresh = try fixture.cache.keep("new\n", pastedAt: .now)
    try FileManager.default.setAttributes(
      [.creationDate: start.addingTimeInterval(1)],
      ofItemAtPath: fresh.url.deletingLastPathComponent().path(percentEncoded: false))

    await fixture.cache.removeLeftovers(madeBefore: start)

    #expect(try fixture.copies == [fresh.url.deletingLastPathComponent().lastPathComponent])
  }
}
