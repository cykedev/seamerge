import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Going through the changes of a window of several files: past the last change of a file, the
/// jump goes on to the next file, and to no other.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct JumpsThroughFilesTests {
  private static let down = SessionCommand.downArrow
  private static let up = SessionCommand.upArrow

  /// A text with two changes, images with one, the bytes of a database with three, a file that is
  /// gone, and a text with one change.
  private static func window() async throws -> SessionWindowController {
    let folder = try SampleImages.folder()
    let lines = (1...200).map { "line \($0)\n" }.joined()
    let changed = lines.replacing("line 9\n", with: "nine\n").replacing("line 180\n", with: "x\n")
    let (oldImage, newImage) = try SampleImages.pair(in: folder)
    let stations = BinaryFiles.stations()
    let collection = FileCollection(files: [
      try SampleCollections.file(
        "a.txt", old: lines, new: changed, number: 1, count: 5, in: folder),
      CollectedFile(
        old: SessionFile(url: oldImage, label: "b.png"),
        new: SessionFile(url: newImage, label: "b.png"),
        difftool: DifftoolContext(path: "b.png", filePosition: FilePosition(number: 2, count: 5))),
      BinaryFiles.collected(
        try BinaryFiles.comparison(old: stations.old, new: stations.new), path: "c.sqlite",
        number: 3, of: 5),
      CollectedFile(
        old: SessionFile(url: folder.appending(path: "gone"), label: "d.txt"),
        new: SessionFile(url: folder.appending(path: "gone"), label: "d.txt"),
        difftool: DifftoolContext(path: "d.txt", filePosition: FilePosition(number: 4, count: 5))),
      try SampleCollections.file("e.txt", old: "1\n", new: "2\n", number: 5, count: 5, in: folder),
    ])
    let controller = try await Windows.controller(for: collection, settings: .exactImages())
    await controller.fileLoad?.value
    return controller
  }

  /// The file in view and its current change, counted from 1.
  private static func place(in controller: SessionWindowController) -> String {
    let change = controller.navigation.current.map { " \($0 + 1)" } ?? ""
    return (controller.window?.title ?? "") + change
  }

  /// Sends Option-Command with `key` as the keyboard does: to the menu, and if its command is not
  /// valid, to the view with the focus.
  private static func press(_ key: String, in controller: SessionWindowController) async throws {
    let command: SessionCommand = key == down ? .nextChange : .previousChange
    let window = try #require(controller.window)
    if controller.canPerform(command) {
      #expect(window.tryToPerform(command.action, with: nil))
    } else {
      window.firstResponder?.keyDown(
        with: try event(
          key, modifiers: [.option, .command, .function, .numericPad], in: window))
    }
    await controller.fileLoad?.value
    await controller.phase.images?.waitForComparison()
  }

  /// With the focus in the list as well as in a pane, every change of every file is visited once,
  /// there and back.
  @Test(arguments: [true, false])
  func jumpsVisitEveryChangeOfEveryFile(focusesTheList: Bool) async throws {
    let controller = try await Self.window()
    let window = try #require(controller.window)
    defer { window.close() }
    if focusesTheList {
      let table = try #require(controller.collectionLayout?.fileList.tableView)
      #expect(window.makeFirstResponder(table))
    }
    let places = [
      "a.txt 1", "a.txt 2", "b.png 1", "c.sqlite 1", "c.sqlite 2", "c.sqlite 3", "d.txt", "e.txt 1",
    ]

    var visited = [Self.place(in: controller)]
    for _ in 0..<places.count {
      try await Self.press(Self.down, in: controller)
      visited.append(Self.place(in: controller))
    }
    #expect(visited == places + ["e.txt 1"])

    visited = [Self.place(in: controller)]
    for _ in 0..<places.count {
      try await Self.press(Self.up, in: controller)
      visited.append(Self.place(in: controller))
    }
    #expect(visited == places.reversed() + ["a.txt 1"])
  }

  /// While the next file is read, the window does not know its changes, so the key waits rather
  /// than passes over the file.
  @Test func jumpWhileAFileIsReadPassesOverNone() async throws {
    let controller = try await Self.window()
    let window = try #require(controller.window)
    defer { window.close() }
    let table = try #require(controller.collectionLayout?.fileList.tableView)
    window.makeFirstResponder(table)
    controller.presentation.jump(to: 1)

    controller.selectNextChange(nil)
    #expect(!controller.canPerform(.nextChange))
    table.keyDown(with: try event(Self.down, modifiers: [.option, .command], in: window))
    await controller.fileLoad?.value

    #expect(controller.window?.title == "b.png")
  }

  /// Images show before their pixels are compared; until the window knows their changes, the jump
  /// waits as well.
  @Test func jumpWhileImagesAreComparedPassesOverNone() async throws {
    let controller = try await Self.window()
    defer { controller.window?.close() }
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    let images = try #require(controller.phase.images)
    try #require(images.outcome == .comparing)

    #expect(!controller.canPerform(.nextChange) && !controller.canPerform(.previousChange))
    await images.waitForComparison()
    #expect(controller.canPerform(.nextChange))
  }

  /// While Undo brings back a comparison, its changes are not in view yet; going on would pass over
  /// them.
  @Test func jumpWhileUndoBringsBackAComparisonWaits() async throws {
    let controller = try await Self.window()
    defer { controller.window?.close() }
    await controller.switchComparison(to: ComparisonOptions(mode: .exact))
    controller.presentation.jump(to: 1)
    try #require(controller.canPerform(.nextChange))

    controller.sessionUndoManager.undo()
    let returning = try #require(controller.comparisonSwitcher.bringingBack)
    #expect(!controller.canPerform(.nextChange))
    await returning.value
    controller.presentation.jump(to: 1)
    #expect(controller.canPerform(.nextChange))
  }

  /// The arrows alone stay in the file, so that a key held down stops at its last change, and say
  /// that there is none after it.
  @Test func arrowsInThePanesStayInTheFile() async throws {
    let controller = try await Self.window()
    let window = try #require(controller.window)
    defer { window.close() }
    window.makeFirstResponder(try #require(controller.presentation.leadingPane).documentView)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    for _ in 0..<3 {
      try SeamergeUITests.press(Self.down, modifiers: [.function, .numericPad], in: controller)
    }
    #expect(Self.place(in: controller) == "a.txt 2")
    #expect(announcements.last == "No next change")

    controller.showFile(at: 4)
    await controller.fileLoad?.value
    try SeamergeUITests.press(Self.up, modifiers: [.function, .numericPad], in: controller)
    #expect(Self.place(in: controller) == "e.txt 1")
    #expect(announcements.last == "No previous change")
  }

  /// Coming from a jump, a file shows its first or last change, wherever the window left it.
  @Test func jumpIntoAFileSeenBeforeStartsAtItsEnd() async throws {
    let controller = try await Self.window()
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    await controller.phase.images?.waitForComparison()

    try await Self.press(Self.up, in: controller)

    #expect(Self.place(in: controller) == "a.txt 2")
    #expect(announcements.last == "a.txt. Change 2 of 2, Line 180")
    let pane = try #require(controller.presentation.leadingPane)
    #expect(pane.showsWhole(rows: pane.content.blocks[1].rows))
  }

  // MARK: Back to the current change

  /// The first and the last change come back into view after scrolling away, also as the current
  /// one: in lines, and with the keys of the panes.
  @Test(arguments: [SessionCommand.firstChange, .lastChange])
  func firstAndLastChangeComeBackIntoView(command: SessionCommand) async throws {
    let controller = try await Self.window()
    defer { controller.window?.close() }
    let presentation = controller.presentation
    controller.presentation.showAllRows()
    controller.perform(command)
    let block = command == .firstChange ? 0 : 1
    #expect(presentation.currentBlock == block)
    let pane = try #require(presentation.leadingPane)
    let rows = pane.content.blocks[block].rows
    #expect(pane.showsWhole(rows: rows))
    pane.scroll(toPlaceRowAtReadingLine: command == .firstChange ? 190 : 0, motion: .cut)
    #expect(!pane.showsWhole(rows: rows))

    #expect(controller.canPerform(command))
    controller.perform(command)
    #expect(pane.showsWhole(rows: rows))
  }

  @Test(arguments: [SessionCommand.firstChange, .lastChange])
  func firstAndLastChangeOfBytesComeBackIntoView(command: SessionCommand) async throws {
    let old = BinaryFiles.database(40_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    defer { controller.window?.close() }
    controller.showAllLines(nil)
    let hex = try #require(controller.phase.hex)
    controller.perform(command)
    let current = try #require(hex.current)
    let place = try #require(hex.place)
    #expect(current == (command == .firstChange ? 0 : hex.changeCount - 1))
    hex.panes[.a]?.scroll(toTopRow: command == .firstChange ? 2_000 : 0)
    try #require(hex.current == current && hex.place != place)

    controller.perform(command)
    #expect(hex.current == current && hex.place == place)
  }
}
