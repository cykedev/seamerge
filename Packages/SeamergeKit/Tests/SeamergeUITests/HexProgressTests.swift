import AppKit
import ByteCompare
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Synchronization
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// How far the comparison of bytes is, as the window says it while it waits or compares anew, and
/// what ends it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexProgressTests {
  /// A comparison of bytes that tells the percents that the test gives it and ends once the test
  /// lets it.
  private final class Held: Sendable {
    private struct State {
      var report: (@Sendable (Int) -> Void)?
      var wasCancelled = false
    }

    private let state = Mutex(State())
    private let (goesOn, end) = AsyncStream.makeStream(of: Never.self)

    /// Whether the comparison runs, so that it can tell percents.
    var isRunning: Bool { state.withLock { $0.report != nil } }

    /// Whether the comparison was cancelled before it ended.
    var wasCancelled: Bool { state.withLock(\.wasCancelled) }

    func tell(_ percent: Int) {
      state.withLock(\.report)?(percent)
    }

    func finish() {
      end.finish()
    }

    /// Runs until the test ends it or its task is cancelled.
    func run(reporting report: @escaping @Sendable (Int) -> Void) async {
      state.withLock { $0.report = report }
      for await _ in goesOn {}
      state.withLock { $0.wasCancelled = Task.isCancelled }
    }
  }

  /// What the toolbar of `controller` says in its middle.
  private func toolbarText(of controller: SessionWindowController) throws -> String {
    let item = try #require(
      controller.toolbar.toolbar.items.first { $0.itemIdentifier == .changeCount })
    return try #require(item.view?.accessibilityLabel())
  }

  /// Two large files open: the window is there before they are compared, then says how far that is,
  /// and at last shows the bytes.
  @Test func windowSaysHowFarTheComparisonItWaitsForIs() async throws {
    let bytes = BinaryFiles.stations()
    let files = try BinaryFiles.comparison(old: bytes.old, new: bytes.new)
    let held = Held()
    let controller = try Windows.controller(
      for: try await files.emptySession(keepingLocations: true),
      content: .hex(
        PendingHex { report in
          await held.run(reporting: report)
          return await HexSides.reading(old: files.old, new: files.new, reporting: report)
        }, of: files))
    defer { controller.window?.close() }
    #expect(controller.waitsForComparison)
    #expect(controller.presentation.headers[.b]?.name == "Data/catalog.sqlite")
    // Nothing yet, since most comparisons end before anyone could read it.
    #expect(try toolbarText(of: controller).isEmpty)
    try await Polling.until({ held.isRunning }, remaining: "the comparison")

    held.tell(7)
    // At once, the controls are those of bytes, without effect yet, rather than those of lines.
    let footer = controller.content.footer
    try await Polling.until({ footer.syntaxChoiceButton.isHidden }, remaining: "the controls")
    #expect(footer.comparisonModeButton.titleOfSelectedItem == "Align Inserted Bytes")
    #expect(!footer.comparisonModeButton.isEnabled && footer.hiddenLinesField.isHidden)
    let arrangement = controller.toolbar.toolbar.items.first {
      $0.itemIdentifier == .lineArrangement
    }
    #expect(arrangement?.isHidden == true)
    try await Polling.until(
      { controller.showsComparisonProgress }, remaining: "the word of the comparison")
    try await Polling.until(
      { (try? toolbarText(of: controller)) == "Comparing… 7 %" }, remaining: "the first percents")
    held.tell(42)
    try await Polling.until(
      { (try? toolbarText(of: controller)) == "Comparing… 42 %" }, remaining: "more percents")

    held.finish()
    await controller.phase.filling?.value
    #expect(try toolbarText(of: controller) == "Change 1 of 3")
    #expect(!controller.showsComparisonProgress && controller.comparisonProgress.percent == nil)
  }

  /// Down Arrow in the list ends the comparison of a large file, and its percents go with it.
  @Test func nextFileOfTheListEndsTheComparison() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let held = Held()
    let controller = try await Windows.controller(
      for: FileCollection(files: commit.files),
      readFile: { navigator, file, options, report in
        if file.path == "Data/catalog.sqlite" {
          await held.run(reporting: report)
        }
        return await navigator.comparison(of: file, options: options, reporting: report)
      })
    let window = try #require(controller.window)
    defer { window.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    try await Polling.until({ held.isRunning }, remaining: "the comparison")
    held.tell(12)
    try await Polling.until(
      { (try? toolbarText(of: controller)) == "Comparing… 12 %" }, remaining: "the percents")
    let table = try #require(controller.collectionLayout?.fileList.tableView)
    window.makeFirstResponder(table)

    try press(SessionCommand.downArrow, modifiers: [.function, .numericPad], in: controller)
    try await Polling.until({ held.wasCancelled }, remaining: "the end of the comparison")
    held.tell(99)
    await controller.fileLoad?.value

    #expect(controller.collectionNavigator?.shownFile?.path != "Data/catalog.sqlite")
    #expect(controller.phase.showsLines && !controller.showsComparisonProgress)
    #expect(try !toolbarText(of: controller).contains("%"))
  }

  /// Comparing anew keeps the bytes in view, and says how far it is; after a command, VoiceOver
  /// hears that it runs, once.
  @Test func comparisonAnewSaysHowFarItIs() async throws {
    let bytes = BinaryFiles.firmware()
    let held = Held()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new),
      compareBytes: { old, new, alignment, report in
        await held.run(reporting: report)
        return try await ByteComparison.compare(old, new, alignment: alignment)
      })
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.compareByOffset(nil)
    try await Polling.until({ held.isRunning }, remaining: "the comparison")
    for percent in [30, 60] {
      held.tell(percent)
      try await Polling.until(
        { (try? toolbarText(of: controller)) == "Comparing… \(percent) %" },
        remaining: "the percents")
      #expect(controller.phase.hex === hex)
    }
    #expect(announcements == ["Comparing…"])

    held.finish()
    try await Polling.until({ controller.phase.hex !== hex }, remaining: "the bytes")
    #expect(announcements.last == "Compare by Offset. 3 Changes")
    #expect(try toolbarText(of: controller).hasPrefix("Change "))
  }

  /// A comparison that ends in a moment never says that it ran.
  @Test func shortComparisonDoesNotFlicker() async throws {
    let bytes = BinaryFiles.firmware()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new),
      compareBytes: { old, new, alignment, report in
        report(50)
        return try await ByteComparison.compare(old, new, alignment: alignment)
      })
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    var texts: Set<String> = []

    controller.compareByOffset(nil)
    while controller.phase.hex === hex {
      texts.insert(try toolbarText(of: controller))
      await Task.yield()
    }

    #expect(texts == ["Change 1 of 4"])
  }

  /// The percents of a comparison whose place another one took say nothing about that one.
  @Test func percentsOfAnEarlierComparisonAreNotTaken() async throws {
    let progress = ComparisonProgress()
    let (earlier, tellEarlier) = AsyncStream.makeStream(of: Int.self)
    let (later, tellLater) = AsyncStream.makeStream(of: Int.self)
    var told: [Int?] = []
    progress.percentDidChange = { told.append(progress.percent) }
    progress.show()
    progress.begin(after: .zero, following: earlier) {}
    tellEarlier.yield(10)
    try await Polling.until({ told == [10] }, remaining: "the first percents")

    progress.begin(after: .zero, following: later) {}
    #expect(progress.percent == nil)
    tellEarlier.yield(20)
    tellLater.yield(5)
    try await Polling.until({ told.count > 1 }, remaining: "the percents of the later one")

    #expect(told == [10, 5])
    progress.end()
    #expect(progress.percent == nil && !progress.isShown)
  }
}
