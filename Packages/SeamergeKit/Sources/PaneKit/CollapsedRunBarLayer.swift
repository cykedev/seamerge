import AppKit

/// The layer above the text and the gutter of a pane that holds the bars of collapsed runs and
/// lets every other click through to the views below.
final class CollapsedRunBarLayer: NSView {
  /// The bars of the runs in view, by the index of their run.
  private(set) var bars: [Int: CollapsedRunBar] = [:]

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    // A bar partly below the visible text, where a scroller may lie, shows only the part above
    // it.
    clipsToBounds = true
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    return hit === self ? nil : hit
  }

  /// Shows a bar across the layer for each collapsed run of `displayRows` within `visible`, the
  /// visible part of the rows, each `rowHeight` high, with its symbol `contentInset` from the
  /// leading edge, and removes the bars of runs out of view; `makeBar` makes the bar of a run
  /// that comes into view.
  func placeBars(
    of displayRows: DisplayRows, in visible: CGRect, rowHeight: CGFloat, contentInset: CGFloat,
    makeBar: (Int) -> CollapsedRunBar
  ) {
    let first = displayRows.displayRow(atLine: Int((visible.minY / rowHeight).rounded(.down)))
    let endLine = Int((visible.maxY / rowHeight).rounded(.up))
    let end = endLine > 0 ? displayRows.displayRow(atLine: endLine - 1) + 1 : 0
    let indices = displayRows.runIndices(withBarsIn: first..<max(first, end))
    for (index, bar) in bars where !indices.contains(index) {
      bar.removeFromSuperview()
      bars[index] = nil
    }
    for index in indices {
      let bar = bars[index] ?? add(makeBar(index), at: index)
      bar.contentInset = contentInset
      bar.frame = CGRect(
        x: 0,
        y: CGFloat(displayRows.firstLine(ofDisplayRow: displayRows.barRow(ofRun: index)))
          * rowHeight - visible.minY,
        width: frame.width, height: rowHeight)
    }
  }

  /// Removes every bar, for runs that changed.
  func removeBars() {
    for bar in bars.values {
      bar.removeFromSuperview()
    }
    bars.removeAll()
  }

  private func add(_ bar: CollapsedRunBar, at index: Int) -> CollapsedRunBar {
    addSubview(bar)
    bars[index] = bar
    return bar
  }
}
