import AppKit
import FolderCompareTestSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// A window that compares several files and shows before a file is compared: it opens with the
/// headers of its first file and empty panes, waits with them for a file the user goes to, and
/// shows only the file in view, never one it no longer waits for.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct CollectionWaitingTests {
  /// A window of `collection` that waits for the comparison of its first file, which the test
  /// finishes when it likes; `failing`, the comparison then finds that the file cannot even be
  /// shown as one that cannot be compared.
  @MainActor
  private struct Waiting {
    let controller: SessionWindowController
    let finish: () -> Void
  }

  private func waiting(
    for collection: FileCollection, settings: UserSettings = .private(), failing: Bool = false
  ) async throws -> Waiting {
    let (go, continuation) = AsyncStream.makeStream(of: Void.self)
    let opening = try await SessionWindowController.opening(collection, settings: settings)
    let comparison = try #require(opening.comparison)
    let held = PendingFile { _ in
      var iterator = go.makeAsyncIterator()
      await iterator.next()
      guard !failing else { return nil }
      return await comparison.value
    }
    WindowAnimations.turnOff()
    TransparentWindows.turnOn()
    let controller = SessionWindowController(
      session: opening.session, content: .collection(opening.navigator, firstFile: held),
      context: opening.context, undoManager: UndoManager(), settings: settings,
      environment: .recording(options: DisplayOptions(reducesMotion: true)))
    return Waiting(controller: controller) {
      continuation.yield()
      continuation.finish()
    }
  }

  private static func commit() throws -> FileCollection {
    FileCollection(files: try SampleCollections.commit(in: try SampleCollections.folder()))
  }

  /// The files of the commit in folders, of which the first has more than one change.
  private static func commitInFolders() throws -> FileCollection {
    FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()).filter {
        $0.path.contains("/")
      })
  }

  @Test func slowFirstFileShowsTheWindowWithItsHeadersBeforeItsLines() async throws {
    let collection = try Self.commitInFolders()
    let waiting = try await waiting(for: collection)
    let controller = waiting.controller
    defer { controller.window?.close() }
    let first = collection.files[0]

    #expect(controller.waitsForComparison)
    #expect(controller.toolbarCount == .waiting)
    #expect(controller.window?.title == first.path)
    let opened = try await Windows.controller(for: try Self.commitInFolders())
    defer { opened.window?.close() }
    #expect(
      controller.presentation.headers.mapValues(\.name)
        == opened.presentation.headers.mapValues(\.name))
    for pane in Windows.panes(of: controller) {
      #expect(pane.documentView.string.isEmpty)
      #expect(pane.documentView.accessibilityPlaceholderValue() == "Comparing…")
    }
    #expect(!controller.canPerform(.nextChange))
    #expect(controller.canPerform(.nextFile))
    // The heading of the folder stands above the first file.
    #expect(controller.collectionLayout?.fileList.tableView.selectedRow == 1)

    waiting.finish()
    await controller.phase.filling?.value
    #expect(!controller.waitsForComparison)
    #expect(controller.presentation.changes.blocks == opened.presentation.changes.blocks)
    #expect(controller.presentation.currentBlock == opened.presentation.currentBlock)
    for (filled, shown) in zip(Windows.panes(of: controller), Windows.panes(of: opened)) {
      #expect(filled.documentView.string == shown.documentView.string)
      #expect(filled.documentView.accessibilityPlaceholderValue() == nil)
    }
    #expect(controller.canPerform(.nextChange))
  }

  @Test func fileShownWhileTheFirstIsComparedStaysWhenTheFirstIsReady() async throws {
    let collection = try Self.commit()
    let waiting = try await waiting(for: collection)
    let controller = waiting.controller
    defer { controller.window?.close() }

    let firstFile = try #require(controller.phase.filling)
    // README.md, at the top of the list, shows first; this is another file.
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    waiting.finish()
    // The comparison of the first file arrives, and then shows nowhere.
    await firstFile.value

    let file = collection.files[0]
    #expect(controller.collectionNavigator?.shownFile == file)
    #expect(controller.window?.title == file.path)
    #expect(controller.presentation.changes.session.inputs.b.label == file.new.label)
    #expect(!controller.waitsForComparison)
    #expect(!controller.presentation.changes.blocks.isEmpty)
  }

  @Test func windowClosedWhileItComparesShowsAndKeepsNothing() async throws {
    let collection = try Self.commit()
    let waiting = try await waiting(for: collection)
    let controller = waiting.controller
    let load = try #require(controller.fileLoad)

    controller.window?.close()
    #expect(load.isCancelled)
    waiting.finish()
    await load.value

    #expect(controller.presentation.changes.blocks.isEmpty)
    #expect(controller.collectionNavigator?.readFiles.isEmpty == true)
    for pane in Windows.panes(of: controller) {
      #expect(pane.documentView.string.isEmpty)
    }
  }

  @Test func fileNotReadyAtOnceShowsItsHeadersAndTellsVoiceOverOnceItIsCompared() async throws {
    let collection = try Self.commit()
    let hold = ReadingHold()
    let controller = try await Windows.controller(for: collection, readFile: hold.readFile)
    defer { controller.window?.close() }
    controller.window?.orderFront(nil)
    controller.fileWait = 0
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    hold.holdNext()
    defer { hold.release() }

    controller.showFile(at: 3)
    await hold.untilHeld()
    // The window shows the headers of the file before its lines are there, and has the file,
    // which is read, only once the hold lets its reading go on.
    try #require(hold.isHolding)
    while !controller.waitsForComparison, !Task.isCancelled {
      await Task.yield()
    }
    try #require(controller.waitsForComparison)
    #expect(controller.window?.title == collection.files[3].path)
    #expect(
      controller.presentation.headers[.b]?.name == collection.files[3].path)
    for pane in Windows.panes(of: controller) {
      #expect(pane.documentView.string.isEmpty)
    }
    hold.release()
    await controller.fileLoad?.value

    #expect(!controller.waitsForComparison)
    #expect(controller.layout.sourcePane(.b)?.documentView.string.isEmpty == false)
    #expect(announcements == ["Files compared. 1 Change"])
  }

  @Test func fileGoneToWhileAnotherWaitsTakesItsPlace() async throws {
    let collection = try Self.commit()
    let hold = ReadingHold()
    let controller = try await Windows.controller(for: collection, readFile: hold.readFile)
    defer { controller.window?.close() }
    controller.fileWait = 0
    hold.holdNext()
    defer { hold.release() }

    controller.showFile(at: 0)
    await hold.untilHeld()
    try #require(hold.isHolding)
    while !controller.waitsForComparison, !Task.isCancelled {
      await Task.yield()
    }
    try #require(controller.waitsForComparison)
    let waited = try #require(controller.phase.filling)
    controller.showFile(at: 3)
    await controller.fileLoad?.value
    hold.release()
    await waited.value

    let file = collection.files[3]
    #expect(controller.collectionNavigator?.shownFile == file)
    #expect(controller.window?.title == file.path)
    #expect(controller.presentation.changes.session.inputs.b.label == file.new.label)
    #expect(!controller.waitsForComparison)
    #expect(!controller.showsComparisonProgress)
  }

  @Test func fileWaitedForThatWentFromTheFoldersEndsTheWait() async throws {
    let folders = try SampleFolders()
    try folders.write("README.md", left: "old\n", right: "new\n")
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let collection = FileCollection(comparer: comparer)
    collection.take(
      .listed(
        comparer.pairs(at: "").map { comparer.file(for: $0, change: comparer.change(of: $0)) },
        waiting: 0))
    collection.take(.finished)
    let waiting = try await waiting(for: collection)
    let controller = waiting.controller
    defer { controller.window?.close() }
    #expect(controller.waitsForComparison)

    collection.take(.replaced([]))

    #expect(controller.phase.placeholder == .sameFiles)
    #expect(!controller.waitsForComparison)
    #expect(controller.toolbarCount == .nothing)
    #expect(!controller.showsComparisonProgress)
    for pane in Windows.panes(of: controller) {
      #expect(pane.documentView.accessibilityPlaceholderValue() == nil)
    }
    waiting.finish()
    await controller.fileLoad?.value
    #expect(controller.phase.placeholder == .sameFiles)
    #expect(!controller.waitsForComparison)
  }

  /// The window says why in place of the lines of a file it waited for that cannot even be shown
  /// as one that cannot be compared, and leaves that file as it leaves any other: it keeps its
  /// place there.
  @Test func fileThatCannotBeShownOnceWaitedForSaysWhyAndIsLeftAsAnyOther() async throws {
    let collection = try Self.commit()
    let waiting = try await waiting(for: collection, failing: true)
    let controller = waiting.controller
    defer { controller.window?.close() }
    let first = try #require(controller.collectionNavigator?.shownFile)
    #expect(controller.waitsForComparison)

    waiting.finish()
    await controller.fileLoad?.value

    #expect(controller.phase.unavailable?.reason == .comparisonFailed)
    #expect(!controller.waitsForComparison)
    #expect(controller.toolbarCount == .nothing)
    let other = try #require(collection.files.firstIndex { $0 != first })
    controller.showFile(at: other)
    await controller.fileLoad?.value
    #expect(controller.collectionNavigator?.place(of: first) != nil)
  }

  /// A file that the window goes on from while it waits for its lines keeps the place the window
  /// left it at before, not that of its empty panes.
  @Test func fileLeftWhileItWaitsKeepsThePlaceLeftBefore() async throws {
    let collection = try Self.commitInFolders()
    let hold = ReadingHold()
    let controller = try await Windows.controller(for: collection, readFile: hold.readFile)
    defer { controller.window?.close() }
    let navigator = try #require(controller.collectionNavigator)
    let first = try #require(navigator.shownFile)
    let firstIndex = try #require(collection.files.firstIndex(of: first))
    let other = try #require(collection.files.indices.first { $0 != firstIndex })
    let lastBlock = try #require(controller.presentation.changes.blocks.indices.last)
    try #require(controller.presentation.currentBlock != lastBlock)
    controller.presentation.setCurrentBlock(lastBlock)
    controller.showFile(at: other)
    await controller.fileLoad?.value
    let left = try #require(navigator.place(of: first))
    #expect(left.currentBlock == lastBlock)

    controller.fileWait = 0
    hold.holdNext()
    defer { hold.release() }
    controller.showFile(at: firstIndex)
    await hold.untilHeld()
    try #require(hold.isHolding)
    while !controller.waitsForComparison, !Task.isCancelled {
      await Task.yield()
    }
    try #require(controller.waitsForComparison)
    controller.showFile(at: other)
    await controller.fileLoad?.value

    #expect(navigator.place(of: first) == left)
  }

  /// Making the sides of the file in view equal on disk changes only what the list says about
  /// it, not its sides; the window goes on to show the file it reads and reads the next ahead.
  @Test func fileInViewWhoseChangeAloneChangesWhileItIsReadShowsAndReadsAhead() async throws {
    let folders = try SampleFolders()
    try folders.write("notes.txt", left: "old\n", right: "new\n")
    try folders.write("README.md", left: "old\n", right: "new\n")
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let collection = FileCollection(comparer: comparer)
    collection.take(
      .listed(
        comparer.pairs(at: "").map { comparer.file(for: $0, change: comparer.change(of: $0)) },
        waiting: 0))
    collection.take(.finished)
    let waiting = try await waiting(for: collection)
    let controller = waiting.controller
    defer { controller.window?.close() }
    let navigator = try #require(controller.collectionNavigator)
    let shown = try #require(navigator.shownFile)
    let next = collection.files[1]

    let identical = CollectedFile(
      old: shown.old, new: shown.new, difftool: shown.difftool, change: .identical)
    collection.take(.replaced([identical, next]))
    waiting.finish()
    await controller.phase.filling?.value
    await controller.fileLoad?.value

    #expect(navigator.shownFile == identical)
    #expect(!controller.waitsForComparison)
    #expect(controller.layout.sourcePane(.b)?.documentView.string.isEmpty == false)
    #expect(navigator.readFiles.keys.contains(next), "Read ahead")
  }

  @Test func rulesChangedWhileTheFirstFileIsComparedApplyOnceItShows() async throws {
    let settings = UserSettings.private()
    let collection = try Self.commit()
    let waiting = try await waiting(for: collection, settings: settings)
    let controller = waiting.controller
    defer { controller.window?.close() }

    settings.enabledBuiltInIgnoreRules = [.timestamps]
    // The window decides at once not to compare the empty panes anew; a comparison it began
    // instead would run in a task of its own, which these turns give the chance to begin. Begun
    // later, it would go unseen here, so this can pass wrongly but never fail wrongly.
    for _ in 0..<20 {
      await Task.yield()
    }
    #expect(controller.waitsForComparison)
    #expect(!controller.comparisonSwitcher.isComparing)
    #expect(controller.presentation.changes.session.ignoreRules.isEmpty)

    waiting.finish()
    await controller.phase.filling?.value
    let rules = settings.ignoreRules.filter(\.isEnabled)
    try await Polling.until(
      {
        !controller.comparisonSwitcher.isComparing
          && controller.presentation.changes.session.ignoreRules == rules
      }, remaining: "the comparison with the rules \(rules.map(\.name))")
    #expect(controller.presentation.changes.session.ignoreRules == rules)
    #expect(controller.collectionNavigator?.shownFile?.path == "README.md")
  }

  @Test func panesOfAComparisonAreMadeAlikeWhateverItsFilesAreCalled() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    defer { controller.window?.close() }
    let other = try await SampleDiffs.diff(old: "a\n", new: "b\n", label: "Notes.txt")
    let renamed = SideHeader.headers(of: other, context: SessionContext())
    let setup = controller.presentation.setup
    #expect(renamed.mapValues(\.name) != controller.presentation.headers.mapValues(\.name))

    controller.presentation.show(renamed)

    #expect(controller.presentation.setup == setup)
    // The decision column of a merge names the inputs.
    let merge = try Windows.controller(for: try await SampleMerges.example())
    defer { merge.window?.close() }
    #expect(merge.presentation.setup.headers == merge.presentation.headers)
  }
}
