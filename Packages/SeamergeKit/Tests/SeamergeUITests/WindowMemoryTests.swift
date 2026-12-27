import AppKit
import Darwin
import FolderCompareTestSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import PaneKit
@testable import SeamergeUI

/// Opening and closing windows again and again: each window, used as the user uses it, gives
/// back what it took once it closes, with its controller, its text views and the comparisons
/// that undo would bring back.
///
/// Each kind of window opens six times; the first two rounds make what every later one reuses,
/// such as the fonts, the finder and the caches of TextKit. After each round the window and its
/// parts must be gone. Over the four rounds after the first two, the memory in use may grow by
/// less than half a file a round, so that not even the text of one side may stay, or by less
/// than a whole file for a window with a list of files. The lower median of the rounds must keep
/// to it, and their sum too, but for one large block. A window that stayed, with the comparisons
/// on its steps of undo and the layout of its text, kept fifteen times the size of a file.
///
/// The run loop turns as in the app meanwhile, or what AppKit autoreleases would stay as well.
/// What a closed window still leaves are objects of AppKit: about 0.1 MB, and 0.7 MB for a
/// window with a list of files while the display sleeps.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2))) struct WindowMemoryTests {
  /// The lines of the files, which make each of them about 1 MB, large enough that what a window
  /// keeps stands out from the noise of the process.
  private static let lineCount = 20_000

  @Test func comparisonGivesBackItsMemoryOnceClosed() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount, kind: .manySmallChanges)
    let texts = largeCase.texts()
    try await expectEveryRoundGivesBackItsMemory(upTo: texts.a.utf8.count / 2) {
      let session = try await Session.diff(
        old: SourceFile(bytes: Data(texts.a.utf8), label: "old.swift"),
        new: SourceFile(bytes: Data(texts.b.utf8), label: "new.swift"), mode: .windowDefault)
      let undoManager = UndoManager()
      undoManager.groupsByEvent = false
      let controller = try Windows.controller(for: session, undoManager: undoManager)
      try await use(
        controller, searchingFor: largeCase.searchTexts.common, undoManager: undoManager)
      return try await close(controller)
    }
  }

  @Test func mergeGivesBackItsMemoryOnceClosed() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount * 5, kind: .conflictingLines)
    let texts = largeCase.texts()
    try await expectEveryRoundGivesBackItsMemory(upTo: texts.a.utf8.count / 2) {
      let session = try await SampleMerges.merge(base: texts.base, a: texts.a, b: texts.b)
      let undoManager = UndoManager()
      undoManager.groupsByEvent = false
      let controller = try Windows.controller(for: session, undoManager: undoManager)
      try await use(
        controller, searchingFor: largeCase.searchTexts.common, undoManager: undoManager)
      return try await close(controller)
    }
  }

  @Test func windowOfSeveralFilesGivesBackItsMemoryOnceClosed() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount, kind: .manySmallChanges)
    let texts = largeCase.texts()
    let folder = try SampleCollections.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let files = [
      try SampleCollections.file(
        "Sources/Large.swift", old: texts.a, new: texts.b, number: 1, count: 2, in: folder),
      try SampleCollections.file(
        "Sources/Order.swift", old: SampleCollections.orderOld, new: SampleCollections.orderNew,
        number: 2, count: 2, in: folder),
    ]
    try await expectEveryRoundGivesBackItsMemory(upTo: texts.a.utf8.count) {
      let controller = try await Windows.controller(for: FileCollection(files: files))
      try await use(controller, searchingFor: largeCase.searchTexts.common)
      controller.showFile(at: 1)
      await controller.fileLoad?.value
      return try await close(controller)
    }
  }

  @Test func comparisonOfFoldersGivesBackItsMemoryOnceClosed() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount, kind: .manySmallChanges)
    let texts = largeCase.texts()
    let folders = try SampleFolders()
    try folders.write("Large.swift", left: texts.a, right: texts.b)
    try folders.write(
      "Order.swift", left: SampleCollections.orderOld, right: SampleCollections.orderNew)
    try folders.write("Same.swift", left: SampleFolders.order, right: SampleFolders.order)
    let pair = folders.pair
    let linkFolder = folders.folder.appending(path: "links")
    let times = RoundTimes(named: "folder-memory-rounds")
    try await expectEveryRoundGivesBackItsMemory(upTo: texts.a.utf8.count, times: times) {
      let collection = FileCollection(
        comparer: FolderComparer(folders: pair, linkFolder: linkFolder))
      try await times.time("comparison") {
        collection.startComparing()
        await collection.waitUntilCompared()
      }
      let controller = try await times.time("opening") {
        let controller = try await Windows.controller(for: collection)
        await controller.fileLoad?.value
        return controller
      }
      #expect(controller.collectionNavigator?.shownFile?.path == "Large.swift")
      try await times.time("use") {
        try await use(controller, searchingFor: largeCase.searchTexts.common)
      }
      try await times.time("file switch") {
        controller.showFile(at: 1)
        await controller.fileLoad?.value
      }
      return try await close(controller)
    }
  }

  @Test func comparisonWithCopiesGivesBackItsMemoryOnceClosed() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount, kind: .manySmallChanges)
    let texts = largeCase.texts()
    try await expectEveryRoundGivesBackItsMemory(upTo: texts.a.utf8.count / 2) {
      let session = try await WritableComparisons.diff(old: texts.a, new: texts.b)
      let undoManager = UndoManager()
      undoManager.groupsByEvent = false
      let controller = try Windows.controller(for: session, undoManager: undoManager)
      for _ in 0..<3 {
        try await copyChange(in: controller, undoManager: undoManager)
      }
      undoManager.undo()
      await controller.comparisonSwitcher.bringingBack?.value
      return try await close(controller)
    }
  }

  @Test func mergeWithDecisionsGivesBackItsMemoryOnceClosed() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount * 5, kind: .conflictingLines)
    let texts = largeCase.texts()
    try await expectEveryRoundGivesBackItsMemory(upTo: texts.a.utf8.count / 2) {
      let session = try await SampleMerges.merge(base: texts.base, a: texts.a, b: texts.b)
      let undoManager = UndoManager()
      undoManager.groupsByEvent = false
      let controller = try Windows.controller(for: session, undoManager: undoManager)
      for _ in 0..<3 {
        let conflict = try #require(controller.presentation.navigation.firstOpenConflict)
        controller.presentation.jump(to: conflict)
        undoManager.beginUndoGrouping()
        controller.perform(.useB)
        undoManager.endUndoGrouping()
      }
      undoManager.undo()
      return try await close(controller)
    }
  }

  /// Copies change after change in one window and keeps little more for undo than the files.
  ///
  /// The steps of undo before the one registered last keep about the bytes of the file each copy
  /// changed, which a copy needs to come back, and the comparison shown before keeps the texts of
  /// its panes. Each step kept three times the size of the file when it kept its whole comparison.
  @Test func copiesKeepLittleMoreForUndoThanTheFilesTheyChanged() async throws {
    let largeCase = LargeFileCase(
      name: "memory", lineCount: Self.lineCount, kind: .manySmallChanges)
    let texts = largeCase.texts()
    let fileSize = texts.b.utf8.count
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let controller = try Windows.controller(
      for: try await WritableComparisons.diff(old: texts.a, new: texts.b),
      undoManager: undoManager)
    defer { controller.window?.close() }
    for _ in 0..<2 {
      try await copyChange(in: controller, undoManager: undoManager)
    }
    let before = Self.bytesInUse()
    let copies = 8
    for _ in 0..<copies {
      try await copyChange(in: controller, undoManager: undoManager)
    }
    let growth = Self.bytesInUse() - before
    #expect(
      growth < copies * fileSize * 3 / 2,
      "\(growth) bytes more in use after \(copies) copies in files of \(fileSize) bytes")
  }

  /// Copies the change in the middle of the comparison of `controller` to the right, as a step
  /// of undo of `undoManager`.
  private func copyChange(
    in controller: SessionWindowController, undoManager: UndoManager
  ) async throws {
    let presentation = controller.presentation
    presentation.jump(to: presentation.changes.blocks.count / 2)
    undoManager.beginUndoGrouping()
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    undoManager.endUndoGrouping()
    try await waitUntilLexed(controller)
    autoreleasepool { controller.window?.contentView?.layoutSubtreeIfNeeded() }
  }

  // MARK: - Rounds

  /// How long each section of each round takes, on the clock and in processor time of the main
  /// thread and of the process, and the memory in use after each round, written down next to the
  /// pictures as the rounds go, so that a round that does not end shows the section it stopped
  /// in.
  @MainActor
  private final class RoundTimes {
    private let name: String?
    private var lines: [String] = []
    private var round = 0

    /// Creates the times written into the file `name`, or nowhere if it is `nil`.
    init(named name: String?) {
      self.name = name
    }

    func begin(round: Int) {
      self.round = round
    }

    /// Carries out `work` as `section` of the current round and writes down how long it took.
    func time<Result>(
      _ section: String, _ work: () async throws -> Result
    ) async throws -> Result {
      let clock = ContinuousClock()
      let start = (clock: clock.now, mainThread: ThreadTime.now, process: Self.processTime)
      try write("round \(round): \(section) started")
      let result = try await work()
      let seconds = [
        clock.now - start.clock, ThreadTime.now - start.mainThread,
        Self.processTime - start.process,
      ].map { $0 / .seconds(1) }
      lines.removeLast()
      try write(
        "round \(round): \(section) "
          + String(
            format: "%.2f s, main thread %.2f s, process %.2f s", seconds[0], seconds[1],
            seconds[2]))
      return result
    }

    /// Writes down `bytes` as the memory in use at the end of the current round.
    func note(bytesInUse bytes: Int) throws {
      try write("round \(round): " + String(format: "%.1f MB in use", Double(bytes) / 1_048_576))
    }

    /// The processor time of every thread of the process.
    private static var processTime: Duration {
      .nanoseconds(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID))
    }

    private func write(_ line: String) throws {
      lines.append(line)
      guard let name else { return }
      try Rendering.write(text: lines.joined(separator: "\n"), named: name)
    }
  }

  /// What a window was made of, held weakly, to tell whether it is gone.
  private struct Parts {
    weak var controller: SessionWindowController?
    weak var window: NSWindow?
    weak var collection: FileCollection?
    var views: [WeakView]

    struct WeakView {
      weak var view: NSView?
    }

    var remaining: [String] {
      var names: [String] = []
      if controller != nil { names.append("controller") }
      if window != nil { names.append("window") }
      if collection != nil { names.append("collection") }
      let classes = views.compactMap { $0.view.map { String(describing: type(of: $0)) } }
      for name in Set(classes).sorted() {
        names.append("\(classes.count { $0 == name }) \(name)")
      }
      return names
    }
  }

  /// Carries out `round`, which opens a window, uses it and closes it, six times, each time
  /// expecting the window gone afterwards, and the memory in use to grow by less than `limit`
  /// bytes a round after the second; `times` writes down how long each round takes.
  private func expectEveryRoundGivesBackItsMemory(
    upTo limit: Int, times: RoundTimes = RoundTimes(named: nil), _ round: () async throws -> Parts
  ) async throws {
    var inUse: [Int] = []
    try await FindPasteboard.preserving {
      try await AppRunLoop.turning {
        for index in 0..<6 {
          times.begin(round: index + 1)
          let parts = try await round()
          try await times.time("settle") { try await settle(until: parts, round: index + 1) }
          inUse.append(Self.bytesInUse())
          try times.note(bytesInUse: inUse[index])
        }
      }
    }
    // One round may add more than a window keeps: a table of the system that has grown to
    // megabytes in the tests before this one takes a larger block once it is full.
    let growths = zip(inUse[2...], inUse[1...]).map { $0 - $1 }
    let growth = Self.lowerMedian(of: growths)
    let total = growths.reduce(0, +)
    let rounds = inUse.map { String(format: "%.1f", Double($0) / 1_048_576) }
    #expect(
      growth < limit, "\(growth) bytes more in use per round, not below \(limit): \(rounds)")
    let totalLimit = growths.count * limit + Self.largestBlock
    #expect(
      total < totalLimit, "\(total) bytes more in use in all, not below \(totalLimit): \(rounds)")
  }

  /// How much one larger block of a table of the system may add to the rounds together.
  ///
  /// The largest such step seen after all other tests added 4.9 MB. A window that keeps 10 MB
  /// every other time adds 20 MB, about twice what this and the rounds may add together.
  private static let largestBlock = 6_000_000

  /// Lets the main actor go until the parts of the closed window of `round` are gone.
  ///
  /// The work the window left, such as a search on a thread of its own or a timer that waits for
  /// scrolling to rest, ends, and what it left to the autorelease pools goes with the task that
  /// left it. Parts that stay keep the test here until the time limit of the suite.
  private func settle(until parts: Parts, round: Int) async throws {
    try await Task.sleep(for: .milliseconds(50))
    try await Polling.until(
      { parts.remaining.isEmpty }, lookingEvery: .milliseconds(50),
      remaining: "round \(round) to give back \(parts.remaining)")
  }

  /// Uses the window of `controller` as the user does: switches the comparison mode there and
  /// back, as two steps of undo of `undoManager` if given, searches for `needle` and scrolls
  /// each pane to its end and back to its middle.
  private func use(
    _ controller: SessionWindowController, searchingFor needle: String,
    undoManager: UndoManager? = nil
  ) async throws {
    let window = try #require(controller.window)
    for mode in [ComparisonMode.exact, .windowDefault] {
      undoManager?.beginUndoGrouping()
      await controller.switchComparison(to: ComparisonOptions(mode: mode))
      undoManager?.endUndoGrouping()
      autoreleasepool { window.contentView?.layoutSubtreeIfNeeded() }
    }
    #expect(controller.comparisonOptions.mode == .windowDefault)

    let driver = SearchDriver(controller)
    #expect(try driver.send(.find))
    try driver.type(needle)
    await driver.waitForMatches { [search = driver.search] in !search.matches.isEmpty }

    for pane in Windows.panes(of: controller) {
      let textView = pane.documentView
      let scrollView = try #require(textView.enclosingScrollView)
      let clip = scrollView.contentView
      let end = max(0, textView.frame.height - clip.bounds.height)
      for y in [end, end / 2] {
        autoreleasepool {
          clip.scroll(to: NSPoint(x: 0, y: y))
          scrollView.reflectScrolledClipView(clip)
          window.contentView?.layoutSubtreeIfNeeded()
        }
      }
      // The timer that waits for scrolling to rest and the passes of discarding, which wait
      // until the run loop is idle, come at once here, so that every round discards alike.
      pane.textView.scrollRestTimer?.fire()
      while pane.textView.discardNextParagraphs() {}
    }
    // Once the panes scrolled, AppKit fades the find indicator of the search out, and lets go
    // of it, of its window and of the text view it points into only as the fading ends, which
    // it never does while the display sleeps, as when the checks run unattended. The window
    // would keep its text views however it gives them back; the indicator goes at once here.
    controller.presentation.search.finder.cancelFindIndicator()
    try await waitUntilLexed(controller)
  }

  /// Waits until every file that the window of `controller` shows is lexed.
  ///
  /// A lexing goes on to its end when its window closes or shows another text, and those of two
  /// files hold about 10 MB until then: a round that ended meanwhile would seem to leave them.
  private func waitUntilLexed(_ controller: SessionWindowController) async throws {
    try await Polling.until(
      { !controller.presentation.syntax.isLexing }, remaining: "the colors of the code")
  }

  /// Closes the window of `controller`, once its files are lexed, and returns its parts.
  private func close(_ controller: SessionWindowController) async throws -> Parts {
    try await waitUntilLexed(controller)
    let window = try #require(controller.window)
    let parts = Parts(
      controller: controller, window: window, collection: controller.collection,
      views: Self.descendants(of: window.contentView).filter(Self.isOfTheApp)
        .map(Parts.WeakView.init))
    autoreleasepool { window.close() }
    return parts
  }

  /// Whether `view` is of a class of the app rather than of the system.
  ///
  /// AppKit keeps a few views of its own past the window, such as those that TextKit drew the
  /// last text with; how many stays the same however many windows close.
  private static func isOfTheApp(_ view: NSView) -> Bool {
    !Bundle(for: type(of: view)).bundlePath.hasPrefix("/System/")
  }

  /// `view` and every view inside it.
  private static func descendants(of view: NSView?) -> [NSView] {
    guard let view else { return [] }
    return [view] + view.subviews.flatMap { descendants(of: $0) }
  }

  /// The value in the middle of `values`, the lower one of two.
  private static func lowerMedian(of values: [Int]) -> Int {
    values.sorted()[(values.count - 1) / 2]
  }

  /// The bytes that the process has allocated and not freed.
  ///
  /// Unlike its footprint, it leaves out the pages that freed memory leaves between allocations,
  /// which grow and shrink with the order of the allocations rather than with what is kept.
  private static func bytesInUse() -> Int {
    var statistics = malloc_statistics_t()
    malloc_zone_statistics(nil, &statistics)
    return statistics.size_in_use
  }
}
