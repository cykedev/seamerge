import AppKit
import Foundation
import GitSupport
import MergeModel
import Synchronization
import Testing

@testable import ByteCompare
@testable import FolderCompare
@testable import SeamergeUI

/// What windows say about files that are neither text nor images.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BinaryComparisonTests {
  private static let title = "Seamerge can’t show the differences of “catalog.sqlite”"
  private static let nextStep = "Open the file in the app that made it."

  // MARK: Windows

  @Test func windowOpensAtOnceAndSaysThenWhereTheBytesDiffer() async throws {
    let database = BinaryFiles.database(50_000)
    let unavailable = try BinaryFiles.comparison(old: database, new: BinaryFiles.edited(database))
    let controller = try Windows.controller(
      for: try await unavailable.emptySession(), content: .unavailable(unavailable),
      context: SampleDiffs.gitContext)
    defer { controller.window?.close() }
    let view = try #require(controller.layout.unavailableView)
    var announcements: [String] = []
    view.announce = { announcements.append($0) }
    let nextStep = Self.nextStep + " Close the window to go on to the next file."
    #expect(BinaryFiles.texts(of: view) == [Self.title, "", nextStep])

    await view.comparison?.value

    let finding = "6 changes, the first at offset 0x1A40. A is 50 KB, B is 54 KB."
    #expect(
      BinaryFiles.texts(of: view).map(Self.withoutSeparators) == [
        Self.title, Self.withoutSeparators(finding), nextStep,
      ])
    // The files were compared before the window showed, which says so once it does.
    #expect(announcements.isEmpty)
    controller.showWindow(nil)
    controller.showWindow(nil)
    #expect(announcements.map(Self.withoutSeparators) == [Self.withoutSeparators(finding)])
  }

  /// The view says that it compares the files once that has taken a moment, and no longer once it
  /// knows how they differ, which VoiceOver hears at once in a window that shows.
  @Test func longComparisonSaysThatItGoesOnUntilItEnds() async throws {
    let (goesOn, end) = AsyncStream.makeStream(of: Never.self)
    var files = BinaryComparison(
      files: try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2])),
      context: SessionContext())
    files.compareBytes = { old, new in
      for await _ in goesOn {}
      return try await ByteComparison.compare(old, new)
    }
    let view = UnavailableComparisonView(title: files.files.title, message: .bytes(files))
    var announcements: [String] = []
    view.announce = { announcements.append($0) }
    let window = NSWindow()
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.contentView = view
    window.orderFront(nil)
    defer { window.close() }

    try await Polling.until(
      { BinaryFiles.texts(of: view)[1] == "Comparing…" }, remaining: "the word of the comparison")
    #expect(view.progress.isShown && announcements.isEmpty)
    end.finish()
    await view.comparison?.value

    #expect(!view.progress.isShown)
    let finding = "1 change, at offset 0x1. Both files are 2 bytes."
    #expect(BinaryFiles.texts(of: view)[1] == finding)
    #expect(announcements == [finding])
  }

  /// All that a window can say fits between the headers and the footer of the smallest one, also
  /// for the longest names that a file can have.
  @Test(arguments: [String(repeating: "a long name ", count: 20) + ".sqlite", longWideName])
  func everyTextFitsInTheSmallestWindow(name: String) async throws {
    let unavailable = try BinaryFiles.comparison(
      old: Data([0, 1]), new: Data([0, 2]), label: name)
    let controller = try Windows.controller(
      for: try await unavailable.emptySession(), content: .unavailable(unavailable))
    let window = try #require(controller.window)
    defer { window.close() }
    window.setContentSize(window.contentMinSize)
    func check(_ comment: String) throws {
      window.contentView?.layoutSubtreeIfNeeded()
      let view = try #require(controller.layout.unavailableView)
      for field in BinaryFiles.fields(of: view) {
        let frame = field.convert(field.bounds, to: view)
        #expect(view.bounds.contains(frame), "\(comment): \(field.stringValue)")
      }
    }

    let url = unavailable.new.url
    let reasons: [SessionLoadingError] = [
      .unreadableFile(url), .filesTooLarge, .comparisonFailed, .undecodableImage(url),
      .binaryFileInPatch(url),
    ]
    for reason in reasons {
      let comparison = UnavailableComparison(
        old: unavailable.old, new: unavailable.new, reason: reason)
      controller.layout.showInPlaceOfTheLines(
        UnavailableComparisonView(
          title: comparison.title, message: comparison.message(in: SampleDiffs.gitContext)))
      try check("\(reason)")
    }
    let sizes = (old: 1_600_000_000, new: 1_600_000_001)
    let findings: [ByteComparison?] = [
      Self.comparison(changing: 0..<sizes.old, oldCount: sizes.old, newCount: sizes.new),
      Self.comparison(
        changing: 0..<sizes.old, oldCount: sizes.old, newCount: sizes.new, alignment: .offset),
      Self.comparison(
        oldCount: sizes.old, newCount: sizes.new, alignment: .offset, joinsNearbyChanges: true),
      nil,
    ]
    for finding in findings {
      var files = BinaryComparison(files: unavailable, context: SampleDiffs.gitContext)
      files.compareBytes = { _, _ in
        guard let finding else { throw ByteCompareError.changedWhileReading }
        return finding
      }
      let view = UnavailableComparisonView(title: unavailable.title, message: .bytes(files))
      controller.layout.showInPlaceOfTheLines(view)
      await view.comparison?.value
      try check("\(BinaryFiles.texts(of: view))")
    }
  }

  @Test func longNameLosesItsMiddle() throws {
    let name = String(repeating: "a", count: 100) + String(repeating: "b", count: 100)
    let comparison = try BinaryFiles.comparison(old: Data(), new: Data(), label: "Data/\(name)")

    let shown = String(repeating: "a", count: 39) + "…" + String(repeating: "b", count: 40)
    #expect(comparison.title == "Seamerge can’t show the differences of “\(shown)”")
  }

  @Test func windowOfAFileThatIsGoneSaysThatItCannotReadIt() async throws {
    let unavailable = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    try FileManager.default.removeItem(at: unavailable.new.url)
    let controller = try Windows.controller(
      for: try await unavailable.emptySession(), content: .unavailable(unavailable))
    defer { controller.window?.close() }
    let view = try #require(controller.layout.unavailableView)

    await view.comparison?.value

    #expect(
      BinaryFiles.texts(of: view) == [
        Self.title,
        "Seamerge can’t read “catalog.sqlite”. Check that it exists and that you may read it.",
      ])
  }

  /// Another app adds to a file while its bytes are read for the first time.
  @Test func fileThatChangesWhileItIsComparedIsComparedAnew() async throws {
    let unavailable = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let url = unavailable.new.url
    let attempts = Mutex(0)
    var files = BinaryComparison(files: unavailable, context: SessionContext())
    files.compareBytes = { old, new in
      if attempts.withLock({
        $0 += 1
        return $0
      }) == 1 {
        try Self.append(Data([3]), to: url)
      }
      return try await ByteComparison.compare(old, new)
    }

    let text = try await files.compare()

    #expect(attempts.withLock(\.self) == 2)
    #expect(text.finding == "1 change, at offset 0x1. A is 2 bytes, B is 3 bytes.")
  }

  @Test func fileThatKeepsChangingSaysSo() async throws {
    let unavailable = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let url = unavailable.new.url
    var files = BinaryComparison(files: unavailable, context: SampleDiffs.gitContext)
    files.compareBytes = { old, new in
      try Self.append(Data([3]), to: url)
      return try await ByteComparison.compare(old, new)
    }

    #expect(
      try await files.compare()
        == BinaryComparison.Text(
          title: Self.title,
          message:
            "Another app keeps writing to the file. Compare it again once that app is done. Close the window to go on to the next file."
        ))
  }

  @Test func anotherFileOfTheWindowEndsTheComparison() async throws {
    let bytes = BinaryFiles.database(400_000)
    let first = try BinaryFiles.comparison(old: bytes, new: Data(bytes.reversed()))
    let second = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2, 3]))
    let controller = try await Windows.controller(
      for: FileCollection(files: [
        BinaryFiles.collected(first, path: "a.bin", number: 1, of: 2),
        BinaryFiles.collected(second, path: "b.bin", number: 2, of: 2),
      ]))
    defer { controller.window?.close() }
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    let comparison = try #require(controller.layout.unavailableView?.comparison)

    controller.showFile(at: 1)
    await controller.fileLoad?.value

    #expect(comparison.isCancelled)
    let view = try #require(controller.layout.unavailableView)
    await view.comparison?.value
    #expect(
      BinaryFiles.texts(of: view)[1]
        == "1 change, at offset 0x1. A is 2 bytes, B is 3 bytes.")
  }

  @Test func closingTheWindowEndsTheComparison() async throws {
    let bytes = BinaryFiles.database(400_000)
    let unavailable = try BinaryFiles.comparison(old: bytes, new: Data(bytes.reversed()))
    let controller = try Windows.controller(
      for: try await unavailable.emptySession(), content: .unavailable(unavailable))
    let view = try #require(controller.layout.unavailableView)
    let comparison = try #require(view.comparison)

    controller.window?.close()

    #expect(comparison.isCancelled)
    #expect(view.comparison == nil)
    await comparison.value
    #expect(BinaryFiles.texts(of: view)[1] == "")
  }

  /// A merge takes one of the files as a whole, wherever they differ.
  @Test func mergeComparesNoBytes() async throws {
    let unavailable = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let merge = await BinaryMerge(
      a: unavailable.old, b: unavailable.new, output: unavailable.new.url,
      found: .read(at: unavailable.new.url))
    let controller = try Windows.controller(
      for: try await merge.emptySession(), content: .binaryMerge(merge))
    defer { controller.window?.close() }

    let view = try #require(controller.layout.unavailableView)
    #expect(view.comparison == nil)
    #expect(BinaryFiles.texts(of: view) == [merge.title, BinaryMerge.message])
  }

  // MARK: Findings

  @Test func newAndDeletedFilesSayHowLargeTheyAre() async throws {
    let bytes = Data(repeating: 0, count: 700)
    let added = try await Self.compared(old: nil, new: bytes)
    let deleted = try await Self.compared(old: bytes, new: nil)

    #expect(added.finding == "The file was added. It is 700 bytes.")
    #expect(deleted.finding == "The file was deleted. It was 700 bytes.")
    #expect(added.title == Self.title && added.message == Self.nextStep)
  }

  @Test func identicalFilesSaySoAndNeedNoOtherApp() async throws {
    let bytes = Data(repeating: 0, count: 700)
    let comparison = BinaryComparison(
      files: try BinaryFiles.comparison(old: bytes, new: bytes), context: SessionContext())
    let text = try await comparison.compare()

    #expect(
      text
        == BinaryComparison.Text(
          title: "The files are identical", finding: "Both files are 700 bytes."))
    #expect(
      comparison.spokenText(of: text) == "The files are identical. Both files are 700 bytes.")
  }

  @Test func emptyFileHasASize() async throws {
    let text = try await Self.compared(old: Data(), new: Data([0]))

    #expect(text.finding == "1 change, at offset 0x0. A is 0 bytes, B is 1 byte.")
  }

  /// Sizes that round to the same number are given to the byte.
  @Test func filesOfAlmostTheSameSizeSayTheirBytes() {
    let finding = Self.comparison(oldCount: 2_580_480, newCount: 2_580_492).sizesText

    #expect(Self.withoutSeparators(finding) == "A is 2580480 bytes, B is 2580492 bytes.")
  }

  @Test func changesThatCoverAlmostEverythingSayWhatThatMeans() throws {
    let covered = 0..<10_000
    let files = BinaryComparison(
      files: try BinaryFiles.comparison(old: Data(), new: Data()), context: SessionContext())
    let compressed = files.text(for: .compared(Self.comparison(changing: covered)))
    let large = files.text(for: .compared(Self.comparison(changing: covered, alignment: .offset)))

    #expect(
      compressed.finding?.split(separator: "\n") == [
        "The changes cover almost the whole file. Both files are 10 KB.",
        "In a compressed or encrypted file, even a small edit can do this.",
      ])
    #expect(
      large.finding
        == "The changes cover almost the whole file. Too large to align. Compared by offset. Both files are 10 KB."
    )
  }

  @Test func filesTooLargeToAlignOrWithTooManyChangesToCountSaySo() {
    let large = Self.comparison(alignment: .offset)
    let coarse = Self.comparison(changing: 0xAB0..<10_000, joinsNearbyChanges: true)

    #expect(
      large.changesText
        == "1 change, at offset 0xAB0. Too large to align. Compared by offset.")
    #expect(
      Self.withoutSeparators(coarse.changesText)
        == "Over 1000000 changes, the first at offset 0xAB0."
    )
  }

  // MARK: Support

  /// What a window says once it compared files with the bytes `old` and `new`.
  private static func compared(old: Data?, new: Data?) async throws -> BinaryComparison.Text {
    try await BinaryComparison(
      files: try BinaryFiles.comparison(old: old, new: new), context: SessionContext()
    ).compare()
  }

  /// A comparison with one change at `changing`, the same offsets in both files.
  private static func comparison(
    changing: Range<Int> = 0xAB0..<0xAB1, oldCount: Int = 10_000, newCount: Int = 10_000,
    alignment: ByteAlignment = .insertedBytes, joinsNearbyChanges: Bool = false
  ) -> ByteComparison {
    ByteComparison(
      changes: [ByteChange(old: changing, new: changing)], oldCount: oldCount, newCount: newCount,
      alignment: alignment, joinsNearbyChanges: joinsNearbyChanges)
  }

  /// A name of 85 characters that take three bytes each, the most that a file can have.
  private nonisolated static let longWideName = String(repeating: "売上", count: 40) + "データベー"

  private nonisolated static func append(_ data: Data, to url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
    try handle.close()
  }

  /// `text` without the separators within its numbers, which follow the region of the Mac.
  private static func withoutSeparators(_ text: String) -> String {
    text.replacing(/(\d)[.,\u{2019}\u{A0}\u{202F}](?=\d)/) { $0.output.1 }
  }
}
