import AppKit
import ImageCompare

/// A small picture of the whole image in the top-right corner of its pane, while the image is
/// zoomed beyond the pane: the part in view framed by a line and the rest shaded, and a mark on
/// each change while the window highlights them; a click or a drag moves the part in view there.
///
/// It appears whenever the image scrolls or zooms, or the pointer moves over the pane, and fades
/// out after a moment of rest, as the overlay scrollers of the system do; it stays while the
/// pointer is over it, and with the scrollers always shown. Resting, it takes neither clicks, nor
/// the cursor, nor a help tag, so that the corner of the image below it belongs to the image. It
/// stands in the bottom-right corner instead while the current change lies below the top-right
/// one. With less motion, it appears and disappears at once.
///
/// VoiceOver passes over it: the scrollers of the pane tell where the part in view lies and move
/// it, the zoom of the pane is its value, and its rotor leads to each change. The navigator
/// repeats that for the eye; an element of its own would only say it twice.
@MainActor
final class ImageNavigatorView: NSView {
  /// The pane whose image the navigator shows and moves; the navigator does not retain it.
  weak var pane: ImagePaneView?

  /// Whether the window shows the navigator of this pane here: one for panes that show
  /// together, one for each pane that zooms on its own.
  var isAllowed = false {
    didSet {
      guard isAllowed != oldValue else { return }
      update()
    }
  }

  /// Whether the navigator shows now or is fading in, rather than resting out of sight.
  private(set) var isShowing = false {
    didSet {
      guard isShowing != oldValue else { return }
      // Resting, the cursor and the help tag belong to the image below.
      toolTip = isShowing ? Self.help : nil
      window?.invalidateCursorRects(for: self)
    }
  }

  /// The rest after which the navigator fades out, while it is under way.
  private var restTimer: Timer?

  /// Whether the pointer is over the navigator, which keeps it in view.
  private var isPointedAt = false

  /// How far from the middle of the part in view the user took hold of it, in pixels of the frame
  /// of the image, while a drag moves it.
  private var grabOffset: CGPoint?

  /// Whether the navigator fades in and out, rather than appearing and disappearing at once.
  private(set) var fades = true

  /// The shade over the parts out of view.
  private var shade = NSColor.black.withAlphaComponent(0.3)

  /// The line around the part in view.
  private var viewLine = NSColor.labelColor

  /// The edge of the line around the part in view and of the marks.
  private var halo = NSColor.textBackgroundColor

  /// The color of the marks of the changes.
  private var markColor = NSColor.magenta

  /// The ring around the mark of the current change.
  private var currentRing = NSColor.controlAccentColor

  /// The edge of the navigator.
  private var border = NSColor.separatorColor

  /// The layers of the navigator: the picture within its rounded edge, the shade, the line around
  /// the part in view, and the marks.
  private let clip = CALayer()
  private let thumbnail = CALayer()
  private let shadeLayer = CAShapeLayer()
  private let viewHaloLayer = CAShapeLayer()
  private let viewLineLayer = CAShapeLayer()
  private let markHaloLayer = CAShapeLayer()
  private let markLayer = CAShapeLayer()
  private let currentRingLayer = CAShapeLayer()

  /// The middle of each change in the navigator, as the marks stand.
  private(set) var markCenters: [CGPoint] = []

  /// The middle of the mark of the current change, which a ring surrounds, or `nil` while none.
  private(set) var currentMark: CGPoint?

  /// What the marks were laid out for: the changes in the navigator, the current one, the scale.
  private var laidOutMarks: (areas: [CGRect], current: Int?, scale: CGFloat)?

  /// The part of the image in view, in the navigator, as the line frames it.
  private(set) var shownViewRect = CGRect.zero

  /// Where the picture of the image lies in the navigator.
  var thumbnailFrame: CGRect {
    thumbnail.frame
  }

