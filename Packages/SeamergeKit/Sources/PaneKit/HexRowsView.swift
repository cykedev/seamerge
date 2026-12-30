import AppKit

/// The rows of a hex pane, the document of its scroll view: as high as all of them, though it
/// asks its source only for those that it draws.
final class HexRowsView: NSView {
  /// The pane around the view, which it tells about clicks.
  weak var pane: HexPaneView?

  /// The fonts and colors of the pane.
  var theme: Theme {
    didSet {
      glyphs = HexGlyphSet(theme: theme)
      gridDidChange()
    }
  }

  private var glyphs: HexGlyphSet

  /// Supplies the rows, or `nil` before there are any.
  private(set) var source: (any HexRowSource)?

  /// The rows as the view shows them.
  private(set) var grid = HexRowGrid(rowCount: 0, bytesPerRow: 8, largestOffset: 0)

  /// The elements of the rows in view, by row.
  ///
  /// VoiceOver runs in a process of its own and only names them, so that each has to live here as
  /// long as VoiceOver may ask about it.
  private var rowElements: [Int: HexRowElement] = [:]

  /// The column in which the drag of the mouse began that is under way, if any.
  private var draggedColumn: HexColumn?

  /// Goes on scrolling and selecting while the pointer of the drag rests beyond an edge.
  private var scrollingWithDrag: Task<Void, Never>?

  /// Where the parts of a row stand.
  private(set) var metrics: HexMetrics

  /// Creates a view without rows, drawn with `theme`.
  init(theme: Theme) {
    self.theme = theme
    glyphs = HexGlyphSet(theme: theme)
    metrics = HexMetrics(
      theme: theme, bytesPerRow: grid.bytesPerRow, offsetDigitCount: grid.offsetDigitCount)
    super.init(frame: .zero)
    setAccessibilityElement(true)
    setAccessibilityEnabled(true)
    setAccessibilityRole(.group)
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { true }

  /// Shows the rows of `source` on `grid`.
  func show(_ source: any HexRowSource, on grid: HexRowGrid) {
    self.source = source
    self.grid = grid
    rowElements = [:]
    gridDidChange()
    NSAccessibility.post(element: self, notification: .layoutChanged)
  }

  private func gridDidChange() {
    metrics = HexMetrics(
      theme: theme, bytesPerRow: grid.bytesPerRow, offsetDigitCount: grid.offsetDigitCount)
    needsDisplay = true
  }

  /// The height of the rows and of the bars of collapsed runs.
  var rowsHeight: CGFloat {
    CGFloat(grid.displayRows.count) * theme.rowHeight
  }

  /// The rectangle of the display row at `index` across the view.
  private func rect(ofDisplayRow index: Int) -> CGRect {
    CGRect(
      x: 0, y: CGFloat(index) * theme.rowHeight, width: bounds.width, height: theme.rowHeight)
  }

  /// The display rows that `rect` shows a part of.
  private func displayRows(in rect: CGRect) -> Range<Int> {
    let count = grid.displayRows.count
    let first = min(max(Int((rect.minY / theme.rowHeight).rounded(.down)), 0), count)
    let end = min(max(Int((rect.maxY / theme.rowHeight).rounded(.up)), first), count)
    return first..<end
  }

  override func draw(_ dirtyRect: NSRect) {
    // AppKit may ask for a strip wholly beyond the rows, such as above the first one.
    let dirtyRect = dirtyRect.intersection(bounds)
    guard !dirtyRect.isEmpty else { return }
    Theme.backgroundColor.setFill()
    dirtyRect.fill()
    guard let source, let context = NSGraphicsContext.current?.cgContext else { return }
    let painter = HexRowPainter(
      theme: theme, metrics: metrics, glyphs: glyphs, hasFocus: hasFocus, context: context)
    for index in displayRows(in: dirtyRect)
    where grid.displayRows.runIndex(atDisplayRow: index) == nil {
      painter.draw(
        source.row(at: grid.displayRows.row(atDisplayRow: index)), in: rect(ofDisplayRow: index))
    }
  }

  // MARK: Focus and keys

  /// Whether the view has the focus in the key window.
  private var hasFocus: Bool {
    window?.isKeyWindow == true && window?.firstResponder === self
  }

  override var acceptsFirstResponder: Bool { true }

  override func becomeFirstResponder() -> Bool {
    needsDisplay = true
    return super.becomeFirstResponder()
  }

  override func resignFirstResponder() -> Bool {
    needsDisplay = true
    return super.resignFirstResponder()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    let names = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification]
    for name in names {
      NotificationCenter.default.removeObserver(self, name: name, object: nil)
    }
    guard let window else { return }
    for name in names {
      NotificationCenter.default.addObserver(
        self, selector: #selector(windowKeyStateDidChange(_:)), name: name, object: window)
    }
  }

  @objc private func windowKeyStateDidChange(_ notification: Notification) {
    needsDisplay = true
  }

  /// The fill of the selection as the rows draw it now.
  var selectionFill: NSColor {
    theme.selectionFill(isEmphasized: hasFocus)
  }

  /// The place of `event`, the row and the point, or `nil` below the last row.
  private func place(of event: NSEvent) -> (displayRow: Int, x: CGFloat)? {
    let point = convert(event.locationInWindow, from: nil)
    let index = Int((point.y / theme.rowHeight).rounded(.down))
    return index >= 0 && index < grid.displayRows.count ? (index, point.x) : nil
  }

  /// The cell at the place of `event`, or `nil` beside the bytes and on a bar.
  private func hit(of event: NSEvent) -> HexHit? {
    guard let place = place(of: event),
      grid.displayRows.runIndex(atDisplayRow: place.displayRow) == nil,
      let column = metrics.column(at: place.x)
    else { return nil }
    return HexHit(
      row: grid.displayRows.row(atDisplayRow: place.displayRow),
      cell: metrics.cell(at: place.x, in: column), column: column)
  }

  /// Makes the change under the pointer current and selects the byte there; with Shift, the
  /// selection reaches to it instead.
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    guard let pane else { return }
    let hit = hit(of: event)
    draggedColumn = hit?.column
    if let hit, event.modifierFlags.contains(.shift) {
      pane.delegate?.hexPane(pane, didExtendSelectionTo: hit)
      return
    }
    if let place = place(of: event),
      grid.displayRows.runIndex(atDisplayRow: place.displayRow) == nil
    {
      pane.delegate?.hexPane(
        pane, didClickRow: grid.displayRows.row(atDisplayRow: place.displayRow))
    }
    pane.delegate?.hexPane(pane, didSelectAt: hit)
  }

