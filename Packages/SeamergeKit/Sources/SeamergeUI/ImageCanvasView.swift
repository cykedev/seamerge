import AppKit

/// The document view of an image pane: the image laid out one point per pixel, its top-left
/// corner at the origin, which the scroll view around it magnifies.
///
/// The view draws nothing itself; its layer shows the rendition of the image, scaled to the
/// view, so that zooming and scrolling move pixels on the graphics card and draw nothing anew.
@MainActor
final class ImageCanvasView: NSView {
  /// Creates the view for an image of `pixelSize` pixels.
  init(pixelSize: CGSize) {
    super.init(frame: CGRect(origin: .zero, size: pixelSize))
    wantsLayer = true
    layerContentsRedrawPolicy = .never
    layer?.contentsGravity = .resize
    layer?.minificationFilter = .trilinear
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  /// Shows `image`, scaled to the view.
  func show(_ image: CGImage) {
    layer?.contents = image
  }

  /// Whether the pixels of the image are drawn sharp, as at Actual Size and larger, rather than
  /// smoothed.
  var showsSharpPixels = false {
    didSet {
      guard showsSharpPixels != oldValue else { return }
      layer?.magnificationFilter = showsSharpPixels ? .nearest : .linear
    }
  }

  /// The view is a picture; the pane around it speaks for it.
  override func isAccessibilityElement() -> Bool {
    false
  }
}
