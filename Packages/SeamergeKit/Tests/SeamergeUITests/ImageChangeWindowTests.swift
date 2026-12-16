import AppKit
import ImageCompare
import MergeModel
import PaneKit
import Testing
import UniformTypeIdentifiers

@testable import SeamergeUI

/// The changed areas of two images in a window: highlighted above the images, counted in the
/// toolbar, stepped through with the commands of the Go menu and the keys of block mode, zoomed
/// in on, and named for VoiceOver.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageChangeWindowTests {
  /// Two images of 640 by 480 pixels whose newer one has a dark area of 40 by 32 pixels in the
  /// middle and another at the bottom right.
  private static func twoChanges() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    func base(_ context: CGContext) {
      context.setFillColor(CGColor(gray: 0.85, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
    }
    let old = try SampleImages.write(width: 640, height: 480, named: "old.png", in: folder) {
      base($0)
    }
    let new = try SampleImages.write(width: 640, height: 480, named: "new.png", in: folder) {
      base($0)
      $0.setFillColor(CGColor(gray: 0.1, alpha: 1))
      // The origin lies at the bottom left: 480 - 224 - 32 and 480 - 400 - 32.
      $0.fill(CGRect(x: 304, y: 224, width: 40, height: 32))
      $0.fill(CGRect(x: 560, y: 48, width: 40, height: 32))
    }
    return (old, new)
  }

  private static let middle = CGRect(x: 304, y: 224, width: 40, height: 32)

  /// The window of the two changes, once their pixels are compared, with what VoiceOver hears.
  private static func comparedWindow(
    options: DisplayOptions = DisplayOptions(reducesMotion: true)
  ) async throws -> (SessionWindowController, ImagePanes, Announcements) {
    let (old, new) = try twoChanges()
    let controller = try await SampleImages.controller(old: old, new: new, options: options)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    return (controller, images, announcements)
  }

  /// What VoiceOver hears.
  private final class Announcements {
    var texts: [String] = []
  }

  @Test func changesAreCountedInTheToolbarAndSteppedThroughInOrder() async throws {
    let (old, new) = try Self.twoChanges()
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    #expect(controller.toolbarCount == .waiting)
    #expect(!controller.canPerform(.nextChange))
    await images.waitForComparison()
    #expect(
      images.changes?.areas == [
        PixelRect(x: 304, y: 224, width: 40, height: 32),
        PixelRect(x: 560, y: 400, width: 40, height: 32),
      ])
    #expect(SessionToolbar.countText(controller.toolbarCount) == "2 Changes")
    #expect(controller.canPerform(.nextChange) && controller.canPerform(.firstChange))
    #expect(controller.canPerform(.lastChange) && !controller.canPerform(.previousChange))
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.selectNextChange(nil)
    #expect(SessionToolbar.countText(controller.toolbarCount) == "Change 1 of 2")
    #expect(announcements.last == "Change 1 of 2, 40 by 32 pixels, center")
    #expect(!controller.canPerform(.firstChange) && !controller.canPerform(.previousChange))

    controller.selectNextChange(nil)
    #expect(SessionToolbar.countText(controller.toolbarCount) == "Change 2 of 2")
    #expect(announcements.last == "Change 2 of 2, 40 by 32 pixels, bottom right")
    #expect(!controller.canPerform(.nextChange) && !controller.canPerform(.lastChange))

    controller.selectFirstChange(nil)
    #expect(images.changes?.current == 0)
    controller.selectLastChange(nil)
    #expect(images.changes?.current == 1)
    controller.selectPreviousChange(nil)
    #expect(images.changes?.current == 0)
  }

  @Test func keysOfBlockModeThatDoNothingForImagesDoNothingButTheSideArrowsScroll() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let window = try #require(controller.window)
    #expect(window.firstResponder === images.panes[.a])
    // Keys of conflicts, decisions and Return reach no view, so that nothing types or beeps.
    for (key, modifiers) in [
      ("n", NSEvent.ModifierFlags()), ("2", []), ("4", []), ("6", []), ("1", .option), ("\r", []),
      ("\u{3}", []), ("j", []),
    ] {
      #expect(controller.handleKeyDown(try event(key, modifiers: modifiers, in: window)), "\(key)")
    }
    for key in [SessionCommand.leftArrow, SessionCommand.rightArrow] {
      #expect(!controller.handleKeyDown(try event(key, in: window)))
    }
  }

  @Test func glideDecodesTheImagesOnceForWhereItEnds() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(
      width: 3200, height: 2400, changedAt: CGPoint(x: 1600, y: 1200), changedSide: 16,
      in: folder)
    let controller = try await SampleImages.controller(
      old: old, new: new, options: DisplayOptions())
    let window = try #require(controller.window)
    window.orderFront(nil)
    defer { window.close() }
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    let left = try #require(images.panes[.a])
    let fitted = left.requestedSide

    controller.selectNextChange(nil)
    let glide = try #require(images.glide)
    let pixelSize = try #require(left.image?.info.pixelSize)
    let end = ImageRendition.longestSide(
      toShow: pixelSize, at: glide.end.magnification, backingScale: window.backingScaleFactor)
    #expect(end > fitted)
    #expect(left.requestedSide == end)
    // The zoom on the way, as the display paces it, decodes nothing more.
    for step in 1...9 {
      let place = ImageGlide.place(from: glide.start, to: glide.end, at: CGFloat(step) / 10)
      left.show(magnification: place.magnification, center: place.center)
      #expect(left.requestedSide == end, "step \(step)")
    }
    glide.finish()
  }

  @Test func keysOfBlockModeStepThroughTheChangesAndSideArrowsScroll() async throws {
    let (controller, images, announcements) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    #expect(controller.window?.firstResponder === left && controller.isInBlockMode)

    try press(SessionCommand.downArrow, in: controller)
    #expect(images.changes?.current == 0)
    try press(SessionCommand.upArrow, in: controller)
    #expect(images.changes?.current == 0)
    #expect(announcements.texts.last == "No previous change")
    try press(SessionCommand.end, in: controller)
    #expect(images.changes?.current == 1)
    try press(SessionCommand.home, in: controller)
    #expect(images.changes?.current == 0)

    // The side arrows copy text; beside images they scroll.
    controller.actualSize(nil)
    controller.zoomIn(nil)
    left.scrollView.contentView.scroll(to: CGPoint(x: 200, y: 0))
    let origin = left.visibleOrigin
    try press(SessionCommand.leftArrow, in: controller)
    #expect(left.visibleOrigin.x < origin.x)
    #expect(!controller.hasUnsavedChanges)
  }

  @Test func tabAndNextPaneMoveTheFocusFromImageToImage() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let window = try #require(controller.window)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(controller.canPerform(.nextPane) && controller.canPerform(.previousPane))
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder === right)
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder === left)
    controller.selectPreviousPane(nil)
    #expect(window.firstResponder === right)
  }

  @Test func tabLeavesTheImagesForTheControlsUnderKeyboardNavigation() async throws {
    let (old, new) = try Self.twoChanges()
    let controller = try await SampleImages.windowOfSeveralFiles(
      old: old, new: new,
      options: DisplayOptions(reducesMotion: true, navigatesWithKeyboard: true))
    let window = try #require(controller.window)
    defer { window.close() }
    let images = try #require(controller.phase.images)
    let right = try #require(images.panes[.b])
    window.recalculateKeyViewLoop()
    window.makeFirstResponder(right)
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder !== right)
    #expect(window.firstResponder !== images.panes[.a])
  }

  @Test func newImageTakesTheFocusBesideAnEmptyPaneThatTakesItAsWell() async throws {
    let folder = try SampleImages.folder()
    let (_, new) = try SampleImages.pair(in: folder)
    let controller = try await SampleImages.controller(old: URL(filePath: "/dev/null"), new: new)
    let images = try #require(controller.phase.images)
    #expect(controller.window?.firstResponder === images.panes[.b])
    // As the empty pane of text of a new file does.
    controller.selectNextPane(nil)
    #expect(controller.window?.firstResponder === images.panes[.a])
    #expect(!controller.canPerform(.nextChange))
    #expect(controller.toolbarCount == .nothing)
  }

  @Test func swapSidesPutsEachImageOnTheOtherSideAndKeepsTheFocus() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    controller.showHighlight(nil)
    let window = try #require(controller.window)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(controller.canPerform(.swapSides))
    #expect(left.convert(left.bounds, to: nil).minX < right.convert(right.bounds, to: nil).minX)

    controller.swapSides(nil)
    #expect(controller.presentation.arrangement.leadingRole == .b)
    #expect(right.convert(right.bounds, to: nil).minX < left.convert(left.bounds, to: nil).minX)
    #expect(window.firstResponder === left)
    // The newer image keeps the overlay of the changes, on whichever side it stands.
    #expect(right.highlight.showsOverlay && !left.highlight.showsOverlay)
  }

  @Test func imagesOfAnotherSizeOrWithoutVisibleChangesHaveNoChangesToStepThrough() async throws {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 40, height: 30, named: "old.png", in: folder) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }
    let new = try SampleImages.write(
      width: 40, height: 30, as: .tiff, named: "new.tiff", in: folder
    ) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }
    let same = try await SampleImages.controller(old: old, new: new)
    await same.phase.images?.waitForComparison()
    #expect(same.phase.images?.outcome == .compared(.noVisibleChanges))
    #expect(SessionToolbar.countText(same.toolbarCount) == "No Changes")
    #expect(!same.canPerform(.nextChange) && !same.canPerform(.lastChange))

    let (small, _) = try SampleImages.pair(width: 20, height: 20, in: try SampleImages.folder())
    let resized = try await SampleImages.controller(old: small, new: old)
    await resized.phase.images?.waitForComparison()
    #expect(resized.phase.images?.outcome == .compared(.sizeChanged))
    #expect(resized.toolbarCount == .nothing)
    #expect(resized.phase.images?.panes[.a]?.highlight.areas.isEmpty == true)
  }

  @Test func changesOfAnSVGFileShownAsImageAreSteppedThroughInItsUnits() async throws {
    let session = try await SampleDiffs.diff(
      old: SampleImages.svg(color: "#3366cc"), new: SampleImages.svg(color: "#cc3366"),
      label: "Icons/dot.svg")
    let controller = try Windows.controller(for: session)
    controller.toggleImageView(nil)
    await controller.imageDisplay.drawing?.value
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    #expect(SessionToolbar.countText(controller.toolbarCount) == "1 Change")
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    controller.selectNextChange(nil)
    #expect(images.changes?.current == 0)
    // The circle is compared drawn at twice its size, 64 pixels on the cells of the
    // comparison; VoiceOver hears the units of the file.
    #expect(announcements.last == "Change 1 of 1, 32 by 32 pixels, center")
    #expect(!controller.canPerform(.nextChange))
  }

  /// Where the area of change `index` of `pane` stands on the screen, worked out through the
  /// window rather than as VoiceOver asks for it.
  private static func screenFrame(ofChange index: Int, in pane: ImagePaneView) -> CGRect {
    let highlight = pane.highlight
    let inWindow = highlight.convert(highlight.shownRect(of: index), to: nil)
    return pane.window?.convertToScreen(inWindow) ?? .null
  }

  @Test func changesStandForVoiceOverWhereTheyStandOnTheScreen() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    let elements = try #require(left.accessibilityChildren() as? [ImageChangeElement])
    func expectInPlace(_ moment: String) {
      for element in elements {
        let expected = Self.screenFrame(ofChange: element.index, in: left)
        let frame = element.accessibilityFrame()
        #expect(
          abs(frame.minX - expected.minX) < 1 && abs(frame.minY - expected.minY) < 1
            && abs(frame.width - expected.width) < 1 && abs(frame.height - expected.height) < 1,
          "\(moment), change \(element.index + 1): \(frame) instead of \(expected)")
      }
    }
    // The second change lies off the middle, at the bottom right.
    expectInPlace("fitted")
    controller.selectLastChange(nil)
    expectInPlace("after the jump")
    let origin = left.visibleOrigin
    left.scrollView.contentView.scroll(to: CGPoint(x: origin.x - 20, y: origin.y - 30))
    expectInPlace("scrolled")
    controller.zoomOut(nil)
    expectInPlace("zoomed out")
  }

  @Test func voiceOverFindsEachChangeAsAnElementAndInTheRotorOfChanges() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    let children = try #require(left.accessibilityChildren() as? [NSAccessibilityElement])
    #expect(
      children.map { $0.accessibilityLabel() } == [
        "Change 1 of 2, 40 by 32 pixels, center", "Change 2 of 2, 40 by 32 pixels, bottom right",
      ])
    #expect(children[0].accessibilityFrame() == Self.screenFrame(ofChange: 0, in: left))

    let rotor = try #require(left.accessibilityCustomRotors().first)
    #expect(rotor.label == "Changes")
    let delegate = try #require(rotor.itemSearchDelegate)
    let parameters = NSAccessibilityCustomRotor.SearchParameters()
    parameters.searchDirection = .next
    let first = try #require(delegate.rotor(rotor, resultFor: parameters))
    #expect(first.customLabel == "Change 1 of 2, 40 by 32 pixels, center")
    // VoiceOver lands on the change itself, framed where its area stands.
    let element = try #require(first.targetElement as? ImageChangeElement)
    #expect(element.index == 0 && element === children[0])
    #expect(element.accessibilityFrame() == Self.screenFrame(ofChange: 0, in: left))
    parameters.currentItem = first
    let second = try #require(delegate.rotor(rotor, resultFor: parameters))
    #expect(second.customLabel?.hasPrefix("Change 2 of 2") == true)
    // Reading a change leaves the current change as it is.
    #expect(images.changes?.current == nil)

    let fitted = try #require(images.percentOfActualSize(focused: left))
    #expect(left.accessibilityValue() as? String == "\(fitted) percent")
    controller.actualSize(nil)
    #expect(left.accessibilityValue() as? String == "100 percent")
  }

  /// A jump to a change out of view glides there at the same zoom, unless the user asks for less
  /// motion; scrolling stops the glide.
  @Test func jumpGlidesUnlessTheUserAsksForLessMotionAndScrollingStopsIt() async throws {
    func zoomedOut(of controller: SessionWindowController, _ images: ImagePanes) throws
      -> CGFloat
    {
      controller.actualSize(nil)
      controller.zoomIn(nil)
      controller.zoomIn(nil)
      let left = try #require(images.panes[.a])
      left.scrollView.contentView.scroll(to: .zero)
      return left.magnification
    }
    let (moving, images, _) = try await Self.comparedWindow(options: DisplayOptions())
    let window = try #require(moving.window)
    window.orderFront(nil)
    defer { window.close() }
    let left = try #require(images.panes[.a])
    let zoom = try zoomedOut(of: moving, images)

    moving.selectNextChange(nil)
    let glide = try #require(images.glide)
    #expect(glide.isGliding)
    #expect(glide.start.magnification == zoom && glide.end.magnification == zoom)
    #expect(glide.end.center == CGPoint(x: Self.middle.midX, y: Self.middle.midY))
    glide.finish()
    #expect(!glide.isGliding)
    #expect(left.magnification == zoom)

    moving.selectNextChange(nil)
    let next = try #require(images.glide)
    #expect(next.isGliding)
    left.scrollView.contentView.scroll(to: CGPoint(x: 10, y: 10))
    #expect(!next.isGliding)

    let (still, stillImages, _) = try await Self.comparedWindow(
      options: DisplayOptions(reducesMotion: true))
    let stillWindow = try #require(still.window)
    stillWindow.orderFront(nil)
    defer { stillWindow.close() }
    let stillZoom = try zoomedOut(of: still, stillImages)
    still.selectNextChange(nil)
    #expect(stillImages.glide == nil)
    #expect(stillImages.panes[.a]?.magnification == stillZoom)
  }

}
