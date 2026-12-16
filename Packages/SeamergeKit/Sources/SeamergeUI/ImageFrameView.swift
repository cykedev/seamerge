import AppKit

/// The document view of an image pane: the frame that the image lies in, one point per pixel,
/// which the scroll view around it magnifies and scrolls.
///
/// The frame is the image's own size, or, while the images of a window show together, the frame
/// they share, as wide as the widest and as tall as the tallest of them, so that all scroll and
/// zoom alike and each lies in it where the alignment puts it.
@MainActor
final class ImageFrameView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layerContentsRedrawPolicy = .never
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  /// The view is a frame; the pane around it speaks for the image.
  override func isAccessibilityElement() -> Bool {
    false
  }
}
