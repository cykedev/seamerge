import AppKit

/// The quiet checkerboard behind an image that shows where the image is transparent: squares of
/// a system gray on the background of text, the same size at every zoom.
///
/// The view covers the room of the image in its pane; the squares fill the part of it where the
/// image lies, starting at the top-left corner of the image, so that they move with the image
/// as it scrolls. They are a pattern of two squares by two, made once for the appearance and the
/// scale of the display; scrolling moves its layers and draws nothing.
@MainActor
final class CheckerboardView: NSView {
  /// The colors of the squares.
  var colors: ImageColors {
    didSet { needsDisplay = true }
  }

  /// Where the image lies in the view, at its zoom.
  var imageFrame = CGRect.zero {
    didSet {
      guard imageFrame != oldValue else { return }
      placePattern()
    }
  }

  /// The colors and the scale the pattern was made in, which a call to make it with the same
  /// leaves as it is.
  private var patternKey: [CGFloat] = []

  /// The layer that shows the pattern where the image lies in view.
  private let imageLayer = CALayer()

  /// The layer the pattern fills, two periods of the pattern larger than the image layer on
  /// each side, so that moving it by less than a period keeps that layer covered.
  let patternLayer = CALayer()

  init(colors: ImageColors) {
    self.colors = colors
    super.init(frame: .zero)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    clipsToBounds = true
    imageLayer.masksToBounds = true
    imageLayer.addSublayer(patternLayer)
    layer?.addSublayer(imageLayer)
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  override var wantsUpdateLayer: Bool { true }

  /// Makes the pattern in the colors of the appearance, at the scale of the display, once for
  /// each appearance, colors and display.
  override func updateLayer() {
    let side = WindowMetrics.checkerboardSquareSide
    var background = NSColor.textBackgroundColor
    var square = NSColor.textBackgroundColor
    effectiveAppearance.performAsCurrentDrawingAppearance {
      background = colors.checkerboardBackground.usingColorSpace(.sRGB) ?? background
      square = colors.checkerboardSquare.usingColorSpace(.sRGB) ?? square
    }
    let scale = window?.backingScaleFactor ?? 2
    let key =
      [scale]
      + [background, square].flatMap { color in
        [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
      }
    // AppKit asks again whenever it marks the view, such as while the image scrolls; the
    // pattern is made only when it would look different.
    guard key != patternKey else { return }
    patternKey = key
    let pixels = Int((side * 2 * scale).rounded())
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { return }
    bitmap.size = CGSize(width: side * 2, height: side * 2)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    background.setFill()
    CGRect(x: 0, y: 0, width: side * 2, height: side * 2).fill()
    square.setFill()
    CGRect(x: side, y: 0, width: side, height: side).fill()
    CGRect(x: 0, y: side, width: side, height: side).fill()
    NSGraphicsContext.restoreGraphicsState()
    let tile = NSImage(size: bitmap.size)
    tile.addRepresentation(bitmap)
    patternLayer.backgroundColor = NSColor(patternImage: tile).cgColor
  }

  override func layout() {
    super.layout()
    placePattern()
  }

  /// Puts the pattern where the image lies in view, so that a dark square starts one square
  /// right of the top-left corner of the image, without animation.
  private func placePattern() {
    let period = WindowMetrics.checkerboardSquareSide * 2
    let shown = imageFrame.intersection(bounds)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.frame = shown.isNull ? .zero : shown
    if !shown.isNull {
      let phase = CGPoint(
        x: (imageFrame.minX - shown.minX).truncatingRemainder(dividingBy: period),
        y: (imageFrame.minY - shown.minY).truncatingRemainder(dividingBy: period))
      // Whole periods, so that the squares fall the same whichever corner the pattern starts at.
      patternLayer.frame = CGRect(
        x: phase.x - 2 * period, y: phase.y - 2 * period,
        width: ((shown.width / period).rounded(.up) + 4) * period,
        height: ((shown.height / period).rounded(.up) + 4) * period)
    }
    CATransaction.commit()
  }

  override func isAccessibilityElement() -> Bool {
    false
  }
}
