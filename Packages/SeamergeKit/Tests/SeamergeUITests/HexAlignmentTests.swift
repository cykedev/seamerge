import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import Synchronization
import Testing

@testable import ByteCompare
@testable import FolderCompare
@testable import SeamergeUI

/// The choice of how bytes line up: from the footer and the menu, where the window stands after
/// it, for which files it holds and when it cannot act.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexAlignmentTests {
  /// The window of a firmware before and after 12 bytes were inserted at 0xAB0, whose header,
  /// checksum and interval changed as well; it compares anew with `compareBytes`.
  private func firmware(
    compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing
  ) async throws -> SessionWindowController {
    let bytes = BinaryFiles.firmware()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: bytes.old, new: bytes.new, label: "Firmware/sensor.bin"),
      compareBytes: compareBytes)
    try #require(controller.phase.hex?.changeCount == 4)
    return controller
  }

  /// Chooses the item of the footer called `title`, as a user does who opens its menu, and returns
  /// the bytes that the window shows then.
  private func choose(
    _ title: String, in controller: SessionWindowController
  ) async throws -> HexPanes {
    let popUp = controller.content.footer.comparisonModeButton
    let item = try #require(popUp.item(withTitle: title))
    #expect(popUp.isEnabled && !popUp.isHidden)
    #expect(item.target == nil && controller.validateUserInterfaceItem(item))
    let before = controller.phase.hex
    // Along the responder chain, as the menu sends it.
    #expect(popUp.tryToPerform(try #require(item.action), with: item))
    try await Polling.until(
      { controller.phase.hex !== before }, remaining: "the bytes compared anew")
    return try #require(controller.phase.hex)
  }

  /// The use case is a firmware of a fixed structure, whose offsets count: the changes are counted
  /// anew, the place stays, and the way back leads to where it began.
  @Test func firmwareIsComparedByOffsetAndAlignedAgainAtTheSamePlace() async throws {
    let controller = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let aligned = try #require(controller.phase.hex)
    controller.selectLastChange(nil)
    window.makeFirstResponder(aligned.panes[.b]?.focusView)
    let place = try #require(aligned.place)
    #expect(place.current?.old == 0xE00)
    let popUp = controller.content.footer.comparisonModeButton
    #expect(popUp.titleOfSelectedItem == "Align Inserted Bytes")
    announcements = []

    let byOffset = try await choose("Compare by Offset", in: controller)

    #expect(popUp.titleOfSelectedItem == "Compare by Offset")
    #expect(controller.summary.changes == "3 changes")
    #expect(announcements == ["Compare by Offset. 3 Changes"])
    // The bytes that the user looks at stand where they stood, though all before them show now.
    #expect(byOffset.place?.rowsAboveCurrent == place.rowsAboveCurrent)
    #expect(byOffset.place?.current?.old == 0xE00)
    let height = try #require(place.rowsAboveCurrent)
    let top = try #require(byOffset.panes[.a]?.topRow)
    let row = byOffset.visibleRows[Int(height.rounded(.up))].row
    #expect(top > 0)
    #expect(try HexReading.row(at: row, on: .a, of: byOffset).offset == 0xE00)
    // The insertion and all after it are one change, the current one.
    #expect(byOffset.current == 2 && byOffset.sides.comparison.changes[2].old.contains(0xE00))
    #expect(window.firstResponder === byOffset.panes[.b]?.focusView)
    #expect(byOffset.sides.note?.text == nil)

    let again = try await choose("Align Inserted Bytes", in: controller)

    #expect(controller.summary.changes == "4 changes")
    #expect(announcements.last == "Align Inserted Bytes. 4 Changes")
    #expect(again.current == 3)
    #expect(again.place?.top == place.top && again.place?.fraction == place.fraction)
    #expect(window.firstResponder === again.panes[.b]?.focusView)
  }

  /// The file on the left is the ruler of the rows, and its offset at the top stays.
  @Test(arguments: [false, true])
  func offsetOnTheLeftStaysAtTheTop(swapped: Bool) async throws {
    let controller = try await firmware()
    defer { controller.window?.close() }
    if swapped {
      controller.swapSides(nil)
    }
    let aligned = try #require(controller.phase.hex)
    controller.showAllLines(nil)
    aligned.panes[swapped ? .b : .a]?.scroll(toTopRow: 200)
    func offset(_ hex: HexPanes) -> Int? { swapped ? hex.place?.top.new : hex.place?.top.old }
    let top = try #require(offset(aligned))
    #expect(top >= 0xAC0)

    let byOffset = try await choose("Compare by Offset", in: controller)

    #expect(offset(byOffset) == top)
    #expect(byOffset.hiddenByteCount == 0)
    let row = Int(try #require(byOffset.panes[.a]).topRow)
    let facing = try Side.allCases.map { try HexReading.row(at: row, on: $0, of: byOffset).offset }
    #expect(facing == [top, top])
  }

  /// The menu Compare offers the choice beside the comparison modes, with a checkmark, and only
  /// while the window shows bytes.
  @Test func menuShowsTheChoiceAndActsOnBytesOnly() async throws {
    let commands = [SessionCommand.alignInsertedBytes, .compareByOffset]
    #expect(SessionCommand.groups(in: .compare).contains(commands))
    func states(in controller: SessionWindowController) -> [NSControl.StateValue] {
      commands.map { command in
        let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
        #expect(
          controller.validateUserInterfaceItem(item) == (controller.phase.hex != nil), "\(command)")
        return item.state
      }
    }
    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    defer { text.window?.close() }
    _ = states(in: text)
    let controller = try await firmware()
    defer { controller.window?.close() }

    #expect(states(in: controller) == [.on, .off])
    _ = try await choose("Compare by Offset", in: controller)
    #expect(states(in: controller) == [.off, .on])
  }

  /// The choice holds for every file of the window that shows its bytes, whether read before it or
  /// after, and no longer than the window.
  @Test func choiceHoldsForEveryFileOfTheWindow() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let bytes = BinaryFiles.firmware()
    let firmware = BinaryFiles.collected(
      try BinaryFiles.comparison(old: bytes.old, new: bytes.new), path: "Firmware/sensor.bin",
      number: 1, of: commit.files.count + 1)
    let controller = try await Windows.controller(
      for: FileCollection(
        files: [commit.files[commit.database], firmware] + commit.files.dropFirst())
    )
    defer { controller.window?.close() }
    let files = try #require(controller.collection?.files)
    func show(_ path: String) async throws {
      controller.showFile(at: try #require(files.firstIndex { $0.path == path }))
      await controller.fileLoad?.value
    }
    try await show("Data/catalog.sqlite")
    try await show("Firmware/sensor.bin")
    #expect(controller.phase.hex?.changeCount == 4)
    try await show("Data/catalog.sqlite")

    _ = try await choose("Compare by Offset", in: controller)
    // Read before as aligned.
    try await show("Firmware/sensor.bin")
    #expect(controller.phase.hex?.changeCount == 3)
    #expect(
      controller.content.footer.comparisonModeButton.titleOfSelectedItem == "Compare by Offset")
    try await show("README.md")
    #expect(controller.content.footer.comparisonModeButton.itemTitles.count == 4)
    #expect(
      controller.content.footer.comparisonModeButton.toolTip == SessionCommand.comparisonModeHelp)
    try await show("Firmware/sensor.bin")
    #expect(controller.phase.hex?.changeCount == 3)
  }

  /// A file of more than a gigabyte is compared by offset whatever the window chose, and says so.
  @Test func largeFilesCannotBeAligned() async throws {
    let bytes = BinaryFiles.database(4_000)
    let files = try BinaryFiles.comparison(old: bytes, new: bytes)
    // The bytes in view are there; more would take a gigabyte.
    let sides = HexSides(
      old: ByteSource(bytes), new: ByteSource(bytes),
      comparison: ByteComparison(
        changes: [ByteChange(old: 0..<16, new: 0..<16)], oldCount: 1_000_000_001,
        newCount: 1_000_000_001, alignment: .offset, joinsNearbyChanges: false))
    let controller = try Windows.controller(
      for: try await files.emptySession(keepingLocations: true),
      content: .hex(PendingHex { _ in .success(sides) }, of: files))
    defer { controller.window?.close() }
    await controller.phase.filling?.value
    let hex = try #require(controller.phase.hex)
    let popUp = controller.content.footer.comparisonModeButton

    #expect(!controller.canPerform(.alignInsertedBytes) && controller.canPerform(.compareByOffset))
    #expect(popUp.titleOfSelectedItem == "Compare by Offset")
    #expect(hex.sides.note?.text == "Too large to align. Compared by offset.")

    // The choice still holds for the other files of the window; there is nothing to compare anew.
    controller.compareByOffset(nil)
    #expect(controller.byteAlignment == .offset && controller.readingAnew == nil)
    #expect(controller.phase.hex === hex)
  }

  /// Who changes their mind while the bytes are compared anew is back at once.
  @Test func wayBackEndsTheComparisonThatRuns() async throws {
    let (goesOn, _) = AsyncStream.makeStream(of: Never.self)
    let wasCancelled = Mutex(false)
    let controller = try await firmware { _, _, _, _ in
      for await _ in goesOn {}
      wasCancelled.withLock { $0 = Task.isCancelled }
      throw CancellationError()
    }
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.compareByOffset(nil)
    let popUp = controller.content.footer.comparisonModeButton
    #expect(popUp.titleOfSelectedItem == "Compare by Offset" && popUp.isEnabled)
    try await Polling.until(
      { controller.showsComparisonProgress }, remaining: "the word of the comparison")
    controller.alignInsertedBytes(nil)

    #expect(popUp.titleOfSelectedItem == "Align Inserted Bytes")
    #expect(!controller.showsComparisonProgress)
    try await Polling.until(
      { wasCancelled.withLock(\.self) }, remaining: "the end of the comparison")
    #expect(controller.phase.hex === hex)
    #expect(!announcements.contains { $0.contains("Offset") })
  }

  /// Two choices in one go are the last one: the bytes that never changed are not compared anew.
  @Test func choicesInOneGoAreTheLastOne() async throws {
    let attempts = Mutex(0)
    let controller = try await firmware { _, _, _, _ in
      attempts.withLock { $0 += 1 }
      throw CancellationError()
    }
    defer { controller.window?.close() }

    controller.compareByOffset(nil)
    controller.alignInsertedBytes(nil)
    // The task of the first choice runs before this one, which comes after it.
    await Task {}.value

    #expect(controller.readingAnew == nil && attempts.withLock(\.self) == 0)
  }

  /// In the smallest window, the choice, the toggle and the number of hidden bytes stand beside
  /// each other or go, but never overlap.
  @Test func smallestWindowCutsNothingOff() async throws {
    let controller = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: window.contentMinSize, appearance: Look.light.appearance)
    let footer = controller.content.footer
    footer.layoutSubtreeIfNeeded()
    let (popUp, toggle) = (
      footer.comparisonModeButton, try #require(footer.button(of: .collapsedLines))
    )

    #expect(popUp.frame.width >= popUp.intrinsicContentSize.width)
    #expect(toggle.frame.minX == popUp.frame.maxX + WindowMetrics.footerGroupSpacing)
    #expect(toggle.frame.maxX <= footer.bounds.maxX - WindowMetrics.footerInset)
    let hidden = footer.hiddenLinesField
    #expect(hidden.isHidden || hidden.frame.minX >= toggle.frame.maxX)
    #expect(popUp.toolTip == "Choose how bytes line up")
  }
}
