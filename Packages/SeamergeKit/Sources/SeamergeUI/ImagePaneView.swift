import AppKit
import ImageCompare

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
}

/// One side of a comparison of images: the image on the background of text, with its top-left
/// corner at the top-left of the pane, zoomed and scrolled in a scroll view, and a quiet
/// checkerboard where it is transparent.
///
/// A pane without an image, the side of a new or a deleted file, shows the background alone.
@MainActor
final class ImagePaneView: NSView {
  /// The image, or `nil` for a missing file.
  let image: ShownImage?

  /// Receives the scrolling and zooming of the pane; the pane does not retain it.
  weak var delegate: (any ImagePaneViewDelegate)?

  /// The scroll view that zooms and scrolls the image.
  let scrollView = ImageScrollView()

  private let canvas: ImageCanvasView?
  /// The checkerboard behind the transparent parts of the image.
  let checkerboard: CheckerboardView
  private var rendition: ImageRendition?
  private var renditionTask: Task<Void, Never>?

  /// The longest side of the rendition decoded last or being decoded, in pixels.
  private var requestedSide = 0

  /// Creates the pane for `image`, or an empty one for `nil`, with the checkerboard in `colors`.
  init(image: ShownImage?, colors: ImageColors) {
    self.image = image
    canvas = image.map { ImageCanvasView(pixelSize: $0.info.pixelSize.size) }
    checkerboard = CheckerboardView(colors: colors)
    super.init(frame: .zero)
    wantsLayer = true
    checkerboard.isHidden = image?.info.hasAlpha != true
    addSubview(checkerboard)
    scrollView.documentView = canvas
    scrollView.frame = bounds
    scrollView.autoresizingMask = [.width, .height]
    addSubview(scrollView)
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

  /// A pane with an image takes the keyboard focus, which scrolls it with the arrow and page
  /// keys and names the side that Show Details opens.
  override var acceptsFirstResponder: Bool { image != nil }

  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    super.mouseDown(with: event)
  }

  override func keyDown(with event: NSEvent) {
    interpretKeyEvents([event])
  }

  /// Tab and Shift-Tab leave the pane for the next or previous view of the window, as from any
  /// view that takes no text.
  override func insertTab(_ sender: Any?) {
    window?.selectNextKeyView(self)
  }

  override func insertBacktab(_ sender: Any?) {
    window?.selectPreviousKeyView(self)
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
    bounds.origin.y = direction * (canvas?.bounds.height ?? 0) * 2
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

  /// The colors of the checkerboard.
  var colors: ImageColors {
    get { checkerboard.colors }
    set { checkerboard.colors = newValue }
  }

  /// The size of the image in pixels, upright, or `nil` for a missing file.
  var pixelSize: CGSize? {
    image?.info.pixelSize.size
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

  /// The pixel of the image at the top-left corner of the room for it, which may lie outside the
  /// image where the pane shows its margin.
  var visibleOrigin: CGPoint {
    scrollView.contentView.bounds.origin
  }

  /// Zooms to `magnification` with the pixel `origin` of the image at the top-left of the room
  /// for it, as far as the image reaches.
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
    placeCheckerboard()
    delegate?.imagePaneDidResize(self)
  }

  @objc private func clipViewBoundsDidChange(_ notification: Notification) {
    placeCheckerboard()
    delegate?.imagePaneDidScroll(self)
  }

  @objc private func scrollViewDidEndMagnifying(_ notification: Notification) {
    updateForMagnification()
    delegate?.imagePaneDidMagnify(self)
  }

  /// Puts the checkerboard behind the part of the image in view, its squares starting at the
  /// top-left corner of the image.
  ///
  /// The place is worked out from the zoom and the scrolling, which the scroll view may not
  /// have passed on to the frame of the image yet.
  private func placeCheckerboard() {
    guard let canvas, !checkerboard.isHidden else { return }
    let clipView = scrollView.contentView
    let room = convert(clipView.frame, from: scrollView)
    if checkerboard.frame != room {
      checkerboard.frame = room
    }
    let magnification = scrollView.magnification
    checkerboard.imageFrame = CGRect(
      x: -clipView.bounds.minX * magnification, y: -clipView.bounds.minY * magnification,
      width: canvas.bounds.width * magnification, height: canvas.bounds.height * magnification)
  }

  /// Draws the pixels sharp at Actual Size and above, smoothed below, and decodes the image
  /// anew where the magnification needs more pixels than the pane holds.
  func updateForMagnification() {
    placeCheckerboard()
    guard let image, let canvas, let backingScale = window?.backingScaleFactor else { return }
    let magnification = scrollView.magnification
    canvas.showsSharpPixels = ImageZoom.showsSharpPixels(
      at: magnification, backingScale: backingScale)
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
    NotificationCenter.default.removeObserver(self)
  }
}

/// The scroll view of an image pane: the system's scrollers and gestures, which zoom as well.
@MainActor
final class ImageScrollView: NSScrollView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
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
