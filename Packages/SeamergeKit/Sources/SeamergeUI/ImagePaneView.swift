import AppKit
import ImageCompare
import MergeModel

/// What an image pane tells the panes of its window.
@MainActor
protocol ImagePaneViewDelegate: AnyObject {
  /// The pane scrolled or zoomed, by the user or by the window.
  func imagePaneDidScroll(_ pane: ImagePaneView)

  /// The user zoomed the pane with a gesture, which ends the fit.
  func imagePaneDidMagnify(_ pane: ImagePaneView)

  /// The pane changed its size, as when the window grows.
  func imagePaneDidResize(_ pane: ImagePaneView)

  /// The pane moved to a display with another number of pixels per point than `oldScale`.
  func imagePane(_ pane: ImagePaneView, didChangeBackingScaleFrom oldScale: CGFloat)

  /// The image of the pane cannot be decoded in full.
  func imagePaneCannotDecode(_ pane: ImagePaneView)

  /// The pane shows its image in another rendition, as once it is decoded for the zoom.
  func imagePaneDidShowRendition(_ pane: ImagePaneView)

  /// The pointer moved over the pane.
  func imagePanePointerDidMove(_ pane: ImagePaneView)

  /// How large the image of `pane` shows, in percent of its actual size, or `nil` if it shows
  /// none.
  func percentOfActualSize(of pane: ImagePaneView) -> Int?

  /// The user double-clicked the image of `pane`, which fits the images, or zooms them back.
  func imagePaneWasDoubleClicked(_ pane: ImagePaneView)
}

/// One side of a comparison of images: the image on the background of text, in its frame, which
/// stands in the middle of the pane where it is smaller than the pane and starts at its edge where
/// it reaches beyond, zoomed and scrolled in a scroll view, a quiet
/// checkerboard where it is transparent, above it the highlights of what changed, and in its
/// top-right corner, while the image is zoomed beyond the pane, the navigator.
///
/// A pane without an image, the side of a new or a deleted file, shows the background alone.
@MainActor
final class ImagePaneView: NSView {
  /// The image, or `nil` for a missing file.
  let image: ShownImage?

  /// The side the pane shows.
  let role: Role

  /// Receives the scrolling and zooming of the pane; the pane does not retain it.
  weak var delegate: (any ImagePaneViewDelegate)?

  /// The scroll view that zooms and scrolls the image.
  let scrollView = ImageScrollView()

  private let canvas: ImageCanvasView?

  /// The frame the image lies in, the document of the scroll view.
  private let frameView: ImageFrameView?

  /// Where the image lies in its frame, in pixels from the top-left corner of the frame.
  private(set) var imageOffset = CGPoint.zero

  /// The checkerboard behind the transparent parts of the image.
  let checkerboard: CheckerboardView

  /// The highlights of the changed pixels and of the current change, above the image.
  let highlight = ChangeHighlightView()

  /// The changes the pane highlights, or `nil` while there are none.
  private(set) var changes: ImageChanges?

  /// The small picture of the whole image that shows where the pane stands, while the window
  /// shows it here.
  let navigator = ImageNavigatorView()

  /// The changes for VoiceOver, while there are any.
  private var changeElements: ImageChangeElements?

  private var rendition: ImageRendition?
  private var renditionTask: Task<Void, Never>?

  /// The longest side of the rendition decoded last or being decoded, in pixels.
  private(set) var requestedSide = 0

  /// Creates the pane of the side of `role` for `image`, or an empty one for `nil`, with the
  /// checkerboard and the highlights in `colors`.
  init(image: ShownImage?, role: Role, colors: ImageColors) {
    self.image = image
    self.role = role
    let canvas = image.map { ImageCanvasView(pixelSize: $0.info.pixelSize.size) }
    self.canvas = canvas
    frameView = canvas.map { ImageFrameView(frame: $0.frame) }
    checkerboard = CheckerboardView(colors: colors)
    super.init(frame: .zero)
    take(colors)
    wantsLayer = true
    checkerboard.isHidden = image?.info.hasAlpha != true
    addSubview(checkerboard)
    if let canvas, let frameView {
      frameView.addSubview(canvas)
    }
    scrollView.documentView = frameView
    scrollView.frame = bounds
    scrollView.autoresizingMask = [.width, .height]
    addSubview(scrollView)
    addSubview(highlight)
    navigator.pane = self
    addSubview(navigator)
    let clipView = scrollView.contentView
    clipView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(clipViewBoundsDidChange(_:)),
      name: NSView.boundsDidChangeNotification, object: clipView)
    NotificationCenter.default.addObserver(
      self, selector: #selector(scrollViewDidEndMagnifying(_:)),
      name: NSScrollView.didEndLiveMagnifyNotification, object: scrollView)
    setAccessibilityElement(true)
    setAccessibilityRole(image == nil ? .group : .image)
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var wantsUpdateLayer: Bool { true }

