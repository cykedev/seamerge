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

    init(bytesPerRow: Int = 16) {
      self.bytesPerRow = bytesPerRow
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

    func changes(inRows rows: Range<Int>) -> [NamedHexChange] {
      rows.overlaps(100..<102) ? [NamedHexChange(rows: 100..<102, name: "Change 1 of 1")] : []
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

  @Test func changesInViewAreElementsThatVoiceOverNames() throws {
    let (pane, _) = pane(of: CountingRows(), rowCount: 1_000)
    let names = { () -> [String?] in
      (pane.focusView.accessibilityChildren() ?? []).map {
        ($0 as? NSAccessibilityElement)?.accessibilityLabel()
      }
    }

    #expect(names() == [])
    pane.scroll(toTopRow: 95)
    #expect(names() == ["Change 1 of 1"])
  }
}
