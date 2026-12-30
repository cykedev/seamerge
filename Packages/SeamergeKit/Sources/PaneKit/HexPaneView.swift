package import AppKit

/// Learns what the user does in a hex pane.
@MainActor
package protocol HexPaneViewDelegate: AnyObject {
  /// The rows of `pane` moved.
  func hexPaneDidScroll(_ pane: HexPaneView)

  /// `pane` changed its size, and with it perhaps how many bytes fit in a row.
  func hexPaneDidResize(_ pane: HexPaneView)

  /// The user clicked `row` of the grid.
  func hexPane(_ pane: HexPaneView, didClickRow row: Int)

  /// The user selected the byte at `hit`, or clicked beside the bytes for `nil`, which selects
  /// nothing.
  func hexPane(_ pane: HexPaneView, didSelectAt hit: HexHit?)

  /// The user dragged the end of the selection to `hit`, or clicked there with Shift.
  func hexPane(_ pane: HexPaneView, didExtendSelectionTo hit: HexHit)

  /// The user moved the end of the selection by `step` with a key.
  func hexPane(_ pane: HexPaneView, didExtendSelectionBy step: HexSelectionStep)

  /// The user pressed the arrow key that points to `column`; tells whether there is a selection,
  /// which then lies in that column.
  func hexPane(_ pane: HexPaneView, didMoveSelectionTo column: HexColumn) -> Bool

  /// The context menu for a click at `hit`, or beside the bytes for `nil`.
  func hexPane(_ pane: HexPaneView, menuAt hit: HexHit?) -> NSMenu?

  /// The user pressed the bar of the collapsed run at `index`.
  func hexPane(_ pane: HexPaneView, didAskToExpandRun index: Int)
}

