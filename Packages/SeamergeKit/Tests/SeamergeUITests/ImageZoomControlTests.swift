import AppKit
import ImageCompare
import MergeModel
import Testing

@testable import SeamergeUI

/// The way back to the whole image: a jump zooms in only on a change too small to see, the zoom
/// in the footer fits the images with one click and says how large they show, a double-click
/// fits them and a second one goes back, and Escape fits them while they are zoomed.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageZoomControlTests {
  /// The window of two images of `width` by `height` whose newer one has dark squares of `side`
  /// pixels at `places`, from the top left, once compared.
  private static func window(
    width: Int = 640, height: Int = 480, side: Int = 40, places: [CGPoint]
  ) async throws -> (SessionWindowController, ImagePanes) {
    let folder = try SampleImages.folder()
    func base(_ context: CGContext) {
      context.setFillColor(CGColor(gray: 0.85, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    let old = try SampleImages.write(
      width: width, height: height, named: "old.png", in: folder, draw: base)
    let new = try SampleImages.write(width: width, height: height, named: "new.png", in: folder) {
      base($0)
      $0.setFillColor(CGColor(gray: 0.1, alpha: 1))
      for place in places {
        $0.fill(
          CGRect(
            x: place.x, y: CGFloat(height) - place.y - CGFloat(side), width: CGFloat(side),
            height: CGFloat(side)))
      }
    }
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    return (controller, images)
  }

  @Test func aJumpKeepsTheZoomOfAChangeLargeEnoughToSee() async throws {
    let (controller, images) = try await Self.window(places: [CGPoint(x: 304, y: 224)])
    let right = try #require(images.panes[.b])
    let fitted = right.magnification
    #expect(images.isFitted)

    controller.selectNextChange(nil)
    #expect(right.magnification == fitted)
    #expect(images.isFitted && !controller.canPerform(.zoomToFit))
    #expect(images.changes?.current == 0)
  }

  @Test func aJumpZoomsInOnATinyChangeOnlyAsFarAsItTakesToSeeIt() async throws {
    let (controller, images) = try await Self.window(
      width: 3200, height: 2400, side: 16, places: [CGPoint(x: 1600, y: 1200)])
    let right = try #require(images.panes[.b])
    let scale = try #require(controller.window?.backingScaleFactor)
    #expect(16 * right.magnification < WindowMetrics.changeDotThreshold)

    controller.selectNextChange(nil)
    let actualSize = 1 / scale
    // 32 points for 16 pixels take 2 points per pixel, a step of Zoom In.
    #expect(16 * right.magnification >= WindowMetrics.zoomedChangeSide)
    #expect(16 * right.magnification / 2 < WindowMetrics.zoomedChangeSide)
    #expect(right.magnification <= actualSize * 8)
    #expect(right.visibleImageRect.contains(CGRect(x: 1600, y: 1200, width: 16, height: 16)))
  }

  @Test func aChangeOutOfViewComesIntoViewAtTheSameZoom() async throws {
    let (controller, images) = try await Self.window(
      width: 2400, height: 1800, places: [CGPoint(x: 2200, y: 1600)])
    let right = try #require(images.panes[.b])
    controller.actualSize(nil)
    right.scrollView.contentView.scroll(to: .zero)
    let zoom = right.magnification
    #expect(!right.visibleImageRect.contains(CGRect(x: 2200, y: 1600, width: 40, height: 40)))

    controller.selectNextChange(nil)
    #expect(right.magnification == zoom)
    #expect(right.visibleImageRect.contains(CGRect(x: 2200, y: 1600, width: 40, height: 40)))
  }

  @Test func doubleClickFitsTheImagesAndASecondOneGoesBack() async throws {
    let (controller, images) = try await Self.window(places: [CGPoint(x: 304, y: 224)])
    let window = try #require(controller.window)
    // The window takes clicks as it does in front.
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    let right = try #require(images.panes[.b])
    controller.actualSize(nil)
    controller.zoomIn(nil)
    let zoom = right.magnification
    let origin = right.visibleOrigin
    func doubleClick() throws {
      // Through the window, as the mouse does: the click lands on the view under the pointer.
      let point = right.convert(CGPoint(x: right.bounds.midX, y: right.bounds.midY), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        window.sendEvent(
          try #require(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [], timestamp: 0,
              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2,
              pressure: 1)))
      }
    }

    try doubleClick()
    #expect(images.isFitted && right.magnification < zoom)

    try doubleClick()
    #expect(!images.isFitted && right.magnification == zoom)
    #expect(right.visibleOrigin == origin)
  }

  /// Escape, pressed as the keyboard does, fits zoomed images from an image and from the
  /// divider; fitted, it has nothing to do and goes on.
  @Test func escapeFitsZoomedImagesAndOtherwiseGoesOn() async throws {
    let (controller, images) = try await Self.window(places: [CGPoint(x: 304, y: 224)])
    let window = try #require(controller.window)
    let right = try #require(images.panes[.b])
    #expect(window.makeFirstResponder(right) && controller.isInBlockMode)
    controller.actualSize(nil)
    controller.zoomIn(nil)
    #expect(!images.isFitted)

    try press("\u{1b}", in: controller)
    #expect(images.isFitted)
    #expect(controller.handleKeyDown(try event("\u{1b}", in: window)) == false)

    controller.showSwipe(nil)
    let handle = try #require(images.divider?.handle)
    #expect(window.makeFirstResponder(handle))
    controller.zoomIn(nil)
    #expect(!images.isFitted)
    try press("\u{1b}", in: controller)
    #expect(images.isFitted)
  }

  @Test func footerShowsOnlyTheControlsOfImagesWithTheirZoom() async throws {
    let (controller, images) = try await Self.window(places: [CGPoint(x: 304, y: 224)])
    let footer = controller.content.footer
    #expect(footer.comparisonModeButton.isHidden && footer.syntaxChoiceButton.isHidden)
    #expect(FooterToggle.allCases.allSatisfy { footer.button(of: $0)?.isHidden != false })
    let buttons = footer.imageZoomButtons
    #expect(buttons.count == 3 && !buttons.contains { $0.isHidden })
    let percent = try #require(images.percentOfActualSize(focused: nil))
    #expect(footer.imageZoomField.stringValue == "\(percent) %")
    #expect(buttons[2].toolTip == SessionCommand.zoomToFit.help)
    #expect(!buttons[2].isEnabled)

    // Each button sends the command of the View menu, which the window takes.
    #expect(buttons.map(\.action) == [.zoomOut, .zoomIn, .zoomToFit].map(\SessionCommand.action))
    func click(_ button: NSButton) throws {
      let action = try #require(button.action)
      #expect(NSApp.sendAction(action, to: controller, from: button))
      controller.stateDidChange()
    }
    try click(buttons[1])
    let zoomed = try #require(images.percentOfActualSize(focused: nil))
    #expect(zoomed > percent)
    #expect(footer.imageZoomField.stringValue == "\(zoomed) %")
    #expect(buttons[2].isEnabled)

    try click(buttons[2])
    #expect(images.isFitted)
    #expect(footer.imageZoomField.stringValue == "\(percent) %")

    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    let textButtons = text.content.footer.imageZoomButtons
    #expect(!textButtons.contains { !$0.isHidden })
    #expect(!text.content.footer.syntaxChoiceButton.isHidden)
  }

  @Test func toggleShowsTheZoomOfTheImageInView() async throws {
    let (controller, images) = try await Self.window(
      width: 3200, height: 2400, side: 16, places: [CGPoint(x: 1600, y: 1200)])
    controller.showToggle(nil)
    controller.selectNextChange(nil)
    let right = try #require(images.panes[.b])
    #expect(right.window != nil && images.panes[.a]?.window == nil)
    let scale = try #require(controller.window?.backingScaleFactor)
    let percent = Int((right.magnification * scale * 100).rounded())
    #expect(controller.content.footer.imageZoomField.stringValue == "\(percent) %")
  }
}