  /// The pane takes the keyboard focus, which scrolls its image with the page keys and names the
  /// side that Show Details opens, also where its file is missing, as the pane of text of a new
  /// or a deleted file does.
  override var acceptsFirstResponder: Bool { true }

  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    if event.clickCount == 2, image != nil {
      delegate?.imagePaneWasDoubleClicked(self)
      return
    }
    super.mouseDown(with: event)
  }

  override func keyDown(with event: NSEvent) {
    interpretKeyEvents([event])
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas where area.owner === self {
      removeTrackingArea(area)
    }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
  }

  override func mouseMoved(with event: NSEvent) {
    delegate?.imagePanePointerDidMove(self)
  }

  override func moveUp(_ sender: Any?) {
    scroll(by: CGPoint(x: 0, y: -WindowMetrics.imageScrollStep))
  }

  override func moveDown(_ sender: Any?) {
    scroll(by: CGPoint(x: 0, y: WindowMetrics.imageScrollStep))
  }

  override func moveLeft(_ sender: Any?) {
    scroll(by: CGPoint(x: -WindowMetrics.imageScrollStep, y: 0))
  }

  override func moveRight(_ sender: Any?) {
    scroll(by: CGPoint(x: WindowMetrics.imageScrollStep, y: 0))
  }

  override func scrollPageUp(_ sender: Any?) {
    scroll(by: CGPoint(x: 0, y: -scrollView.contentView.bounds.height * Self.pageFraction))
  }

  override func scrollPageDown(_ sender: Any?) {
    scroll(by: CGPoint(x: 0, y: scrollView.contentView.bounds.height * Self.pageFraction))
  }

  override func pageUp(_ sender: Any?) {
    scrollPageUp(sender)
  }

  override func pageDown(_ sender: Any?) {
    scrollPageDown(sender)
  }

  override func scrollToBeginningOfDocument(_ sender: Any?) {
    scroll(toEdge: -1)
  }

  override func scrollToEndOfDocument(_ sender: Any?) {
    scroll(toEdge: 1)
  }

  /// Scrolls the image to its top for `-1`, or to its bottom for `1`, as far as it reaches.
  private func scroll(toEdge direction: CGFloat) {
    let clipView = scrollView.contentView
    var bounds = clipView.bounds
    bounds.origin.y = direction * (frameView?.bounds.height ?? 0) * 2
    clipView.setBoundsOrigin(clipView.constrainBoundsRect(bounds).origin)
    scrollView.reflectScrolledClipView(clipView)
  }

  /// Scrolls the image by `distance` points of the pane, as far as it reaches.
  private func scroll(by distance: CGPoint) {
    let clipView = scrollView.contentView
    let magnification = max(scrollView.magnification, .leastNormalMagnitude)
    var bounds = clipView.bounds
    bounds.origin.x += distance.x / magnification
    bounds.origin.y += distance.y / magnification
    clipView.setBoundsOrigin(clipView.constrainBoundsRect(bounds).origin)
    scrollView.reflectScrolledClipView(clipView)
  }

  /// The part of the height of the pane that a page key scrolls, which keeps some of the
  /// image in view, as text views do.
  private static let pageFraction: CGFloat = 0.9

  override func updateLayer() {
    layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
  }

  /// The colors of the checkerboard and the highlights.
  var colors: ImageColors {
    get { checkerboard.colors }
    set {
      checkerboard.colors = newValue
      take(newValue)
    }
  }

  /// Gives the highlights the colors and strengths of `colors`.
  private func take(_ colors: ImageColors) {
    highlight.overlayColor = colors.changedPixels
    highlight.overlayOpacity = colors.overlayOpacity
    highlight.shade = colors.shade
    highlight.halo = colors.halo
    highlight.rim = colors.currentChangeRim
    highlight.fadesIn = colors.fadesInTheCurrentChange
    navigator.take(colors)
  }

  /// Highlights the current change of `changes`, and with `overlaid` its changed pixels, or
  /// nothing for `nil`.
  func show(_ changes: ImageChanges?, overlaid: Bool) {
    highlight.showsOverlay = overlaid
    let pixelsChanged = changes?.pixels != self.changes?.pixels
    self.changes = changes
    if pixelsChanged {
      highlight.pixels = changes?.pixels
    }
    highlight.current = changes?.current
    guard pixelsChanged else { return }
    changeElements = changes.map { ImageChangeElements(changes: $0, in: self) }
    setAccessibilityCustomRotors(changeElements?.rotor.map { [$0] } ?? [])
    placeOverlays()
  }

  /// Lights `areas`, in pixels of the image, in the spotlight, without making them changes of
  /// the pane: on the base of a merge, the areas that either side changed in it.
  func light(_ areas: [CGRect]) {
    guard areas != highlight.litAreas else { return }
    highlight.litAreas = areas
    placeOverlays()
  }

  /// The frame on the screen of the area of change `index`, as the image lies now.
  func screenFrame(ofChange index: Int) -> CGRect {
    guard highlight.areas.indices.contains(index) else { return .zero }
    return NSAccessibility.screenRect(fromView: highlight, rect: highlight.shownRect(of: index))
  }

  /// The image and its changes for VoiceOver.
  override func accessibilityChildren() -> [Any]? {
    changeElements?.elements
  }

  /// How large the image shows, in percent of its actual size, such as “200 percent”.
  override func accessibilityValue() -> Any? {
    guard image != nil, let percent = delegate?.percentOfActualSize(of: self) else { return nil }
    return String(
      localized: "\(percent) percent", bundle: .module,
      comment:
        "VoiceOver: a share in percent: how large an image shows, or where the divider between two images stands."
    )
  }

  /// The size of the image in pixels, upright, or `nil` for a missing file.
  var pixelSize: CGSize? {
    image?.info.pixelSize.size
  }

  /// The size of the frame the image lies in, in pixels: its own size, or the frame that the
  /// images of the window share while they show together; `nil` for a missing file.
  var frameSize: CGSize? {
    frameView?.frame.size
  }

  /// Lays the image into a frame of `size` pixels, its top-left corner at `offset` in it, and
  /// keeps the same pixel of the image at the top-left of the room for it, as far as the frame
  /// reaches.
  func place(inFrameOf size: CGSize, at offset: CGPoint) {
    guard let frameView, let canvas, size != frameView.frame.size || offset != imageOffset else {
      return
    }
    let origin = visibleOrigin
    let shift = CGPoint(x: offset.x - imageOffset.x, y: offset.y - imageOffset.y)
    imageOffset = offset
    frameView.setFrameSize(size)
    canvas.setFrameOrigin(offset)
    show(
      magnification: magnification, origin: CGPoint(x: origin.x + shift.x, y: origin.y + shift.y))
  }

  /// Whether the frame of the image reaches beyond the room for it at the zoom, so that only a
  /// part of it is in view.
  var isZoomedBeyondItsRoom: Bool {
    guard let frameSize else { return false }
    let room = roomForImage
    return frameSize.width * magnification > room.width + Self.roundingSlack
      || frameSize.height * magnification > room.height + Self.roundingSlack
  }

  /// How far a frame may reach beyond the room for it, in points, and still count as fitting,
  /// for the rounding of a fitted zoom.
  private static let roundingSlack: CGFloat = 0.5

  /// The part of the frame of the image in view, in its pixels, within the frame.
  var visibleFrameRect: CGRect {
    guard let frameSize else { return .zero }
    return scrollView.contentView.bounds.intersection(CGRect(origin: .zero, size: frameSize))
  }

  /// The image as the pane shows it now, the rendition decoded last, or `nil` before any.
  var shownImage: CGImage? {
    rendition?.image
  }

  /// The room the image has in the pane, in points, inside the margin around it.
  var roomForImage: CGSize {
    let insets = scrollView.contentInsets
    return CGSize(
      width: max(bounds.width - insets.left - insets.right, 1),
      height: max(bounds.height - insets.top - insets.bottom, 1))
  }

  /// How many points of the pane one pixel of the image takes.
  var magnification: CGFloat {
    scrollView.magnification
  }

  /// The pixel of the frame of the image at the top-left corner of the room for it, which may lie
  /// outside the frame where the pane shows its margin; panes that show together share it.
  var visibleOrigin: CGPoint {
    scrollView.contentView.bounds.origin
  }

  /// Zooms to `magnification` with the pixel `origin` of the frame of the image at the top-left
  /// of the room for it, as far as the frame reaches.
  func show(magnification: CGFloat, origin: CGPoint) {
    if scrollView.magnification != magnification {
      scrollView.magnification = magnification
    }
    let clipView = scrollView.contentView
    let constrained = clipView.constrainBoundsRect(
      CGRect(origin: origin, size: clipView.bounds.size))
    if clipView.bounds.origin != constrained.origin {
      clipView.setBoundsOrigin(constrained.origin)
      scrollView.reflectScrolledClipView(clipView)
    }
    updateForMagnification()
  }

  /// The part of the image in view, in its pixels.
  var visibleImageRect: CGRect {
    scrollView.contentView.bounds.offsetBy(dx: -imageOffset.x, dy: -imageOffset.y)
  }

  /// The pixel of the image in the middle of the pane.
  var visibleCenter: CGPoint {
    let bounds = visibleImageRect
    return CGPoint(x: bounds.midX, y: bounds.midY)
  }

  /// Zooms to `magnification` with the pixel `center` of the image in the middle of the pane, as
  /// far as its frame reaches.
  ///
  /// The middle is taken once the zoom is set, as the scrollers that a zoom brings in take room.
  func show(magnification: CGFloat, center: CGPoint) {
    if scrollView.magnification != magnification {
      scrollView.magnification = magnification
      scrollView.tile()
    }
    let size = scrollView.contentView.bounds.size
    show(
      magnification: magnification,
      origin: CGPoint(
        x: center.x + imageOffset.x - size.width / 2,
        y: center.y + imageOffset.y - size.height / 2))
  }

  /// Zooms to `magnification` around the middle of the part of the image in view.
  func zoom(to magnification: CGFloat) {
    let clipBounds = scrollView.contentView.bounds
    scrollView.setMagnification(
      magnification, centeredAt: CGPoint(x: clipBounds.midX, y: clipBounds.midY))
    updateForMagnification()
  }

  /// Sets the least and the most magnification that a gesture of the trackpad reaches.
  func allowMagnifications(from minimum: CGFloat, to maximum: CGFloat) {
    scrollView.minMagnification = minimum
    scrollView.maxMagnification = maximum
  }

  /// The pixels of the display per point when the pane last laid out its image.
  private var backingScale: CGFloat?

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    noteBackingScale()
  }

  /// Tells the delegate once the pane shows on a display with another number of pixels per
  /// point, which changes Actual Size, the fit and the pixels the zoom needs.
  func noteBackingScale() {
    guard let scale = window?.backingScaleFactor else { return }
    defer { backingScale = scale }
    guard let oldScale = backingScale, oldScale != scale else { return }
    checkerboard.needsDisplay = true
    delegate?.imagePane(self, didChangeBackingScaleFrom: oldScale)
    updateForMagnification()
  }

  override func layout() {
    super.layout()
    if backingScale == nil {
      backingScale = window?.backingScaleFactor
    }
    placeOverlays()
    delegate?.imagePaneDidResize(self)
  }

  @objc private func clipViewBoundsDidChange(_ notification: Notification) {
    placeOverlays()
    delegate?.imagePaneDidScroll(self)
  }

  @objc private func scrollViewDidEndMagnifying(_ notification: Notification) {
    updateForMagnification()
    delegate?.imagePaneDidMagnify(self)
  }

  /// Puts the checkerboard behind the part of the image in view, its squares starting at the
  /// top-left corner of the image, and the highlights of the changes above it.
  private func placeOverlays() {
    guard let canvas else { return }
    let room = roomFrame
    let imageFrame = imageFrameInRoom(of: canvas)
    if !checkerboard.isHidden {
      if checkerboard.frame != room {
        checkerboard.frame = room
      }
      checkerboard.imageFrame = imageFrame
    }
    guard highlight.pixels != nil || !highlight.litAreas.isEmpty else { return }
    if highlight.frame != room {
      highlight.frame = room
    }
    if let scale = window?.backingScaleFactor {
      highlight.backingScale = scale
    }
    highlight.pixelSize = canvas.bounds.size
    highlight.imageFrame = imageFrame
  }

  /// The part of the pane in which the image scrolls, inside the scrollers.
  var roomFrame: CGRect {
    convert(scrollView.contentView.frame, from: scrollView)
  }

  /// Where the image lies at its zoom, from the top-left corner of the room for it.
  ///
  /// The place is worked out from the zoom and the scrolling, which the scroll view may not
  /// have passed on to the frame of the image yet.
  private func imageFrameInRoom(of canvas: ImageCanvasView) -> CGRect {
    let clipView = scrollView.contentView
    let magnification = scrollView.magnification
    return CGRect(
      x: (imageOffset.x - clipView.bounds.minX) * magnification,
      y: (imageOffset.y - clipView.bounds.minY) * magnification,
      width: canvas.bounds.width * magnification, height: canvas.bounds.height * magnification)
  }

  /// The part of the pane in which the image shows now, or `nil` where none shows.
  var shownImageFrame: CGRect? {
    guard let canvas else { return nil }
    let room = roomFrame
    let shown = imageFrameInRoom(of: canvas).offsetBy(dx: room.minX, dy: room.minY)
      .intersection(room)
    return shown.isEmpty ? nil : shown
  }

  /// Draws the pixels sharp at Actual Size and above, smoothed below, and decodes the image
  /// anew where the magnification needs more pixels than the pane holds.
  func updateForMagnification() {
    placeOverlays()
    guard let canvas, let backingScale = window?.backingScaleFactor else { return }
    canvas.showsSharpPixels = ImageZoom.showsSharpPixels(
      at: scrollView.magnification, backingScale: backingScale)
    decode(toShowAt: scrollView.magnification)
  }

  /// Decodes the image in the size that `magnification` needs, unless a rendition as large or
  /// larger is shown or being decoded; a glide asks for the size of its end at its start, so
  /// that the zoom on the way decodes nothing.
  func decode(toShowAt magnification: CGFloat) {
    guard let image, let canvas, let backingScale = window?.backingScaleFactor else { return }
    let longestSide = ImageRendition.longestSide(
      toShow: image.info.pixelSize, at: magnification, backingScale: backingScale)
    // A larger rendition than the zoom needs is kept, or awaited while it is decoded.
    guard longestSide > requestedSide else { return }
    requestedSide = longestSide
    renditionTask?.cancel()
    renditionTask = Task { [weak self] in
      let rendition = await ImageRendition.make(of: image, longestSide: longestSide)
      guard !Task.isCancelled, let self else { return }
      guard let rendition else {
        delegate?.imagePaneCannotDecode(self)
        return
      }
      self.rendition = rendition
      canvas.show(rendition.image)
      delegate?.imagePaneDidShowRendition(self)
    }
  }

  /// Waits until the pane shows the rendition its magnification needs, or knows that it cannot
  /// decode it.
  func waitForRendition() async {
    while let task = renditionTask {
      await task.value
      if task == renditionTask { return }
    }
  }

  /// Stops decoding, as the pane goes away.
  func close() {
    renditionTask?.cancel()
    highlight.close()
    navigator.close()
    NotificationCenter.default.removeObserver(self)
  }
}

