import AppKit
import ByteCompare
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Selecting bytes with the mouse and with the keyboard, copying them and their offset, and going to
/// an offset.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexSelectionTests {
  /// The window of the firmware, whose third change inserts 12 bytes at 0xAB0.
  private func firmware(
    settings: UserSettings = .private()
  ) async throws -> (SessionWindowController, HexPanes) {
    let bytes = BinaryFiles.firmware()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new), settings: settings)
    return (controller, try #require(controller.phase.hex))
  }

  private func pane(_ side: Side, of hex: HexPanes) throws -> HexPaneView {
    try #require(hex.panes[side.role])
  }

  /// Selects `offsets` of the file of `side`, as a drag over them does.
  private func select(_ offsets: Range<Int>, on side: Side, in hex: HexPanes) {
    hex.selection = HexSelection(
      side: side, anchor: offsets.lowerBound, head: offsets.upperBound - 1, column: .bytes)
  }

  /// Presses an arrow key with Shift, as the keyboard does.
  private func pressShift(
    _ key: String, times: Int = 1, in controller: SessionWindowController
  ) throws {
    for _ in 0..<times {
      try press(key, modifiers: [.shift, .function, .numericPad], in: controller)
    }
  }

  /// What the pasteboard of the window, its own, holds after `action` of the Edit menu.
  private func copied(
    by action: Selector, in controller: SessionWindowController
  ) throws -> String? {
    let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
    try #require(controller.validateUserInterfaceItem(item))
    let responder = try #require(controller.window?.firstResponder)
    #expect(
      NSApp.sendAction(action, to: nil, from: item) || responder.tryToPerform(action, with: item))
    return controller.pasteboard.string(forType: .string)
  }

  private static let copy = #selector(NSText.copy(_:))

  // MARK: Use cases

  /// The use case of two firmwares: click on the right, Go to Offset with the range of the inserted
  /// bytes, Copy, and the bytes are ready for the ticket.
  @Test func insertedBytesAreCopiedByTheirOffsets() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    window.makeFirstResponder(try pane(.b, of: hex).focusView)

    controller.goToLine(nil)
    let sheet = try #require(window.attachedSheet)
    let field = try #require(sheet.initialFirstResponder as? NSTextField)
    let go = try #require(buttons(of: sheet).first { $0.title == "Go" })
    #expect(!go.isEnabled)
    field.stringValue = "0xAB0-0xABB"
    field.delegate?.controlTextDidChange?(
      Notification(name: NSControl.textDidChangeNotification, object: field))
    #expect(go.isEnabled)
    go.performClick(nil)
    try await Polling.until({ hex.selection != nil }, remaining: "the selection")

    #expect(
      hex.selection == HexSelection(side: .b, anchor: 0xAB0, head: 0xABB, column: .bytes))
    #expect(hex.current == 2 && controller.toolbarCount == .changes(current: 2, total: 4))
    #expect(hex.visibleRows.contains { $0.isCurrent })
    #expect(announcements.last == "12 bytes selected, offset A B 0 to A B B")
    #expect(
      try copied(by: Self.copy, in: controller) == "5F 00 5F 05 5F 0A 5F 0F 5F 14 5F 19")
    #expect(
      try copied(by: SessionCommand.copyOffset.action, in: controller) == "0xAB0-0xABB")
  }

  /// The same without a sheet, from a change with the keyboard alone: the first press selects the
  /// first byte of the current change, each further one grows the selection, and Right Arrow takes
  /// it to the characters.
  @Test func keysSelectFromTheCurrentChangeOn() async throws {
    let bytes = BinaryFiles.stations()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new))
    let window = try #require(controller.window)
    defer { window.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let hex = try #require(controller.phase.hex)
    let change = hex.sides.comparison.changes[0]
    window.makeFirstResponder(try pane(.b, of: hex).focusView)
    #expect(!controller.canPerform(.copyOffset))

    try pressShift(SessionCommand.rightArrow, in: controller)
    #expect(hex.selection?.offsets == change.new.lowerBound..<change.new.lowerBound + 1)
    try pressShift(SessionCommand.rightArrow, times: 4, in: controller)
    #expect(hex.selection?.offsets.count == 5 && hex.current == 0)
    #expect(announcements.last?.hasPrefix("5 bytes selected, offset ") == true)
    #expect(try copied(by: Self.copy, in: controller) == "42 65 72 67 2E")

    try press(SessionCommand.rightArrow, modifiers: [.function, .numericPad], in: controller)
    #expect(hex.selection?.column == .characters)
    #expect(try copied(by: Self.copy, in: controller) == "Berg.")
    try pressShift(SessionCommand.leftArrow, times: 2, in: controller)
    #expect(try copied(by: Self.copy, in: controller) == "Ber")

    // The arrow keys without Shift still go from change to change, where the next selection begins.
    try press(SessionCommand.downArrow, modifiers: [.function, .numericPad], in: controller)
    #expect(hex.current == 1 && hex.selection == nil)
    try pressShift(SessionCommand.rightArrow, in: controller)
    let next = hex.sides.comparison.changes[1].new.lowerBound
    #expect(hex.selection?.offsets == next..<next + 1 && hex.isInView(1))

    try press("\u{1B}", in: controller)
    #expect(hex.selection == nil && !controller.canPerform(.copyOffset))
    #expect(announcements.last == "Nothing selected")
  }

  // MARK: Selecting

  /// The other pane shows the place in the same cells, those of an insertion included, and Copy
  /// leaves out cells without a byte.
  @Test func selectionShowsItsPlaceOnTheOtherSideAndPassesOverGaps() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    window.makeFirstResponder(try pane(.a, of: hex).focusView)

    select(0xAAE..<0xAB2, on: .a, in: hex)

    let old = Array(BinaryFiles.firmware().old[0xAAE..<0xAB2])
    #expect(try copied(by: Self.copy, in: controller) == HexText.digits(of: old))
    let rows = hex.visibleRows.map(\.row)
    let (own, other) = (
      try rows.compactMap { try HexReading.row(at: $0, on: .a, of: hex).selection },
      try rows.compactMap { try HexReading.row(at: $0, on: .b, of: hex).selection }
    )
    #expect(own.map(\.cells) == other.map(\.cells))
    #expect(own.map(\.cells).reduce(0) { $0 + $1.count } == 4 + 12)
    #expect(own.allSatisfy { $0.column == .bytes } && other.allSatisfy { $0.column == nil })

    // Down from the row before the insertion, the selection reaches the next byte of the side.
    try pressShift(SessionCommand.downArrow, in: controller)
    let first = try #require(hex.selection?.head)
    #expect(first > 0xAB1)
    try pressShift(SessionCommand.upArrow, times: 3, in: controller)
    #expect(try #require(hex.selection?.head) < 0xAAE)
  }

  /// Command with Shift and the arrow keys selects to the ends of the row and of the file.
  @Test func selectionReachesToTheEndsOfTheRowAndOfTheFile() async throws {
    let (controller, hex) = try await firmware()
    defer { controller.window?.close() }
    let view = try pane(.b, of: hex).focusView
    let count = try #require(hex.sides.byteCount(of: .b))
    for (move, offsets) in [
      (#selector(NSResponder.moveToLeftEndOfLineAndModifySelection(_:)), 0x10..<0x16),
      (#selector(NSResponder.moveToRightEndOfLineAndModifySelection(_:)), 0x15..<0x20),
      (#selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)), 0..<0x16),
      (#selector(NSResponder.moveToEndOfDocumentAndModifySelection(_:)), 0x15..<count),
    ] {
      select(0x15..<0x16, on: .b, in: hex)
      #expect(view.tryToPerform(move, with: nil))
      #expect(hex.selection?.offsets == offsets, "\(move)")
    }
  }

  /// VoiceOver finds the selection as the value of the element that it lands on.
  @Test func selectionIsTheValueOfItsPane() async throws {
    let (controller, hex) = try await firmware()
    defer { controller.window?.close() }
    let views = try [Side.a, .b].map { try pane($0, of: hex).focusView }
    #expect(views.allSatisfy { $0.isAccessibilityElement() })

    select(0xAB0..<0xABC, on: .b, in: hex)
    #expect(views[1].accessibilityValue() as? String == hex.selectionText)
    #expect(hex.selectionText == "12 bytes selected, offset A B 0 to A B B")
    #expect(views[0].accessibilityValue() == nil)
    hex.selection = nil
    #expect(views[1].accessibilityValue() == nil)
  }

  /// Copy never leaves something else on the pasteboard unsaid: the window compares the file anew.
  @Test func bytesOfAChangedFileAreNotCopied() async throws {
    let old = BinaryFiles.database(600_000)
    let files = try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old))
    let controller = try await BinaryFiles.window(of: files)
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    window.makeFirstResponder(try pane(.b, of: hex).focusView)
    controller.pasteboard.clearContents()
    select(500_000..<500_004, on: .b, in: hex)
    try BinaryFiles.write(Data([1, 2, 3, 4]), at: 500_000, into: files.new.url)

    controller.copy(nil as Any?)

    #expect(controller.pasteboard.string(forType: .string) == nil && hex.hasFailed)
    try await Polling.until({ controller.phase.hex !== hex }, remaining: "the comparison anew")
  }

  /// A drag that rests below the pane goes on scrolling and selecting, until the button is up.
  @Test func dragBeyondTheEdgeGoesOnSelecting() async throws {
    let old = BinaryFiles.database(60_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    let view = try pane(.b, of: hex).focusView
    let visible = view.visibleRect
    let (start, below) = (
      NSPoint(x: visible.minX + 150, y: visible.midY),
      NSPoint(x: visible.minX + 150, y: visible.maxY + 30)
    )
    func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
      try #require(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: 0,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
          pressure: 1))
    }
    let (from, to) = (view.convert(start, to: nil), view.convert(below, to: nil))

    view.mouseDown(with: try event(.leftMouseDown, at: from))
    view.mouseDragged(with: try event(.leftMouseDragged, at: to))
    let count = try #require(hex.selection?.offsets.count)
    try await Polling.until(
      { hex.selection?.offsets.count ?? 0 > count + 64 }, remaining: "more selected bytes")
    view.mouseUp(with: try event(.leftMouseUp, at: to))

    let selection = hex.selection
    try await Task.sleep(for: .milliseconds(120))
    #expect(hex.selection == selection)
  }

  /// A drag over a cell without a byte ends at the closest one on the way.
  @Test func dragOverMissingBytesEndsBesideThem() async throws {
    let (controller, hex) = try await firmware()
    defer { controller.window?.close() }
    let pane = try pane(.a, of: hex)
    let row = hex.layout.rows.rows(ofChange: 2).lowerBound
    let column = hex.layout.rows[row].change?.cells.lowerBound ?? 0

    hex.hexPane(pane, didSelectAt: HexHit(row: row, cell: column, column: .bytes))
    #expect(hex.selection == nil)
    select(0xAA0..<0xAA1, on: .a, in: hex)
    hex.hexPane(
      pane, didExtendSelectionTo: HexHit(row: row, cell: column + 1, column: .bytes))
    #expect(hex.selection?.offsets == 0xAA0..<0xAB0)
    select(0xAC0..<0xAC1, on: .a, in: hex)
    hex.hexPane(
      pane, didExtendSelectionTo: HexHit(row: row, cell: column + 1, column: .bytes))
    #expect(hex.selection?.offsets == 0xAB0..<0xAC1)
  }

  /// A step over a bar takes in all that it hides, which Copy copies, and the bar shows it.
  @Test func selectionReachesOverCollapsedBytes() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    let pane = try pane(.a, of: hex)
    window.makeFirstResponder(pane.focusView)
    let run = try #require(pane.grid.collapsedRuns.first).rows
    let before = try #require(try HexReading.row(at: run.lowerBound - 1, on: .a, of: hex).offset)
    let after = try #require(try HexReading.row(at: run.upperBound, on: .a, of: hex).offset)

    select(before + 2..<before + 3, on: .a, in: hex)
    try pressShift(SessionCommand.downArrow, in: controller)
    #expect(hex.selection?.offsets == before + 2..<after + 3)
    try pressShift(SessionCommand.upArrow, in: controller)
    #expect(hex.selection?.offsets.count == 1)

    select(before + 15..<before + 16, on: .a, in: hex)
    try pressShift(SessionCommand.rightArrow, in: controller)
    #expect(hex.selection?.offsets == before + 15..<after + 1)
    try pressShift(SessionCommand.leftArrow, in: controller)
    #expect(hex.selection?.offsets.count == 1)
  }

  @Test func allBytesAreSelectedAndACopyThatIsTooLargeIsNotOffered() async throws {
    let old = BinaryFiles.database(1_000_001)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: old + Data([1])))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    window.makeFirstResponder(try pane(.a, of: hex).focusView)
    let copy = NSMenuItem(title: "Copy", action: Self.copy, keyEquivalent: "c")
    let all = NSMenuItem(title: "", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    #expect(!controller.validateUserInterfaceItem(copy))
    #expect(controller.validateUserInterfaceItem(all))

    controller.selectAll(nil)

    #expect(hex.selection?.offsets == 0..<1_000_001)
    #expect(!controller.validateUserInterfaceItem(copy) && controller.canPerform(.copyOffset))
    try pressShift(SessionCommand.leftArrow, in: controller)
    #expect(controller.validateUserInterfaceItem(copy))
  }

  /// The selection is one of bytes: other rows, swapped sides and collapsed runs leave it be.
  @Test func selectionStaysAsTheRowsChange() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    select(0xAB0..<0xABC, on: .b, in: hex)
    let selection = hex.selection

    window.setContentSize(CGSize(width: 800, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    controller.showAllLines(nil)
    controller.swapSides(nil)

    #expect(hex.selection == selection)
    let cells = try (0..<hex.layout.rows.count).compactMap {
      try HexReading.row(at: $0, on: .b, of: hex)
    }.filter { $0.selection != nil }
    #expect(cells.first?.offset ?? 0 <= 0xAB0)
    #expect(cells.reduce(0) { $0 + ($1.selection?.cells.count ?? 0) } == 12)
  }

  @Test func clickSelectsAByteAndItsMenuCopiesItAndItsOffset() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    let pane = try pane(.b, of: hex)
    window.makeFirstResponder(pane.focusView)

    let menu = try #require(
      hex.hexPane(pane, menuAt: HexHit(row: 0, cell: 1, column: .bytes)))

    #expect(menu.items.map(\.title) == ["Copy", "Copy Offset"])
    #expect(menu.items.allSatisfy { $0.isEnabled && $0.keyEquivalent.isEmpty })
    for (item, text) in zip(menu.items, ["53", "0x1"]) {
      #expect(NSApp.sendAction(try #require(item.action), to: item.target, from: item))
      #expect(controller.pasteboard.string(forType: .string) == text)
    }
    // Within the selection, the menu is about all of it.
    select(0..<8, on: .b, in: hex)
    _ = hex.hexPane(pane, menuAt: HexHit(row: 0, cell: 3, column: .bytes))
    #expect(hex.selection?.offsets == 0..<8)
    // Beside the bytes, there is nothing to copy.
    hex.selection = nil
    #expect(hex.hexPane(pane, menuAt: nil)?.items.allSatisfy { !$0.isEnabled } == true)
  }

  // MARK: Going to an offset

  @Test func goToLineIsCalledGoToOffsetBesideBytes() async throws {
    let (controller, _) = try await firmware()
    defer { controller.window?.close() }
    let item = NSMenuItem(title: "", action: SessionCommand.goToLine.action, keyEquivalent: "l")
    #expect(controller.validateUserInterfaceItem(item) && item.title == "Go to Offset…")
    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    #expect(text.validateUserInterfaceItem(item) && item.title == "Go to Line…")
  }

  @Test func offsetSheetSaysWhatItTakesAndWhereTheFileEnds() {
    let sheet = OffsetSheet(fileName: "main", byteCount: 0x1200)
    func type(_ text: String) {
      sheet.field.stringValue = text
      sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }
    let hint =
      "Hexadecimal, as beside the bytes, such as 0A84 or 0xA84. A range has a dash: 0xA84-0xA8F."
    #expect(sheet.alert.informativeText == hint && !sheet.alert.buttons[0].isEnabled)
    type("A8G")
    #expect(sheet.alert.informativeText == hint && !sheet.alert.buttons[0].isEnabled)
    type("0xFFFFFFFFFFFFFFFFF")
    #expect(sheet.alert.informativeText == "The last byte is at 0x11FF.")
    type("0x1200")
    #expect(
      sheet.alert.informativeText == "The last byte is at 0x11FF."
        && !sheet.alert.buttons[0].isEnabled)
    type("0x11FF")
    #expect(sheet.alert.buttons[0].isEnabled && sheet.offsets == 0x11FF..<0x1200)
    #expect(sheet.alert.informativeText == hint)
  }

  /// The side that a new file lacks has no bytes to select or to go to, whichever has the focus.
  @Test func newFileHasOnlyOneSideToSelectAndGoTo() async throws {
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: nil, new: BinaryFiles.stations().new))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    let all = NSMenuItem(title: "", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    window.makeFirstResponder(try pane(.b, of: hex).focusView)
    #expect(controller.validateUserInterfaceItem(all))
    window.makeFirstResponder(try pane(.a, of: hex).focusView)
    #expect(!controller.validateUserInterfaceItem(all))

    #expect(controller.canPerform(.goToLine))
    controller.goToLine(nil)
    let sheet = try #require(window.attachedSheet)
    let field = try #require(sheet.initialFirstResponder as? NSTextField)
    field.stringValue = "16"
    field.delegate?.controlTextDidChange?(
      Notification(name: NSControl.textDidChangeNotification, object: field))
    try #require(buttons(of: sheet).first { $0.title == "Go" }).performClick(nil)
    try await Polling.until({ hex.selection != nil }, remaining: "the selection")
    #expect(hex.selection?.side == .b && hex.selection?.offsets == 0x16..<0x17)
    #expect(window.firstResponder === hex.panes[.b]?.focusView)

    let empty = try await BinaryFiles.window(of: try BinaryFiles.comparison(old: nil, new: Data()))
    defer { empty.window?.close() }
    #expect(empty.phase.hex != nil && !empty.canPerform(.goToLine))
  }

  /// Bytes behind a bar come out from behind it.
  @Test func offsetInCollapsedBytesShows() async throws {
    let (controller, hex) = try await firmware()
    defer { controller.window?.close() }
    let hidden = hex.hiddenByteCount
    hex.select(0x700..<0x701, on: .a, motion: .cut)
    #expect(hex.hiddenByteCount < hidden)
    let pane = try pane(.a, of: hex)
    let row = hex.layout.cell(ofByteAt: 0x700, isLeading: true).row
    let visible = pane.scrollView.contentView.bounds
    let distance = pane.verticalSpan(ofRows: row..<row + 1).lowerBound - visible.minY
    #expect(abs(distance - Theme.readingLine * visible.height) <= 1)
  }

  private func buttons(of window: NSWindow) -> [NSButton] {
    func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
    return window.contentView.map(views)?.compactMap { $0 as? NSButton } ?? []
  }
}