  /// The image the navigator shows: the rendition its pane shows, not a copy.
  var thumbnailImage: CGImage? {
    guard let contents = thumbnail.contents,
      CFGetTypeID(contents as CFTypeRef) == CGImage.typeID
    else { return nil }
    // The type ID says it is an image, which Swift cannot check for a type of Core Foundation.
    return unsafeDowncast(contents as AnyObject, to: CGImage.self)
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    isHidden = true
    alphaValue = 0
    clip.masksToBounds = true
    clip.cornerRadius = WindowMetrics.imageNavigatorCornerRadius
    clip.borderWidth = 1
    thumbnail.contentsGravity = .resize
    thumbnail.minificationFilter = .trilinear
    shadeLayer.fillRule = .evenOdd
    for line in [viewHaloLayer, viewLineLayer, currentRingLayer] {
      line.fillColor = nil
    }
    viewHaloLayer.lineWidth = WindowMetrics.imageNavigatorViewLineWidth + 2
    viewLineLayer.lineWidth = WindowMetrics.imageNavigatorViewLineWidth
    currentRingLayer.lineWidth = WindowMetrics.imageNavigatorViewLineWidth
    for sublayer in [
      thumbnail, shadeLayer, viewHaloLayer, viewLineLayer, markHaloLayer, markLayer,
      currentRingLayer,
    ] {
      clip.addSublayer(sublayer)
    }
    layer?.addSublayer(clip)
    let lift = NSShadow()
    lift.shadowColor = NSColor.black.withAlphaComponent(Self.shadowOpacity)
    lift.shadowBlurRadius = Self.shadowRadius
    lift.shadowOffset = CGSize(width: 0, height: -1)
    shadow = lift
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  override var wantsUpdateLayer: Bool { true }

  /// The navigator repeats for the eye what the scrollers, the zoom and the rotor of the pane tell
  /// VoiceOver.
  override func isAccessibilityElement() -> Bool {
    false
  }

  override func accessibilityChildren() -> [Any]? {
    []
  }

  /// Takes the colors of `colors`, and whether it fades.
  func take(_ colors: ImageColors) {
    fades = colors.fadesTheNavigator
    shade = colors.navigatorShade
    viewLine = colors.navigatorViewLine
    halo = colors.halo
    markColor = colors.changedPixels
    currentRing = colors.currentChangeRim
    border = colors.navigatorBorder
    needsDisplay = true
  }

  /// Whether the navigator may show at all: the window shows it here, and the image reaches
  /// beyond its pane.
  var isWanted: Bool {
    guard isAllowed, let pane, pane.window != nil, !pane.isHiddenOrHasHiddenAncestor else {
      return false
    }
    return pane.isZoomedBeyondItsRoom && navigatorFrame != nil
  }

  /// Lays the navigator out anew from its pane: where it stands, the picture, the part in view
  /// and the marks; hides it at once where it is no longer wanted.
  func update() {
    guard isWanted, let pane, let frame = navigatorFrame, let frameSize = pane.frameSize,
      frameSize.width > 0, frameSize.height > 0
    else {
      rest(fading: false)
      isHidden = true
      return
    }
    isHidden = false
    if self.frame != frame {
      self.frame = frame
    }
    let scale = min(frame.width / frameSize.width, frame.height / frameSize.height)
    let content = CGRect(
      x: (frame.width - frameSize.width * scale) / 2,
      y: (frame.height - frameSize.height * scale) / 2,
      width: frameSize.width * scale, height: frameSize.height * scale)
    let imageSize = pane.pixelSize ?? frameSize
    let offset = pane.imageOffset
    let visible = pane.visibleFrameRect
    let view = backingAlignedRect(
      CGRect(
        x: content.minX + visible.minX * scale, y: content.minY + visible.minY * scale,
        width: visible.width * scale, height: visible.height * scale),
      options: .alignAllEdgesNearest
    ).intersection(bounds)
    shownViewRect = view
    withoutAnimation {
      clip.frame = bounds
      if (thumbnail.contents as AnyObject?) !== pane.shownImage {
        thumbnail.contents = pane.shownImage
      }
      thumbnail.frame = CGRect(
        x: content.minX + offset.x * scale, y: content.minY + offset.y * scale,
        width: imageSize.width * scale, height: imageSize.height * scale)
      let shaded = CGMutablePath()
      shaded.addRect(bounds)
      shaded.addRect(view)
      shadeLayer.path = shaded
      let line = view.insetBy(
        dx: WindowMetrics.imageNavigatorViewLineWidth / 2,
        dy: WindowMetrics.imageNavigatorViewLineWidth / 2)
      let linePath = CGPath(rect: line, transform: nil)
      viewHaloLayer.path = linePath
      viewLineLayer.path = linePath
      for sublayer in [shadeLayer, viewHaloLayer, viewLineLayer] {
        sublayer.frame = bounds
      }
    }
    layOutMarks(of: pane, in: content, scale: scale)
  }

  /// Puts a mark on the middle of each change of `pane` that the window highlights, and of each
  /// area its spotlight lights, with a ring around the current change, unless they lie where they
  /// lay.
  private func layOutMarks(of pane: ImagePaneView, in content: CGRect, scale: CGFloat) {
    let marksChanges = pane.highlight.showsSpotlight || pane.highlight.showsOverlay
    let offset = pane.imageOffset
    // The base of a merge marks the areas that the sides changed in it, as its spotlight lights.
    let shownAreas =
      (pane.changes.map { changes in changes.areas.indices.map(changes.rect(of:)) } ?? [])
      + pane.highlight.litAreas
    let areas =
      marksChanges
      ? shownAreas.map {
        CGRect(
          x: content.minX + ($0.minX + offset.x) * scale,
          y: content.minY + ($0.minY + offset.y) * scale,
          width: $0.width * scale, height: $0.height * scale)
      } : []
    let current = marksChanges ? pane.changes?.current : nil
    if let laidOut = laidOutMarks, laidOut.areas == areas, laidOut.current == current,
      laidOut.scale == scale
    {
      return
    }
    laidOutMarks = (areas, current, scale)
    markCenters = areas.map { CGPoint(x: $0.midX, y: $0.midY) }
    let radius = WindowMetrics.imageNavigatorMarkDiameter / 2
    let haloWidth = WindowMetrics.changeDotHaloWidth
    let dots = CGMutablePath()
    let halos = CGMutablePath()
    for center in markCenters {
      dots.addEllipse(in: Self.circle(around: center, radius: radius))
      halos.addEllipse(in: Self.circle(around: center, radius: radius + haloWidth))
    }
    var ring: CGPath?
    currentMark = current.flatMap { markCenters.indices.contains($0) ? markCenters[$0] : nil }
    if let current, markCenters.indices.contains(current) {
      ring = CGPath(
        ellipseIn: Self.circle(
          around: markCenters[current],
          radius: radius + haloWidth + WindowMetrics.imageNavigatorViewLineWidth / 2),
        transform: nil)
    }
    withoutAnimation {
      for sublayer in [markHaloLayer, markLayer, currentRingLayer] {
        sublayer.frame = bounds
      }
      markLayer.path = dots
      markHaloLayer.path = halos
      currentRingLayer.path = ring
    }
  }

  /// The square around a circle of `radius` around `center`.
  private static func circle(around center: CGPoint, radius: CGFloat) -> CGRect {
    CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
  }

  /// Where the navigator stands in its superview: at the top-right corner of the room of its
  /// pane, or at the bottom-right one while the current change lies below the top-right one, as
  /// large as the frame of the image fits into its largest size and a share of the pane, or
  /// `nil` where the pane is too small for it.
  private var navigatorFrame: CGRect? {
    guard let pane, let superview, let frameSize = pane.frameSize, frameSize.width > 0,
      frameSize.height > 0
    else { return nil }
    let room = superview.convert(pane.roomFrame, from: pane)
    let largest = WindowMetrics.imageNavigatorSize
    let share = WindowMetrics.imageNavigatorShareOfPane
    let box = CGSize(
      width: min(largest.width, room.width * share),
      height: min(largest.height, room.height * share))
    let scale = min(box.width / frameSize.width, box.height / frameSize.height)
    let least = WindowMetrics.imageNavigatorMarkDiameter * 3
    let size = CGSize(
      width: max(frameSize.width * scale, least), height: max(frameSize.height * scale, least)
    )
    guard max(size.width, size.height) >= WindowMetrics.imageNavigatorLeastSide else {
      return nil
    }
    let inset = WindowMetrics.imageNavigatorInset
    let top = superview.isFlipped ? room.minY + inset : room.maxY - inset - size.height
    let bottom = superview.isFlipped ? room.maxY - inset - size.height : room.minY + inset
    var frame = CGRect(
      x: room.maxX - inset - size.width, y: top, width: size.width, height: size.height)
    if let current = currentChangeFrame(in: superview),
      current.intersects(frame.insetBy(dx: -inset, dy: -inset))
    {
      frame.origin.y = bottom
    }
    return superview.backingAlignedRect(frame, options: .alignAllEdgesNearest)
  }

  /// Where the current change of the pane shows in `superview`, or `nil` while there is none.
  private func currentChangeFrame(in superview: NSView) -> CGRect? {
    guard let highlight = pane?.highlight, let current = highlight.current,
      highlight.areas.indices.contains(current)
    else { return nil }
    return superview.convert(highlight.shownRect(of: current), from: highlight)
  }

  /// Shows the navigator, if it is wanted, and lets it rest again after a moment, unless the
  /// pointer is over it, a drag moves it, or the scrollers always show.
  func wake() {
    // A navigator in view is laid out already, as whatever moved the image laid it out.
    if !isShowing {
      update()
    }
    guard isWanted else { return }
    if !isShowing {
      isShowing = true
      fade(to: 1)
    }
    restTimer?.invalidate()
    restTimer = nil
    guard !isPointedAt, grabOffset == nil, !staysInView else { return }
    let timer = Timer(timeInterval: Self.restDelay, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.rest(fading: true)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    restTimer = timer
  }

  /// Whether the navigator stays in view while it is wanted: as the scrollers do, when the user
  /// chose to see them always.
  private var staysInView: Bool {
    pane?.scrollView.scrollerStyle == .legacy
  }

  /// Lets the navigator rest out of sight, fading out with `fading` unless the user asks for less
  /// motion; it stays while the pointer is over it, a drag moves it, or the scrollers always
  /// show.
  func rest(fading: Bool) {
    restTimer?.invalidate()
    restTimer = nil
    guard isShowing else { return }
    if fading, isWanted, isPointedAt || grabOffset != nil || staysInView { return }
    isShowing = false
    fade(to: 0, animated: fading)
  }

  /// Fades the navigator to `alpha`, at once without `animated` or with less motion.
  private func fade(to alpha: CGFloat, animated: Bool = true) {
    guard animated, fades, window != nil else {
      alphaValue = alpha
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = alpha > 0 ? Self.fadeInDuration : Self.fadeOutDuration
      animator().alphaValue = alpha
    }
  }

  /// Stops the rest, as the pane goes away.
  func close() {
    restTimer?.invalidate()
    restTimer = nil
  }

  /// The navigator takes clicks only while it shows; out of sight, they go to the image below.
  override func hitTest(_ point: NSPoint) -> NSView? {
    isShowing ? super.hitTest(point) : nil
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    true
  }

  override func resetCursorRects() {
    guard isShowing else { return }
    addCursorRect(bounds, cursor: .openHand)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas {
      removeTrackingArea(area)
    }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self))
  }

