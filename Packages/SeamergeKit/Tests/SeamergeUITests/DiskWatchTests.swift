import Foundation
import Testing

@testable import SeamergeUI

/// The watch of the files of a window: when it has them reloaded, and when it holds back.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DiskWatchTests {
  /// A window that answers as told and counts its reloads; with `holdsReloads`, each reload
  /// waits until the test lets it end.
  @MainActor
  private final class Window: DiskWatchDelegate {
    var readiness = DiskWatch.Readiness.ready
    var holdsReloads = false
    private(set) var reloadCount = 0

    /// What happens as the window begins to reload.
    var onReload: () -> Void = {}
    private var heldReload: CheckedContinuation<Void, Never>?
    private let reloads: AsyncStream<Int>.Continuation
    let reloadCounts: AsyncStream<Int>

    init() {
      (reloadCounts, reloads) = AsyncStream.makeStream()
    }

    func readinessToReload(for watch: DiskWatch) -> DiskWatch.Readiness {
      readiness
    }

    func reloadChangedFiles(for watch: DiskWatch) async {
      reloadCount += 1
      onReload()
      reloads.yield(reloadCount)
      if holdsReloads {
        await withCheckedContinuation { heldReload = $0 }
      }
    }

    func diskWatchDidReload(_ watch: DiskWatch) {}

    func endHeldReload() {
      heldReload?.resume()
      heldReload = nil
    }
  }

  @Test func changeWhileTheWindowIsBusyIsLookedAtOnceItIsFree() async {
    let window = Window()
    let watch = DiskWatch(pause: {})
    watch.delegate = window
    window.readiness = .busy

    await watch.reloadChangedFiles()
    #expect(window.reloadCount == 0)

    window.readiness = .ready
    watch.lookAgainIfAsked()
    var counts = window.reloadCounts.makeAsyncIterator()
    #expect(await counts.next() == 1)
  }

  @Test func changeDuringAReloadIsLookedAtAfterIt() async {
    let window = Window()
    let watch = DiskWatch(pause: {})
    watch.delegate = window
    window.holdsReloads = true
    var counts = window.reloadCounts.makeAsyncIterator()

    let first = Task { await watch.reloadChangedFiles() }
    #expect(await counts.next() == 1)
    #expect(watch.isReloading)
    await watch.reloadChangedFiles()
    #expect(window.reloadCount == 1)

    window.holdsReloads = false
    window.endHeldReload()
    await first.value
    #expect(await counts.next() == 2)
  }

  @Test func windowWithNothingToReloadIsNotAskedToReload() async {
    let window = Window()
    let watch = DiskWatch(pause: {})
    watch.delegate = window
    window.readiness = .nothingToReload

    await watch.reloadChangedFiles()
    window.readiness = .ready
    watch.lookAgainIfAsked()
    // A look that the window asked for would run before this one, which comes after it.
    await Task { await watch.reloadChangedFiles() }.value

    #expect(window.reloadCount == 1)
  }

  @Test func eachFileIsWatchedOnceInTheOrderGiven() {
    let folder = FileManager.default.temporaryDirectory
    let name = "DiskWatchTests-\(UUID().uuidString)"
    let (a, b) = (folder.appending(path: "\(name)-a.txt"), folder.appending(path: "\(name)-b.txt"))
    let watch = DiskWatch(pause: {})

    watch.watch([b, a, b])
    #expect(watch.watchedURLs == [b, a])
    watch.stop()
    #expect(watch.watchedURLs.isEmpty)
  }

  @Test func burstOfChangesIsOneLookAtTheFiles() async {
    let window = Window()
    let watch = DiskWatch(pause: {})
    watch.delegate = window

    for _ in 0..<3 {
      watch.filesMayHaveChanged()
    }
    // The look runs before this task, which comes after it.
    await Task {}.value
    #expect(window.reloadCount == 1)

    watch.filesMayHaveChanged()
    await Task {}.value
    #expect(window.reloadCount == 2)
  }

  @Test func changeOfAWatchedFileHasTheWindowReload() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "DiskWatchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let url = folder.appending(path: "watched.txt")
    try Data("one\n".utf8).write(to: url)
    let window = Window()
    let watch = DiskWatch(pause: {})
    watch.delegate = window
    watch.watch([url])
    var counts = window.reloadCounts.makeAsyncIterator()

    try Data("two\n".utf8).write(to: url, options: .atomic)

    #expect(await counts.next() == 1)
  }

  @Test func fileModifiedSinceItWasReadIsLookedAtOnceAndOnlyThen() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "DiskWatchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let url = folder.appending(path: "read.txt")
    // Read well before the file is written, so that the clock of the file system, which may
    // lag a little behind the clock of the system, still dates the change after it.
    let readSince = Date(timeIntervalSinceNow: -10)
    try Data("one\n".utf8).write(to: url)
    let window = Window()
    let watch = DiskWatch(pause: {})
    watch.delegate = window
    watch.watch([url, URL(filePath: "/dev/null")])

    watch.lookIfModified(since: Date.distantFuture)
    await Task {}.value
    #expect(window.reloadCount == 0)

    watch.lookIfModified(since: readSince)
    await Task {}.value
    #expect(window.reloadCount == 1)
  }

  // MARK: Files at rest

  /// A file that another app writes piece by piece, as the time between two looks passes, and
  /// that a window watches.
  @MainActor
  private final class SlowFile {
    let folder: URL
    let url: URL

    /// What the file holds after each pause, or `nil` where the app writes nothing meanwhile; it
    /// stays as it is once they are used up.
    var pieces: [String?]

    /// How many pauses the watch made.
    private(set) var pauseCount = 0

    /// How many of them it made before the window looked at the file first.
    ///
    /// The file system may tell of the last piece only after that, which has the window look once
    /// more.
    private var pauseCountOfFirstLook: Int?

    init(pieces: [String?]) throws {
      self.pieces = pieces
      folder = FileManager.default.temporaryDirectory.appending(
        path: "DiskWatchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      url = folder.appending(path: "slow.txt")
      try Data("before\n".utf8).write(to: url)
    }

    isolated deinit {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("Could not remove \(folder.path): \(error)")
      }
    }

    func write(_ text: String) throws {
      try Data(text.utf8).write(to: url)
    }

    /// Has a window in `readiness` watch the file, which holds `text` now, and returns how many
    /// pauses the watch makes before the window looks at it.
    func pausesBeforeALook(
      at text: String, in readiness: DiskWatch.Readiness = .ready
    ) async throws -> Int? {
      let window = Window()
      window.readiness = readiness
      window.onReload = { [weak self] in
        guard let self, pauseCountOfFirstLook == nil else { return }
        pauseCountOfFirstLook = pauseCount
      }
      // A pause without end must not keep the time limit of the test from ending it.
      let watch = DiskWatch(pause: { [weak self] in
        await Task.yield()
        try self?.pause()
      })
      defer { watch.stop() }
      watch.delegate = window
      watch.watch([url])
      var counts = window.reloadCounts.makeAsyncIterator()
      try write(text)
      watch.filesMayHaveChanged()
      #expect(await counts.next() == 1)
      return pauseCountOfFirstLook
    }

    func pause() throws {
      pauseCount += 1
      if !pieces.isEmpty, let piece = pieces.removeFirst() {
        try write(piece)
      }
    }
  }

  /// `command > file` empties the file at once and fills it as it goes: the window looks once the
  /// command is done, not at the empty file, even if that stays empty for a while.
  @Test(arguments: [[nil, nil, "one\n", "one\ntwo\n"], ["one\n", "one\ntwo\n"]])
  func fileIsLookedAtOnceItIsAtRest(pieces: [String?]) async throws {
    let file = try SlowFile(pieces: pieces)
    // The pieces, and one more pause after which the file is the same.
    #expect(try await file.pausesBeforeALook(at: "") == pieces.count + 1)
    #expect(file.pieces.isEmpty)
  }

  @Test func fileWrittenInOneGoIsLookedAtAfterOnePause() async throws {
    let file = try SlowFile(pieces: [])
    #expect(try await file.pausesBeforeALook(at: "one\n") == 1)
  }

  /// A file that never rests, such as a log, is looked at in the end, and so is one that stays
  /// empty.
  @Test(arguments: [(1...50).map { String(repeating: "line\n", count: $0) }, []])
  func fileThatNeverRestsIsLookedAtInTheEnd(pieces: [String]) async throws {
    let file = try SlowFile(pieces: pieces)
    #expect(try await file.pausesBeforeALook(at: "") == 10)
  }

  /// A window that gave up on such a file is not asked before the file is at rest for good: here
  /// it is written with rests between, each of which is enough for any other window.
  @Test func windowThatGaveUpOnAFileLooksOnceItIsAtRestForGood() async throws {
    let pieces = (1...13).flatMap { [String(repeating: "line\n", count: $0), nil, nil] }
    let file = try SlowFile(pieces: pieces)
    // The last piece comes with the 37th pause.
    #expect(try await file.pausesBeforeALook(at: "", in: .readyAtRest) == 47)
  }

  /// A file that was emptied for good, as a log that begins anew, is at rest then as well.
  @Test func windowThatGaveUpOnAFileLooksAtItEmpty() async throws {
    let file = try SlowFile(pieces: [])
    #expect(try await file.pausesBeforeALook(at: "", in: .readyAtRest) == 10)
  }

  /// The file may be gone for a while before a command creates it anew: empty at first, it is as
  /// little at rest as one that the command emptied.
  @Test func fileCreatedAnewIsLookedAtOnceItHasText() async throws {
    let file = try SlowFile(pieces: [nil, nil, "one\n"])
    try FileManager.default.removeItem(at: file.url)
    #expect(try await file.pausesBeforeALook(at: "") == 4)
    #expect(file.pieces.isEmpty)
  }

  /// A file that the window looked at while it was empty is at rest like that the next time.
  @Test func fileThatStayedEmptyIsAtRestTheNextTime() async throws {
    let file = try SlowFile(pieces: [])
    let window = Window()
    var pauseCounts: [Int] = []
    window.onReload = { pauseCounts.append(file.pauseCount) }
    let watch = DiskWatch(pause: { try file.pause() })
    defer { watch.stop() }
    watch.delegate = window
    watch.watch([file.url])
    var counts = window.reloadCounts.makeAsyncIterator()

    try file.write("")
    watch.filesMayHaveChanged()
    #expect(await counts.next() == 1)
    watch.filesMayHaveChanged()
    #expect(await counts.next() == 2)

    // The file system may have the window look a third time.
    #expect(pauseCounts.prefix(2) == [10, 11])
  }

  /// A file that was empty all along, as the base of a file that both sides added, is at rest.
  @Test func fileThatWasEmptyBeforeKeepsNobodyWaiting() async throws {
    let file = try SlowFile(pieces: [])
    try file.write("")
    #expect(try await file.pausesBeforeALook(at: "") == 1)
  }

  @Test func watchThatStopsWhileItWaitsLooksNoMore() async throws {
    let window = Window()
    let quietTime = QuietTime()
    let watch = DiskWatch(pause: { try await quietTime.wait() })
    watch.delegate = window
    watch.filesMayHaveChanged()
    await quietTime.waitForWait { true }

    watch.stop()
    quietTime.pass()
    // The look would run before this one, which comes after it.
    await Task {}.value

    #expect(window.reloadCount == 0)
  }

  @Test func dateWithAFractionCountsAsItIsAndOneInWholeSecondsWithLeeway() {
    let read = Date(timeIntervalSinceReferenceDate: 800_000_000.5)

    #expect(DiskWatch.mayHaveBeenModified(at: read, since: read))
    #expect(!DiskWatch.mayHaveBeenModified(at: read - 0.001, since: read))
    #expect(DiskWatch.mayHaveBeenModified(at: read - 1.5, since: read))
    #expect(!DiskWatch.mayHaveBeenModified(at: read - 2.5, since: read))
  }
}
