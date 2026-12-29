import AppKit

/// The place at the top of the view of a pane, which goes along with its line while the text
/// changes above it, so that the pane can bring it back to the top.
struct HeldPlace {
  /// Where the line starts in the text.
  private(set) var lineStart: Int

  /// How far down the line the top of the view passes, as a fraction of its height.
  let fraction: Double

  /// Moves the place along with `edits`, each in the text that the edits before it left.
  ///
  /// A line whose start is replaced goes on where the new text starts.
  mutating func follow(_ edits: [PaneEdit]) {
    for edit in edits where edit.range.lowerBound < lineStart {
      let length = edit.text.utf16.count
      lineStart =
        edit.range.upperBound <= lineStart
        ? lineStart + length - edit.range.count : edit.range.lowerBound + length
    }
  }
}

extension PaneView {
  /// The place at the top of the view.
  var placeAtTheTop: HeldPlace {
    let position = displayRows.rowPosition(ofLine: Double(clipView.bounds.minY / rowHeight))
    let row = min(max(Int(position), 0), textView.grid.rowCount - 1)
    return HeldPlace(
      lineStart: textView.grid.offsets(ofRow: row).lowerBound, fraction: position - Double(row))
  }

  /// Scrolls `place` to the top of the view, or as near to it as the text allows; the panes
  /// coupled with this one follow.
  func scrollToTheTop(_ place: HeldPlace) {
    fitTextViewHeight()
    let row = textView.grid.row(containingOffset: min(place.lineStart, textView.grid.textLength))
    let y = CGFloat(displayRows.linePosition(ofRow: Double(row) + place.fraction)) * rowHeight
    // A place that is there already stays to the fraction of a point.
    guard abs(y - clipView.bounds.minY) >= 0.01 else { return }
    scroll(
      to: CGPoint(x: clipView.bounds.minX, y: min(max(y.rounded(), 0), verticalScrollRange)))
  }
}
