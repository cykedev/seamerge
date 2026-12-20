import AppKit
import Darwin
import Testing

@testable import PaneKit

/// The selection of whole lines of the current block from the keyboard, and the marks of the
/// selected lines in the gutter.
@MainActor
@Suite struct LineSelectionTests {
  /// A focused pane of 40 rows with a block over rows 10 to 19, current, whose last two rows
  /// are filler rows.
  private static func pane(
    rowCount: Int = 40, block: Range<Int> = 10..<20, fillers: Int = 2, firstLine: Int32 = 0,
    look: Look = Look.all[0]
  ) throws -> (PaneView, NSWindow) {
    let pane = PaneView(theme: Theme(increasesContrast: look.increasesContrast))
    var content = CodeRows.content(
      count: rowCount, blocks: [PaneBlock(rows: block, style: .tinted(.a))])
    var line = firstLine
    content.lineNumbers = (0..<rowCount).map { row in
      guard row < block.upperBound - fillers || row >= block.upperBound else { return -1 }
      defer { line += 1 }
      return line
    }
    pane.content = content
    pane.currentBlock = 0
    let window = Rendering.host(
      pane, size: CGSize(width: 360, height: 300), appearance: look.appearance, isKey: true)
    window.makeFirstResponder(pane.documentView)
    return (pane, window)
  }

  /// The rows that the selection of `pane` touches, as whole rows.
  private static func selectedRows(of pane: PaneView) -> Range<Int> {
    let selection = pane.documentView.selectedRange()
    guard selection.length > 0 else { return 0..<0 }
    return pane.row(containingOffset: selection.location)..<pane.row(
      containingOffset: NSMaxRange(selection) - 1) + 1
  }

  @Test func changingTheCurrentBlockLetsGoOfTheLinesTheKeysSelected() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    var content = pane.content
    content.blocks.append(PaneBlock(rows: 30..<32, style: .tinted(.a)))
    pane.content = content
    pane.currentBlock = 0
    pane.selectLine(.down)
    pane.selectLine(.down)
    let start = pane.documentView.selectedRange().location

    pane.currentBlock = 1

