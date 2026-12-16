import AppKit
import ImageCompare

/// What shows above an image where it changed: on the image that shows the changes, a
/// translucent overlay over exactly the changed pixels, faint where a pixel changed slightly and
/// strong where it changed much (``ChangeMask``), and a dot on each
/// changed area too small to find at the zoom, in place of its overlay; on every image of the
/// changes, while the spotlight is on, a faint shade over the image with a softly rounded opening
/// over each change, and a fine rim in the accent color around the current one.
///
/// The shade lies over the image alone, never over the empty room around it. The base of a
/// merge, which has no changes of its own, takes the same shade with an opening over each area
/// that a side changed in it (``litAreas``).
///
/// The overlays are drawn for each step of the zoom, away from the main actor, on a grid of one
/// square per pixel from the actual size on and coarser below it (``MaskGrid``), so that a single
/// changed pixel stays visible however far the image is zoomed out. Scrolling and zooming move
/// layers and draw nothing anew; overlays and dots out of view are hidden.
@MainActor
final class ChangeHighlightView: NSView {
  /// The changed pixels, area by area, or `nil` while there are none.
  var pixels: ChangedPixels? {
    didSet {
      guard pixels != oldValue else { return }
      makeLayers()
    }
  }

  /// The changed areas, in pixels of the image from its top-left corner.
  private(set) var areas: [CGRect] = []

  /// Areas that the spotlight lights without being changes of this image, in pixels of the image
  /// from its top-left corner: on the base of a merge, the areas that either side changed in it,
  /// so that the base shows under the same light as the sides.
  var litAreas: [CGRect] = [] {
    didSet {
      guard litAreas != oldValue else { return }
      placeSpotlight(fadingIn: false)
    }
  }

  /// The index of the current change, which a rim marks, or `nil`.
  var current: Int? {
    didSet {
      guard current != oldValue else { return }
      placeSpotlight(fadingIn: true)
    }
  }

  /// Whether the spotlight shows: the shade with an opening over each change and the rim around
  /// the current one; without it, the image shows as it is.
  var showsSpotlight = true {
    didSet {
      guard showsSpotlight != oldValue else { return }
      placeSpotlight(fadingIn: showsSpotlight)
    }
  }

  /// Where the image lies in the view, at its zoom.
  var imageFrame = CGRect.zero {
    didSet {
      guard imageFrame != oldValue else { return }
      placeLayers()
      updateMasks()
    }
  }

  /// The size of the image in pixels, which `imageFrame` shows.
  var pixelSize = CGSize(width: 1, height: 1) {
    didSet {
      guard pixelSize != oldValue else { return }
      placeLayers()
      updateMasks()
    }
  }

  /// Whether the image shows the overlay and the dots of its changes, as the newer image of a
  /// comparison and each side of a merge do, or only the light around the current change.
  var showsOverlay = true {
    didSet {
      guard showsOverlay != oldValue else { return }
      placeLayers()
      updateMasks()
    }
  }

  /// The color of the overlay and of the dots.
  var overlayColor = NSColor.magenta {
    didSet { needsDisplay = true }
  }

  /// How much of its color the overlay lays over a changed pixel, by how much it changed.
  var overlayOpacity = OverlayOpacity.standard {
    didSet {
      guard overlayOpacity != oldValue else { return }
      redrawMasks()
    }
  }

  /// The shade over the image around the changes.
  var shade = NSColor.black.withAlphaComponent(0.25) {
    didSet { needsDisplay = true }
  }

  /// The rim around the current change.
  var rim = NSColor.controlAccentColor {
    didSet { needsDisplay = true }
  }

  /// The ring around the dots, in the background of text.
  var halo = NSColor.textBackgroundColor {
    didSet { needsDisplay = true }
  }

  /// Whether the spotlight and the rim fade in when they appear.
  var fadesIn = true

  /// The pixels of the display per point, which set how fine the overlays are drawn.
  var backingScale: CGFloat = 2 {
    didSet {
      guard backingScale != oldValue else { return }
      updateMasks()
    }
  }

  /// The grid the overlays are drawn on for the zoom, as last asked for; `nil` before any.
  private(set) var maskGrid: MaskGrid?

  /// The color of a square of the overlay, red, green and blue in sRGB, or `nil` before the view
  /// is drawn.
  private var maskColor: [UInt8]?

  /// The layers of each area: its overlay, whose contents come with the grid of the zoom, and its
  /// dot.
  private var areaLayers: [(mask: CALayer, dot: CALayer)] = []

  /// The overlays of the areas as they show, or `nil` where one is still being drawn.
  private var masks: [ChangeMask?] = []

  /// The shade around the changes.
  private let shadeLayer = CAShapeLayer()

