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

/// Files that turn into others while a window shows their bytes or their images: it asks anew
/// whether they are text, then whether they are images, as when it opened.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ChangedKindTests {
  private static let oldText = Data("one\ntwo\nthree\n".utf8)
  private static let newText = Data("one\n2\nthree\n".utf8)

  private static func write(_ text: (old: Data, new: Data), into files: (old: URL, new: URL)) throws
  {
    try text.old.write(to: files.old, options: .atomic)
    try text.new.write(to: files.new, options: .atomic)
  }

  /// Checks that `controller` shows the lines of the two texts as a window that opened with them
  /// does, with the focus in them.
  private static func expectLines(in controller: SessionWindowController) {
    guard case .ready = controller.phase else {
      Issue.record("The window shows \(controller.phase)")
      return
    }
    #expect(controller.presentation.changes.blocks.count == 1)
    #expect(controller.toolbarCount == .changes(current: 0, total: 1))
    #expect(controller.summary.changes == "1 change")
    #expect(controller.layout.sourcePanes.allSatisfy { !$0.pane.isHidden })
    #expect(controller.presentation.headers[.b]?.details.encoding != nil)
    #expect(controller.presentation.headers[.b]?.exactSize == nil)
    #expect(controller.canPerform(.find) && controller.hasPatch)
    #expect(!controller.showsComparisonProgress)
    #expect(
      controller.window?.firstResponder === controller.presentation.leadingPane?.documentView)
  }

  @Test func bytesThatBecameTextShowTheirLines() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let controller = try await BinaryFiles.window(
      of: files, context: SessionContext(difftool: DifftoolContext(path: "a.txt")))
    defer { controller.window?.close() }
    try #require(controller.phase.hex != nil)

    try Self.write((Self.oldText, Self.newText), into: (files.old.url, files.new.url))
    await controller.diskWatch.reloadChangedFiles()

    Self.expectLines(in: controller)
  }

  @Test func imagesThatBecameTextShowTheirLines() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let controller = try await SampleImages.controller(old: old, new: new)
    defer { controller.window?.close() }

    try Self.write((Self.oldText, Self.newText), into: (old, new))
    await controller.diskWatch.reloadChangedFiles()

    Self.expectLines(in: controller)
  }

  /// In a window of several files, the lines are there again after another file, too.
  @Test func fileOfACollectionThatBecameTextStaysText() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let database = commit.files[commit.database]
    let controller = try await Windows.controller(for: FileCollection(files: commit.files))
    let window = try #require(controller.window)
    defer { window.close() }
    func show(_ index: Int) async {
      controller.showFile(at: index)
      await controller.fileLoad?.value
    }
    await show(1)
    await show(commit.database)
    window.makeFirstResponder(controller.phase.hex?.panes[.a]?.focusView)

    try Self.write((Self.oldText, Self.newText), into: (database.old.url, database.new.url))
    await controller.diskWatch.reloadChangedFiles()
    Self.expectLines(in: controller)

    await show(1)
    await show(commit.database)
    #expect(controller.presentation.changes.blocks.count == 1 && controller.phase.hex == nil)
  }

  /// An app that saves an image in two steps, and rests between them.
  @Test func imageSavedInTwoStepsShowsAsAnImageInTheEnd() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let bytes = try Data(contentsOf: new)
    let controller = try await SampleImages.controller(old: old, new: new)
    defer { controller.window?.close() }
    try Data([0, 1, 2, 3]).write(to: new)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.hex != nil)

    try bytes.write(to: new)
    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.images != nil)
  }

  /// The window forgets the image that it read before, and shows the bytes after another file, too.
  @Test func imageOfACollectionThatIsNoneAnyMoreStaysBytes() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let controller = try await SampleImages.windowOfSeveralFiles(old: old, new: new)
    defer { controller.window?.close() }
    try #require(controller.phase.images != nil)
    try Data([0, 1, 2, 3]).write(to: new)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.hex != nil)

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value

    #expect(controller.phase.hex?.sides.byteCount(of: .b) == 4)
  }

  /// Who goes to another file before the changed one is read anew finds it as it is, too.
  @Test func imageThatChangedIsReadAnewAfterAnotherFile() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let image = CollectedFile(
      old: SessionFile(url: old, label: "logo.png"), new: SessionFile(url: new, label: "logo.png"),
      difftool: DifftoolContext(
        path: "logo.png", filePosition: FilePosition(number: 1, count: 2)))
    let text = try SampleCollections.file(
      "notes.txt", old: "one\n", new: "two\n", number: 2, count: 2, in: try SampleImages.folder())
    let (goesOn, _) = AsyncStream.makeStream(of: Never.self)
    let hasBegun = Mutex(false)
    let controller = try await Windows.controller(
      for: FileCollection(files: [image, text]), settings: .exactImages(),
      compareBytes: { _, _, _, _ in
        hasBegun.withLock { $0 = true }
        for await _ in goesOn {}
        throw CancellationError()
      })
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    try Data([0, 1, 2, 3]).write(to: new)
    Task { await controller.diskWatch.reloadChangedFiles() }
    try await Polling.until({ hasBegun.withLock(\.self) }, remaining: "the comparison")

    controller.showFile(at: 1)
    // Waiting for the reload itself would never end, should its comparison go on.
    try await Polling.until(
      { !controller.diskWatch.isReloading }, remaining: "the end of the comparison")
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value

    #expect(controller.phase.hex?.sides.byteCount(of: .b) == 4)
  }

  /// A file that was gone is remembered as it is now, not as the one that could not be read.
  @Test func fileOfACollectionThatIsBackStaysSo() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let url = commit.files[commit.database].new.url
    let bytes = try Data(contentsOf: url)
    let controller = try await Windows.controller(for: FileCollection(files: commit.files))
    defer { controller.window?.close() }
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    try FileManager.default.removeItem(at: url)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.unavailable != nil)
    try bytes.write(to: url)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.hex != nil)

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value

    #expect(controller.phase.hex != nil && controller.phase.unavailable == nil)
  }

  /// The window compares text in its mode, whatever it showed before.
  @Test func modeOfTheWindowOutlastsFilesThatAreNotText() async throws {
    let settings = UserSettings.private()
    settings.comparisonMode = .exact
    let commit = try BinaryFiles.commitWithDatabase()
    let controller = try await Windows.controller(
      for: FileCollection(files: commit.files), settings: settings)
    defer { controller.window?.close() }
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    // The mode is the one that every window starts with, so the subtitle does not name it.
    #expect(!controller.summary.accessibilityTitle.contains("ignored"))

    controller.showFile(at: 1)
    await controller.fileLoad?.value

    #expect(controller.comparisonOptions.mode == .exact)
  }

  /// The mode that the user chose while a file that is not text was read ahead already holds for the
  /// files after it.
  @Test(arguments: [true, false])
  func chosenModeOutlastsAFileReadAhead(isImage: Bool) async throws {
    let folder = try SampleImages.folder()
    let notText: UnavailableComparison
    if isImage {
      let (old, new) = try SampleImages.pair(in: folder)
      notText = UnavailableComparison(
        old: SessionFile(url: old, label: "b"), new: SessionFile(url: new, label: "b"),
        reason: .binaryFile(new))
    } else {
      notText = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    }
    let controller = try await Windows.controller(
      for: FileCollection(files: [
        try SampleCollections.file(
          "a.txt", old: "one\n", new: "two\n", number: 1, count: 3, in: folder),
        BinaryFiles.collected(notText, path: "b", number: 2, of: 3),
        try SampleCollections.file(
          "z.txt", old: "one\n", new: "two\n", number: 3, count: 3, in: folder),
      ]))
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    try #require(controller.collectionNavigator?.readFiles.count == 2, "Read ahead")

    await controller.switchComparison(to: ComparisonOptions(mode: .ignoreAllWhitespace))
    for index in [1, 2, 1, 0] {
      controller.showFile(at: index)
      await controller.fileLoad?.value
      #expect(controller.comparisonOptions.mode == .ignoreAllWhitespace, "file \(index)")
      #expect((controller.phase.hex != nil || controller.phase.images != nil) == (index == 1))
    }
  }

  /// A file that cannot be read keeps the mode of the window as well.
  @Test func modeOfTheWindowOutlastsAFileThatCannotBeRead() async throws {
    let settings = UserSettings.private()
    settings.comparisonMode = .exact
    let folder = try SampleCollections.folder()
    let files = try (1...2).map { (number: Int) in
      try SampleCollections.file(
        "\(number).txt", old: "one\n", new: "two\n", number: number, count: 2, in: folder)
    }
    try FileManager.default.removeItem(at: files[0].new.url)
    let controller = try await Windows.controller(
      for: FileCollection(files: files), settings: settings)
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    try #require(controller.phase.unavailable != nil)

    controller.showFile(at: 1)
    await controller.fileLoad?.value

    #expect(controller.comparisonOptions.mode == .exact)
  }

  /// A file read anew while the window is about to show the next one is not taken for that one if
  /// the reading begins before the user goes there; after that, none begins.
  @Test(arguments: [true, false])
  func fileReadAnewIsNotTakenForTheNextOne(beginsBefore: Bool) async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let (goesOn, end) = AsyncStream.makeStream(of: Never.self)
    let hasBegun = Mutex(false)
    let hold = ReadingHold()
    let controller = try await Windows.controller(
      for: FileCollection(files: commit.files), readFile: hold.readFile,
      compareBytes: { _, _, _, _ in
        hasBegun.withLock { $0 = true }
        for await _ in goesOn {}
        throw ByteCompareError.notARegularFile
      })
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    let changed = Data(count: 7_000)

    if beginsBefore {
      try changed.write(to: commit.files[commit.database].new.url)
      Task { await controller.diskWatch.reloadChangedFiles() }
      try await Polling.until({ hasBegun.withLock(\.self) }, remaining: "the reading anew")
    }
    // The window still shows the file read anew while it waits for the next one.
    controller.fileWait = 60
    hold.holdNext()
    controller.showFile(at: 1)
    await hold.untilHeld()
    if !beginsBefore {
      try changed.write(to: commit.files[commit.database].new.url)
      await controller.diskWatch.reloadChangedFiles()
      let readsAnew = hasBegun.withLock(\.self)
      #expect(!readsAnew)
    }
    end.finish()
    try await Polling.until(
      { !controller.diskWatch.isReloading }, remaining: "the end of the reading anew")
    hold.release()
    await controller.fileLoad?.value
    controller.showFile(at: 2)
    await controller.fileLoad?.value
    controller.showFile(at: 1)
    await controller.fileLoad?.value

    #expect(controller.phase.unavailable == nil && controller.phase.showsLines)
  }

  // MARK: Files that another app does not stop writing to

  /// Once the file is at rest, the window compares it again, without a command.
  @Test func fileThatKeptChangingIsComparedOnceItIsAtRest() async throws {
    let old = BinaryFiles.database(200_000)
    let files = try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old))
    let isWritten = Mutex(true)
    let controller = try await BinaryFiles.window(
      of: files,
      compareBytes: { old, new, _, _ in
        guard !isWritten.withLock(\.self) else { throw ByteCompareError.changedWhileReading }
        return try await ByteComparison.compare(old, new)
      })
    defer { controller.window?.close() }
    try BinaryFiles.write(Data(repeating: 0xEE, count: 64), at: 150_016, into: files.new.url)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.unavailable?.reason == .filesKeepChanging)

    isWritten.withLock { $0 = false }
    try BinaryFiles.write(Data(repeating: 0xEE, count: 64), at: 100_000, into: files.new.url)
    try await Polling.until({ controller.phase.hex != nil }, remaining: "the bytes")

    #expect(controller.phase.hex?.changeCount == 8)
  }

  /// While the file is written on and on, though with a rest now and then, it is not compared in
  /// vain, however long that takes.
  @Test func fileThatIsWrittenOnAndOnIsComparedOnceInTheEnd() async throws {
    let quiet = QuietTime()
    let old = BinaryFiles.database(200_000)
    let files = try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old))
    let isWritten = Mutex(true)
    let attempts = Mutex(0)
    let controller = try await BinaryFiles.window(
      of: files,
      compareBytes: { old, new, _, _ in
        attempts.withLock { $0 += 1 }
        guard !isWritten.withLock(\.self) else { throw ByteCompareError.changedWhileReading }
        return try await ByteComparison.compare(old, new)
      }, pauseBetweenLooks: { try await quiet.wait() })
    defer { controller.window?.close() }
    try BinaryFiles.write(Data([0]), at: 150_016, into: files.new.url)
    await controller.diskWatch.reloadChangedFiles()
    try #require(controller.phase.unavailable?.reason == .filesKeepChanging)

    controller.diskWatch.filesMayHaveChanged()
    // Far more pauses than the watch waits for files that a window can reload; in between, the
    // file rests as long as is enough for those.
    for number in UInt8(1)...60 {
      await quiet.waitForWait { true }
      if number.isMultiple(of: 4) {
        try BinaryFiles.write(Data([number]), at: 150_016, into: files.new.url)
      }
      quiet.pass()
    }
    await quiet.waitForWait { true }
    #expect(attempts.withLock(\.self) == 3)

    isWritten.withLock { $0 = false }
    try await Polling.until(
      {
        quiet.pass()
        return controller.phase.hex != nil
      }, remaining: "the bytes")
    #expect(attempts.withLock(\.self) == 4)
  }

  /// A window that never showed the file, as one that opens, tries again as well.
  @Test func windowThatOpensWithSuchAFileShowsAndTriesAgain() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let controller = try Windows.controller(
      for: try await files.emptySession(keepingLocations: true),
      content: .hex(PendingHex { _ in .failure(.filesKeepChanging) }, of: files))
    defer { controller.window?.close() }
    await controller.phase.filling?.value
    #expect(controller.phase.unavailable?.reason == .filesKeepChanging)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    controller.window?.orderFront(nil)

    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.phase.hex?.changeCount == 1)
    #expect(announcements == ["Files compared. 1 Change"])
  }

  /// Such a file is no reason to refuse the window, which will show it.
  @Test func windowOpensThoughTheFileKeepsChanging() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))

    let controller = try await SessionWindowController.openHex(
      old: files.old, new: files.new, mode: .exact, context: SessionContext(),
      undoManager: UndoManager(), settings: .private(),
      comparing: { _, _, _, _ in throw ByteCompareError.changedWhileReading })
    defer { controller.window?.close() }

    #expect(controller.phase.unavailable?.reason == .filesKeepChanging)
    #expect(controller.readinessToReload(for: controller.diskWatch) == .readyAtRest)
  }

  // MARK: The end of the window

  /// What was read in full shows no more if the window closed while its lines were made ready.
  @Test func filesReadAnewDoNotShowOnceTheWindowClosed() async throws {
    let files = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2]))
    let (goesOn, end) = AsyncStream.makeStream(of: Never.self)
    let controller = try await BinaryFiles.window(
      of: files,
      compareBytes: { old, new, _, _ in
        for await _ in goesOn {}
        return try await ByteComparison.compare(old, new)
      })
    let hex = try #require(controller.phase.hex)
    try Data([0, 2, 3]).write(to: files.new.url)
    Task { await controller.diskWatch.reloadChangedFiles() }
    try await Polling.until({ controller.readingAnew != nil }, remaining: "the reading anew")

    end.finish()
    #expect(await controller.readingAnew?.value?.hex != nil)
    controller.window?.close()
    try await Polling.until(
      { !controller.diskWatch.isReloading }, remaining: "the end of the reading anew")

    #expect(controller.phase.hex === hex)
  }

  /// Reading the files anew, whatever for, ends as the window closes.
  @Test func closingTheWindowEndsTheReadingAnew() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let comparison = UnavailableComparison(
      old: SessionFile(url: old, label: "logo.png"), new: SessionFile(url: new, label: "logo.png"),
      reason: .binaryFile(new))
    let (goesOn, _) = AsyncStream.makeStream(of: Never.self)
    let state = Mutex((hasBegun: false, wasCancelled: false))
    let controller = try Windows.controller(
      for: try await comparison.emptySession(keepingLocations: true),
      content: .images(try await SampleImages.sides(old: old, new: new)),
      compareBytes: { _, _, _, _ in
        state.withLock { $0.hasBegun = true }
        for await _ in goesOn {}
        state.withLock { $0.wasCancelled = Task.isCancelled }
        throw CancellationError()
      })
    try Data([0, 1, 2, 3]).write(to: new)
    Task { await controller.diskWatch.reloadChangedFiles() }
    try await Polling.until({ state.withLock(\.hasBegun) }, remaining: "the comparison")

    controller.window?.close()
    // Waiting for the reload itself would never end, should its comparison go on.
    try await Polling.until(
      { !controller.diskWatch.isReloading }, remaining: "the end of the comparison")

    #expect(state.withLock(\.wasCancelled) == true)
    #expect(controller.phase.hex == nil)
  }
}
