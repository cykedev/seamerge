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
    gridDidChange()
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
    let dirtyRect = dirtyRect.intersection(bounds)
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

  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    let index = Int(
      (convert(event.locationInWindow, from: nil).y / theme.rowHeight).rounded(.down))
    guard index >= 0, index < grid.displayRows.count,
      grid.displayRows.runIndex(atDisplayRow: index) == nil
    else { return }
    pane?.rowWasClicked(grid.displayRows.row(atDisplayRow: index))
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

  override func moveLeft(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: -metrics.byteCellWidth, dy: 0))
  }

  override func moveRight(_ sender: Any?) {
    pane?.scroll(by: CGVector(dx: metrics.byteCellWidth, dy: 0))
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

  // MARK: VoiceOver

  /// The changes in view, each named, where they stand on the screen.
  override func accessibilityChildren() -> [Any]? {
    guard let source else { return nil }
    let displayRows = displayRows(in: visibleRect)
    guard let first = displayRows.first, let last = displayRows.last else { return nil }
    let rows =
      grid.displayRows.row(atDisplayRow: first)..<grid.displayRows.row(
        atDisplayRow: last) + 1
    return source.changes(inRows: rows).map { change in
      let shown = grid.displayRows.displayRows(ofRows: change.rows)
      let frame = rect(ofDisplayRow: shown.lowerBound)
        .union(rect(ofDisplayRow: shown.upperBound - 1)).intersection(visibleRect)
      return NSAccessibilityElement.element(
        withRole: .staticText, frame: NSAccessibility.screenRect(fromView: self, rect: frame),
        label: change.name, parent: self)
    }
  }
}
