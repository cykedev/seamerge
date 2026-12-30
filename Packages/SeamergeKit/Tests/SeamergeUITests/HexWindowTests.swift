import AppKit
import ByteCompare
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import SwiftUI
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Windows that show the bytes of files that are neither text nor images: going through them, in
/// a window of several files too, which commands act, and that the comparison ends in time.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexWindowTests {
  /// The window of the weather stations before and after an edit, which has three changes.
  private func stations(
    settings: UserSettings = .private()
  ) async throws -> (SessionWindowController, HexPanes) {
    let bytes = BinaryFiles.stations()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new), settings: settings)
    return (controller, try #require(controller.phase.hex))
  }

  /// The pane of `role` in `hex`.
  private func pane(_ role: Role, of hex: HexPanes) throws -> HexPaneView {
    try #require(hex.panes[role])
  }

  /// What the row at `index` of the pane of `role` shows as characters.
  private func characters(ofRow index: Int, on side: Side, of hex: HexPanes) throws -> String {
    try HexReading.row(at: index, on: side, of: hex).cells.map { cell in
      guard case .byte(let byte, _) = cell else { return " " }
      return (0x20...0x7E).contains(byte) ? String(UnicodeScalar(byte)) : "·"
    }.joined()
  }

  // MARK: Going through the changes

  /// The use case that the bytes are shown for: click the changed database in a directory diff,
  /// stand at its first change, go to the last with the keyboard, read the new name in plain text,
  /// go on to the next file and back to the same place.
  @Test func changedDatabaseOfADirectoryDiffIsReadFromChangeToChange() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let controller = try await Windows.controller(for: FileCollection(files: commit.files))
    let window = try #require(controller.window)
    defer { window.close() }
    await controller.fileLoad?.value
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value

    let hex = try #require(controller.phase.hex)
    #expect(window.title == "Data/catalog.sqlite")
    #expect(controller.summary.changes == "3 changes")
    #expect(controller.toolbarCount == .changes(current: 0, total: 3))
    #expect(controller.presentation.headers[.b]?.sizeSummary == "7 KB")
    // The separator within the number follows the region of the Mac.
    #expect(controller.presentation.headers[.b]?.exactSize?.filter(\.isNumber) == "6656")
    let place = try #require(hex.visibleRows.first { $0.isCurrent })
    #expect(try characters(ofRow: place.row, on: .a, of: hex).contains("r Asten"))
    #expect(try characters(ofRow: place.row, on: .b, of: hex).contains("r Berg."))

    // Down Arrow in the panes, and Option-Command-Down Arrow of the menu, go on.
    window.makeFirstResponder(try pane(.a, of: hex).focusView)
    try press(SessionCommand.downArrow, modifiers: [.function, .numericPad], in: controller)
    #expect(hex.current == 1)
    controller.selectNextChange(nil)
    #expect(hex.current == 2)
    #expect(!controller.canPerform(.nextChange) && controller.canPerform(.previousChange))
    #expect(
      announcements.suffix(2) == [
        "Change 2 of 3, offset C0C, 1 byte changed: 42 to 4B",
        "Change 3 of 3, offset 138A, 1 byte changed: 75 to 6F",
      ])
    #expect(hex.visibleRows.contains { $0.isCurrent })

    let left = hex.place
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    #expect(controller.phase.hex == nil)
    #expect(controller.layout.sourcePanes.allSatisfy { !$0.pane.isHidden })
    #expect(controller.canPerform(.find))
    // The focus was in the bytes and goes on to the lines.
    #expect(window.firstResponder === controller.presentation.leadingPane?.documentView)

    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    let again = try #require(controller.phase.hex)
    #expect(again !== hex && again.place == left)
    #expect(controller.toolbarCount == .changes(current: 2, total: 3))
    #expect(window.firstResponder === again.panes[.a]?.focusView)
  }

  /// After 12 inserted bytes, the same bytes face each other again.
  @Test func sameBytesFaceEachOtherAfterAnInsertion() async throws {
    let bytes = BinaryFiles.firmware()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    #expect(controller.summary.changes == "4 changes")

    controller.selectLastChange(nil)
    controller.selectPreviousChange(nil)

    let row = try #require(hex.visibleRows.first { $0.isCurrent }?.row)
    let (old, new) = (
      try HexReading.row(at: row, on: .a, of: hex), try HexReading.row(at: row, on: .b, of: hex)
    )
    #expect(old.cells.prefix(8) == ArraySlice(repeating: .missing, count: 8))
    #expect(old.change?.marker == nil && new.change?.marker == .added)
    #expect(new.offset == 0xAB0)
    for later in row + 2..<row + 6 {
      let sides = try [Side.a, .b].map { try HexReading.row(at: later, on: $0, of: hex) }
      #expect(sides[0].cells == sides[1].cells && !sides[0].cells.isEmpty)
      #expect(sides[1].offset == sides[0].offset.map { $0 + 12 })
    }
  }

  /// In a change as long on both sides, only the bytes that differ stand out; in any other, all of
  /// them.
  ///
  /// The mark stands at the first row of a change alone.
  @Test func bytesThatDifferStandOutAndTheFirstRowHasTheMark() async throws {
    let old = BinaryFiles.database(1_000)
    var new = old
    for offset in [100, 110, 125, 140] { new[offset] ^= 1 }
    new.replaceSubrange(600..<604, with: Data([1, 2, 3, 4, 5, 6]) + old[600..<601])
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: new))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    try #require(hex.changeCount == 2)

    for side in Side.allCases {
      let rows = try hex.visibleRows.filter { $0.change == 0 }.map {
        try HexReading.row(at: $0.row, on: side, of: hex)
      }
      let highlighted = rows.flatMap { row in
        row.cells.enumerated().compactMap { cell, content -> Int? in
          guard case .byte(_, isHighlighted: true) = content else { return nil }
          return (row.offset ?? 0) + cell
        }
      }
      #expect(highlighted == [100, 110, 125, 140])
      #expect(rows.map(\.change?.marker) == [.changed, nil, nil])
    }
    let last = hex.visibleRows.filter { $0.change == 1 }.map(\.row)
    let replaced = try last.flatMap { try HexReading.row(at: $0, on: .b, of: hex).cells }.count {
      if case .byte(_, isHighlighted: true) = $0 { true } else { false }
    }
    #expect(replaced == 7)
  }

  @Test func archiveSaysAboveThePanesWhyAlmostAllDiffers() async throws {
    let old = BinaryFiles.database(4_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: Data(old.reversed()), label: "report.zip"))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    window.setContentSize(window.contentMinSize)
    window.contentView?.layoutSubtreeIfNeeded()

    let note = try #require(
      Self.descendants(of: controller.layout.view).first { $0 is HexNoteView })
    let field = try #require(note.subviews.compactMap { $0 as? NSTextField }.first)
    #expect(field.stringValue.hasPrefix("The changes cover almost the whole file."))
    #expect(note.bounds.contains(field.frame))
    // The bytes begin below the line, on both sides at the same height.
    let noteBottom = note.convert(note.bounds, to: nil).minY
    for pane in hex.panes.values {
      #expect(pane.convert(pane.bounds, to: nil).maxY == noteBottom)
      // Eight bytes fit in the smallest window without scrolling sideways.
      #expect(!pane.scrollView.hasHorizontalScroller && pane.grid.bytesPerRow == 8)
    }
  }

  @Test func jumpBringsTheStartOfTheChangeToTheReadingLine() async throws {
    let old = BinaryFiles.database(200_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    controller.showAllLines(nil)

    controller.selectNextChange(nil)
    controller.selectNextChange(nil)

    let pane = try pane(.b, of: hex)
    let current = try #require(hex.visibleRows.first { $0.isCurrent }?.row)
    let visible = pane.scrollView.contentView.bounds
    let distance = pane.verticalSpan(ofRows: current..<current + 1).lowerBound - visible.minY
    #expect(abs(distance - Theme.readingLine * visible.height) <= 1)
  }

  // MARK: Panes

  @Test func panesScrollTogether() async throws {
    let old = BinaryFiles.database(200_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    let (a, b) = (try pane(.a, of: hex), try pane(.b, of: hex))
    controller.showAllLines(nil)

    for (moved, other) in [(a, b), (b, a)] {
      moved.scroll(to: CGPoint(x: 0, y: moved === a ? 4_321 : 1_234))
      #expect(
        other.scrollView.contentView.bounds.origin == moved.scrollView.contentView.bounds.origin)
    }
  }

  /// Sixteen bytes stand in a row where both panes have the room, else eight; the byte at the top
  /// stays there.
  @Test func rowsGetNarrowerWithTheWindowAndKeepTheTopByte() async throws {
    let old = BinaryFiles.database(200_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    let pane = try pane(.a, of: hex)
    controller.showAllLines(nil)
    pane.scroll(toTopRow: 1_000)
    #expect(pane.grid.bytesPerRow == 16)
    #expect(hex.place?.top.old == 16_000)

    window.setContentSize(CGSize(width: 800, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    #expect(hex.panes.values.map(\.grid.bytesPerRow) == [8, 8])
    #expect(pane.topRow == 2_000 && hex.place?.top.old == 16_000)

    window.setContentSize(CGSize(width: 1_400, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    #expect(pane.topRow == 1_000)
  }

  @Test func collapsedBytesExpandFromTheirBarTheFooterAndTheMenu() async throws {
    let (controller, hex) = try await stations()
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let footer = controller.content.footer
    let toggle = try #require(footer.button(of: .collapsedLines))
    let hidden = hex.hiddenByteCount
    #expect(hidden > 5_000 && controller.canPerform(.showAllLines))
    #expect(!controller.canPerform(.collapseUnchangedLines))
    #expect(toggle.state == .on && toggle.toolTip == "Show every byte")

    let bar = try #require(
      Self.descendants(of: try pane(.a, of: hex)).compactMap { $0 as? NSButton }.first)
    bar.performClick(nil)
    #expect(hex.hiddenByteCount < hidden && hex.hiddenByteCount > 0)
    #expect(toggle.state == .mixed)
    let grids = hex.panes.values.map(\.grid.collapsedRuns)
    #expect(grids[0] == grids[1])

    controller.showAllLines(nil)
    #expect(hex.hiddenByteCount == 0 && !controller.canPerform(.showAllLines))
    controller.collapseUnchangedLines(nil)
    #expect(hex.hiddenByteCount == hidden)
    #expect(announcements == ["All bytes shown", "Unchanged bytes collapsed"])
  }

  /// A pane too narrow for eight bytes scrolls sideways, and takes the other one along.
  @Test func narrowPanesScrollSidewaysTogether() async throws {
    let settings = UserSettings.private()
    settings.fontSize = 20
    let (controller, hex) = try await stations(settings: settings)
    let window = try #require(controller.window)
    defer { window.close() }
    window.setContentSize(window.contentMinSize)
    window.contentView?.layoutSubtreeIfNeeded()
    let (a, b) = (try pane(.a, of: hex), try pane(.b, of: hex))
    try #require(a.scrollView.hasHorizontalScroller && b.scrollView.hasHorizontalScroller)

    b.scroll(to: CGPoint(x: 30, y: 0))

    #expect(a.scrollView.contentView.bounds.minX == 30)
    // Both reach the end of their rows.
    b.scroll(to: CGPoint(x: 10_000, y: 0))
    #expect(a.scrollView.contentView.bounds.minX == b.scrollView.contentView.bounds.minX)
    #expect(a.scrollView.contentView.bounds.minX > 30)
  }

  /// The marks lie on the half of the bar and in the color of their side; pressing one, as a
  /// click does, makes its change current.
  @Test func overviewBarHasAMarkOfEachSideThatLeadsToItsChange() async throws {
    let (controller, hex) = try await stations()
    defer { controller.window?.close() }
    let bar = try #require(try pane(.b, of: hex).overviewBar)
    #expect(
      bar.marks.map(\.placement) == [.leading, .trailing, .leading, .trailing, .leading, .trailing])
    #expect(bar.marks.prefix(2).map(\.style) == [.tinted(.a), .tinted(.b)])
    #expect(bar.currentBlock == 0)
    let elements = try #require(bar.accessibilityChildren() as? [NSAccessibilityElement])

    #expect(elements[4].accessibilityPerformPress())
    #expect(hex.current == 2 && bar.currentBlock == 2)
    #expect(controller.toolbarCount == .changes(current: 2, total: 3))
    #expect(elements[3].accessibilityPerformPress())
    #expect(hex.current == 1)

    controller.swapSides(nil)
    let swapped = try #require(try pane(.a, of: hex).overviewBar)
    #expect(swapped.marks.prefix(2).map(\.style) == [.tinted(.b), .tinted(.a)])
  }

  @Test func clickOnAChangeMakesItCurrent() async throws {
    let (controller, hex) = try await stations()
    defer { controller.window?.close() }
    let pane = try pane(.b, of: hex)
    let row = try #require(hex.visibleRows.last { $0.change != nil }?.row)

    hex.hexPane(pane, didClickRow: row)

    #expect(hex.current == 2)
    #expect(controller.toolbarCount == .changes(current: 2, total: 3))
    hex.hexPane(pane, didClickRow: row + 1)
    #expect(hex.current == 2)
  }

  /// The file on the left is the ruler of the rows, and the marks read from left to right.
  @Test func swappedSidesStandTheOtherWayRound() async throws {
    let bytes = BinaryFiles.firmware()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    controller.window?.makeFirstResponder(try pane(.a, of: hex).focusView)
    controller.selectNextChange(nil)
    controller.selectNextChange(nil)

    controller.swapSides(nil)

    let panes = try [Role.b, .a].map { try pane($0, of: hex) }
    let edges = panes.map { $0.convert($0.bounds, to: nil).minX }
    #expect(edges[0] < edges[1])
    #expect(panes[0].overviewBar == nil && panes[1].overviewBar != nil)
    #expect(hex.current == 2)
    #expect(controller.window?.firstResponder === panes[1].focusView)
    let row = try #require(hex.visibleRows.first { $0.isCurrent }?.row)
    #expect(try HexReading.row(at: row, on: .b, of: hex).change?.marker == .removed)
    #expect(try HexReading.row(at: row + 2, on: .b, of: hex).offset?.isMultiple(of: 16) == true)
  }

  @Test func missingFileHasNoBytesAndTheOtherSideAllOfThem() async throws {
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: nil, new: BinaryFiles.stations().new))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)

    #expect(controller.summary.changes == "1 addition")
    #expect(controller.presentation.headers[.a]?.name == "Added File")
    #expect(controller.presentation.headers[.a]?.sizeSummary == nil)
    let (old, new) = (
      try HexReading.row(at: 0, on: .a, of: hex), try HexReading.row(at: 0, on: .b, of: hex)
    )
    #expect(old.cells.isEmpty && old.change?.isCurrent == true)
    // All of them differ, which the tint of the rows says; no byte stands out from the others.
    #expect(new.cells.first == .byte(0x53, isHighlighted: false))
    #expect(new.change?.marker == .added)
  }

  /// The byte at the top stays there to the fraction of its row as the text gets larger.
  @Test func zoomKeepsTheTopByteAndThePartOfItsRow() async throws {
    let old = BinaryFiles.database(200_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    let pane = try pane(.a, of: hex)
    controller.showAllLines(nil)
    pane.scroll(toTopRow: 1_000.5)
    let top = try #require(hex.place)
    #expect(top.top.old == 16_000 && top.fraction == 0.5)

    controller.zoomIn(nil)

    let zoomed = try #require(hex.place)
    let row = pane.grid.bytesPerRow
    #expect(zoomed.top.old == 16_000 / row * row)
    // The text moves by whole points.
    #expect(abs(zoomed.fraction - 0.5) <= 1 / pane.theme.rowHeight)
  }

  @Test func zoomSizesTheBytesAndSettingsReachThem() async throws {
    let settings = UserSettings.private()
    let (controller, hex) = try await stations(settings: settings)
    defer { controller.window?.close() }
    let pane = try pane(.a, of: hex)
    let size = pane.theme.font.pointSize

    controller.zoomIn(nil)
    #expect(pane.theme.font.pointSize > size)
    controller.actualSize(nil)
    #expect(pane.theme.font.pointSize == size)
    settings.fontSize = 18
    #expect(hex.panes.values.allSatisfy { $0.theme.font.pointSize == 18 })
  }

  /// The files changed while the window showed another one, and have fewer changes and bytes.
  @Test func placeInAFileThatShrankSinceIsOneThatItHas() async throws {
    let old = BinaryFiles.database(200_000)
    let long = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    defer { long.window?.close() }
    long.selectLastChange(nil)
    let place = try #require(long.phase.hex?.place)
    #expect(place.current == BytePlace(old: 200_000, new: 200_000))
    let (controller, hex) = try await stations()
    defer { controller.window?.close() }

    hex.show(place)

    #expect(hex.current == 2)
    #expect(hex.place.map { $0.top.old <= 0x1A00 } == true)
  }

  // MARK: Commands

  /// Every command of the menus: those that act on bytes, at a change between two others and with
  /// one run expanded, and no other, so that none is offered without an effect.
  @Test func onlyCommandsThatActOnBytesAreValid() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let controller = try await Windows.controller(for: FileCollection(files: commit.files))
    let window = try #require(controller.window)
    defer { window.close() }
    await controller.fileLoad?.value
    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    let hex = try #require(controller.phase.hex)
    window.makeFirstResponder(try pane(.a, of: hex).focusView)
    controller.selectNextChange(nil)
    hex.hexPane(try pane(.a, of: hex), didAskToExpandRun: 0)

    let valid = Set(SessionCommand.allCases.filter(controller.canPerform))
    let expected: Set<SessionCommand> = [
      .nextChange, .previousChange, .firstChange, .lastChange, .nextPane, .previousPane, .zoomIn,
      .zoomOut, .showAllLines, .collapseUnchangedLines, .swapSides, .openInEditor, .showDetails,
      .alignInsertedBytes, .compareByOffset,
      // Those of a window of several files, whatever the file in view.
      .nextFile, .previousFile, .filterFiles, .toggleFooter, .copyPatch, .exportPatch,
    ]
    #expect(valid == expected, "\(valid.symmetricDifference(expected))")
    #expect(!controller.canChooseSyntax)
  }

  /// What has no effect on bytes does not show beside them either.
  @Test func toolbarAndFooterShowOnlyWhatActsOnBytes() async throws {
    let (controller, _) = try await stations()
    defer { controller.window?.close() }
    let footer = controller.content.footer

    let choices = controller.toolbar.toolbar.items.filter {
      [.lineArrangement, .imageView].contains($0.itemIdentifier)
    }
    #expect(choices.count == 2 && choices.allSatisfy(\.isHidden))
    #expect(!footer.comparisonModeButton.isHidden && footer.syntaxChoiceButton.isHidden)
    #expect(
      footer.comparisonModeButton.itemTitles == ["Align Inserted Bytes", "Compare by Offset"])
    for toggle in footer.toggles {
      #expect(footer.button(of: toggle)?.isHidden == (toggle != .collapsedLines), "\(toggle)")
    }
    footer.layoutSubtreeIfNeeded()
    #expect(!footer.hiddenLinesField.isHidden)
    #expect(footer.hiddenLinesField.stringValue.hasSuffix("Bytes Hidden"))
  }

  /// Files that are not text have no lines for a patch of their own, a new file neither.
  @Test func singleComparisonHasNoPatch() async throws {
    let bytes = BinaryFiles.stations()
    for (old, new) in [(bytes.old, bytes.new), (nil, bytes.new), (bytes.old, nil)] {
      let controller = try await BinaryFiles.window(
        of: try BinaryFiles.comparison(old: old, new: new),
        context: SessionContext(difftool: DifftoolContext(path: "Data/catalog.sqlite")))
      defer { controller.window?.close() }
      #expect(!controller.hasPatch)
      #expect(!controller.canPerform(.copyPatch) && !controller.canPerform(.exportPatch))
    }
  }

  @Test func arrowsAndTabGoThroughTheBytes() async throws {
    let (controller, hex) = try await stations()
    let window = try #require(controller.window)
    defer { window.close() }
    let (a, b) = (try pane(.a, of: hex), try pane(.b, of: hex))
    #expect(window.firstResponder === a.focusView)

    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder === b.focusView)
    try press(SessionCommand.end, modifiers: .function, in: controller)
    #expect(hex.current == 2)
    try press(SessionCommand.home, modifiers: .function, in: controller)
    #expect(hex.current == 0)
    // A key of a command without an effect on bytes does nothing.
    try press("2", in: controller)
    #expect(hex.current == 0 && window.firstResponder === b.focusView)
  }

  /// A window whose lines show in a single column shows bytes side by side, and lines in the
  /// column again.
  @Test func singleColumnGivesWayToTheBytes() async throws {
    let settings = UserSettings.private()
    settings.showsSingleColumn = true
    let commit = try BinaryFiles.commitWithDatabase()
    let controller = try await Windows.controller(
      for: FileCollection(files: commit.files), settings: settings)
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    try #require(controller.layout.showsSingleColumn)

    controller.showFile(at: commit.database)
    await controller.fileLoad?.value
    #expect(!controller.layout.showsSingleColumn)
    #expect(controller.phase.hex?.panes.values.allSatisfy { $0.window != nil } == true)
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    #expect(controller.layout.showsSingleColumn)
  }

  @Test func headerShowsWhichPaneHasTheFocus() async throws {
    let bytes = BinaryFiles.stations()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new), window: KeySessionWindow())
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)

    for role in [Role.b, .a] {
      window.makeFirstResponder(try pane(role, of: hex).focusView)
      controller.windowDidChangeFirstResponder(window)
      #expect(controller.layout.paneWithFocus === controller.layout.sourcePane(role))
      #expect(controller.sideWithFocus?.role == role)
    }
  }

  /// The search does not reach bytes, so its bar goes as they show, as it does for images.
  @Test func findBarHidesBesideBytesAndImages() async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let image = CollectedFile(
      old: SessionFile(url: old, label: "logo.png"), new: SessionFile(url: new, label: "logo.png"),
      difftool: DifftoolContext(path: "logo.png"))
    let controller = try await Windows.controller(
      for: FileCollection(files: commit.files + [image]))
    defer { controller.window?.close() }
    await controller.fileLoad?.value

    for path in ["logo.png", "Data/catalog.sqlite", "logo.png"] {
      // The collection sorts its files.
      let files = try #require(controller.collection?.files)
      let index = try #require(files.firstIndex { $0.path == path })
      controller.showFile(at: try #require(files.firstIndex { $0.path == "README.md" }))
      await controller.fileLoad?.value
      controller.presentation.search.perform(.showFindInterface)
      try #require(controller.content.findBar.isFindBarVisible)
      controller.showFile(at: index)
      await controller.fileLoad?.value
      #expect(!controller.content.findBar.isFindBarVisible, "\(path)")
      #expect(path == "logo.png" ? controller.phase.images != nil : controller.phase.hex != nil)
    }
  }

  @Test func detailsOfAMissingFileNameNoEncoding() async throws {
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: nil, new: BinaryFiles.stations().new))
    defer { controller.window?.close() }

    let headers = controller.presentation.headers
    #expect(headers[.a]?.details.encoding == nil && headers[.a]?.exactSize == nil)
    #expect(headers[.b]?.exactSize != nil)
    // The popover of the file has a row more, that of its size.
    let heights = try [Role.a, .b].map { role in
      NSHostingView(
        rootView: SideDetailsView(header: try #require(headers[role]), theme: Theme())
      ).fittingSize.height
    }
    #expect(heights[1] > heights[0])
  }

  @Test func panesAndMarksHaveNamesForVoiceOver() async throws {
    let (controller, hex) = try await stations()
    defer { controller.window?.close() }
    let pane = try pane(.b, of: hex)

    #expect(
      hex.panes[.a]?.focusView.accessibilityLabel()
        == "A, Earlier Version, Data/catalog.sqlite, read-only")
    let marks = try #require(pane.overviewBar?.accessibilityChildren() as? [NSAccessibilityElement])
    #expect(marks.first?.accessibilityLabel() == "Change 1 of 3, offset 74A, 5 bytes changed")
    let changes = pane.focusView.accessibilityChildren() ?? []
    #expect(
      (changes.first as? NSAccessibilityElement)?.accessibilityLabel()
        == "Change 1 of 3, offset 74A, 5 bytes changed: 41 73 74 65, and 1 more to 42 65 72 67, and 1 more"
    )
  }

  // MARK: Waiting and ending

  /// A comparison that takes a moment shows the headers of its files; closing the window ends it.
  @Test func closingTheWindowEndsTheComparison() async throws {
    let bytes = BinaryFiles.database(400_000)
    let files = try BinaryFiles.comparison(old: bytes, new: Data(bytes.reversed()))
    let (goesOn, _) = AsyncStream.makeStream(of: Never.self)
    let pending = PendingHex { _ in
      for await _ in goesOn {}
      return .failure(.comparisonFailed)
    }
    let controller = try Windows.controller(
      for: try await files.emptySession(keepingLocations: true),
      content: .hex(pending, of: files))
    #expect(controller.waitsForComparison && controller.toolbarCount == .waiting)
    #expect(controller.presentation.headers[.b]?.name == "Data/catalog.sqlite")
    #expect(!controller.canPerform(.nextChange))

    controller.window?.close()

    try await Polling.until({ pending.isCancelled }, remaining: "the end of the comparison")
    #expect(controller.phase.hex == nil)
  }

  /// A window that showed before the bytes were compared says that they are, or why they cannot be.
  @Test func windowThatWaitedTellsTheOutcome() async throws {
    let bytes = BinaryFiles.stations()
    let files = try BinaryFiles.comparison(old: bytes.old, new: bytes.new)
    let sides = try await HexSides.read(old: files.old, new: files.new)
    for (outcome, announcement) in [
      (Result<HexSides, SessionLoadingError>.success(sides), "Files compared. 3 Changes"),
      (
        .failure(.filesKeepChanging),
        "Seamerge can’t show the differences of “catalog.sqlite”"
      ),
    ] {
      let (goesOn, end) = AsyncStream.makeStream(of: Never.self)
      let controller = try Windows.controller(
        for: try await files.emptySession(keepingLocations: true),
        content: .hex(
          PendingHex { _ in
            for await _ in goesOn {}
            return outcome
          }, of: files))
      defer { controller.window?.close() }
      var announcements: [String] = []
      controller.presentation.announce = { announcements.append($0) }
      controller.window?.orderFront(nil)

      end.finish()
      await controller.phase.filling?.value

      #expect(announcements == [announcement])
      #expect(!controller.waitsForComparison)
      let isShown = controller.phase.hex != nil
      #expect(isShown == (announcement.hasPrefix("Files")))
      #expect(isShown || controller.phase.unavailable?.reason == .filesKeepChanging)
      let texts = Self.descendants(of: controller.layout.view).compactMap {
        ($0 as? NSTextField)?.stringValue
      }
      #expect(isShown || texts.contains(announcement))
    }
  }

  /// Going on to another file ends the comparison of the first one, which began as the window
  /// opened.
  @Test func anotherFileOfTheWindowEndsTheComparisonItOpenedWith() async throws {
    let bytes = BinaryFiles.database(3_000_000)
    let large = try BinaryFiles.comparison(old: bytes, new: Data(bytes.reversed()))
    let small = try BinaryFiles.comparison(old: Data([0, 1]), new: Data([0, 2, 3]))
    let opening = try await SessionWindowController.opening(
      FileCollection(files: [
        BinaryFiles.collected(large, path: "a.bin", number: 1, of: 2),
        BinaryFiles.collected(small, path: "b.bin", number: 2, of: 2),
      ]), settings: .private())
    let controller = SessionWindowController(
      session: opening.session,
      content: .collection(opening.navigator, firstFile: opening.comparison),
      context: opening.context, undoManager: UndoManager(), settings: .private(),
      environment: .recording())
    defer { controller.window?.close() }
    let firstLoad = try #require(controller.fileLoad)

    controller.showFile(at: 1)
    await firstLoad.value
    await controller.fileLoad?.value

    #expect(opening.comparison?.isCancelled == true)
    #expect(controller.phase.hex?.sides.byteCount(of: .b) == 3)
  }

  /// A comparison that is cancelled ends without a file to show or to keep.
  @Test func cancelledComparisonLeavesNothingBehind() async throws {
    let bytes = BinaryFiles.database(3_000_000)
    let file = BinaryFiles.collected(
      try BinaryFiles.comparison(old: bytes, new: Data(bytes.reversed())), path: "a.bin",
      number: 1, of: 1)
    let navigator = CollectionNavigator(
      collection: FileCollection(files: [file]), showsIdenticalFiles: false)

    let reading = Task {
      await navigator.comparison(of: file, options: ReadingOptions(mode: .exact, ignoreRules: []))
    }
    reading.cancel()

    #expect(await reading.value == nil)
    #expect(navigator.readFiles.isEmpty)
  }

  @Test func filesThatAreNotTextOpenWithTheirBytes() async throws {
    let bytes = BinaryFiles.stations()
    let files = try BinaryFiles.comparison(old: bytes.old, new: bytes.new)
    let controller = try await SessionWindowController.openDiff(
      old: files.old, new: files.new, mode: .exact, context: SessionContext(),
      undoManager: UndoManager(), settings: .private())
    defer { controller.window?.close() }
    #expect(controller.phase.hex?.changeCount == 3)

    try FileManager.default.removeItem(at: files.new.url)
    await #expect(throws: SessionLoadingError.unreadableFile(files.new.url)) {
      _ = try await SessionWindowController.openDiff(
        old: files.old, new: files.new, mode: .exact, context: SessionContext(),
        undoManager: UndoManager(), settings: .private())
    }
  }

  private static func descendants(of view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(descendants(of:))
  }
}