    #expect(pane.documentView.selectedRange() == NSRange(location: start, length: 0))
    #expect(pane.selectedLinesByBlock.isEmpty)
    pane.selectLine(.down)
    #expect(Self.selectedRows(of: pane) == 30..<31)
  }

  @Test func changingTheCurrentBlockKeepsASelectionMadeOtherwise() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    pane.selectLine(.down)
    let mouse = pane.textRange(ofRows: 12..<14)
    pane.documentView.setSelectedRange(mouse)

    pane.currentBlock = nil

    #expect(pane.documentView.selectedRange() == mouse)
  }

  @Test func selectionWithinTheBlockGrowsAtItsEndInWholeLines() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    // From the middle of row 12 to the middle of row 13.
    let rows = pane.textRange(ofRows: 12..<14)
    pane.documentView.setSelectedRange(NSRange(location: rows.location + 4, length: 70))

    pane.selectLine(.down)
    #expect(Self.selectedRows(of: pane) == 12..<15)
    pane.selectLine(.up)
    pane.selectLine(.up)
    #expect(Self.selectedRows(of: pane) == 12..<13)
    // Back past where it began, it selects upward from there, as Shift and an arrow key do.
    pane.selectLine(.up)
    pane.selectLine(.up)
    #expect(Self.selectedRows(of: pane) == 11..<12)
  }

  /// The pane of a side takes no typing and shows no insertion point, so an insertion point
  /// in the block is no place one could see to start from.
  @Test func insertionPointInTheBlockStartsAtItsFirstLine() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    pane.documentView.setSelectedRange(
      NSRange(location: pane.textRange(ofRows: 14..<15).location, length: 0))

    pane.selectLine(.down)

    #expect(Self.selectedRows(of: pane) == 10..<11)
  }

  @Test func selectionReachingBeyondTheBlockStartsAnew() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    pane.documentView.setSelectedRange(pane.textRange(ofRows: 8..<12))

    pane.selectLine(.down)

    #expect(Self.selectedRows(of: pane) == 10..<11)
  }

  @Test func placeholderOfMissingLinesIsPassedOver() throws {
    let (pane, window) = try Self.pane(fillers: 0)
    defer { window.close() }
    pane.collapsedRuns = [CollapsedRun(rows: 12..<13, missingLineCount: 5)]

    for _ in 0..<3 {
      pane.selectLine(.down)
    }

    #expect(pane.selectedLinesByBlock[0] == IndexSet([10, 11, 13]))
  }

  @Test func wrappedLinesAreSelectedWholeALineAtATime() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    pane.wrapsLines = true
    pane.layoutSubtreeIfNeeded()

    pane.selectLine(.down)
    pane.selectLine(.down)

    #expect(Self.selectedRows(of: pane) == 10..<12)
    #expect(
      NSMaxRange(pane.documentView.selectedRange()) == pane.textRange(ofRows: 12..<13).location)
  }

  /// A step finds the next line among the rows of the selection it keeps, not among the rows
  /// of the whole block: a hundred steps after the first cost less than a few first steps,
  /// which go through every row of the block.
  @Test func stepsTakeAsLongHoweverLongTheBlockIs() throws {
    let (pane, window) = try Self.pane(rowCount: 100_000, block: 0..<100_000, fillers: 0)
    defer { window.close() }
    var first = UInt64.max
    var further = UInt64.max
    for _ in 0..<3 {
      pane.documentView.setSelectedRange(NSRange(location: 0, length: 0))
      var start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      pane.selectLine(.down)
      first = min(first, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      for _ in 0..<100 {
        pane.selectLine(.down)
      }
      further = min(further, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      #expect(Self.selectedRows(of: pane) == 0..<101)
    }
    // Were every step as costly as the first, the hundred would take a hundred times as long.
    #expect(Double(further) < 20 * Double(first), "first \(first) ns, then \(further) ns")
  }

  @Test func gutterMarksOnlyTheSelectedLinesOfBlocksWhoseLinesCanBeTaken() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    pane.documentView.setSelectedRange(pane.textRange(ofRows: 8..<20))
    pane.marksSelectedLines = true
    #expect(pane.selectedLineRows(within: 0...39).isEmpty)

    pane.takesLinesOfBlock = { _ in true }
    // Not the rows before the block, nor its filler rows.
    #expect(pane.selectedLineRows(within: 0...39) == IndexSet(integersIn: 10..<18))
    #expect(pane.selectedLineRows(within: 12...13) == IndexSet(integersIn: 12..<14))
    pane.takesLinesOfBlock = { _ in false }
    #expect(pane.selectedLineRows(within: 0...39).isEmpty)
  }

  @Test func gutterMarksNoLineWhileTheCommandPassesOverTheSelectionOfThePane() throws {
    let (pane, window) = try Self.pane()
    defer { window.close() }
    pane.documentView.setSelectedRange(pane.textRange(ofRows: 8..<20))
    pane.takesLinesOfBlock = { _ in true }
    #expect(pane.selectedLineRows(within: 0...39).isEmpty)

    pane.marksSelectedLines = true
    #expect(pane.selectedLineRows(within: 0...39) == IndexSet(integersIn: 10..<18))
    pane.marksSelectedLines = false
    #expect(pane.selectedLineRows(within: 0...39).isEmpty)
  }

  @Test(arguments: Look.all)
  func markOfASelectedLineShowsInTheCellsOfTheCurrentBlock(look: Look) throws {
    let (pane, window) = try Self.pane(look: look)
    defer { window.close() }
    pane.takesLinesOfBlock = { _ in true }
    pane.marksSelectedLines = true
    pane.selectLine(.down)
    let bitmap = try Rendering.bitmap(of: pane)
    // Just inside the top of the mark, above the digits, against the cell of the next row.
    let span = try markSpan(ofRow: 10, against: 11, in: bitmap, of: pane)
    #expect(span != nil, "no mark on the selected line in \(look.name)")
  }

  /// The mark holds the digits of its number with as much room on either side, whether the
  /// number has one digit, two or five; the numbers still end on the same edge.
  @Test(arguments: [(2..<8, Int32(0)), (10..<20, Int32(0)), (10..<20, Int32(9_990))])
  func markHoldsItsNumberInTheMiddle(block: Range<Int>, firstLine: Int32) throws {
    let (pane, window) = try Self.pane(block: block, fillers: 0, firstLine: firstLine)
    defer { window.close() }
    pane.takesLinesOfBlock = { _ in true }
    pane.marksSelectedLines = true
    pane.selectLine(.down)
    let row = block.lowerBound
    let bitmap = try Rendering.bitmap(of: pane)
    let mark = try #require(try markSpan(ofRow: row, against: row + 1, in: bitmap, of: pane))
    let digits = try #require(try digitSpan(ofRow: row + 1, in: bitmap, of: pane))
    let markMiddle = (mark.lowerBound + mark.upperBound) / 2
    let digitMiddle = (digits.lowerBound + digits.upperBound) / 2
    #expect(abs(markMiddle - digitMiddle) <= 1, "mark \(mark), digits \(digits)")
    #expect(mark.upperBound - digits.upperBound <= Theme.selectionMarkPadding + 1)
  }

  /// The horizontal extent, in points, of what differs at least 3:1 between `row` and `other`
  /// just inside the top of a mark, above the digits.
  private func markSpan(
    ofRow row: Int, against other: Int, in bitmap: NSBitmapImageRep, of pane: PaneView
  ) throws -> ClosedRange<CGFloat>? {
    let height = pane.theme.rowHeight
    let y = CGFloat(row) * height + Theme.selectionMarkInset + 1.5
    let otherY = CGFloat(other) * height + Theme.selectionMarkInset + 1.5
    return try span(in: pane) { x in
      let marked = try Rendering.color(in: bitmap, at: CGPoint(x: x, y: y))
      let plain = try Rendering.color(in: bitmap, at: CGPoint(x: x, y: otherY))
      return Contrast.ratio(marked, plain) >= 3
    }
  }

  /// The horizontal extent, in points, of the digits of the number of `row`, which stands on
  /// the cell of the current block.
  private func digitSpan(
    ofRow row: Int, in bitmap: NSBitmapImageRep, of pane: PaneView
  ) throws -> ClosedRange<CGFloat>? {
    let y = middle(of: row, pane)
    let cell = try Rendering.color(in: bitmap, at: CGPoint(x: 1, y: y))
    return try span(in: pane) { x in
      Contrast.ratio(try Rendering.color(in: bitmap, at: CGPoint(x: x, y: y)), cell) >= 2
    }
  }

  /// The first and last of the x positions across the gutter of `pane`, in half points, at
  /// which `hits` holds.
  private func span(
    in pane: PaneView, where hits: (CGFloat) throws -> Bool
  ) throws -> ClosedRange<CGFloat>? {
    var found: [CGFloat] = []
    for x in stride(from: CGFloat(0.25), to: pane.gutterView.bounds.width, by: 0.5)
    where try hits(x) {
      found.append(x)
    }
    guard let first = found.first, let last = found.last else { return nil }
    return first...last
  }

  private func middle(of row: Int, _ pane: PaneView) -> CGFloat {
    (CGFloat(row) + 0.5) * pane.theme.rowHeight
  }
}
