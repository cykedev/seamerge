import AppKit
import ByteCompare
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import Synchronization
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Files that change on disk while a window shows their bytes: it never shows bytes that belong
/// to another comparison than the one in view, and compares the files anew.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexReloadTests {
  /// The comparison of a file of `count` bytes with six changes.
  private static func files(of count: Int = 200_000) throws -> UnavailableComparison {
    let old = BinaryFiles.database(count)
    return try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old))
  }

  private static let otherBytes = Data(repeating: 0xEE, count: 64)

  /// The rows of `side` in view, as `hex` draws them.
  private func shownRows(of side: Side, in hex: HexPanes) throws -> [HexRow] {
    try hex.visibleRows.map { try HexReading.row(at: $0.row, on: side, of: hex) }
  }

  // MARK: Changes in place

  /// A database writes into its file: the change shows as one, and the top byte stays.
  @Test func bytesWrittenInPlaceAreComparedAnewWhereTheWindowStands() async throws {
    let files = try Self.files()
    let controller = try await BinaryFiles.window(of: files)
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    controller.showAllLines(nil)
    controller.selectNextChange(nil)
    window.makeFirstResponder(hex.panes[.b]?.focusView)
    hex.panes[.a]?.scroll(toTopRow: 9_375.5)
    #expect(hex.place?.top.old == 150_000)

    try BinaryFiles.write(Self.otherBytes, at: 150_016, into: files.new.url)
    await controller.diskWatch.reloadChangedFiles()

    let reloaded = try #require(controller.phase.hex)
    #expect(reloaded !== hex)
    #expect(reloaded.changeCount == 7 && controller.summary.changes == "7 changes")
    #expect(reloaded.place?.top.old == 150_000 && reloaded.place?.fraction == 0.5)
    #expect(reloaded.current == 1)
    #expect(window.firstResponder === reloaded.panes[.b]?.focusView)
    let row = try #require(try shownRows(of: .b, in: reloaded).first { $0.offset == 150_016 })
    #expect(row.cells == Array(repeating: .byte(0xEE, isHighlighted: true), count: 16))
  }

  /// Until the files are at rest and compared, rows that would need the new bytes stay empty.
  @Test func bytesOfAnotherComparisonNeverShow() async throws {
    let quiet = QuietTime()
    let files = try Self.files(of: 600_000)
    let controller = try await BinaryFiles.window(
      of: files, pauseBetweenLooks: { try await quiet.wait() })
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    controller.showAllLines(nil)

    // Beyond what the window has read around its place.
    try BinaryFiles.write(Self.otherBytes, at: 500_000, into: files.new.url)
    hex.panes[.a]?.scroll(toTopRow: 31_240)

    #expect(try shownRows(of: .b, in: hex).allSatisfy(\.cells.isEmpty))
    #expect(try shownRows(of: .a, in: hex).allSatisfy { !$0.cells.isEmpty })
    try await Polling.until(
      {
        quiet.pass()
        return controller.phase.hex !== hex
      }, remaining: "the comparison anew")
    let reloaded = try #require(controller.phase.hex)
    #expect(reloaded.place?.top.old == 499_840)
    let bytes = try shownRows(of: .b, in: reloaded).flatMap(\.cells)
    #expect(bytes.count { $0 == .byte(0xEE, isHighlighted: true) } == 64)
    #expect(!controller.showsComparisonProgress)
  }

  // MARK: Other files

  @Test func replacedFileIsComparedAnewWithThePlaceMovingAlong() async throws {
    let files = try Self.files()
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    controller.selectLastChange(nil)
    controller.selectPreviousChange(nil)
    let start = try #require(hex.place?.current)
    hex.hexPane(try #require(hex.panes[.a]), didAskToExpandRun: 1)
    let hidden = hex.hiddenByteCount

    // A change comes before all others, so that every later one has another number.
    var bytes = try Data(contentsOf: files.new.url)
    bytes[0x100] ^= 1
    try bytes.write(to: files.new.url, options: .atomic)
    await controller.diskWatch.reloadChangedFiles()

    let reloaded = try #require(controller.phase.hex)
    #expect(reloaded.changeCount == 7 && reloaded.current == 5)
    #expect(reloaded.place?.current == start)
    // The run that the user expanded stays so; the first one gave rows to the new change.
    #expect(reloaded.place?.expandedRuns.count == 1)
    #expect(reloaded.hiddenByteCount < hidden && reloaded.hiddenByteCount > hidden - 256)
  }

  /// Bytes that come before the place in one file leave the view and the current change at the same
  /// bytes of the other one, whichever file it is.
  @Test(arguments: [Role.a, .b])
  func bytesInsertedBeforeThePlaceLeaveItWhereItIs(changedRole: Role) async throws {
    func offset(_ place: BytePlace?) -> Int? {
      changedRole == .a ? place?.new : place?.old
    }
    for collapses in [false, true] {
      let files = try Self.files(of: 400_000)
      let controller = try await BinaryFiles.window(of: files)
      defer { controller.window?.close() }
      let hex = try #require(controller.phase.hex)
      for _ in 0..<3 {
        controller.selectNextChange(nil)
      }
      #expect(hex.current == 3)
      if !collapses {
        controller.showAllLines(nil)
        hex.panes[.a]?.scroll(toTopRow: 15_000.5)
        #expect(hex.place?.top.old == 240_000)
      }
      let place = try #require(hex.place)

      let url = changedRole == .a ? files.old.url : files.new.url
      var bytes = try Data(contentsOf: url)
      bytes.insert(contentsOf: BinaryFiles.database(100_000).reversed(), at: 0x40)
      try bytes.write(to: url, options: .atomic)
      await controller.diskWatch.reloadChangedFiles()

      let reloaded = try #require(controller.phase.hex)
      #expect(reloaded.changeCount == 7 && reloaded.current == 4)
      #expect(offset(reloaded.place?.current) == offset(place.current))
      #expect(offset(reloaded.place?.top) == offset(place.top))
      // The text moves by whole points.
      let (now, before) = (try #require(reloaded.place?.fraction), place.fraction)
      #expect(abs(now - before) <= 1 / Theme().rowHeight)
    }
  }

  /// New changes show rows that were hidden between the top and the current change, which stays in
  /// view at its height, so that the window shows the change that the toolbar counts.
  @Test func currentChangeInViewStaysThereAmongNewOnes() async throws {
    let files = try Self.files(of: 400_000)
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    controller.selectNextChange(nil)
    controller.selectNextChange(nil)
    let place = try #require(hex.place)
    let height = try #require(place.rowsAboveCurrent)

    // Between the changes before it, behind the bars.
    for offset in stride(from: 0x1B00, to: 0x3800, by: 0x200) {
      try BinaryFiles.write(Self.otherBytes, at: offset, into: files.new.url)
    }
    await controller.diskWatch.reloadChangedFiles()

    let reloaded = try #require(controller.phase.hex)
    #expect(reloaded.changeCount > 15 && reloaded.place?.current == place.current)
    #expect(reloaded.place?.rowsAboveCurrent == height)
    #expect(reloaded.visibleRows.contains { $0.isCurrent })
  }

  /// Where the current change went, the next one takes its place, and the window goes there.
  @Test func changeAfterOneThatWentComesIntoView() async throws {
    let files = try Self.files(of: 400_000)
    let old = try Data(contentsOf: files.old.url)
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    controller.showAllLines(nil)
    controller.selectLastChange(nil)
    controller.selectPreviousChange(nil)
    #expect(controller.phase.hex?.current == 4)

    // The last of the five single bytes is as before; the bytes at the end stay.
    let offset = 0x1A40 + 4 * 4096
    try BinaryFiles.write(old[offset..<offset + 1], at: offset, into: files.new.url)
    await controller.diskWatch.reloadChangedFiles()

    let reloaded = try #require(controller.phase.hex)
    #expect(reloaded.changeCount == 5 && reloaded.current == 4)
    #expect(reloaded.visibleRows.contains { $0.isCurrent })
  }

  /// The missing side of a new file never changes, and has no offset that could tell the place.
  @Test func newFileKeepsItsPlaceAsItChanges() async throws {
    let bytes = BinaryFiles.database(200_000)
    let files = try BinaryFiles.comparison(old: nil, new: bytes)
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    hex.panes[.a]?.scroll(toTopRow: 9_375)
    let top = try #require(hex.place?.top)
    #expect(top.new == 150_000)

    try (bytes + Data([1, 2, 3])).write(to: files.new.url, options: .atomic)
    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.hex !== hex && controller.phase.hex?.place?.top == top)
  }

  /// Which bytes of a change differ, only the other file tells; while it is another one, none
  /// stands out, though the row keeps the tint and the mark of its change.
  @Test func bytesBesideAFileOfAnotherComparisonDoNotStandOut() async throws {
    let quiet = QuietTime()
    let files = try Self.files(of: 600_000)
    let controller = try await BinaryFiles.window(
      of: files, pauseBetweenLooks: { try await quiet.wait() })
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    controller.showAllLines(nil)
    let row = 0x1A40 / 16
    let before = try HexReading.row(at: row, on: .a, of: hex)
    #expect(before.cells.count { $0.isHighlighted } == 1)

    try BinaryFiles.write(Self.otherBytes, at: 500_000, into: files.new.url)
    // The window reads other bytes, and has to read those of the first change again.
    _ = try HexReading.row(at: 31_250, on: .a, of: hex)
    _ = try HexReading.row(at: 31_250, on: .b, of: hex)
    let beside = try HexReading.row(at: row, on: .a, of: hex)

    #expect(beside.cells.count == 16 && !beside.cells.contains { $0.isHighlighted })
    #expect(beside.change == before.change && beside.change?.marker == .changed)
    #expect(try HexReading.row(at: row, on: .b, of: hex) == HexRow())
  }

  @Test func fileCutShortShowsWhatIsLeft() async throws {
    let files = try Self.files()
    let controller = try await BinaryFiles.window(of: files)
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    controller.selectLastChange(nil)
    let handle = try FileHandle(forWritingTo: files.new.url)
    try handle.truncate(atOffset: 100)
    try handle.close()
    controller.showAllLines(nil)
    _ = try Rendering.bitmap(of: window)

    try await Polling.until({ controller.phase.hex !== hex }, remaining: "the comparison anew")

    let reloaded = try #require(controller.phase.hex)
    #expect(reloaded.sides.byteCount(of: .b) == 100)
    #expect(reloaded.changeCount == 1 && reloaded.current == 0)
  }

  @Test func fileThatIsGoneSaysWhy() async throws {
    let files = try Self.files()
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    try FileManager.default.removeItem(at: files.new.url)

    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.unavailable?.reason == .unreadableFile(files.new.url))
  }

  /// A build removes the file, and writes it anew after a while.
  @Test func fileThatIsBackIsComparedAgain() async throws {
    let files = try Self.files()
    let bytes = try Data(contentsOf: files.new.url)
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    try FileManager.default.removeItem(at: files.new.url)
    try await Polling.until(
      { controller.phase.unavailable != nil }, remaining: "the word that the file is gone")
    // Still gone: the window goes on saying so.
    await controller.diskWatch.reloadChangedFiles()
    #expect(controller.phase.unavailable?.reason == .unreadableFile(files.new.url))

    try (bytes + Data([1, 2, 3])).write(to: files.new.url)
    try await Polling.until({ controller.phase.hex != nil }, remaining: "the bytes")

    #expect(controller.phase.hex?.sides.byteCount(of: .b) == bytes.count + 3)
    #expect(controller.summary.changes == "6 changes")
  }

  @Test func imageThatIsBackShowsAsAnImage() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let bytes = try Data(contentsOf: new)
    let controller = try await SampleImages.controller(old: old, new: new)
    defer { controller.window?.close() }
    try FileManager.default.removeItem(at: new)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.unavailable != nil)

    try bytes.write(to: new)
    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.images != nil)
  }

  /// A file that another app saves again unchanged says nothing and stays where it is.
  @Test func fileWithTheSameBytesSaysNothing() async throws {
    let files = try Self.files()
    let controller = try await BinaryFiles.window(of: files)
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    controller.window?.orderFront(nil)

    // Nothing changed at all: the window keeps what it shows.
    await controller.diskWatch.reloadChangedFiles()
    #expect(controller.phase.hex === hex)

    try Data(contentsOf: files.new.url).write(to: files.new.url, options: .atomic)
    await controller.diskWatch.reloadChangedFiles()
    let place = try #require(controller.phase.hex?.place)
    #expect(place.top == hex.place?.top && place.current == hex.place?.current)
    #expect(announcements.isEmpty)

    try BinaryFiles.write(Self.otherBytes, at: 150_016, into: files.new.url)
    await controller.diskWatch.reloadChangedFiles()
    #expect(announcements == ["Files compared. 7 Changes"])
  }

  /// A file that another app does not stop writing to is not compared again and again, but only
  /// once it is at rest.
  @Test func fileThatKeepsChangingSaysSoUntilItIsAtRest() async throws {
    let quiet = QuietTime()
    let files = try Self.files()
    let attempts = Mutex(0)
    let controller = try await BinaryFiles.window(
      of: files,
      compareBytes: { _, _, _, _ in
        attempts.withLock { $0 += 1 }
        throw ByteCompareError.changedWhileReading
      }, pauseBetweenLooks: { try await quiet.wait() })
    defer { controller.window?.close() }
    try BinaryFiles.write(Self.otherBytes, at: 150_016, into: files.new.url)

    await controller.diskWatch.reloadChangedFiles()
    #expect(controller.phase.unavailable?.reason == .filesKeepChanging)
    try BinaryFiles.write(Self.otherBytes, at: 100_000, into: files.new.url)
    await quiet.waitForWait { true }
    #expect(attempts.withLock(\.self) == 3)

    try await Polling.until(
      {
        quiet.pass()
        return attempts.withLock(\.self) >= 6
      }, remaining: "the comparison of the file at rest")

    #expect(controller.phase.unavailable?.reason == .filesKeepChanging)
  }

  /// An image that another app writes other bytes into is no image any more, but still a file.
  @Test func imageThatIsNoneAnyMoreShowsItsBytes() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let controller = try await SampleImages.controller(old: old, new: new)
    defer { controller.window?.close() }
    try #require(controller.phase.images != nil)
    try Data([0, 1, 2, 3]).write(to: new)

    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.hex?.sides.byteCount(of: .b) == 4)
  }

  // MARK: Several files

  @Test func fileOfACollectionIsCurrentWheneverItShows() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let url = commit.files[commit.database].new.url
    let controller = try await Windows.controller(for: FileCollection(files: commit.files))
    defer { controller.window?.close() }
    func show(_ index: Int) async throws -> Int? {
      controller.showFile(at: index)
      await controller.fileLoad?.value
      return controller.phase.hex?.sides.byteCount(of: .b)
    }
    _ = try await show(1)
    #expect(try await show(commit.database) == 6_656)

    // Changed in view, and shown again after another file.
    try Data(count: 7_000).write(to: url)
    await controller.diskWatch.reloadChangedFiles()
    #expect(controller.phase.hex?.sides.byteCount(of: .b) == 7_000)
    _ = try await show(1)
    #expect(try await show(commit.database) == 7_000)

    // Changed while another file is in view, which the window does not watch.
    _ = try await show(1)
    try BinaryFiles.write(Self.otherBytes, at: 7_000, into: url)
    #expect(try await show(commit.database) == 7_064)
  }

  /// The focus was in the bytes, which are gone, and goes to the list.
  @Test func fileOfACollectionThatIsGoneLeavesTheFocusToTheList() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let controller = try await Windows.controller(for: FileCollection(files: commit.files))
    let window = try #require(controller.window)
    defer { window.close() }
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    window.makeFirstResponder(controller.phase.hex?.panes[.b]?.focusView)
    try FileManager.default.removeItem(at: commit.files[commit.database].new.url)

    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.unavailable != nil)
    #expect(window.firstResponder === controller.collectionLayout?.fileList.tableView)
  }

  /// Going on to another file ends a comparison anew; the toolbar says meanwhile that it runs.
  @Test func anotherFileEndsTheComparisonAnew() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let (goesOn, _) = AsyncStream.makeStream(of: Never.self)
    let wasCancelled = Mutex(false)
    let controller = try await Windows.controller(
      for: FileCollection(files: commit.files),
      compareBytes: { _, _, _, _ in
        for await _ in goesOn {}
        wasCancelled.withLock { $0 = Task.isCancelled }
        throw CancellationError()
      })
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    try Data(count: 7_000).write(to: commit.files[commit.database].new.url)
    Task { await controller.diskWatch.reloadChangedFiles() }
    try await Polling.until(
      { controller.showsComparisonProgress }, remaining: "the word of the comparison")

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    // Waiting for the reload itself would never end, should its comparison go on.
    try await Polling.until(
      { !controller.diskWatch.isReloading }, remaining: "the end of the comparison")

    #expect(wasCancelled.withLock(\.self) == true)
    #expect(controller.phase.hex == nil && controller.phase.unavailable == nil)
    #expect(!controller.showsComparisonProgress)
  }
}

extension HexRow.Cell {
  /// Whether the cell holds a byte that stands out.
  fileprivate var isHighlighted: Bool {
    if case .byte(_, isHighlighted: true) = self { true } else { false }
  }
}