  /// The rim around the current change: a soft glow under a fine line.
  private let rimGlowLayer = CAShapeLayer()
  private let rimLineLayer = CAShapeLayer()

  /// The openings in the shade, in the view, as last placed.
  private(set) var spotlightOpenings: [CGRect] = []

  private var drawing: Task<Void, Never>?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    clipsToBounds = true
    shadeLayer.isHidden = true
    shadeLayer.zPosition = 1
    layer?.addSublayer(shadeLayer)
    for (rimLayer, width) in [
      (rimGlowLayer, WindowMetrics.currentChangeRimGlowWidth),
      (rimLineLayer, WindowMetrics.currentChangeRimWidth),
    ] {
      rimLayer.fillColor = nil
      rimLayer.lineWidth = width
      rimLayer.isHidden = true
      rimLayer.zPosition = 2
      layer?.addSublayer(rimLayer)
    }
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  override var wantsUpdateLayer: Bool { true }

  /// The highlights take no clicks; the image below them does.
  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  /// The pane around the highlights speaks for them, with an element for each change.
  override func isAccessibilityElement() -> Bool {
    false
  }

  /// Gives the layers the colors of the appearance in which the view is drawn now, and draws the
  /// overlays anew if their color changed.
  override func updateLayer() {
    var change: CGColor?
    var shadeColor: CGColor?
    var haloColor: CGColor?
    var rimColor: CGColor?
    effectiveAppearance.performAsCurrentDrawingAppearance {
      change = overlayColor.cgColor
      shadeColor = shade.cgColor
      haloColor = halo.cgColor
      rimColor = rim.cgColor
    }
    let color = Self.rgb(change)
    if color != maskColor {
      maskColor = color
      redrawMasks()
    }
    // AppKit asks again whenever it marks the view, as while the image below scrolls; the
    // layers take the colors only when they change.
    guard
      shadeLayer.fillColor != shadeColor || areaLayers.first?.dot.backgroundColor != change
        || areaLayers.first?.dot.borderColor != haloColor || rimLineLayer.strokeColor != rimColor
    else { return }
    withoutAnimation {
      shadeLayer.fillColor = shadeColor
      rimLineLayer.strokeColor = rimColor
      rimGlowLayer.strokeColor = rimColor?.copy(alpha: Self.rimGlowAlpha)
      for layers in areaLayers {
        layers.dot.backgroundColor = change
        layers.dot.borderColor = haloColor
      }
    }
  }

  override func layout() {
    super.layout()
    placeLayers()
  }

  /// Stops drawing overlays, as the pane goes away.
  func close() {
    drawing?.cancel()
  }

  /// The rectangle of area `index` in the view, at the zoom of the image.
  func shownRect(of index: Int) -> CGRect {
    shownRect(ofArea: areas[index])
  }

  /// The rectangle of `area`, in pixels of the image, in the view, at the zoom of the image.
  private func shownRect(ofArea area: CGRect) -> CGRect {
    let scaleX = imageFrame.width / max(pixelSize.width, 1)
    let scaleY = imageFrame.height / max(pixelSize.height, 1)
    return CGRect(
      x: imageFrame.minX + area.minX * scaleX, y: imageFrame.minY + area.minY * scaleY,
      width: area.width * scaleX, height: area.height * scaleY)
  }

  /// Whether area `index` is marked with a dot: smaller at the zoom than its pixels can be found
  /// by.
  func showsDot(of index: Int) -> Bool {
    let shown = shownRect(of: index)
    return max(shown.width, shown.height) < WindowMetrics.changeDotThreshold
  }

  /// The indices of the overlays that show, crossing the part of the image in view.
  var shownMasks: [Int] {
    areaLayers.indices.filter { !areaLayers[$0].mask.isHidden }
  }

  /// The indices of the dots that show.
  var shownDots: [Int] {
    areaLayers.indices.filter { !areaLayers[$0].dot.isHidden }
  }

  /// The rim around the current change, in the view, or `nil` while none shows.
  var rimFrame: CGRect? {
    guard let current, areas.indices.contains(current), !rimLineLayer.isHidden else {
      return nil
    }
    return lightRect(of: current)
  }

  /// Whether the rim around the current change is fading in.
  var isRimFadingIn: Bool {
    rimLineLayer.animation(forKey: "fade") != nil
  }

  /// Whether the shade of the spotlight shows.
  var showsShade: Bool {
    !shadeLayer.isHidden
  }

  /// The overlay of area `index` as it shows, or `nil` while it is being drawn.
  func mask(of index: Int) -> ChangeMask? {
    masks.indices.contains(index) ? masks[index] : nil
  }

  /// The layers of the overlays and dots, in the order of the areas.
  var areaSublayers: [CALayer] {
    areaLayers.flatMap { [$0.mask, $0.dot] }
  }

