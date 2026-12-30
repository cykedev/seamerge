import AppKit
import Testing

@testable import PaneKit

/// Checks how a pane shows bytes: that it asks only for the rows in view, where they stand, and
/// what it draws and tells of them.
@MainActor
@Suite struct HexPaneTests {
  /// Rows made up as they are asked for: a change of two rows, 100 and 101, in rows that hold
  /// their own number.
  private final class CountingRows: HexRowSource {
    let bytesPerRow: Int
    private(set) var askedRows: [Int] = []

    /// What VoiceOver says before the number of a row.
    private let prefix: String

    init(bytesPerRow: Int = 16, prefix: String = "Row") {
      self.bytesPerRow = bytesPerRow
      self.prefix = prefix
    }

    func forgetAskedRows() {
      askedRows = []
    }

    func row(at index: Int) -> HexRow {
      askedRows.append(index)
      let change =
        [100, 101].contains(index)
        ? HexRow.Change(
          marker: index == 100 ? .changed : nil, style: .tinted(.a), isCurrent: false) : nil
      let cells = (0..<bytesPerRow).map { cell -> HexRow.Cell in
        if index == 101 { return .missing }
        return .byte(UInt8(truncatingIfNeeded: index), isHighlighted: index == 100 && cell < 4)
      }
      return HexRow(
        offset: index == 101 ? nil : index * bytesPerRow, cells: cells, change: change)
    }

    func byteCount(inRows rows: Range<Int>) -> Int {
      rows.count * bytesPerRow
    }

    func spokenText(ofRow index: Int) -> String? {
      index == 200 ? nil : "\(prefix) \(index)"
    }
  }

  /// Records what the pane tells.
  private final class Recorder: HexPaneViewDelegate {
    var clickedRows: [Int] = []
    var expandedRuns: [Int] = []
    var scrolls = 0

    func hexPaneDidScroll(_ pane: HexPaneView) { scrolls += 1 }
    func hexPaneDidResize(_ pane: HexPaneView) {}
    func hexPane(_ pane: HexPaneView, didClickRow row: Int) { clickedRows.append(row) }
    func hexPane(_ pane: HexPaneView, didAskToExpandRun index: Int) { expandedRuns.append(index) }

    /// Where the user selected, `nil` for a click beside the bytes, and where a drag or a click with
    /// Shift led.
    var selected: [HexHit?] = []
    var extended: [HexHit] = []
    var steps: [HexSelectionStep] = []
    var columns: [HexColumn] = []
    var hasSelection = false

    func hexPane(_ pane: HexPaneView, didSelectAt hit: HexHit?) { selected.append(hit) }
    func hexPane(_ pane: HexPaneView, didExtendSelectionTo hit: HexHit) { extended.append(hit) }
    func hexPane(_ pane: HexPaneView, didExtendSelectionBy step: HexSelectionStep) {
      steps.append(step)
    }
    func hexPane(_ pane: HexPaneView, didMoveSelectionTo column: HexColumn) -> Bool {
      columns.append(column)
      return hasSelection
    }
    func hexPane(_ pane: HexPaneView, menuAt hit: HexHit?) -> NSMenu? {
      selected.append(hit)
      return NSMenu(title: "Bytes")
    }
  }

  private static let size = CGSize(width: 700, height: 400)

  /// A pane of `rowCount` rows in a window that never shows.
  private func pane(
    of source: CountingRows, rowCount: Int, collapsedRuns: [CollapsedRun] = [],
    theme: Theme = Theme(), size: CGSize = size
  ) -> (pane: HexPaneView, window: NSWindow) {
    let pane = HexPaneView(theme: theme)
    pane.overviewBar = OverviewBar()
    let window = Rendering.host(pane, size: size)
    pane.show(
      source,
      on: HexRowGrid(
        rowCount: rowCount, bytesPerRow: source.bytesPerRow,
        largestOffset: rowCount * source.bytesPerRow - 1, collapsedRuns: collapsedRuns))
    pane.layoutSubtreeIfNeeded()
    return (pane, window)
  }

  /// A file of more than a billion rows, some 20 GB, costs as many rows as one of a thousand,
  /// wherever the pane stands in it.
  @Test(arguments: [1_000, 1_250_000_000])
  func paneAsksOnlyForTheRowsInView(rowCount: Int) throws {
    let source = CountingRows()
    let (pane, _) = pane(of: source, rowCount: rowCount)
    let visibleCount = Int(Self.size.height / pane.theme.rowHeight)

    for top in [0, rowCount / 2, rowCount - visibleCount] {
      pane.scroll(toTopRow: Double(top))
      source.forgetAskedRows()
      _ = try Rendering.bitmap(of: pane)
      #expect(Set(source.askedRows) == Set(top..<top + visibleCount), "at row \(top)")
      // AppKit may draw the view for its layer and for the picture.
      #expect(source.askedRows.count <= 2 * visibleCount, "at row \(top)")
    }
  }

