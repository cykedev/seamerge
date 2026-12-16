import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Two images across the divider in Swipe, which the mouse drags, the keyboard and the View menu
/// move, Tab reaches after the images, and VoiceOver finds as a slider.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageDividerTests {
  /// The window of two images of `width` by `height` pixels, in a single column, once they are
  /// compared, with what VoiceOver hears.
  private static func column(width: Int = 640, height: Int = 480) async throws -> (
    SessionWindowController, ImagePanes, Announcements
  ) {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: width, height: height, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.showToggle(nil)
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    return (controller, images, announcements)
  }

  /// What VoiceOver hears.
  private final class Announcements {
    var texts: [String] = []
  }

  @Test func dividerShowsAOnItsLeftAndBOnItsRightAtTheSameZoomAndPlace() async throws {
    let (controller, images, _) = try await Self.column(width: 2400, height: 1800)
    let window = try #require(controller.window)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    controller.showSideBySide(nil)
    controller.toggleScrollSynchronization(nil)
    #expect(!images.isCoupled)
    controller.showToggle(nil)

    controller.showSwipe(nil)
    let divider = try #require(images.divider)
    divider.layoutSubtreeIfNeeded()
    #expect(left.window === window && right.window === window)
    #expect(left.convert(left.bounds, to: nil) == right.convert(right.bounds, to: nil))
    // The divider stands in the middle of the images in view, not of the column.
    let shown = try #require(right.shownImageFrame)
    #expect(abs(divider.dividerX - shown.midX) <= 1)
    #expect(abs(left.visibleRect.width - divider.dividerX) <= 1)

    // Across the divider, the images zoom and scroll together, coupled or not.
    controller.actualSize(nil)
    controller.zoomIn(nil)
    right.scrollView.contentView.scroll(to: CGPoint(x: 300, y: 200))
    #expect(left.magnification == right.magnification)
    #expect(left.visibleOrigin == right.visibleOrigin)

    divider.position = 0.25
    divider.layoutSubtreeIfNeeded()
    #expect(abs(left.visibleRect.width - divider.bounds.width / 4) <= 1)
    #expect(divider.handle.frame.midX == divider.dividerX)
  }

  @Test func dividerMovesWithTheArrowKeysInStepsAndFinelyWithOption() async throws {
    let (controller, images, _) = try await Self.column()
    controller.showSwipe(nil)
    let handle = try #require(images.divider?.handle)
    let window = try #require(controller.window)
    #expect(window.makeFirstResponder(handle))
    handle.position = 0.5

    handle.keyDown(with: try event(SessionCommand.rightArrow, in: window))
    #expect(handle.percent == 55)
    handle.keyDown(with: try event(SessionCommand.rightArrow, modifiers: .option, in: window))
    #expect(handle.percent == 56)
    handle.keyDown(with: try event(SessionCommand.leftArrow, in: window))
    #expect(handle.percent == 50)
    for _ in 1...30 {
      handle.keyDown(with: try event(SessionCommand.leftArrow, in: window))
    }
    #expect(handle.percent == 0)
  }

  /// The mouse drags the line from where it took hold of it, through the window as the mouse
  /// does; a click on the grip beside the line does not move it.
  @Test func dividerFollowsTheMouseFromWhereItTookHold() async throws {
    let (controller, images, _) = try await Self.column()
    controller.showSwipe(nil)
    let divider = try #require(images.divider)
    let window = try #require(controller.window)
    // The window takes clicks as it does in front.
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    divider.position = 0.5
    divider.layoutSubtreeIfNeeded()
    func send(_ type: NSEvent.EventType, atX x: CGFloat) throws {
      let point = divider.convert(CGPoint(x: x, y: divider.bounds.midY), to: nil)
      window.sendEvent(
        try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: 1)))
    }
    let line = divider.dividerX
    try send(.leftMouseDown, atX: line + 10)
    #expect(divider.handle.percent == 50)
    #expect(window.firstResponder === divider.handle)
    try send(.leftMouseDragged, atX: divider.bounds.width * 0.7 + 10)
    try send(.leftMouseUp, atX: divider.bounds.width * 0.7 + 10)
    #expect(divider.handle.percent == 70)
  }

  /// Scrolling and a double-click on the line act on the images below it, as anywhere on them.
  @Test func scrollingAndDoubleClicksOnTheLineGoToTheImages() async throws {
    let (controller, images, _) = try await Self.column(width: 2400, height: 1800)
    controller.showSwipe(nil)
    let divider = try #require(images.divider)
    let window = try #require(controller.window)
    // The window takes clicks as it does in front.
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    let right = try #require(images.panes[.b])
    controller.actualSize(nil)
    // A turn of a wheel of a mouse, which scrolls by lines and without momentum.
    let origin = right.visibleOrigin
    let wheel = try #require(
      CGEvent(
        scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: -3, wheel2: -3,
        wheel3: 0))
    wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
    divider.handle.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
    #expect(right.visibleOrigin != origin)

    let point = divider.convert(CGPoint(x: divider.dividerX, y: divider.bounds.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      window.sendEvent(
        try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2,
            pressure: 1)))
    }
    #expect(images.isFitted)
  }

  /// Tab reaches the divider after the images, and the View menu moves it.
  @Test func tabReachesTheDividerAndTheMenuMovesIt() async throws {
    let (controller, images, _) = try await Self.column()
    controller.showSwipe(nil)
    let window = try #require(controller.window)
    let handle = try #require(images.divider?.handle)
    let (left, right) = (try #require(images.panes[.a]), try #require(images.panes[.b]))
    #expect(window.makeFirstResponder(left))
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder === right)
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder === handle)
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder === left)
    try press(SessionCommand.backTab, modifiers: .shift, in: controller)
    #expect(window.firstResponder === handle)
    // On the divider, the arrow keys move it.
    handle.position = 0.5
    try press(SessionCommand.rightArrow, in: controller)
    #expect(handle.percent == 55)

    #expect(SessionCommand.groups(in: .view).contains { $0.contains(.moveDividerLeft) })
    #expect(SessionCommand.moveDividerLeft.title == "Move Divider Left")
    controller.moveDividerLeft(nil)
    #expect(handle.percent == 50)
    controller.moveDividerRight(nil)
    #expect(handle.percent == 55)
    controller.showSideBySide(nil)
    #expect(!controller.canPerform(.moveDividerRight))
  }

  @Test func dividerIsASliderForVoiceOverWithItsPlaceInPercent() async throws {
    let (controller, images, _) = try await Self.column()
    controller.showSwipe(nil)
    let handle = try #require(images.divider?.handle)
    handle.position = 0.5
    #expect(handle.isAccessibilityElement())
    #expect(handle.accessibilityRole() == .slider)
    #expect(handle.accessibilityLabel() == "Divider")
    #expect(handle.accessibilityValue() as? NSNumber == 50)
    #expect(handle.accessibilityValueDescription() == "50 percent")
    #expect(handle.accessibilityPerformIncrement())
    #expect(handle.accessibilityValue() as? NSNumber == 55)
    #expect(handle.accessibilityPerformDecrement() && handle.accessibilityPerformDecrement())
    #expect(handle.accessibilityValueDescription() == "45 percent")
    #expect(handle.canBecomeKeyView && handle.acceptsFirstResponder)
  }

  /// A window that opens in Swipe stands the divider in the middle of the images, also as the
  /// window grows, until the user moves it.
  @Test func dividerOfANewWindowKeepsToTheImagesUntilTheUserMovesIt() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 640, height: 640, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new, view: .swipe)
    let window = try #require(controller.window)
    let images = try #require(controller.phase.images)
    let divider = try #require(images.divider)
    let right = try #require(images.panes[.b])
    func isInTheMiddle() throws -> Bool {
      window.contentView?.layoutSubtreeIfNeeded()
      let shown = try #require(right.shownImageFrame)
      return abs(divider.dividerX - shown.midX) <= 1
    }
    #expect(controller.shownImageView == .swipe)
    #expect(try isInTheMiddle())
    window.setContentSize(CGSize(width: window.frame.width + 300, height: window.frame.height))
    #expect(try isInTheMiddle())

    divider.handle.step(by: 1, fine: false)
    let moved = divider.position
    window.setContentSize(CGSize(width: window.frame.width + 200, height: window.frame.height))
    window.contentView?.layoutSubtreeIfNeeded()
    #expect(divider.position == moved)
  }

  @Test func swipeActsOnlyOnTwoImagesOfAComparison() async throws {
    #expect(SessionCommand.groups(in: .view).contains { $0.contains(.showSwipe) })
    #expect(SessionCommand.showSwipe.title == "Swipe")
    #expect(SessionCommand.showSwipe.keyEquivalent(in: .diff)?.key == "3")
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    #expect(controller.canPerform(.showSwipe))

    let added = try await SampleImages.controller(old: URL(filePath: "/dev/null"), new: new)
    #expect(!added.canPerform(.showSwipe))
    #expect(!added.canPerform(.showToggle))
    #expect(added.phase.images?.divider == nil)

    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    #expect(!text.canPerform(.showSwipe))
  }

  @Test func swipeStaysAcrossFilesAndTheFocusComesAlong() async throws {
    let (controller, images, _) = try await Self.column()
    let window = try #require(controller.window)
    let right = try #require(images.panes[.b])
    #expect(window.makeFirstResponder(right))
    controller.showSwipe(nil)
    #expect(window.firstResponder === images.divider?.handle)

    controller.showSideBySide(nil)
    #expect(images.divider?.window == nil)
    #expect(images.panes.values.allSatisfy { $0.window === window })
    #expect(window.firstResponder === images.panes[images.shownInColumn])
    controller.showSwipe(nil)
    #expect(images.showsDivider)
    #expect(images.divider?.window === window)
  }

  /// The line of the divider stands out from any image between its thin lines in the background
  /// of text.
  @Test(arguments: Look.all)
  func lineOfTheDividerStandsOutFromItsEdges(look: Look) throws {
    let colors = ImageColors(DisplayOptions(increasesContrast: look.increasesContrast))
    let line = try #require(Contrast.resolve(colors.dividerLine, in: look.appearance))
    let halo = try #require(Contrast.resolve(colors.halo, in: look.appearance))
    #expect(Contrast.ratio(line, halo) >= 3, "\(look.name)")
  }
}
