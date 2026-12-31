import AppKit

/// What the views of a text view that hold its lines drew when they were last displayed.
///
/// On the screen, TextKit draws each line into a view of its own, whose layer keeps the drawing
/// until it is marked as needing display. A picture made for a test draws every view anew and
/// shows nothing of a line that was forgotten.
@MainActor
struct KeptDrawings {
  /// The drawing of each view, with the view, so that no other takes its place in memory.
  private var drawings: [ObjectIdentifier: (view: NSView, drawing: Data)] = [:]

  /// Displays the views within `textView`, and returns the frames of those that would go on
  /// showing what they drew before, although they draw something else now.
  ///
  /// - Precondition: The window of the view is on the screen.
  mutating func forgottenFrames(in textView: NSTextView) -> [CGRect] {
    textView.layoutSubtreeIfNeeded()
    let views = Self.lineViews(in: textView)
    let kept = views.filter { $0.layer?.needsDisplay() == false }
    let new = views.map { ($0, Self.drawing(of: $0)) }
    let forgotten = new.filter { view, drawing in
      guard kept.contains(view), let last = drawings[ObjectIdentifier(view)] else { return false }
      return last.drawing != drawing
    }
    for view in views {
      view.layer?.displayIfNeeded()
    }
    drawings = Dictionary(
      uniqueKeysWithValues: new.map { (ObjectIdentifier($0), (view: $0, drawing: $1)) })
    return forgotten.map(\.0.frame)
  }

  /// The views within `view` that hold no others, without those that draw the insertion point.
  private static func lineViews(in view: NSView) -> [NSView] {
    view.subviews.flatMap { subview -> [NSView] in
      if subview is NSTextInsertionIndicator { return [] }
      return subview.subviews.isEmpty ? [subview] : lineViews(in: subview)
    }
  }

  private static func drawing(of view: NSView) -> Data {
    guard !view.bounds.isEmpty,
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
    else { return Data() }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let bytes = bitmap.bitmapData else { return Data() }
    return Data(bytes: bytes, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
  }
}