  /// AppKit may ask for a strip beyond the rows, such as above the first one; it shows none.
  @Test func stripBeyondTheRowsDrawsNoRow() throws {
    let source = CountingRows()
    let (pane, _) = pane(of: source, rowCount: 1_000)
    let rows = pane.focusView
    let width = rows.bounds.width
    source.forgetAskedRows()
    for y in [-6, rows.bounds.maxY + 2] {
      try Rendering.draw(CGRect(x: 0, y: y, width: width, height: 4), of: rows)
    }
    #expect(source.askedRows.isEmpty)

    try Rendering.draw(CGRect(x: 0, y: -2, width: width, height: 4), of: rows)
    #expect(source.askedRows == [0])
  }

  /// The last rows of a huge file stand on whole points like the first, and look the same.
  @Test func rowsFarDownLookAsTheyDoAtTheTop() throws {
    let rowCount = 1_250_000_000
    // Rows whose number ends in the same byte hold the same bytes.
    let source = CountingRows()
    let (pane, _) = pane(of: source, rowCount: rowCount)
    let metrics = HexMetrics(
      theme: pane.theme, bytesPerRow: 16, offsetDigitCount: pane.grid.offsetDigitCount)
    let bytes = CGRect(
      x: metrics.gutterWidth, y: 0, width: metrics.rowWidth - metrics.gutterWidth,
      height: Self.size.height)
    func picture(at row: Int) throws -> Data {
      pane.scroll(toTopRow: Double(row))
      let bitmap = try #require(pane.bitmapImageRepForCachingDisplay(in: bytes))
      pane.cacheDisplay(in: bytes, to: bitmap)
      return try #require(bitmap.tiffRepresentation)
    }

    #expect(try picture(at: 512) == picture(at: 1_249_999_872))
  }

  @Test func collapsedRunHidesItsRowsBehindABarThatNamesItsBytes() throws {
    let source = CountingRows()
    let recorder = Recorder()
    let (pane, _) = pane(
      of: source, rowCount: 1_000, collapsedRuns: [CollapsedRun(rows: 3..<60)])
    pane.delegate = recorder
    pane.setAccessibilityLabel("A, sensor.bin")
    let bar = try #require(CollapsingTests.bars(of: pane).first)

    _ = try Rendering.bitmap(of: pane)
    #expect(source.askedRows.prefix(5) == [0, 1, 2, 60, 61])
    #expect(bar.frame.minY == 3 * pane.theme.rowHeight)
    #expect(bar.accessibilityLabel() == "912 unchanged bytes in A, sensor.bin, collapsed")
    #expect(bar.accessibilityHelp() == "Shows the hidden bytes.")
    bar.performClick(nil)
    #expect(recorder.expandedRuns == [0])
  }

  @Test func clickTellsTheRowAndGivesThePaneTheFocus() throws {
    let recorder = Recorder()
    let (pane, window) = pane(
      of: CountingRows(), rowCount: 1_000, collapsedRuns: [CollapsedRun(rows: 3..<60)])
    pane.delegate = recorder

    try Clicking.click(pane.focusView, at: CGPoint(x: 100, y: 5.5 * pane.theme.rowHeight))

    #expect(recorder.clickedRows == [61])
    #expect(window.firstResponder === pane.focusView)
  }

  /// A byte that differs has the fill of a changed run in both columns, a missing one half the
  /// tint of the row.
  @Test func changedBytesStandOutAndMissingOnesAreHalfAsStrong() throws {
    let theme = Theme()
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000, theme: theme)
    pane.scroll(toTopRow: 100)
    let bitmap = try Rendering.bitmap(of: pane)
    let metrics = HexMetrics(
      theme: theme, bytesPerRow: 16, offsetDigitCount: pane.grid.offsetDigitCount)
    let appearance = try #require(NSAppearance(named: .aqua))
    func resolve(_ color: NSColor?) -> NSColor? { Contrast.resolve(color, in: appearance) }
    let row = Contrast.over(
      resolve(theme.rowFill(for: .tinted(.a), isFiller: false, isCurrent: false)), .white)
    let changed = Contrast.over(
      resolve(theme.runFill(for: .tinted(.a), isCurrent: false)), row)

