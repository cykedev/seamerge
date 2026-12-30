import Foundation
import GitSupport
import MergeModel
import Synchronization
import Testing

@testable import ByteCompare
@testable import SeamergeUI

/// Reading the bytes of files that are neither text nor images, and what the window says about
/// how they differ.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HexSidesTests {
  /// The sides of a comparison of files with the bytes `old` and `new`.
  private static func sides(old: Data?, new: Data?) async throws -> HexSides {
    let files = try BinaryFiles.comparison(old: old, new: new)
    return try await HexSides.read(old: files.old, new: files.new)
  }

  /// Sides of `count` bytes each with one change at `changing`, the same offsets in both files.
  private static func sides(
    count: Int = 10_000, changing: Range<Int> = 0xAB0..<0xAB1,
    alignment: ByteAlignment = .insertedBytes, joinsNearbyChanges: Bool = false
  ) -> HexSides {
    let bytes = ByteSource(Data(count: 10_000))
    return HexSides(
      old: bytes, new: bytes,
      comparison: ByteComparison(
        changes: [ByteChange(old: changing, new: changing)], oldCount: count, newCount: count,
        alignment: alignment, joinsNearbyChanges: joinsNearbyChanges))
  }

  private nonisolated static func append(_ data: Data, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
    try handle.close()
  }

  @Test func newFileHasNoOldSideAndIsOneChange() async throws {
    let sides = try await Self.sides(old: nil, new: Data([0, 1, 2]))

    #expect(sides.byteCount(of: .a) == nil && sides.byteCount(of: .b) == 3)
    #expect(sides.comparison.changes == [ByteChange(old: 0..<0, new: 0..<3)])
    #expect(sides.subtitle(isRenamed: false) == "1 addition")
  }

  @Test func deletedFileIsADeletion() async throws {
    let sides = try await Self.sides(old: Data([0, 1, 2]), new: nil)

    #expect(sides.subtitle(isRenamed: false) == "1 deletion")
  }

  @Test func sameBytesAreNoChangesOrARename() async throws {
    let sides = try await Self.sides(old: Data([0, 1]), new: Data([0, 1]))

    #expect(sides.subtitle(isRenamed: false) == "No changes")
    #expect(sides.subtitle(isRenamed: true) == "Renamed without changes")
    #expect(sides.note == nil)
  }

  /// Another app adds to a file while its bytes are read for the first time.
  @Test func fileThatChangesWhileItIsComparedIsComparedAnew() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let url = files.new.url
    let attempts = Mutex(0)

    let sides = try await HexSides.read(old: files.old, new: files.new) { old, new, _, _ in
      let attempt = attempts.withLock {
        $0 += 1
        return $0
      }
      if attempt == 1 {
        try Self.append(Data([3]), to: url)
      }
      return try await ByteComparison.compare(old, new)
    }

    #expect(attempts.withLock(\.self) == 2)
    #expect(sides.byteCount(of: .b) == 3 && sides.comparison.newCount == 3)
  }

  @Test func fileThatKeepsChangingSaysSo() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let url = files.new.url

    await #expect(throws: SessionLoadingError.filesKeepChanging) {
      _ = try await HexSides.read(old: files.old, new: files.new) { old, new, _, _ in
        try Self.append(Data([3]), to: url)
        return try await ByteComparison.compare(old, new)
      }
    }
    let unavailable = UnavailableComparison(
      old: files.old, new: files.new, reason: .filesKeepChanging)
    #expect(
      unavailable.message(in: SessionContext())
        == "Another app keeps writing to the file. Seamerge compares it again once that app is done."
    )
  }

  /// Whoever waits learns at once that bytes are compared, then how far that is.
  @Test func readingTellsItsProgressFromTheStart() async throws {
    let bytes = BinaryFiles.database(400_000)
    let files = try BinaryFiles.comparison(old: bytes, new: Data(bytes.reversed()))
    let percents = Mutex<[Int]>([])

    _ = try await HexSides.read(
      old: files.old, new: files.new,
      reporting: { percent in percents.withLock { $0.append(percent) } })

    let told = percents.withLock(\.self)
    #expect(told.first == 0 && told.count > 3 && told == told.sorted())
  }

  @Test func fileThatIsGoneCannotBeRead() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    try FileManager.default.removeItem(at: files.new.url)

    await #expect(throws: SessionLoadingError.unreadableFile(files.new.url)) {
      _ = try await HexSides.read(old: files.old, new: files.new)
    }
  }

  @Test func noteSaysWhyThereMayBeMoreChangesThanEdits() {
    let covered = 0..<10_000

    #expect(
      Self.sides(changing: covered).note
        == "The changes cover almost the whole file. In a compressed or encrypted file, even a small edit can do this."
    )
    // Whoever compares by offset knows why all bytes after inserted ones differ.
    #expect(Self.sides(changing: covered, alignment: .offset).note == nil)
    #expect(
      Self.sides(count: 1_000_000_001, alignment: .offset).note
        == "Too large to align. Compared by offset.")
    #expect(Self.sides(count: 1_000_000_000).note == nil)
    #expect(Self.sides().note == nil)
  }

  @Test func changesTooManyToCountSaySo() {
    let subtitle = Self.sides(joinsNearbyChanges: true).subtitle(isRenamed: false)

    // The separators within the number follow the region of the Mac.
    #expect(subtitle.filter { $0.isNumber || $0.isLetter } == "Over1000000changes")
  }
}