  /// Selects from the byte where the drag began to the one closest to the pointer, in the same
  /// column, and scrolls along beyond the edges, also while the pointer rests there.
  override func mouseDragged(with event: NSEvent) {
    scrollingWithDrag?.cancel()
    guard draggedColumn != nil, autoscroll(with: event) else {
      extendSelection(to: event)
      return
    }
    extendSelection(to: event)
    scrollingWithDrag = Task { [weak self] in
      while (try? await Task.sleep(for: .milliseconds(50))) != nil,
        self?.autoscroll(with: event) == true
      {
        self?.extendSelection(to: event)
      }
    }
  }

  /// Extends the selection of the drag to the byte closest to the pointer of `event`.
  private func extendSelection(to event: NSEvent) {
    guard let pane, let column = draggedColumn, grid.displayRows.count > 0 else { return }
    let point = convert(event.locationInWindow, from: nil)
    let index = Int((point.y / theme.rowHeight).rounded(.down))
    let row = grid.displayRows.row(
      atDisplayRow: min(max(index, 0), grid.displayRows.count - 1))
    pane.delegate?.hexPane(
      pane,
      didExtendSelectionTo: HexHit(
        row: row, cell: metrics.cell(at: point.x, in: column), column: column))
  }

  override func mouseUp(with event: NSEvent) {
    scrollingWithDrag?.cancel()
    draggedColumn = nil
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    window?.makeFirstResponder(self)
    return pane.flatMap { $0.delegate?.hexPane($0, menuAt: hit(of: event)) }
  }

  override func keyDown(with event: NSEvent) {
    interpretKeyEvents([event])
  }