    /// How far the color at `point` lies from `color`, as the largest difference of a component.
    func distance(at point: CGPoint, from color: NSColor) throws -> CGFloat {
      let drawn = try Rendering.color(in: bitmap, at: point)
      return max(
        abs(drawn.redComponent - color.redComponent),
        abs(drawn.greenComponent - color.greenComponent),
        abs(drawn.blueComponent - color.blueComponent))
    }
    #expect(try distance(at: CGPoint(x: metrics.byteX(0) + 1, y: 1), from: changed) < 0.02)
    #expect(try distance(at: CGPoint(x: metrics.characterX(1), y: 1), from: changed) < 0.02)
    #expect(try distance(at: CGPoint(x: metrics.byteX(5) + 1, y: 1), from: row) < 0.02)
    // The row of missing bytes, beside the hatching.
    let filler = Contrast.over(
      resolve(theme.rowFill(for: .tinted(.a), isFiller: true, isCurrent: false)), .white)
    #expect(
      try distance(
        at: CGPoint(x: metrics.rowWidth + 20, y: theme.rowHeight + 1), from: filler) < 0.02)
  }

  /// With a larger text, or in a narrow pane, sixteen bytes no longer fit.
  @Test func overhangTellsWhetherRowsFit() {
    let (pane, _) = pane(of: CountingRows(), rowCount: 4_096)

    #expect(pane.overhang(ofRowsWith: 16) == 0)
    pane.theme = Theme(font: .monospacedSystemFont(ofSize: 20, weight: .regular))
    #expect(pane.overhang(ofRowsWith: 16) > 0)
    #expect(pane.overhang(ofRowsWith: 8) == 0)
  }

  @Test func overviewBarScrollsThePaneAndFollowsIt() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_250_000_000)
    let bar = try #require(pane.overviewBar)
    #expect(bar.doubleValue == 0 && bar.isEnabled)

    bar.doubleValue = 1
    bar.sendAction(bar.action, to: bar.target)
    #expect(pane.topRow == 1_250_000_000 - 20)
    pane.scroll(toTopRow: 0)
    #expect(bar.doubleValue == 0)
  }

  /// Command-Down Arrow and Command-Up Arrow go to the ends, as in text.
  @Test func commandArrowsGoToTheEnds() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)

    pane.focusView.keyDown(with: try commandArrow(NSDownArrowFunctionKey))
    #expect(pane.topRow == 980)
    pane.focusView.keyDown(with: try commandArrow(NSUpArrowFunctionKey))
    #expect(pane.topRow == 0)
  }

  /// The press of an arrow key with Command.
  private func commandArrow(_ key: Int) throws -> NSEvent {
    let characters = String(UnicodeScalar(UInt32(key)).map(Character.init) ?? " ")
    return try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.command, .function, .numericPad],
        timestamp: 0, windowNumber: 0, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false,
        keyCode: key == NSDownArrowFunctionKey ? 125 : 126))
  }

  // MARK: VoiceOver

  /// The elements that VoiceOver finds in the rows of `pane`: what it says for each, and where each
  /// stands on the screen.
  private func elements(of pane: HexPaneView) -> [(label: String?, frame: CGRect)] {
    (pane.focusView.accessibilityChildren() ?? []).map { child in
      let element = child as? any NSAccessibilityProtocol
      return (element?.accessibilityLabel(), element?.accessibilityFrame() ?? .zero)
    }
  }

  /// The rows in view and the bar between them, from the top down and none beside the others.
  @Test func rowsAndBarsInViewAreElementsInTheirOrder() throws {
    let (pane, _) = pane(
      of: CountingRows(), rowCount: 1_000, collapsedRuns: [CollapsedRun(rows: 3..<60)])

    let elements = elements(of: pane)

    #expect(elements.count == Int(Self.size.height / pane.theme.rowHeight))
    #expect(
      elements.prefix(5).map(\.label) == [
        "Row 0", "Row 1", "Row 2", "912 unchanged bytes, collapsed", "Row 60",
      ])
    // Each stands a row below the one before; the coordinates of the screen go up.
    let steps = zip(elements, elements.dropFirst()).map { $0.frame.midY - $1.frame.midY }
    #expect(Set(steps) == [pane.theme.rowHeight])
    let children = try #require(
      pane.focusView.accessibilityChildren() as? [any NSAccessibilityProtocol])
    #expect(pane.focusView.isAccessibilityEnabled())
    #expect(children.allSatisfy { $0.isAccessibilityEnabled() }, "the rows and the bar")
    let bar = try #require(children[3] as? NSButton)
    #expect(bar.accessibilityRole() == .button)
    #expect(bar.accessibilityParent() as? NSView === pane.focusView)
  }

  /// VoiceOver, in a process of its own, cannot hold the elements that it was told of: the pane
  /// does, and gives the same ones again.
  @Test func elementsLiveWithoutAnyoneElseHoldingThem() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    func identities() throws -> [ObjectIdentifier] {
      try #require(pane.focusView.accessibilityChildren() as? [HexRowElement]).map(
        ObjectIdentifier.init)
    }
    weak var element: HexRowElement?
    let first = try autoreleasepool {
      element = pane.focusView.accessibilityChildren()?.first as? HexRowElement
      return try identities()
    }

    #expect(element != nil && element?.accessibilityLabel() == "Row 0")
    #expect(try identities() == first)
    pane.redrawRows()
    #expect(try identities() == first)
  }

  /// The element of a row stays the same while the row is in view, and moves with it.
  @Test func elementOfARowStaysTheSameWhileThePaneScrolls() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    let element = try #require(pane.accessibilityElement(ofRow: 10))
    let frame = element.accessibilityFrame()

    pane.scroll(toTopRow: 5)

    let children = try #require(pane.focusView.accessibilityChildren() as? [HexRowElement])
    #expect(children.map(\.row) == Array(5..<25))
    #expect(children[5] === element)
    #expect(element.accessibilityFrame().minY == frame.minY + 5 * pane.theme.rowHeight)
    pane.scroll(toTopRow: 500)
    #expect(element.accessibilityFrame() == .zero)
  }

  /// Other rows, as after a swap of the sides or in another width, have other elements, and those of
  /// rows that left the view go.
  @Test func elementsGoWithTheirRows() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    let text = try #require(pane.accessibilityElement(ofRow: 0)).accessibilityLabel()
    weak var element: HexRowElement?
    autoreleasepool {
      element = pane.focusView.accessibilityChildren()?.first as? HexRowElement
      pane.scroll(toTopRow: 500)
      _ = pane.focusView.accessibilityChildren()
    }
    #expect(element == nil)

    pane.scroll(toTopRow: 0)
    _ = pane.focusView.accessibilityChildren()
    pane.show(
      CountingRows(prefix: "Other row"),
      on: HexRowGrid(rowCount: 1_000, bytesPerRow: 16, largestOffset: 15_999))

    let later = try #require(pane.accessibilityElement(ofRow: 0)).accessibilityLabel()
    #expect(text == "Row 0" && later == "Other row 0")
    #expect(elements(of: pane).first?.label == "Other row 0")
  }

  /// The bars stand among the rows and nowhere else.
  @Test func barsAreElementsOnlyOnce() throws {
    let (pane, _) = pane(
      of: CountingRows(), rowCount: 1_000, collapsedRuns: [CollapsedRun(rows: 3..<60)])
    let layer = try #require(pane.subviews.compactMap { $0 as? CollapsedRunBarLayer }.first)

    #expect(layer.bars.count == 1 && layer.accessibilityChildren()?.isEmpty == true)
  }

  /// A row whose bytes cannot be read says nothing wrong, but nothing at all.
  @Test func rowThatCannotBeReadIsNoElement() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    pane.scroll(toTopRow: 199)

    #expect(elements(of: pane).prefix(2).map(\.label) == ["Row 199", "Row 201"])
  }

  // MARK: Selecting

  /// A mouse event of `type` at the middle of `cell` of `column` in the display row `row`.
  private func mouse(
    _ type: NSEvent.EventType, row: Int, x: CGFloat, modifiers: NSEvent.ModifierFlags = [],
    in pane: HexPaneView
  ) throws -> NSEvent {
    let point = CGPoint(x: x, y: (CGFloat(row) + 0.5) * pane.theme.rowHeight)
    return try #require(
      NSEvent.mouseEvent(
        with: type, location: pane.focusView.convert(point, to: nil), modifierFlags: modifiers,
        timestamp: 0, windowNumber: pane.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1))
  }

  /// Bytes and characters are told apart by where the pointer is; a drag stays in the column where
  /// it began, however far it leads.
  @Test func mouseSelectsInTheColumnWhereItWasPressed() throws {
    let recorder = Recorder()
    let (pane, window) = pane(
      of: CountingRows(), rowCount: 1_000, collapsedRuns: [CollapsedRun(rows: 3..<60)])
    pane.delegate = recorder
    let metrics = HexMetrics(theme: pane.theme, bytesPerRow: 16, offsetDigitCount: 4)
    let bytes = { (cell: Int) in metrics.byteX(cell) + metrics.byteCellWidth / 2 }
    let characters = { (cell: Int) in metrics.characterX(cell) + metrics.characterCellWidth / 2 }
    let view = pane.focusView

    view.mouseDown(with: try mouse(.leftMouseDown, row: 1, x: bytes(9), in: pane))
    #expect(recorder.selected == [HexHit(row: 1, cell: 9, column: .bytes)])
    #expect(window.firstResponder === view && recorder.clickedRows == [1])
    // Row 4 of the view follows the bar, and the pointer went over to the characters.
    view.mouseDragged(with: try mouse(.leftMouseDragged, row: 4, x: characters(2), in: pane))
    #expect(recorder.extended == [HexHit(row: 60, cell: 15, column: .bytes)])
    view.mouseUp(with: try mouse(.leftMouseUp, row: 4, x: characters(2), in: pane))

    view.mouseDown(with: try mouse(.leftMouseDown, row: 0, x: characters(0), in: pane))
    #expect(recorder.selected.last == HexHit(row: 0, cell: 0, column: .characters))
    view.mouseDown(
      with: try mouse(.leftMouseDown, row: 2, x: characters(15), modifiers: .shift, in: pane))
    #expect(recorder.extended.last == HexHit(row: 2, cell: 15, column: .characters))
    // The offset is no byte, though its row belongs to a change; neither is the bar.
    view.mouseDown(with: try mouse(.leftMouseDown, row: 1, x: 4, in: pane))
    #expect(recorder.selected.last == .some(nil) && recorder.clickedRows.last == 1)
    #expect(view.menu(for: try mouse(.rightMouseDown, row: 2, x: bytes(3), in: pane)) != nil)
    #expect(recorder.selected.last == HexHit(row: 2, cell: 3, column: .bytes))
  }

  @Test func arrowKeysWithShiftSelectAndThoseToTheSideChooseTheColumn() {
    let recorder = Recorder()
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    pane.delegate = recorder
    let view = pane.focusView

    view.moveRightAndModifySelection(nil)
    view.moveUpAndModifySelection(nil)
    view.moveToRightEndOfLineAndModifySelection(nil)
    view.moveToBeginningOfDocumentAndModifySelection(nil)
    #expect(
      recorder.steps == [
        .byte(forward: true), .rows(-1), .rowEnd(forward: true), .fileEnd(forward: false),
      ])
    view.moveRight(nil)
    view.moveLeft(nil)
    #expect(recorder.columns == [.characters, .bytes])
  }

  @Test func barsShowThatTheSelectionReachesOverThem() throws {
    let (pane, _) = pane(
      of: CountingRows(), rowCount: 1_000,
      collapsedRuns: [CollapsedRun(rows: 3..<60), CollapsedRun(rows: 63..<90)])
    let bars = CollapsingTests.bars(of: pane).compactMap { $0 as? CollapsedRunBar }
      .sorted { $0.frame.minY < $1.frame.minY }
    try #require(bars.count == 2)

    pane.selectedRows = 2..<61
    #expect(bars.map(\.isWithinSelection) == [true, false])
    #expect(bars[0].selectionFill() != nil)
    pane.selectedRows = nil
    #expect(bars.map(\.isWithinSelection) == [false, false])
  }

  /// A row that is out of view comes into view at the closest edge; one in view stays.
  @Test func revealedRowMovesTheViewNoFurtherThanNeeded() {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    let rowHeight = pane.theme.rowHeight
    pane.reveal(row: 5, column: .bytes)
    #expect(pane.topRow == 0)
    pane.reveal(row: 100, column: .bytes)
    #expect(abs(pane.topRow - (101 - Double(Self.size.height / rowHeight))) < 0.1)
    pane.reveal(row: 50, column: .bytes)
    #expect(pane.topRow == 50)
  }

  @Test func rowsAreCountedAsTheyShow() {
    let (pane, _) = pane(
      of: CountingRows(), rowCount: 100,
      collapsedRuns: [CollapsedRun(rows: 3..<60), CollapsedRun(rows: 90..<100)])
    #expect(pane.row(1, rowsFrom: 1) == 2)
    #expect(pane.row(1, rowsFrom: 2) == 60)
    #expect(pane.row(-1, rowsFrom: 60) == 2)
    // Beyond the last bar there is no row.
    #expect(pane.row(1, rowsFrom: 89) == 89)
    #expect(pane.row(-5, rowsFrom: 2) == 0)
  }
}
