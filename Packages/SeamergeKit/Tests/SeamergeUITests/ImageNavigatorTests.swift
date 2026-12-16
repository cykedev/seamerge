import AppKit
import MergeModel
import Testing

@testable import SeamergeUI

/// The navigator of a zoomed image: it shows once the image reaches beyond its pane, in the
/// top-right corner, frames the part in view and marks the changes; a click or a drag moves the
/// part in view; it rests after a moment and comes back as the image moves; one serves the panes
/// that show together.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageNavigatorTests {
  /// Where the newer image of 2400 by 1800 pixels changed, from the top left: squares of 24
  /// pixels near the corners and in the middle.
  private static let changes = [
    CGPoint(x: 100, y: 80), CGPoint(x: 2200, y: 120), CGPoint(x: 1200, y: 900),
    CGPoint(x: 300, y: 1650),
  ]

  /// The window of two large images that changed at ``changes``, once they are compared, in
  /// `view`, with `options`.
  private static func window(
    view: ImageView = .sideBySide, options: DisplayOptions = DisplayOptions(reducesMotion: true)
  ) async throws -> (SessionWindowController, ImagePanes) {
    let folder = try SampleImages.folder()
    func base(_ context: CGContext) {
      context.setFillColor(CGColor(gray: 0.85, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
    }
    let old = try SampleImages.write(
      width: 2400, height: 1800, named: "old.png", in: folder, draw: base)
    let new = try SampleImages.write(width: 2400, height: 1800, named: "new.png", in: folder) {
      base($0)
      $0.setFillColor(CGColor(gray: 0.1, alpha: 1))
      for change in changes {
        // The origin lies at the bottom left.
        $0.fill(CGRect(x: change.x, y: 1800 - change.y - 24, width: 24, height: 24))
      }
    }
    let controller = try await SampleImages.controller(
      old: old, new: new, options: options, view: view)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    return (controller, images)
  }

  /// The navigators that show now.
  private static func shown(in images: ImagePanes) -> [ImageNavigatorView] {
    images.navigators.filter { !$0.isHidden && $0.isShowing }
  }

  @Test func navigatorShowsOnlyOnceTheImageReachesBeyondItsPane() async throws {
    let (controller, images) = try await Self.window()
    #expect(images.isFitted)
    #expect(Self.shown(in: images).isEmpty)

    controller.actualSize(nil)

    let right = try #require(images.panes[.b])
    #expect(Self.shown(in: images).map(\.pane) == [right])
    // In the top-right corner of the pane, clear of its edges.
    let navigator = right.navigator
    let room = right.roomFrame
    #expect(navigator.superview === right)
    #expect(abs(navigator.frame.maxX - (room.maxX - WindowMetrics.imageNavigatorInset)) <= 1)
    #expect(abs(navigator.frame.minY - (room.minY + WindowMetrics.imageNavigatorInset)) <= 1)
    // The whole image in at most its largest size, in the proportions of the image.
    #expect(navigator.frame.width <= WindowMetrics.imageNavigatorSize.width)
    #expect(abs(navigator.frame.width / navigator.frame.height - 2400 / 1800) < 0.05)

    controller.zoomToFit(nil)
    #expect(Self.shown(in: images).isEmpty)
    #expect(navigator.isHidden)
  }

  /// The line in the navigator frames the part of the image in view, at the scale of the
  /// navigator, and follows as the image scrolls.
  @Test func navigatorFramesThePartInView() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    let navigator = right.navigator
    func expected() -> CGRect {
      let scale = navigator.bounds.width / 2400
      let visible = right.visibleFrameRect
      return CGRect(
        x: visible.minX * scale, y: visible.minY * scale, width: visible.width * scale,
        height: visible.height * scale)
    }
    #expect(navigator.shownViewRect.isClose(to: expected()))
    #expect(navigator.shownViewRect.width < navigator.bounds.width)

    right.show(magnification: right.magnification, center: CGPoint(x: 1800, y: 1300))

    #expect(navigator.shownViewRect.isClose(to: expected()))
    #expect(navigator.shownViewRect.midX > navigator.bounds.midX)
  }

  /// A click in the navigator brings that place of the image into the middle of the pane, and
  /// the other pane with it; a drag on the part in view moves it with the pointer.
  @Test func clickAndDragInTheNavigatorMoveThePartInView() async throws {
    let (controller, images) = try await Self.window()
    let window = try #require(controller.window)
    // The window takes clicks as it does in front.
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    controller.actualSize(nil)
    let (left, right) = (try #require(images.panes[.a]), try #require(images.panes[.b]))
    let navigator = right.navigator
    let scale = navigator.bounds.width / 2400
    func send(_ type: NSEvent.EventType, at point: CGPoint) throws {
      window.sendEvent(
        try #require(
          NSEvent.mouseEvent(
            with: type, location: navigator.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)))
    }

    // Zoomed in far enough that the place lies beside the part in view.
    controller.zoomIn(nil)
    controller.zoomIn(nil)
    let target = CGPoint(x: 1700 * scale, y: 1000 * scale)
    #expect(!navigator.shownViewRect.contains(target))
    try send(.leftMouseDown, at: target)
    try send(.leftMouseUp, at: target)

    #expect(abs(right.visibleCenter.x - 1700) < 2 / scale)
    #expect(abs(right.visibleCenter.y - 1000) < 2 / scale)
    #expect(left.visibleOrigin == right.visibleOrigin)
    #expect(window.firstResponder !== navigator)

    // Taken hold of off its middle, the part in view keeps that grip as it moves.
    let view = navigator.shownViewRect
    let grip = CGPoint(x: view.minX + 4, y: view.minY + 4)
    let before = right.visibleCenter
    try send(.leftMouseDown, at: grip)
    #expect(right.visibleCenter.isClose(to: before, within: 1 / scale))
    try send(.leftMouseDragged, at: CGPoint(x: grip.x - 20, y: grip.y - 10))
    try send(.leftMouseUp, at: CGPoint(x: grip.x - 20, y: grip.y - 10))
    #expect(
      right.visibleCenter.isClose(
        to: CGPoint(x: before.x - 20 / scale, y: before.y - 10 / scale), within: 2 / scale))
  }

  /// The navigator rests after a moment, as the overlay scrollers do, and comes back when the
  /// image moves.
  ///
  /// While it rests, clicks go to the image below. With the scrollers always shown, it stays.
  @Test func navigatorRestsAndComesBackWhenTheImageMoves() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    let navigator = right.navigator
    // Overlay scrollers, which fade as well, whatever the pointing device of the Mac.
    right.scrollView.scrollerStyle = .overlay
    let middle = CGPoint(x: navigator.frame.midX, y: navigator.frame.midY)
    #expect(navigator.isShowing)
    #expect(navigator.hitTest(middle) === navigator)

    navigator.rest(fading: true)

    #expect(!navigator.isShowing)
    #expect(navigator.alphaValue == 0)
    #expect(navigator.hitTest(middle) == nil)

    right.show(magnification: right.magnification, center: CGPoint(x: 900, y: 700))
    #expect(navigator.isShowing)
    #expect(navigator.alphaValue == 1)

    right.scrollView.scrollerStyle = .legacy
    navigator.rest(fading: true)
    #expect(navigator.isShowing)
  }

  /// Moving the pointer over the pane brings the navigator back, also on its own corner.
  ///
  /// Shown, it stays while the pointer is over it. Resting, it leaves the cursor, the help tag
  /// and the clicks to the image below.
  @Test func pointerMovingOverThePaneBringsTheNavigatorBack() async throws {
    let (controller, images) = try await Self.window()
    let window = try #require(controller.window)
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    right.scrollView.scrollerStyle = .overlay
    let navigator = right.navigator
    let middle = CGPoint(x: navigator.frame.midX, y: navigator.frame.midY)
    func event(_ type: NSEvent.EventType) throws -> NSEvent {
      let location = right.convert(middle, to: nil)
      return try #require(
        type == .mouseMoved
          ? NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0,
            pressure: 0)
          : NSEvent.enterExitEvent(
            with: type, location: location, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0,
            userData: nil))
    }
    right.updateTrackingAreas()
    #expect(right.trackingAreas.contains { $0.owner === right && $0.options.contains(.mouseMoved) })
    #expect(navigator.toolTip != nil)

    navigator.rest(fading: true)
    #expect(navigator.toolTip == nil)
    #expect(navigator.hitTest(middle) == nil)
    // The pointer resting on the corner does not bring it back; moving does.
    navigator.mouseEntered(with: try event(.mouseEntered))
    #expect(!navigator.isShowing)

    right.mouseMoved(with: try event(.mouseMoved))

    #expect(navigator.isShowing)
    #expect(navigator.toolTip != nil)
    navigator.mouseEntered(with: try event(.mouseEntered))
    navigator.rest(fading: true)
    #expect(navigator.isShowing)
    navigator.mouseExited(with: try event(.mouseExited))
    navigator.rest(fading: true)
    #expect(!navigator.isShowing)
  }

  /// The navigator stands in the bottom-right corner while the current change lies below the
  /// top-right one, so that it never hides the change a jump went to.
  @Test func navigatorMakesWayForTheCurrentChange() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    let navigator = right.navigator
    let room = right.roomFrame
    let inset = WindowMetrics.imageNavigatorInset
    #expect(abs(navigator.frame.minY - (room.minY + inset)) <= 1)

    // The second change lies at the top-right corner of the image.
    images.showChange(1, focused: nil, glides: false)

    let current = right.convert(
      right.highlight.shownRect(of: 1), from: right.highlight)
    #expect(abs(navigator.frame.maxY - (room.maxY - inset)) <= 1)
    #expect(!navigator.frame.intersects(current))
  }

  /// With less motion, the navigator appears and disappears at once; otherwise it fades.
  @Test func navigatorFadesUnlessTheUserAsksForLessMotion() async throws {
    let (still, stillImages) = try await Self.window()
    still.actualSize(nil)
    let navigator = try #require(stillImages.panes[.b]?.navigator)
    stillImages.panes[.b]?.scrollView.scrollerStyle = .overlay
    #expect(navigator.alphaValue == 1)
    navigator.rest(fading: true)
    #expect(navigator.alphaValue == 0)

    let (moving, movingImages) = try await Self.window(options: DisplayOptions())
    moving.actualSize(nil)
    let fading = try #require(movingImages.panes[.b]?.navigator)
    #expect(fading.isShowing)
    #expect(ImageColors(DisplayOptions()).fadesTheNavigator)
    #expect(!ImageColors(DisplayOptions(reducesMotion: true)).fadesTheNavigator)
  }

  /// New display options reach every navigator, also the one above the divider of Swipe.
  @Test func navigatorsTakeNewDisplayOptions() async throws {
    let (controller, images) = try await Self.window(view: .swipe)
    let divider = try #require(images.divider)
    #expect(images.navigators.allSatisfy { !$0.fades })
    #expect(divider.navigator.pane != nil)

    controller.displayOptions = DisplayOptions(increasesContrast: true)

    #expect(images.navigators.allSatisfy { $0.fades })
    #expect(images.panes[.b]?.highlight.overlayOpacity == .increased)
  }

  /// One navigator serves the panes that show together, the one at the right; panes that zoom
  /// on their own each have one; across the divider, one stands above both images.
  @Test func oneNavigatorForPanesThatShowTogetherAndOneForEachOnItsOwn() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let (left, right) = (try #require(images.panes[.a]), try #require(images.panes[.b]))
    #expect(right.navigator.isAllowed && !left.navigator.isAllowed)

    controller.toggleScrollSynchronization(nil)
    #expect(!images.isCoupled)
    controller.actualSize(nil)
    left.show(magnification: left.magnification, center: CGPoint(x: 600, y: 500))
    right.show(magnification: right.magnification, center: CGPoint(x: 1800, y: 1300))
    #expect(left.navigator.isAllowed && right.navigator.isAllowed)
    #expect(Set(Self.shown(in: images).map(ObjectIdentifier.init)).count == 2)

    controller.toggleScrollSynchronization(nil)
    controller.showSwipe(nil)
    controller.zoomIn(nil)
    let divider = try #require(images.divider)
    #expect(Self.shown(in: images) == [divider.navigator])
    #expect(divider.navigator.superview === divider)
    #expect(divider.navigator.pane === right)
    // Above the panes and the line, wherever the line stands.
    #expect(divider.subviews.last === divider.navigator)
    divider.position = 0.98
    divider.layoutSubtreeIfNeeded()
    #expect(divider.subviews.last === divider.navigator)
  }

  /// The navigator marks each change in view of the window's highlights, the current one with a
  /// ring; with the images as they are, it marks none.
  @Test func marksStandOnTheChangesWhileTheWindowHighlightsThem() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let navigator = try #require(images.panes[.b]?.navigator)
    let scale = navigator.bounds.width / 2400
    let expected = Self.changes.map { CGPoint(x: ($0.x + 12) * scale, y: ($0.y + 12) * scale) }
    #expect(navigator.markCenters.count == Self.changes.count)
    for center in expected {
      #expect(navigator.markCenters.contains { $0.isClose(to: center, within: 8 * scale + 0.5) })
    }

    controller.selectNextChange(nil)
    #expect(navigator.currentMark != nil)

    controller.toggleChangeSpotlight(nil)
    #expect(navigator.markCenters.isEmpty)
  }

  /// The navigator only repeats for the eye what the scrollers, the zoom and the rotor of the
  /// pane tell VoiceOver, and VoiceOver passes over it.
  @Test func voiceOverPassesOverTheNavigator() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    #expect(!right.navigator.isAccessibilityElement())
    #expect(right.navigator.accessibilityChildren()?.isEmpty == true)
    #expect(right.accessibilityValue() as? String != nil)
    #expect(right.scrollView.verticalScroller?.isAccessibilityElement() != false)
  }

  /// The navigator shows the rendition the pane shows, without an image of its own.
  @Test func navigatorShowsTheImageOfThePaneWithoutACopy() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    await right.waitForRendition()
    images.updateNavigators()
    let shown = try #require(right.shownImage)
    #expect(right.navigator.thumbnailImage === shown)
  }

  /// Of images of different sizes, the navigator shows the frame they share, the image where the
  /// alignment puts it in it.
  @Test func navigatorShowsTheImageWhereTheAlignmentPutsIt() async throws {
    let folder = try SampleImages.folder()
    func image(width: Int, height: Int, named name: String) throws -> URL {
      try SampleImages.write(width: width, height: height, named: name, in: folder) {
        $0.setFillColor(CGColor(gray: 0.6, alpha: 1))
        $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
      }
    }
    let controller = try await SampleImages.controller(
      old: try image(width: 3200, height: 2400, named: "old.png"),
      new: try image(width: 2400, height: 1800, named: "new.png"))
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.alignCenters(nil)
    controller.actualSize(nil)
    let right = try #require(images.panes[.b])
    let navigator = right.navigator
    #expect(navigator.isShowing)
    let scale = navigator.bounds.width / 3200
    let shown = navigator.thumbnailFrame
    #expect(abs(shown.minX - 400 * scale) <= 1 && abs(shown.minY - 300 * scale) <= 1)
    #expect(abs(shown.width - 2400 * scale) <= 1)

    // A click lands on the pixel of the frame below it, which lies 400 by 300 pixels from the
    // corner of the smaller image.
    let window = try #require(controller.window)
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    controller.zoomIn(nil)
    controller.zoomIn(nil)
    let target = CGPoint(x: 1800 * scale, y: 1400 * scale)
    #expect(!navigator.shownViewRect.contains(target))
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      window.sendEvent(
        try #require(
          NSEvent.mouseEvent(
            with: type, location: navigator.convert(target, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)))
    }
    #expect(abs(right.visibleCenter.x - 1400) < 2 / scale)
    #expect(abs(right.visibleCenter.y - 1100) < 2 / scale)
  }

  /// The marks stand out from their ring and the line around the part in view from its edge by
  /// 3:1 in every look.
  @Test(arguments: Look.all)
  func marksAndTheLineStandOutInEveryLook(look: Look) throws {
    let options = DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true)
    let colors = ImageColors(options)
    let halo = try #require(Contrast.resolve(colors.halo, in: look.appearance))
    let mark = try #require(Contrast.resolve(colors.changedPixels, in: look.appearance))
    let line = try #require(Contrast.resolve(colors.navigatorViewLine, in: look.appearance))
    #expect(Contrast.ratio(mark, halo) >= 3, "\(look.name) mark")
    #expect(Contrast.ratio(line, halo) >= 3, "\(look.name) line")
    // The line also stands out on the shade it borders.
    let shaded = Contrast.over(colors.navigatorShade, halo)
    #expect(Contrast.ratio(line, shaded) >= 3, "\(look.name) line on the shade")
  }
}

extension CGRect {
  /// Whether the rectangle lies within a point of `other` on every edge.
  fileprivate func isClose(to other: CGRect) -> Bool {
    abs(minX - other.minX) <= 1 && abs(minY - other.minY) <= 1 && abs(maxX - other.maxX) <= 1
      && abs(maxY - other.maxY) <= 1
  }
}

extension CGPoint {
  /// Whether the point lies within `distance` of `other` on both axes.
  fileprivate func isClose(to other: CGPoint, within distance: CGFloat) -> Bool {
    abs(x - other.x) <= distance && abs(y - other.y) <= distance
  }
}