  override func moveUp(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: 0, dy: -theme.rowHeight))
  }

  override func moveDown(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: 0, dy: theme.rowHeight))
  }

  /// Left Arrow and Right Arrow take the selection to the column that they point to, which decides
  /// what Copy copies; without one, they scroll.
  override func moveLeft(_ sender: Any?) {
    moveSelection(to: .bytes, orScrollBy: -metrics.byteCellWidth)
  }

  override func moveRight(_ sender: Any?) {
    moveSelection(to: .characters, orScrollBy: metrics.byteCellWidth)
  }

  private func moveSelection(to column: HexColumn, orScrollBy distance: CGFloat) {
    guard let pane, pane.delegate?.hexPane(pane, didMoveSelectionTo: column) != true else { return }
    pane.scroll(by: CGVector(dx: distance, dy: 0))
  }

  override func pageUp(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: 0, dy: theme.rowHeight - visibleRect.height))
  }

  override func pageDown(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: 0, dy: visibleRect.height - theme.rowHeight))
  }

  override func scrollPageUp(_ sender: Any?) {
    pageUp(sender)
  }

  override func scrollPageDown(_ sender: Any?) {
    pageDown(sender)
  }

  override func scrollToBeginningOfDocument(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: 0, dy: -bounds.height))
  }

  override func scrollToEndOfDocument(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: 0, dy: bounds.height))
  }

  /// Command-Up Arrow and Command-Down Arrow go to the ends, as in text; the bytes hold no insertion
  /// point that would go along.
  override func moveToBeginningOfDocument(_ sender: Any?) {
    scrollToBeginningOfDocument(sender)
  }

  override func moveToEndOfDocument(_ sender: Any?) {
    scrollToEndOfDocument(sender)
  }

  // MARK: Selecting with keys

  /// How many rows a page key moves the end of the selection by: those in view but one.
  private var pageRowCount: Int {
    max(Int(visibleRect.height / theme.rowHeight) - 1, 1)
  }

  private func extendSelection(by step: HexSelectionStep) {
    guard let pane else { return }
    pane.delegate?.hexPane(pane, didExtendSelectionBy: step)
  }

  override func moveLeftAndModifySelection(_ sender: Any?) {
    extendSelection(by: .byte(forward: false))
  }

  override func moveRightAndModifySelection(_ sender: Any?) {
    extendSelection(by: .byte(forward: true))
  }

  override func moveUpAndModifySelection(_ sender: Any?) {
    extendSelection(by: .rows(-1))
  }

  override func moveDownAndModifySelection(_ sender: Any?) {
    extendSelection(by: .rows(1))
  }

  override func pageUpAndModifySelection(_ sender: Any?) {
    extendSelection(by: .rows(-pageRowCount))
  }

  override func pageDownAndModifySelection(_ sender: Any?) {
    extendSelection(by: .rows(pageRowCount))
  }

  override func moveToLeftEndOfLineAndModifySelection(_ sender: Any?) {
    extendSelection(by: .rowEnd(forward: false))
  }

  override func moveToRightEndOfLineAndModifySelection(_ sender: Any?) {
    extendSelection(by: .rowEnd(forward: true))
  }

  override func moveToBeginningOfDocumentAndModifySelection(_ sender: Any?) {
    extendSelection(by: .fileEnd(forward: false))
  }

  override func moveToEndOfDocumentAndModifySelection(_ sender: Any?) {
    extendSelection(by: .fileEnd(forward: true))
  }

  // MARK: VoiceOver

  /// The rows in view and the bars between them, in the order in which they stand.
  override func accessibilityChildren() -> [Any]? {
    var elements: [Int: HexRowElement] = [:]
    let children = displayRows(in: visibleRect).compactMap { displayRow -> Any? in
      if let run = grid.displayRows.runIndex(atDisplayRow: displayRow) {
        return pane?.runBar(ofRun: run)
      }
      let element = rowElement(at: grid.displayRows.row(atDisplayRow: displayRow))
      if let element {
        elements[element.row] = element
      }
      return element
    }
    rowElements = elements
    return children
  }

  /// The element of `row`, the same one as long as the row stays in view, or `nil` if its bytes
  /// cannot be read.
  func rowElement(at row: Int) -> HexRowElement? {
    if let element = rowElements[row] { return element }
    guard let text = source?.spokenText(ofRow: row) else { return nil }
    let element = HexRowElement(row: row, text: text, parent: self) { [weak self] in
      self?.screenFrame(ofRow: row) ?? .zero
    }
    rowElements[row] = element
    return element
  }

  /// Where the part of `row` in view stands on the screen; empty for a row out of view.
  private func screenFrame(ofRow row: Int) -> CGRect {
    let displayRow = grid.displayRows.displayRows(ofRows: row..<row + 1).lowerBound
    let shown = rect(ofDisplayRow: displayRow).intersection(visibleRect)
    return shown.isEmpty ? .zero : NSAccessibility.screenRect(fromView: self, rect: shown)
  }
}