  /// Makes the layers of each area, in place of the ones before, and draws their overlays.
  private func makeLayers() {
    drawing?.cancel()
    for layers in areaLayers {
      layers.mask.removeFromSuperlayer()
      layers.dot.removeFromSuperlayer()
    }
    areas = pixels?.rects.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) } ?? []
    areaLayers = areas.map { _ in
      let mask = CALayer()
      // Each square of the overlay covers its pixels with sharp edges at every zoom.
      mask.magnificationFilter = .nearest
      mask.minificationFilter = .nearest
      mask.contentsGravity = .resize
      let dot = CALayer()
      dot.cornerRadius = WindowMetrics.changeDotDiameter / 2 + WindowMetrics.changeDotHaloWidth
      dot.borderWidth = WindowMetrics.changeDotHaloWidth
      dot.zPosition = 2
      return (mask, dot)
    }
    for layers in areaLayers {
      layer?.addSublayer(layers.mask)
      layer?.addSublayer(layers.dot)
    }
    maskGrid = nil
    masks = areas.map { _ in nil }
    needsDisplay = true
    placeLayers()
    updateMasks()
  }

  /// Draws the overlays anew where the zoom needs a finer or a coarser grid than the one they show.
  private func updateMasks() {
    guard pixels != nil, showsOverlay, imageFrame.width > 0 else { return }
    let grid = MaskGrid(
      displayPixelsPerPixel: imageFrame.width / max(pixelSize.width, 1) * backingScale)
    guard grid != maskGrid else { return }
    maskGrid = grid
    redrawMasks()
  }

  /// Draws the overlays on ``maskGrid`` in ``maskColor`` at ``overlayOpacity``, away from the main
  /// actor, one area
  /// after the other; each takes the place of the one before as soon as it is drawn, so that the
  /// overlays of two grids never take memory at once beyond the one area being drawn.
  private func redrawMasks() {
    guard let pixels, let maskColor, let maskGrid, showsOverlay else { return }
    let opacity = overlayOpacity
    drawing?.cancel()
    drawing = Task { [weak self] in
      // One grid for all areas, so that together they stay within the budget of the overlay.
      let bounded = maskGrid.bounded(for: pixels.rects)
      for index in pixels.areas.indices {
        let made = await Self.mask(
          of: pixels, area: index, on: bounded, color: maskColor, opacity: opacity)
        guard !Task.isCancelled, let self, self.pixels == pixels, self.maskGrid == maskGrid,
          self.maskColor == maskColor, overlayOpacity == opacity, masks.indices.contains(index)
        else { return }
        masks[index] = made
        withoutAnimation {
          areaLayers[index].mask.contents = made?.image
        }
        placeLayers()
      }
    }
  }

  /// Waits until the overlays show on the grid the zoom needs.
  func waitForMasks() async {
    while let task = drawing {
      await task.value
      if task == drawing { return }
    }
  }

  /// `color` as red, green and blue in sRGB, or `nil` while the color is unknown.
  private static func rgb(_ color: CGColor?) -> [UInt8]? {
    guard
      let components = color?.converted(to: sRGB, intent: .defaultIntent, options: nil)?
        .components, components.count >= 3
    else { return nil }
    return components.prefix(3).map { UInt8((min(max($0, 0), 1) * 255).rounded()) }
  }

  private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  /// The overlay of area `index` of `pixels` on `grid` in `color` at `opacity`.
  @concurrent
  private static func mask(
    of pixels: ChangedPixels, area index: Int, on grid: MaskGrid, color: [UInt8],
    opacity: OverlayOpacity
  ) async -> ChangeMask? {
    ChangeMask.make(of: pixels, area: index, on: grid, color: color, opacity: opacity)
  }

  /// Puts each overlay and dot on its area as the image lies in view, hides those out of view, and
  /// moves the light with the current change, without animation.
  private func placeLayers() {
    withoutAnimation {
      let scaleX = imageFrame.width / max(pixelSize.width, 1)
      let scaleY = imageFrame.height / max(pixelSize.height, 1)
      for (index, layers) in areaLayers.enumerated() {
        let shown = shownRect(of: index)
        let isInView =
          showsOverlay && shown.insetBy(dx: -dotReach, dy: -dotReach).intersects(bounds)
        let showsDot = isInView && showsDot(of: index)
        layers.dot.isHidden = !showsDot
        if showsDot {
          let side = WindowMetrics.changeDotDiameter + 2 * WindowMetrics.changeDotHaloWidth
          layers.dot.frame = backingAlignedRect(
            CGRect(x: shown.midX - side / 2, y: shown.midY - side / 2, width: side, height: side),
            options: .alignAllEdgesNearest)
        }
        let mask = masks.indices.contains(index) ? masks[index] : nil
        // A dot stands for the overlay until the zoom makes the change large enough to see.
        layers.mask.isHidden = !isInView || showsDot || mask == nil
        guard let mask, !layers.mask.isHidden else { continue }
        layers.mask.frame = CGRect(
          x: imageFrame.minX + mask.frame.minX * scaleX,
          y: imageFrame.minY + mask.frame.minY * scaleY,
          width: mask.frame.width * scaleX, height: mask.frame.height * scaleY)
      }
    }
    placeSpotlight(fadingIn: false)
  }

  /// How far beyond its area a dot reaches.
  private var dotReach: CGFloat {
    WindowMetrics.changeDotDiameter / 2 + WindowMetrics.changeDotHaloWidth
  }

  /// The opening in the shade around change `index`: its area, or its dot, with room around.
  private func lightRect(of index: Int) -> CGRect {
    var shown = shownRect(of: index)
    if showsOverlay, showsDot(of: index) {
      shown = shown.insetBy(
        dx: min(shown.width / 2 - dotReach, 0), dy: min(shown.height / 2 - dotReach, 0))
    }
    return opening(around: shown)
  }

  /// The opening in the shade around `area`, a lit area in pixels of the image, with room around.
  private func lightRect(ofArea area: CGRect) -> CGRect {
    opening(around: shownRect(ofArea: area))
  }

  /// The opening in the shade around `shown`, a rectangle in the view, with room around, on
  /// pixels of the display.
  private func opening(around shown: CGRect) -> CGRect {
    let padding = WindowMetrics.currentChangePadding
    return backingAlignedRect(
      shown.insetBy(dx: -padding, dy: -padding), options: .alignAllEdgesNearest)
  }

  /// The part of the view that the shade covers while it shows: the image, as far as it is in
  /// view.
  var shadedRect: CGRect {
    imageFrame.intersection(bounds)
  }

  /// Lays the shade over the image, as far as it shows in the view, with a rounded opening over
  /// each change and each lit area in view, and the rim around the current change, or takes them
  /// away while the spotlight is off or there is nothing to light; with `fadingIn`, the rim, and
  /// the shade if it was hidden, fade in unless ``fadesIn`` is off.
  ///
  /// The empty room around the image stays as it is, so that a small image is not framed by
  /// shade and the panes of a window look alike whatever their images.
  ///
  /// Openings that touch make one, so their overlap is not shaded twice; there are at most as
  /// many as there are areas, 50 for each image compared, whatever the size of the image.
  private func placeSpotlight(fadingIn: Bool) {
    let shadedRect = shadedRect
    guard showsSpotlight, !areas.isEmpty || !litAreas.isEmpty, !shadedRect.isEmpty else {
      spotlightOpenings = []
      withoutAnimation {
        shadeLayer.isHidden = true
        rimGlowLayer.isHidden = true
        rimLineLayer.isHidden = true
      }
      return
    }
    spotlightOpenings = (areas.indices.map(lightRect) + litAreas.map(lightRect(ofArea:)))
      .filter { $0.intersects(shadedRect) }
    let openings = CGMutablePath()
    for opening in spotlightOpenings {
      let radius = Self.cornerRadius(of: opening)
      openings.addRoundedRect(in: opening, cornerWidth: radius, cornerHeight: radius)
    }
    let shaded = CGPath(rect: shadedRect, transform: nil).subtracting(openings)
    let wasHidden = shadeLayer.isHidden
    var rimPath: CGPath?
    if let current, areas.indices.contains(current) {
      let light = lightRect(of: current)
      let radius = Self.cornerRadius(of: light)
      rimPath = CGPath(
        roundedRect: light, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    withoutAnimation {
      shadeLayer.frame = bounds
      shadeLayer.path = shaded
      shadeLayer.isHidden = false
      for rimLayer in [rimGlowLayer, rimLineLayer] {
        rimLayer.frame = bounds
        rimLayer.path = rimPath
        rimLayer.isHidden = rimPath == nil
      }
    }
    guard fadingIn, fadesIn else { return }
    var fading = rimPath == nil ? [] : [rimGlowLayer, rimLineLayer]
    if wasHidden {
      fading.append(shadeLayer)
    }
    for layer in fading {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = Self.fadeDuration
      layer.add(fade, forKey: "fade")
    }
  }

  /// The radius of the corners of `opening`: soft, but no more than half its sides.
  private static func cornerRadius(of opening: CGRect) -> CGFloat {
    min(WindowMetrics.currentChangeCornerRadius, opening.width / 2, opening.height / 2)
  }

  /// Changes the layers without the implicit animations of Core Animation.
  private func withoutAnimation(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
  }

  /// How long the spotlight and the rim fade in.
  private static let fadeDuration: CFTimeInterval = 0.2

  /// How strong the glow of the rim is, against its line.
  private static let rimGlowAlpha: CGFloat = 0.35
}
