import AppKit

/// The outlines of the changed areas of an image, above the part of the image in view: a
/// rectangle of a double hairline around each area, inside in the color of the side, outside in
/// the background of text, so that one of its edges stands out from any content, and a little
/// away from the area, so that it hides none of its changed pixels.
///
/// The outline of the current change is thicker. Every outline is a pair of layers whose borders
/// the graphics card draws; scrolling and zooming move them and draw nothing anew, and outlines
/// out of view are hidden.
@MainActor
final class ChangeOutlineView: NSView {
  /// The changed areas, in pixels of the image from its top-left corner.
  var areas: [CGRect] = [] {
    didSet {
      guard areas != oldValue else { return }
      makeLayers()
    }
  }

  /// The index of the current change, whose outline is thicker, or `nil`.
  var current: Int? {
    didSet {
      guard current != oldValue else { return }
      placeOutlines()
    }
  }

  /// Where the image lies in the view, at its zoom.
  var imageFrame = CGRect.zero {
    didSet {
      guard imageFrame != oldValue else { return }
      placeOutlines()
    }
  }

  /// The size of the image in pixels, which `imageFrame` shows.
  var pixelSize = CGSize(width: 1, height: 1) {
    didSet {
      guard pixelSize != oldValue else { return }
      placeOutlines()
    }
  }

  /// The color of the inner line, the color of the side.
  var lineColor = NSColor.labelColor {
    didSet { needsDisplay = true }
  }

  /// The width of the inner line: a hairline, or wider with increased contrast.
  var lineWidth: CGFloat = 1 {
    didSet {
      guard lineWidth != oldValue else { return }
      placeOutlines()
    }
  }

  /// The layers of each outline, its halo outside and its line inside, in the order of the areas.
  private var outlineLayers: [(halo: CALayer, line: CALayer)] = []

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    clipsToBounds = true
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  override var wantsUpdateLayer: Bool { true }

  /// The outlines take no clicks; the image below them does.
  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  /// The pane around the outlines speaks for them, with an element for each change.
  override func isAccessibilityElement() -> Bool {
    false
  }

  /// Gives the layers the colors of the appearance in which the view is drawn now.
  override func updateLayer() {
    var line: CGColor?
    var halo: CGColor?
    effectiveAppearance.performAsCurrentDrawingAppearance {
      line = lineColor.cgColor
      halo = NSColor.textBackgroundColor.cgColor
    }
    // AppKit asks again whenever it marks the view, as while the image below scrolls; the
    // layers take the colors only when they change.
    guard let first = outlineLayers.first,
      first.line.borderColor != line || first.halo.borderColor != halo
    else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for layers in outlineLayers {
      layers.line.borderColor = line
      layers.halo.borderColor = halo
    }
    CATransaction.commit()
  }

  override func layout() {
    super.layout()
    placeOutlines()
  }

  /// The rectangle of area `index` in the view, at the zoom of the image.
  func shownRect(of index: Int) -> CGRect {
    let area = areas[index]
    let scaleX = imageFrame.width / max(pixelSize.width, 1)
    let scaleY = imageFrame.height / max(pixelSize.height, 1)
    return CGRect(
      x: imageFrame.minX + area.minX * scaleX, y: imageFrame.minY + area.minY * scaleY,
      width: area.width * scaleX, height: area.height * scaleY)
  }

  /// The indices of the outlines that show, crossing the part of the image in view.
  var shownOutlines: [Int] {
    outlineLayers.indices.filter { !outlineLayers[$0].halo.isHidden }
  }

  /// The width of the inner line of outline `index`: one point more for the current change.
  func lineWidth(of index: Int) -> CGFloat {
    index == current ? lineWidth + Self.currentExtraWidth : lineWidth
  }

  /// The outer edge of the inner line of outline `index` in the view, aligned to the pixels of
  /// the display: as far from its area as the line is wide, and as the distance.
  func lineFrame(of index: Int) -> CGRect {
    let outset = Self.distance + lineWidth(of: index)
    return backingAlignedRect(
      shownRect(of: index).insetBy(dx: -outset, dy: -outset), options: .alignAllEdgesNearest)
  }

  /// Makes a pair of layers for each area, in place of the ones before.
  private func makeLayers() {
    for layers in outlineLayers {
      layers.halo.removeFromSuperlayer()
      layers.line.removeFromSuperlayer()
    }
    outlineLayers = areas.map { _ in
      let halo = CALayer()
      halo.borderWidth = Self.haloWidth
      let line = CALayer()
      return (halo, line)
    }
    for layers in outlineLayers {
      layer?.addSublayer(layers.halo)
      layer?.addSublayer(layers.line)
    }
    needsDisplay = true
    placeOutlines()
  }

  /// Puts each outline around its area as the image lies in view, aligned to the pixels of the
  /// display, and hides the outlines out of view, without animation.
  private func placeOutlines() {
    guard !outlineLayers.isEmpty else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, layers) in outlineLayers.enumerated() {
      let width = lineWidth(of: index)
      let line = lineFrame(of: index)
      let halo = line.insetBy(dx: -Self.haloWidth, dy: -Self.haloWidth)
      let isShown = halo.intersects(bounds)
      layers.halo.isHidden = !isShown
      layers.line.isHidden = !isShown
      guard isShown else { continue }
      layers.line.frame = line
      layers.line.borderWidth = width
      layers.halo.frame = halo
    }
    CATransaction.commit()
  }

  private static let distance = WindowMetrics.changeOutlineDistance
  private static let haloWidth = WindowMetrics.changeOutlineHaloWidth
  private static let currentExtraWidth = WindowMetrics.currentChangeOutlineExtraWidth
}