/// A pane of bytes: of each row the offset of its first byte, its bytes as hexadecimal digits, and
/// the characters that they stand for in ASCII.
///
/// The pane draws only the rows in view, which it asks its ``HexRowSource`` for, so that a file of
/// any size costs the same. Panes side by side show the same ``HexRowGrid``; whoever puts them
/// there keeps them at the same place.
package final class HexPaneView: NSView {
  /// The fonts and colors of the pane.
  package var theme: Theme {
    get { rowsView.theme }
    set {
      rowsView.theme = newValue
      gridDidChange()
    }
  }

  /// Learns what the user does; the pane does not retain it.
  package weak var delegate: (any HexPaneViewDelegate)?

  /// The overview bar at the trailing edge, which also scrolls the pane, if any.
  package var overviewBar: OverviewBar? {
    didSet {
      guard overviewBar !== oldValue else { return }
      if oldValue?.superview === self {
        oldValue?.removeFromSuperview()
      }
      if let overviewBar {
        overviewBar.target = self
        overviewBar.action = #selector(overviewBarDidScroll(_:))
        overviewBar.displayRows = grid.displayRows
        addSubview(overviewBar)
      }
      needsLayout = true
    }
  }

  /// How far the panes side by side scroll sideways, so that they keep to the same place: as far
  /// as the one with the least room needs.
  package var horizontalScrollRange: CGFloat = 0 {
    didSet {
      if horizontalScrollRange != oldValue {
        needsLayout = true
      }
    }
  }

  /// The scroll view of the rows.
  package let scrollView: NSScrollView = PaneScrollView()

  private let rowsView: HexRowsView
  private let runBarLayer = CollapsedRunBarLayer()

  /// Creates a pane without rows.
  package init(theme: Theme) {
    rowsView = HexRowsView(theme: theme)
    super.init(frame: .zero)
    rowsView.pane = self
    scrollView.documentView = rowsView
    addSubview(scrollView)
    addSubview(runBarLayer)
    // The rows have the bars among them, in the order in which one reads both.
    runBarLayer.setAccessibilityChildren([])
    NotificationCenter.default.addObserver(
      self, selector: #selector(clipViewBoundsDidChange(_:)),
      name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
  }

  /// Panes are never archived.
  package required init?(coder: NSCoder) {
    nil
  }

  package override var isFlipped: Bool { true }

  /// The rows that the pane shows.
  package var grid: HexRowGrid { rowsView.grid }

  /// The view that takes the keyboard focus.
  package var focusView: NSView { rowsView }

  /// Shows the rows of `source` on `grid`; the pane stays as many points from the top as it was.
  package func show(_ source: any HexRowSource, on grid: HexRowGrid) {
    rowsView.show(source, on: grid)
    gridDidChange()
  }

  /// Draws the rows in view again, as after another change became the current one.
  package func redrawRows() {
    rowsView.needsDisplay = true
  }

  /// The rows that the selection reaches over, whose bars say so where they hide some of them.
  package var selectedRows: Range<Int>? {
    didSet {
      redrawRows()
      markBarsWithinSelection()
    }
  }

  private func markBarsWithinSelection() {
    for (index, bar) in runBarLayer.bars {
      let isWithinSelection = selectedRows?.overlaps(grid.collapsedRuns[index].rows) == true
      if isWithinSelection || bar.isWithinSelection {
        // The fill also changes with the focus.
        bar.needsDisplay = true
      }
      bar.isWithinSelection = isWithinSelection
    }
  }

  /// Moves the view at once as little as it takes to show `row` as a whole, with `column` if the
  /// rows are wider than the pane.
  package func reveal(row: Int, column: HexColumn) {
    let rows = verticalSpan(ofRows: row..<row + 1)
    let metrics = rowsView.metrics
    let columns =
      switch column {
      case .bytes: 0..<metrics.characterX(0)
      case .characters: metrics.characterX(0)..<metrics.rowWidth
      }
    scroll(
      to: CGPoint(
        x: Self.origin(showing: columns, from: visible.minX, extent: visible.width),
        y: Self.origin(showing: rows, from: visible.minY, extent: visible.height)))
  }

  /// Where a view `extent` long that begins at `origin` has to begin to show `span`, or at least
  /// its start.
  private static func origin(
    showing span: Range<CGFloat>, from origin: CGFloat, extent: CGFloat
  ) -> CGFloat {
    min(max(origin, span.upperBound - extent), span.lowerBound)
  }

  /// The row that `count` rows as shown lead to from `row`, without those behind bars, as far as
  /// there are any.
  package func row(_ count: Int, rowsFrom row: Int) -> Int {
    let displayRows = grid.displayRows
    var target = min(max(displayRows.displayRow(ofRow: row) + count, 0), displayRows.count - 1)
    let step = count < 0 ? -1 : 1
    // A bar holds no row to stand in; the one beyond it follows, or else the one before.
    while displayRows.runIndex(atDisplayRow: target) != nil {
      guard (0..<displayRows.count).contains(target + step) else { return row }
      target += step
    }
    return displayRows.row(atDisplayRow: target)
  }

  private func gridDidChange() {
    runBarLayer.removeBars()
    overviewBar?.displayRows = grid.displayRows
    fitRowsView()
    needsLayout = true
    rowsDidMove()
  }

  /// Names the pane for VoiceOver on its rows and on the scroll view around them, where it lands.
  package override func setAccessibilityLabel(_ label: String?) {
    super.setAccessibilityLabel(label)
    rowsView.setAccessibilityLabel(label)
    scrollView.setAccessibilityLabel(label)
  }

  /// Tells the value of the pane, what is selected in it, to VoiceOver on its rows, which are the
  /// element; the pane is none.
  package override func setAccessibilityValue(_ accessibilityValue: Any?) {
    rowsView.setAccessibilityValue(accessibilityValue)
  }

  /// The element of `row` for VoiceOver, or `nil` if its bytes cannot be read.
  package func accessibilityElement(ofRow row: Int) -> HexRowElement? {
    rowsView.rowElement(at: row)
  }

  /// The bar that hides the collapsed run at `index`, while it is in view.
  func runBar(ofRun index: Int) -> CollapsedRunBar? {
    runBarLayer.bars[index]
  }

  // MARK: Geometry

  /// How much wider than the pane rows of `bytesPerRow` bytes are, or 0 if they fit.
  package func overhang(ofRowsWith bytesPerRow: Int) -> CGFloat {
    let metrics = HexMetrics(
      theme: theme, bytesPerRow: bytesPerRow, offsetDigitCount: grid.offsetDigitCount)
    return max(metrics.rowWidth - roomForRows, 0)
  }

  /// The width that the overview bar leaves for the rows.
  private var roomForRows: CGFloat {
    max(bounds.width - (overviewBar == nil ? 0 : Theme.overviewBarWidth), 0)
  }

  /// The place of `rows` of the grid in the coordinates of the document, or that of the bar that
  /// hides them.
  package func verticalSpan(ofRows rows: Range<Int>) -> Range<CGFloat> {
    let displayRows = grid.displayRows.displayRows(ofRows: rows)
    return CGFloat(displayRows.lowerBound) * theme.rowHeight..<CGFloat(displayRows.upperBound)
      * theme.rowHeight
  }

  /// The row of the grid at the top of the view, with how far the view begins below its upper
  /// edge as a fraction; a bar counts for the rows that it hides.
  package var topRow: Double {
    grid.displayRows.rowPosition(ofDisplay: Double(visible.minY / theme.rowHeight))
  }

  /// Scrolls at once so that ``topRow`` is `position`, as far as the rows reach.
  package func scroll(toTopRow position: Double) {
    scroll(
      to: CGPoint(
        x: visible.minX,
        y: (CGFloat(grid.displayRows.displayPosition(ofRow: position)) * theme.rowHeight)
          .rounded()))
  }

  private var visible: CGRect { scrollView.contentView.bounds }

  /// How far the rows scroll.
  package var verticalScrollRange: CGFloat {
    max(rowsView.frame.height - visible.height, 0)
  }

  /// Moves the top left corner of the view to `origin`, as far as the rows reach.
  package func scroll(to origin: CGPoint) {
    let target = CGPoint(
      x: min(max(origin.x, 0), max(rowsView.frame.width - visible.width, 0)),
      y: min(max(origin.y, 0), verticalScrollRange))
    guard target != visible.origin else { return }
    scrollView.contentView.scroll(to: target)
    scrollView.reflectScrolledClipView(scrollView.contentView)
  }

  /// Moves the view by `distance`, as far as the rows reach.
  func scroll(by distance: CGVector) {
    scroll(to: CGPoint(x: visible.minX + distance.dx, y: visible.minY + distance.dy))
  }

  // MARK: Layout

  package override func setFrameSize(_ newSize: NSSize) {
    let changed = newSize != frame.size
    super.setFrameSize(newSize)
    if changed {
      delegate?.hexPaneDidResize(self)
    }
  }

  package override func layout() {
    super.layout()
    let barWidth = bounds.width - roomForRows
    scrollView.frame = CGRect(x: 0, y: 0, width: roomForRows, height: bounds.height)
    overviewBar?.frame = CGRect(x: roomForRows, y: 0, width: barWidth, height: bounds.height)
    let hasHorizontalScroller = horizontalScrollRange > 0
    if scrollView.hasHorizontalScroller != hasHorizontalScroller {
      scrollView.hasHorizontalScroller = hasHorizontalScroller
    }
    scrollView.tile()
    fitRowsView()
    rowsDidMove()
  }

  /// Gives the rows the height of all of them, and at least that of the view, so that a click
  /// below the last one still reaches the pane.
  private func fitRowsView() {
    rowsView.setFrameSize(
      CGSize(
        width: visible.width + horizontalScrollRange,
        height: max(rowsView.rowsHeight, visible.height)
      ))
  }

  @objc private func clipViewBoundsDidChange(_ notification: Notification) {
    rowsDidMove()
    delegate?.hexPaneDidScroll(self)
  }

  /// Moves the bars of collapsed runs and the overview bar along with the rows.
  private func rowsDidMove() {
    runBarLayer.frame = scrollView.contentView.frame
    runBarLayer.placeBars(
      of: grid.displayRows, in: visible, rowHeight: theme.rowHeight,
      contentInset: rowsView.metrics.gutterWidth + Theme.textInset, makeBar: makeRunBar)
    markBarsWithinSelection()
    overviewBar?.showVisiblePart(visible, ofHeight: rowsView.frame.height)
  }

  /// Hands scrolling over the overview bar to the rows.
  package override func scrollWheel(with event: NSEvent) {
    scrollView.scrollWheel(with: event)
  }

  @objc private func overviewBarDidScroll(_ sender: OverviewBar) {
    let top = sender.requestedTop(
      from: visible, knobTop: CGFloat(sender.doubleValue) * verticalScrollRange)
    scroll(to: CGPoint(x: visible.minX, y: top.rounded()))
  }

  // MARK: Collapsed runs and clicks

  private func makeRunBar(_ index: Int) -> CollapsedRunBar {
    let byteCount = rowsView.source?.byteCount(inRows: grid.collapsedRuns[index].rows) ?? 0
    let bar = CollapsedRunBar(runIndex: index, contents: .unchangedBytes(byteCount), theme: theme)
    bar.target = self
    bar.action = #selector(runBarWasPressed(_:))
    bar.setAccessibilityParent(rowsView)
    bar.paneName = { [weak self] in self?.accessibilityLabel() }
    bar.selectionFill = { [weak self] in self?.rowsView.selectionFill }
    bar.focusPane = { [weak self] in
      guard let self else { return }
      window?.makeFirstResponder(rowsView)
    }
    return bar
  }

  @objc private func runBarWasPressed(_ sender: CollapsedRunBar) {
    // The bar goes with its run; the focus stays in the pane.
    if window?.firstResponder === sender {
      window?.makeFirstResponder(rowsView)
    }
    delegate?.hexPane(self, didAskToExpandRun: sender.runIndex)
  }
}
