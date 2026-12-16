import AppKit
import ImageCompare
import MergeModel
import Testing

@testable import SeamergeUI

/// Where an image stands in its pane and what the spotlight covers: a fitted image in the middle
/// of the pane in every view, as Preview shows it, an image zoomed beyond its pane from its edge,
/// and the shade of the spotlight over the images alone, the base of a merge included.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImagePlacementTests {
  /// The window of two tall images of `width` by 400 pixels, 200 unless a test asks for another,
  /// whose newer one has a dark square of 20 pixels at 90, 190 from the top left, once compared,
  /// so that the panes, wider than tall, leave room beside the fitted images; in `window`.
  private static func window(
    width: Int = 200, in window: SessionWindow = SessionWindow()
  ) async throws -> (SessionWindowController, ImagePanes) {
    let (old, new) = try SampleImages.pair(
      width: width, height: 400, changedAt: CGPoint(x: 90, y: 190), changedSide: 20,
      in: try SampleImages.folder())
    let controller = try await SampleImages.controller(old: old, new: new, window: window)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    return (controller, images)
  }

  /// Whether `first` and `second` lie within a point of each other.
  private static func isNear(_ first: CGFloat, _ second: CGFloat) -> Bool {
    abs(first - second) <= 1
  }

  /// The panes that show an image now.
  private static func shownPanes(of images: ImagePanes) -> [ImagePaneView] {
    images.panes.values.filter { $0.window != nil && !$0.isHiddenOrHasHiddenAncestor }
  }

  @Test(arguments: [ImageView.sideBySide, .highlight, .swipe, .toggle])
  func aFittedImageStandsInTheMiddleOfItsPane(view: ImageView) async throws {
    let (controller, images) = try await Self.window()
    _ = NSApp.sendAction(view.command.action, to: controller, from: nil)
    controller.window?.contentView?.layoutSubtreeIfNeeded()
    #expect(images.isFitted)
    let panes = Self.shownPanes(of: images)
    #expect(!panes.isEmpty)
    for pane in panes {
      let room = pane.roomFrame
      let shown = try #require(pane.shownImageFrame)
      // The image fills the height and leaves room on both sides, as much on the left as on the
      // right.
      #expect(shown.width < room.width - 40, "\(view)")
      #expect(Self.isNear(shown.midX, room.midX), "\(view): \(shown) in \(room)")
      #expect(Self.isNear(shown.midY, room.midY), "\(view): \(shown) in \(room)")
    }
    // The divider stands in the middle of the images, which is the middle of the panes now.
    if view == .swipe, let divider = images.divider, let right = images.panes[.b] {
      let shown = try #require(right.shownImageFrame)
      let middle = divider.convert(CGPoint(x: shown.midX, y: 0), from: right).x
      #expect(Self.isNear(divider.dividerX, middle))
    }
  }

  /// A centered image starts on a whole pixel of the display, on a display of one pixel per point
  /// and of two, fitted and zoomed, so that from the actual size on its pixels stay sharp.
  @Test(arguments: [CGFloat(1), 2])
  func aCenteredImageStartsOnAWholePixelOfTheDisplay(scale: CGFloat) async throws {
    let window = ScaledSessionWindow()
    window.scale = scale
    // An odd width leaves an odd gap beside the image, which a half would split.
    let (controller, images) = try await Self.window(width: 201, in: window)
    for view in [ImageView.sideBySide, .swipe] {
      _ = NSApp.sendAction(view.command.action, to: controller, from: nil)
      for zooms in [false, true] {
        if zooms {
          controller.actualSize(nil)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        let panes = Self.shownPanes(of: images)
        #expect(!panes.isEmpty)
        for pane in panes {
          let shown = try #require(pane.shownImageFrame)
          #expect(shown.width < pane.roomFrame.width, "\(view), zoomed: \(zooms)")
          let edge = pane.convert(shown, to: nil).origin
          // Within the rounding of the zoom, which a fitted zoom keeps a hair below its exact
          // value.
          for pixels in [edge.x * scale, edge.y * scale] {
            #expect(
              abs(pixels - pixels.rounded()) < 0.01,
              "\(view), zoomed: \(zooms), scale \(scale): \(edge)")
          }
          // The clip view leaves a whole number of pixels of the display beside the image itself,
          // whatever AppKit does with the place it asks for.
          let clip = pane.scrollView.contentView
          let frame = try #require(clip.documentView?.frame)
          let bounds = clip.constrainBoundsRect(clip.bounds)
          let pixelsPerUnit = scale * clip.frame.width / bounds.width
          for gap in [frame.minX - bounds.minX, frame.minY - bounds.minY] where gap > 0 {
            let pixels = gap * pixelsPerUnit
            #expect(abs(pixels - pixels.rounded()) < 0.01, "\(view), scale \(scale): \(pixels)")
          }
        }
        if zooms {
          controller.zoomToFit(nil)
        }
      }
    }
  }

  /// Zoomed beyond its pane, the image starts at the edge of the pane and scrolls as before;
  /// where it still fits across, it stays in the middle across.
  @Test func anImageZoomedBeyondItsPaneStartsAtItsEdge() async throws {
    let (controller, images) = try await Self.window()
    let right = try #require(images.panes[.b])
    controller.actualSize(nil)
    for _ in 1...3 {
      controller.zoomIn(nil)
    }
    let room = right.roomFrame
    let frameSize = try #require(right.frameSize)
    #expect(frameSize.height * right.magnification > room.height)
    right.show(magnification: right.magnification, origin: CGPoint(x: -1e9, y: -1e9))
    let shown = try #require(right.shownImageFrame)
    #expect(Self.isNear(shown.minY, room.minY + WindowMetrics.imageMargin))
    if frameSize.width * right.magnification < room.width {
      #expect(Self.isNear(shown.midX, room.midX))
    } else {
      #expect(Self.isNear(shown.minX, room.minX + WindowMetrics.imageMargin))
    }
  }

  /// A double-click on the middle of the centered image, sent through the window as the mouse
  /// does, reaches the image, and a jump brings the change into view where it lies.
  @Test func clicksAndJumpsFindTheImageWhereItStands() async throws {
    let (controller, images) = try await Self.window()
    let window = try #require(controller.window)
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    let right = try #require(images.panes[.b])
    controller.zoomIn(nil)
    #expect(!images.isFitted)
    let shown = try #require(right.shownImageFrame)
    let point = right.convert(CGPoint(x: shown.midX, y: shown.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      window.sendEvent(
        try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2,
            pressure: 1)))
    }
    #expect(images.isFitted)
    #expect(window.firstResponder === right)

    controller.selectNextChange(nil)
    let rim = try #require(right.highlight.rimFrame)
    let image = try #require(right.shownImageFrame)
    let change = right.convert(rim, from: right.highlight)
    // The change lies at 90 to 110 of 200 pixels across, in the middle of the image.
    #expect(Self.isNear(change.midX, image.midX))
    #expect(image.insetBy(dx: -10, dy: -10).contains(change))
  }

  /// The shade of the spotlight lies over the image only: the empty room beside a small image
  /// stays as it is.
  @Test(arguments: [ImageView.sideBySide, .swipe])
  func theSpotlightShadesTheImageAndNotTheRoomAroundIt(view: ImageView) async throws {
    let (controller, images) = try await Self.window()
    _ = NSApp.sendAction(view.command.action, to: controller, from: nil)
    controller.window?.contentView?.layoutSubtreeIfNeeded()
    for pane in Self.shownPanes(of: images) {
      let highlight = pane.highlight
      #expect(highlight.showsShade)
      let shown = try #require(pane.shownImageFrame)
      let shaded = pane.convert(highlight.shadedRect, from: highlight)
      #expect(shaded.width < pane.roomFrame.width - 40)
      #expect(Self.isNear(shaded.minX, shown.minX) && Self.isNear(shaded.maxX, shown.maxX))
      #expect(Self.isNear(shaded.minY, shown.minY) && Self.isNear(shaded.maxY, shown.maxY))
      #expect(highlight.spotlightOpenings.count == 1)
    }
  }

  /// In a merge, the base shows under the same spotlight as the sides: shaded on its image, with
  /// an opening over each area that a side changed in it, and none while the spotlight is off.
  @Test func theBaseOfAMergeShowsUnderTheSameSpotlightAsTheSides() async throws {
    let files = try ImageMerges.write(in: try SampleImages.folder())
    let controller = try await ImageMerges.controller(files)
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    let panes = try [Role.a, .base, .b].map { try #require(images.panes[$0]) }
    let (a, base, b) = (panes[0], panes[1], panes[2])
    let changedByA = try #require(a.changes)
    let changedByB = try #require(b.changes)
    #expect(base.changes == nil)
    let lit = [changedByA, changedByB].flatMap { changes in
      changes.areas.indices.map(changes.rect(of:))
    }
    #expect(base.highlight.litAreas == lit)
    for pane in panes {
      #expect(pane.highlight.showsShade, "\(pane.role)")
      let shown = try #require(pane.shownImageFrame)
      let shaded = pane.convert(pane.highlight.shadedRect, from: pane.highlight)
      #expect(Self.isNear(shaded.width, shown.width) && Self.isNear(shaded.minX, shown.minX))
    }
    #expect(base.highlight.spotlightOpenings.count == lit.count)
    #expect(
      base.highlight.spotlightOpenings.count
        == a.highlight.spotlightOpenings.count + b.highlight.spotlightOpenings.count)

    controller.toggleChangeSpotlight(nil)
    for pane in panes {
      #expect(!pane.highlight.showsShade, "\(pane.role)")
    }
  }

  /// The navigator of the base, zoomed on its own, marks the places that the sides changed in
  /// it, as its spotlight lights them, and none while the spotlight is off.
  @Test func theNavigatorOfTheBaseMarksWhatTheSidesChanged() async throws {
    let files = try ImageMerges.write(in: try SampleImages.folder())
    let controller = try await ImageMerges.controller(files)
    let window = try #require(controller.window)
    defer { window.close() }
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    let base = try #require(images.panes[.base])
    if images.isCoupled {
      controller.toggleScrollSynchronization(nil)
    }
    #expect(!images.zoomsTogether)
    #expect(window.makeFirstResponder(base))
    while !base.isZoomedBeyondItsRoom, images.zoomedIn(focused: base) != nil {
      controller.zoomIn(nil)
    }
    #expect(base.isZoomedBeyondItsRoom)
    images.updateNavigators()
    let navigator = base.navigator
    let lit = base.highlight.litAreas
    #expect(lit.count == 2)
    #expect(navigator.markCenters.count == lit.count)
    // The navigator fits the image of 256 pixels in the middle of itself.
    let size = navigator.bounds.size
    let scale = min(size.width, size.height) / 256
    let origin = CGPoint(x: (size.width - 256 * scale) / 2, y: (size.height - 256 * scale) / 2)
    for area in lit {
      let center = CGPoint(x: origin.x + area.midX * scale, y: origin.y + area.midY * scale)
      #expect(
        navigator.markCenters.contains {
          abs($0.x - center.x) <= 1 && abs($0.y - center.y) <= 1
        }, "\(center) in \(navigator.markCenters)")
    }

    controller.toggleChangeSpotlight(nil)
    #expect(navigator.markCenters.isEmpty)
  }
}
