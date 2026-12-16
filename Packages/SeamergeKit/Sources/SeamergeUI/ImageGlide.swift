import AppKit

/// The short glide of the image panes to a change they jump to: the zoom grows or shrinks by the
/// same factor in every frame while the middle of the view moves in a straight line, easing in
/// and out, so that the eye can follow where the change lies.
///
/// The display of the panes paces the frames. Where the user asks for less motion, or the window
/// does not show, the panes cut to the change instead.
@MainActor
final class ImageGlide: NSObject {
  /// A place of the panes: their zoom and the pixel of the image in their middle.
  struct Place: Equatable {
    /// How many points of the pane one pixel of the image takes.
    var magnification: CGFloat

    /// The pixel of the image in the middle of the pane.
    var center: CGPoint
  }

  /// Where the glide starts.
  let start: Place

  /// Where the glide ends.
  let end: Place

  private let show: (Place) -> Void
  private var displayLink: CADisplayLink?
  private var startTime: CFTimeInterval?

  /// Creates the glide from `start` to `end`, paced by the display of `view`, which hands each
  /// place on the way to `show`.
  init(from start: Place, to end: Place, pacedBy view: NSView, show: @escaping (Place) -> Void) {
    self.start = start
    self.end = end
    self.show = show
    super.init()
    let displayLink = view.displayLink(target: self, selector: #selector(step(_:)))
    displayLink.add(to: .main, forMode: .common)
    self.displayLink = displayLink
  }

  /// Whether the glide is still on its way.
  var isGliding: Bool {
    displayLink != nil
  }

  /// Shows the end at once and stops, as when another command takes over.
  func finish() {
    guard isGliding else { return }
    stop()
    show(end)
  }

  /// Stops where the glide is, as when the user scrolls or zooms meanwhile.
  func stop() {
    displayLink?.invalidate()
    displayLink = nil
  }

  @objc private func step(_ displayLink: CADisplayLink) {
    let startTime = self.startTime ?? displayLink.timestamp
    self.startTime = startTime
    let progress = min((displayLink.targetTimestamp - startTime) / Self.duration, 1)
    guard progress < 1 else {
      finish()
      return
    }
    show(Self.place(from: start, to: end, at: progress))
  }

  /// The place `progress` of the way from `start` to `end`, from 0 to 1, eased in and out: the
  /// zoom changes by the same factor in equal steps of the way, the middle in a straight line.
  nonisolated static func place(from start: Place, to end: Place, at progress: CGFloat) -> Place {
    let eased = progress * progress * (3 - 2 * progress)
    let magnification =
      start.magnification * pow(end.magnification / start.magnification, eased)
    return Place(
      magnification: magnification,
      center: CGPoint(
        x: start.center.x + (end.center.x - start.center.x) * eased,
        y: start.center.y + (end.center.y - start.center.y) * eased))
  }

  /// How long the panes glide to a change.
  static let duration: CFTimeInterval = 0.25
}