/// The scroll view of an image pane: the system's scrollers and gestures, which zoom as well.
@MainActor
final class ImageScrollView: NSScrollView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    contentView = ImageClipView()
    allowsMagnification = true
    hasVerticalScroller = true
    hasHorizontalScroller = true
    autohidesScrollers = true
    borderType = .noBorder
    drawsBackground = false
    contentView.drawsBackground = false
    automaticallyAdjustsContentInsets = false
    let margin = WindowMetrics.imageMargin
    contentInsets = NSEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)
  }

  /// Scroll views of image panes are never archived.
  required init?(coder: NSCoder) {
    nil
  }
}

extension PixelSize {
  /// The size as a size of Core Graphics.
  var size: CGSize {
    CGSize(width: width, height: height)
  }
}

/// The clip view of an image pane, which keeps the frame of the image in the middle of the room
/// for it in each direction in which the frame is smaller than the room, as Preview does, and
/// lets it scroll as any document where it reaches beyond.
///
/// Every place the pane shows goes through ``constrainBoundsRect(_:)``: fitting, zooming, jumps,
/// and panes that follow one another, so that each pane centers its frame in its own room.
@MainActor
final class ImageClipView: NSClipView {
  override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
    var bounds = super.constrainBoundsRect(proposedBounds)
    guard let frame = documentView?.frame, bounds.width > 0, bounds.height > 0 else {
      return bounds
    }
    // The margin around the room is the same on each side, so the middle of the bounds is the
    // middle of the room. The image starts on a pixel of the display, so that it stays sharp.
    let pixelsPerUnit = (window?.backingScaleFactor ?? 1) * self.frame.width / bounds.width
    if frame.width < bounds.width {
      let gap = ((bounds.width - frame.width) / 2 * pixelsPerUnit).rounded(.down) / pixelsPerUnit
      bounds.origin.x = frame.minX - gap
    }
    if frame.height < bounds.height {
      let gap = ((bounds.height - frame.height) / 2 * pixelsPerUnit).rounded(.down) / pixelsPerUnit
      bounds.origin.y = frame.minY - gap
    }
    return bounds
  }
}
