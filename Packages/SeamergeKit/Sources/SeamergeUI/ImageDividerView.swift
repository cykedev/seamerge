import AppKit

/// Two images in one place, the leading one left of a divider and the trailing one right of it,
/// at the same zoom and scrolled alike, so that each pixel shows where the other image has the
/// same pixel.
///
/// Both panes fill the view; the leading one shows only left of the divider. The user drags the
/// divider, or moves it with the arrow keys once it has the focus.
@MainActor
final class ImageDividerView: NSView {
  /// Where the divider stands, as a share of the width of the view, from 0 to 1.
  var position: CGFloat {
    get { handle.position }
    set { handle.position = newValue }
  }

  /// The divider, which the user drags or moves with the keyboard.
  let handle = ImageDividerHandle()

  /// The pane left of the divider.
  private(set) weak var leading: ImagePaneView?

  /// The pane right of the divider.
  private(set) weak var trailing: ImagePaneView?

  /// Keeps the leading pane to the left of the divider.
  private let leadingClip = NSView()

  /// The navigator of the trailing pane, above both panes and the divider, which the leading
  /// pane would cover in the pane itself.
  let navigator = ImageNavigatorView()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    leadingClip.clipsToBounds = true
    addSubview(leadingClip)
    addSubview(handle)
    addSubview(navigator)
    handle.didMove = { [weak self] in self?.needsLayout = true }
    handle.paneBelow = { [weak self] in self?.trailing }
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  /// Shows `leading` left of the divider and `trailing` right of it, both across the view.
  func show(leading: ImagePaneView, trailing: ImagePaneView) {
    self.leading = leading
    self.trailing = trailing
    navigator.pane = trailing
    for pane in [trailing, leading] {
      pane.removeFromSuperview()
      pane.translatesAutoresizingMaskIntoConstraints = true
      pane.autoresizingMask = []
    }
    addSubview(trailing, positioned: .below, relativeTo: leadingClip)
    leadingClip.addSubview(leading)
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  /// Puts the divider in the middle of the part of the images in view, where it divides what
  /// both show, rather than of the view, much of which a small image leaves empty; it keeps to
  /// the middle as the images are fitted anew, until the user moves it.
  func centerOnTheImages() {
    handle.keepsToTheImages = true
    guard bounds.width > 0,
      let shown = [leading, trailing].compactMap({ $0?.shownImageFrame }).reduce(
        nil,
        {
          (union: CGRect?, frame) in union.map { $0.union(frame) } ?? frame
        })
    else { return }
    position = shown.midX / bounds.width
  }

  /// The place of the divider in the view, on a pixel of the display.
  var dividerX: CGFloat {
    backingAlignedRect(
      CGRect(x: bounds.width * position, y: 0, width: 0, height: 1),
      options: .alignAllEdgesNearest
    ).minX
  }

  override func layout() {
    super.layout()
    let x = dividerX
    if trailing?.superview === self, trailing?.frame != bounds {
      trailing?.frame = bounds
    }
    leadingClip.frame = CGRect(x: 0, y: 0, width: x, height: bounds.height)
    if leading?.superview === leadingClip, leading?.frame != bounds {
      leading?.frame = bounds
    }
    let width = WindowMetrics.imageDividerHitWidth
    handle.frame = CGRect(x: x - width / 2, y: 0, width: width, height: bounds.height)
    navigator.update()
  }
}

/// The divider between two images: a line in the color of labels between two thin lines in the
/// background of text, so that it stands out from any image, with a round grip in its middle.
///
/// It behaves as a slider of the system: the mouse drags it, the left and right arrow keys move
/// it in steps once it has the focus, with the Option key in fine steps, and VoiceOver finds it
/// as an adjustable element whose value is its place in percent of the width.
@MainActor
final class ImageDividerHandle: NSView {
  /// Whether the divider keeps to the middle of the images, as it does until the user moves it.
  var keepsToTheImages = true

  /// The pane below the divider, which takes the scrolling, the zooming and the double-clicks
  /// that land on it, so that the line is no dead strip in the middle of the images.
  var paneBelow: () -> ImagePaneView? = { nil }

  /// How far from the line the user took hold of it, which a drag keeps.
  private var grabOffset: CGFloat = 0

  /// Where the divider stands, as a share of the width of the view around it, from 0 to 1.
  var position: CGFloat = 0.5 {
    didSet {
      position = min(max(position, 0), 1)
      guard position != oldValue else { return }
      didMove()
      NSAccessibility.post(element: self, notification: .valueChanged)
    }
  }

  /// Tells the view around the divider that it moved.
  var didMove: () -> Void = {}

  /// The color of the line and of the edge of the grip.
  var lineColor = NSColor.labelColor {
    didSet { needsDisplay = true }
  }