  override func mouseEntered(with event: NSEvent) {
    isPointedAt = true
    // Resting, the navigator leaves the corner of the image below it to the pointer.
    if isShowing {
      wake()
    }
  }

  override func mouseExited(with event: NSEvent) {
    isPointedAt = false
    if isShowing {
      wake()
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard let pane, let point = framePoint(of: event) else { return }
    let visible = pane.visibleFrameRect
    // A click on the part in view takes hold of it where it lands; one beside it brings its
    // middle there.
    grabOffset =
      visible.contains(point)
      ? CGPoint(x: point.x - visible.midX, y: point.y - visible.midY) : .zero
    move(to: point)
  }

  override func mouseDragged(with event: NSEvent) {
    guard let point = framePoint(of: event) else { return }
    move(to: point)
  }

  override func mouseUp(with event: NSEvent) {
    grabOffset = nil
    wake()
  }

  override func scrollWheel(with event: NSEvent) {
    pane?.scrollView.scrollWheel(with: event)
  }

  override func magnify(with event: NSEvent) {
    pane?.scrollView.magnify(with: event)
  }

  /// The pixel of the frame of the image under the pointer of `event`.
  private func framePoint(of event: NSEvent) -> CGPoint? {
    framePoint(at: convert(event.locationInWindow, from: nil))
  }

  /// The pixel of the frame of the image at `point` of the navigator, or `nil` while it shows
  /// none.
  func framePoint(at point: CGPoint) -> CGPoint? {
    guard let frameSize = pane?.frameSize, frameSize.width > 0, frameSize.height > 0,
      bounds.width > 0, bounds.height > 0
    else { return nil }
    let scale = min(bounds.width / frameSize.width, bounds.height / frameSize.height)
    let originX = (bounds.width - frameSize.width * scale) / 2
    let originY = (bounds.height - frameSize.height * scale) / 2
    return CGPoint(x: (point.x - originX) / scale, y: (point.y - originY) / scale)
  }

  /// Moves the part in view of the pane so that its middle, less the place the user took hold
  /// of, lies on `point` of the frame of the image.
  private func move(to point: CGPoint) {
    guard let pane else { return }
    let grab = grabOffset ?? .zero
    let offset = pane.imageOffset
    pane.show(
      magnification: pane.magnification,
      center: CGPoint(x: point.x - grab.x - offset.x, y: point.y - grab.y - offset.y))
  }

  /// Gives the layers the colors of the appearance in which the view is drawn now.
  override func updateLayer() {
    var colors: [CGColor] = []
    effectiveAppearance.performAsCurrentDrawingAppearance {
      colors = [
        NSColor.textBackgroundColor, shade, viewLine, halo, markColor, currentRing, border,
      ].map(\.cgColor)
    }
    withoutAnimation {
      clip.backgroundColor = colors[0]
      shadeLayer.fillColor = colors[1]
      viewLineLayer.strokeColor = colors[2]
      viewHaloLayer.strokeColor = colors[3]
      markHaloLayer.fillColor = colors[3]
      markLayer.fillColor = colors[4]
      currentRingLayer.strokeColor = colors[5]
      clip.borderColor = colors[6]
    }
  }

  /// Changes the layers without the implicit animations of Core Animation.
  private func withoutAnimation(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
  }

  /// The help tag of the navigator while it shows.
  private static let help = String(
    localized: "Click or drag to show another part of the image", bundle: .module,
    comment: "Help tag of the navigator, the small picture of a zoomed image.")

  /// How long the navigator stays after the image last moved, in seconds.
  static let restDelay: TimeInterval = 1.5

  /// How long the navigator takes to fade in.
  private static let fadeInDuration: TimeInterval = 0.15

  /// How long the navigator takes to fade out.
  private static let fadeOutDuration: TimeInterval = 0.4

  /// How strong the shadow below the navigator is, which lifts it off the image.
  private static let shadowOpacity: CGFloat = 0.25

  /// How far the shadow below the navigator reaches.
  private static let shadowRadius: CGFloat = 3
}
