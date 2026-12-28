import AppKit
import PaneKit
import Testing

/// Checks how a pane brings a place into view: a jump to a block, a find result, the selection;
/// and that nothing else moves the text once the user has scrolled.
@MainActor
@Suite struct RevealTests {
  @Test func jumpShowsTheFirstChangeOfABlockWithSomeTextBeforeIt() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 150)
    defer { window.close() }
    pane.reveal(block: 0)
    let visible = pane.documentView.visibleRect
    let theme = pane.theme
    let changeX = Self.textInset + 150 * Self.characterWidth(theme)
    #expect(abs(changeX - visible.minX - 8 * Self.characterWidth(theme)) < 1)
    // The row of the change rests at the reading line, a quarter down.
    #expect(visible.minY == (Self.blockRow * theme.rowHeight - 0.25 * visible.height).rounded())
    _ = provider
  }

  @Test func jumpMovesNothingWhenTheChangeIsInView() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 150)
    defer { window.close() }
    pane.reveal(block: 0)
    let first = pane.documentView.visibleRect.origin
    pane.documentView.scroll(CGPoint(x: first.x - 40, y: first.y - 60))
    let moved = pane.documentView.visibleRect.origin
    pane.reveal(block: 0)
    #expect(pane.documentView.visibleRect.origin == moved)
    _ = provider
  }

  @Test func changeNearTheStartOfItsLineIsShownWithTheWholeStart() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 12)
    defer { window.close() }
    pane.documentView.scroll(CGPoint(x: 600, y: 0))
    pane.reveal(block: 0)
    #expect(pane.documentView.visibleRect.minX == 0)
    _ = provider
  }

  @Test func rangesOutOfViewBringTheFirstOfThemIntoView() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 0)
    defer { window.close() }
    pane.reveal(anyOf: [Self.range(ofRow: 700), Self.range(ofRow: 400)])
    let visible = pane.documentView.visibleRect
    #expect(visible.minY == (400 * pane.theme.rowHeight - 0.25 * visible.height).rounded())
    _ = provider
  }

  @Test(arguments: [400, 700])
  func oneOfTheRangesInViewIsEnoughToMoveNothing(row: Int) throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 0)
    defer { window.close() }
    pane.documentView.scroll(CGPoint(x: 0, y: CGFloat(row - 2) * pane.theme.rowHeight + 3))
    let origin = pane.documentView.visibleRect.origin
    pane.reveal(anyOf: [Self.range(ofRow: 700), Self.range(ofRow: 400)])
    #expect(pane.documentView.visibleRect.origin == origin)
    _ = provider
  }

  @Test func rowsThatReachIntoViewMoveNothing() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 0)
    defer { window.close() }
    pane.documentView.scroll(CGPoint(x: 0, y: 500 * pane.theme.rowHeight))
    let origin = pane.documentView.visibleRect.origin
    let rows = Self.range(ofRow: 300).lowerBound..<Self.range(ofRow: 501).upperBound
    pane.reveal(anyOf: [rows])
    #expect(pane.documentView.visibleRect.origin == origin)
    // A row of which only a part is in view is not enough.
    pane.reveal(anyOf: [rows.lowerBound..<Self.range(ofRow: 499).upperBound])
    #expect(pane.documentView.visibleRect.minY < origin.y)
    _ = provider
  }

  @Test func placeBesideTheVisiblePartOfItsRowComesIntoView() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 0)
    defer { window.close() }
    pane.documentView.scroll(CGPoint(x: 0, y: 400 * pane.theme.rowHeight))
    let origin = pane.documentView.visibleRect.origin
    let start = Self.range(ofRow: 402).lowerBound
    pane.reveal(anyOf: [start + 3..<start + 3])
    #expect(pane.documentView.visibleRect.origin == origin)
    pane.reveal(anyOf: [start + 200..<start + 200])
    let visible = pane.documentView.visibleRect
    let x = Self.textInset + 200 * Self.characterWidth(pane.theme)
    #expect(visible.minX <= x && x <= visible.maxX)
    #expect(visible.minY == origin.y)
    _ = provider
  }

  @Test func findResultComesIntoViewLikeAJump() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 150)
    defer { window.close() }
    pane.reveal(block: 0)
    let jump = pane.documentView.visibleRect.origin
    pane.documentView.scroll(.zero)
    // The find bar has the focus while it brings its result into view this way.
    let offset = CodeRows.start(ofRow: Int(Self.blockRow), length: Self.length) + 150
    pane.documentView.scrollRangeToVisible(NSRange(location: offset, length: 6))
    #expect(pane.documentView.visibleRect.origin == jump)
    _ = provider
  }

  @Test func selectionInThePartlyVisibleLastRowMovesTheTextOnlyAsFarAsItTakes() throws {
    let pane = PaneView()
    pane.content = CodeRows.content(count: 1_000, length: 300)
    let window = Rendering.host(pane, size: CGSize(width: 500, height: 290))
    defer { window.close() }
    let textView = pane.documentView
    window.makeFirstResponder(textView)
    textView.scroll(CGPoint(x: 120, y: 400))
    let before = textView.visibleRect
    let rowHeight = pane.theme.rowHeight
    let lastRow = Int((before.maxY / rowHeight).rounded(.down))
    try #require(CGFloat(lastRow + 1) * rowHeight > before.maxY, "the last row is cut off")
    // A click selects in the row and has the text view bring the selection into view.
    let offset = CodeRows.start(ofRow: lastRow, length: 300) + 20
    textView.setSelectedRange(NSRange(location: offset, length: 0))
    textView.scrollRangeToVisible(textView.selectedRange())
    let after = textView.visibleRect
    #expect(after.maxY == CGFloat(lastRow + 1) * rowHeight, "the row just comes into view")
    #expect(after.minY - before.minY < rowHeight)
    #expect(after.minX == before.minX)
  }

  @Test func extendingTheSelectionAtTheEdgeMovesTheTextByARowAtMost() throws {
    let pane = PaneView()
    pane.content = CodeRows.content(count: 1_000, length: 60)
    let window = Rendering.host(pane, size: CGSize(width: 500, height: 290))
    defer { window.close() }
    let textView = pane.documentView
    window.makeFirstResponder(textView)
    textView.scroll(CGPoint(x: 0, y: 400))
    let before = textView.visibleRect
    let rowHeight = pane.theme.rowHeight
    let lastRow = Int((before.maxY / rowHeight).rounded(.down))
    let offset = CodeRows.start(ofRow: lastRow - 1, length: 60) + 4
    textView.setSelectedRange(NSRange(location: offset, length: 0))
    textView.moveDownAndModifySelection(nil)
    textView.moveDownAndModifySelection(nil)
    let after = textView.visibleRect
    #expect(after.minY > before.minY, "the selection pulls the text along")
    #expect(after.minY - before.minY <= 2 * rowHeight)
  }

  @Test func coupledPanesFollowAJump() throws {
    let layout = CoupledLayout(merge: .transcoder, repeats: 12, theme: Theme())
    let window = Rendering.host(layout, size: CGSize(width: 900, height: 600))
    defer { window.close() }
    let last = layout.upperPanes[2].content.blocks.count - 1
    layout.upperPanes[2].reveal(block: last)
    let origin = layout.upperPanes[2].documentView.visibleRect.origin
    #expect(origin.y > 0)
    for pane in layout.upperPanes {
      #expect(pane.documentView.visibleRect.origin == origin)
    }
  }

  @Test func nothingMovesTheTextAfterTheUserScrolled() throws {
    let (pane, window, provider) = Self.pane(changeAtColumn: 150)
    defer { window.close() }
    pane.documentView.scroll(CGPoint(x: 230, y: 410))
    let origin = pane.documentView.visibleRect.origin
    pane.currentBlock = 0
    pane.highlightProvider = provider
    pane.showsInvisibles = true
    let (theme, content) = (pane.theme, pane.content)
    pane.theme = theme
    pane.content = content
    pane.documentView.setSelectedRange(NSRange(location: 5, length: 10))
    window.setContentSize(CGSize(width: 460, height: 300))
    pane.layoutSubtreeIfNeeded()
    _ = try Rendering.bitmap(of: pane)
    #expect(pane.documentView.visibleRect.origin == origin)
  }

  /// Revealing a row far down lays out its paragraph and none far from it.
  ///
  /// So a jump takes as long in a file of a hundred thousand rows as in a short one. The fastest
  /// of three reveals, each of a row far from those before, takes the main thread less than
  /// 100 ms of processor time.
  @Test func revealingAFarRowLaysOutOnlyItsOwnParagraph() throws {
    let pane = PaneView()
    let length = 300
    let rows = [75_000, 90_000, 98_765]
    pane.content = CodeRows.content(
      count: 100_000, length: length,
      blocks: rows.map { PaneBlock(rows: $0..<$0 + 1, style: .tinted(.a)) })
    let provider = FixedHighlights(
      Dictionary(
        uniqueKeysWithValues: rows.enumerated().map { block, row in
          let start = CodeRows.start(ofRow: row, length: length)
          return (block, [start + 250..<start + 255])
        }))
    pane.highlightProvider = provider
    let window = Rendering.host(pane, size: CGSize(width: 500, height: 400))
    defer { window.close() }
    var fastest = Duration.seconds(60)
    for block in [2, 0, 1] {
      let row = rows[block]
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      pane.reveal(block: block)
      fastest = min(fastest, .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))

      #expect(pane.documentView.visibleRect.minX > 0)
      #expect(Self.isLaidOut(row: row, length: length, in: pane.documentView))
      // The first screen was laid out as the pane was shown.
      for far in [1_000, 50_000, 98_000] {
        #expect(!Self.isLaidOut(row: far, length: length, in: pane.documentView), "row \(far)")
      }
    }
    #expect(fastest < .milliseconds(100), "fastest of three reveals: \(fastest)")
  }

  /// Whether TextKit has laid out the paragraph of `row` of rows `length` long, without laying it
  /// out.
  private static func isLaidOut(row: Int, length: Int, in textView: NSTextView) -> Bool {
    guard let manager = textView.textLayoutManager,
      let location = manager.location(
        manager.documentRange.location, offsetBy: CodeRows.start(ofRow: row, length: length))
    else { return false }
    var isLaidOut = false
    manager.enumerateTextLayoutFragments(from: location) { fragment in
      isLaidOut = fragment.state == .layoutAvailable
      return false
    }
    return isLaidOut
  }

  /// The row of the changed block.
  private static let blockRow: CGFloat = 600

  /// The length of every line.
  private static let length = 300

  private static let textInset: CGFloat = 12

  /// The text of `row` with its line feed.
  private static func range(ofRow row: Int) -> Range<Int> {
    CodeRows.start(ofRow: row, length: length)..<CodeRows.start(ofRow: row + 1, length: length)
  }

  /// A pane of 1 000 long rows whose block at row 600 changes the text from `changeAtColumn`.
  private static func pane(changeAtColumn column: Int) -> (PaneView, NSWindow, FixedHighlights) {
    let row = Int(blockRow)
    let pane = PaneView()
    pane.content = CodeRows.content(
      count: 1_000, length: length,
      blocks: [PaneBlock(rows: row..<row + 2, style: .tinted(.b), marker: .changed)])
    let start = CodeRows.start(ofRow: row, length: length)
    let provider = FixedHighlights([0: [start + column..<start + column + 5]])
    pane.highlightProvider = provider
    let window = Rendering.host(pane, size: CGSize(width: 500, height: 300))
    return (pane, window, provider)
  }

  private static func characterWidth(_ theme: Theme) -> CGFloat {
    ("0" as NSString).size(withAttributes: [.font: theme.font]).width
  }
}

/// Highlights given in advance for each block.
@MainActor
final class FixedHighlights: PaneHighlightProvider {
  private let runs: [Int: [Range<Int>]]

  init(_ runs: [Int: [Range<Int>]]) {
    self.runs = runs
  }

  func highlights(forBlock block: Int) -> [Range<Int>] {
    runs[block] ?? []
  }
}