  /// The color of the thin lines along the line and of the face of the grip.
  var halo = NSColor.textBackgroundColor {
    didSet { needsDisplay = true }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    setAccessibilityElement(true)
    setAccessibilityRole(.slider)
    setAccessibilityLabel(
      String(
        localized: "Divider", bundle: .module,
        comment: "VoiceOver: the divider between image A on its left and image B on its right."))
    setAccessibilityHelp(SessionCommand.showSwipe.help)
    toolTip = String(
      localized: "Drag to show more of A or of B", bundle: .module,
      comment: "Help tag of the divider between two images in a single column.")
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var isFlipped: Bool { true }

  override var isOpaque: Bool { false }

  override var acceptsFirstResponder: Bool { true }

  override var canBecomeKeyView: Bool { true }

  override var focusRingMaskBounds: NSRect {
    gripFrame
  }

  override func drawFocusRingMask() {
    NSBezierPath(ovalIn: gripFrame).fill()
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .columnResize)
  }

  /// Where the grip lies, in the middle of the height.
  var gripFrame: CGRect {
    let size = WindowMetrics.imageDividerGripSize
    return CGRect(
      x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width,
      height: size.height)
  }

  /// Where the line lies, in the middle of the width.
  var lineFrame: CGRect {
    let width = WindowMetrics.imageDividerLineWidth
    return CGRect(x: bounds.midX - width / 2, y: 0, width: width, height: bounds.height)
  }

  override func draw(_ dirtyRect: NSRect) {
    let line = lineFrame
    let haloWidth = WindowMetrics.imageDividerHaloWidth
    halo.setFill()
    line.insetBy(dx: -haloWidth, dy: 0).fill()
    lineColor.setFill()
    line.fill()
    let grip = NSBezierPath(ovalIn: gripFrame.insetBy(dx: 0.5, dy: 0.5))
    halo.setFill()
    grip.fill()
    lineColor.setStroke()
    grip.lineWidth = 1
    grip.stroke()
    guard
      let symbol = NSImage(
        systemSymbolName: "arrow.left.and.right", accessibilityDescription: nil)?
        .withSymbolConfiguration(
          NSImage.SymbolConfiguration(pointSize: Self.symbolSize, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [lineColor])))
    else { return }
    let size = symbol.size
    symbol.draw(
      in: CGRect(
        x: gripFrame.midX - size.width / 2, y: gripFrame.midY - size.height / 2,
        width: size.width, height: size.height))
  }

  /// The line moves with the first click, also in a window in the background, as the divider of
  /// a split view does and as the images below it scroll.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    true
  }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2, let pane = paneBelow() {
      pane.mouseDown(with: event)
      return
    }
    window?.makeFirstResponder(self)
    guard let superview else { return }
    // The line keeps the distance from the pointer at which the user took hold of it.
    let x = superview.convert(event.locationInWindow, from: nil).x
    grabOffset = x - superview.bounds.width * position
  }

  override func mouseDragged(with event: NSEvent) {
    guard let superview, superview.bounds.width > 0 else { return }
    let x = superview.convert(event.locationInWindow, from: nil).x - grabOffset
    keepsToTheImages = false
    position = x / superview.bounds.width
  }

  override func scrollWheel(with event: NSEvent) {
    paneBelow()?.scrollView.scrollWheel(with: event)
  }

  override func magnify(with event: NSEvent) {
    paneBelow()?.scrollView.magnify(with: event)
  }

  override func keyDown(with event: NSEvent) {
    let fine = event.modifierFlags.contains(.option)
    switch event.specialKey {
    case .leftArrow: step(by: -1, fine: fine)
    case .rightArrow: step(by: 1, fine: fine)
    default: super.keyDown(with: event)
    }
  }

  /// Moves the divider one step to the right for `1` or to the left for `-1`; with `fine`, a
  /// smaller step.
  func step(by direction: CGFloat, fine: Bool) {
    let step = fine ? WindowMetrics.imageDividerStep.fine : WindowMetrics.imageDividerStep.standard
    keepsToTheImages = false
    position =
      ((position * 100 + direction * CGFloat(step)) / CGFloat(step)).rounded()
      * CGFloat(step) / 100
  }

  /// The place of the divider in percent of the width, rounded.
  var percent: Int {
    Int((position * 100).rounded())
  }

  override func accessibilityValue() -> Any? {
    NSNumber(value: percent)
  }

  override func accessibilityValueDescription() -> String? {
    String(
      localized: "\(percent) percent", bundle: .module,
      comment:
        "VoiceOver: a share in percent: how large an image shows, or where the divider between two images stands."
    )
  }

  override func accessibilityMinValue() -> Any? {
    NSNumber(value: 0)
  }

  override func accessibilityMaxValue() -> Any? {
    NSNumber(value: 100)
  }

  override func accessibilityPerformIncrement() -> Bool {
    step(by: 1, fine: false)
    return true
  }

  override func accessibilityPerformDecrement() -> Bool {
    step(by: -1, fine: false)
    return true
  }

  /// The size of the arrows on the grip, in points.
  private static let symbolSize: CGFloat = 11
}
