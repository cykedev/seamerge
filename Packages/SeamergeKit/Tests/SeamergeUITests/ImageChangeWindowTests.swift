import AppKit
import FolderCompareTestSupport
import GitSupport
import ImageCompare
import MergeModel
import PaneKit
import Testing
import UniformTypeIdentifiers

@testable import FolderCompare
@testable import SeamergeUI

/// The changed areas of two images in a window: outlined above the images, counted in the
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

  /// Whether `first` and `second` look the same in the light and the dark appearance.
  private static func isSame(_ first: NSColor, _ second: NSColor) -> Bool {
    [Look.light, .dark].allSatisfy { look in
      first.resolved(in: look.appearance) == second.resolved(in: look.appearance)
    }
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
      images.outcome
        == .compared(
          .changed([
            PixelRect(x: 304, y: 224, width: 40, height: 32),
            PixelRect(x: 560, y: 400, width: 40, height: 32),
          ])))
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

  @Test func jumpBringsTheChangeToTheMiddleZoomedInUntilItFillsHalfThePane() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    controller.toggleScrollSynchronization(nil)
    #expect(!images.isCoupled)

    controller.selectNextChange(nil)
    let magnification = left.magnification
    let room = left.roomForImage
    let area = Self.middle
    #expect(area.width * magnification <= room.width / 2)
    #expect(area.height * magnification <= room.height / 2)
    // The next step of the zoom would fill more than half the pane.
    #expect(
      area.width * magnification * 2 > room.width / 2
        || area.height * magnification * 2 > room.height / 2)
    // The middle of the change in the middle of the pane, though the zoom brought in scrollers.
    #expect(abs(left.visibleCenter.x - area.midX) < 1 && abs(left.visibleCenter.y - area.midY) < 1)
    // Both panes show the change, coupled or not.
    #expect(right.magnification == magnification)
    #expect(right.visibleOrigin == left.visibleOrigin)
    #expect(!images.isFitted && controller.canPerform(.zoomToFit))
  }

  @Test func outlinesStandOutsideTheChangedAreasAndOnlyThoseInViewShow() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    let outlines = left.outlines
    #expect(outlines.areas == [Self.middle, CGRect(x: 560, y: 400, width: 40, height: 32)])
    #expect(outlines.shownOutlines == [0, 1])
    for index in outlines.areas.indices {
      let area = outlines.shownRect(of: index)
      let line = outlines.lineFrame(of: index)
      // The line stands two points away from the area and hides none of its pixels.
      #expect(line.minX <= area.minX - 3 + 0.5 && line.maxX >= area.maxX + 3 - 0.5)
      let inside = line.insetBy(dx: outlines.lineWidth, dy: outlines.lineWidth)
      #expect(inside.contains(area))
    }

    controller.selectNextChange(nil)
    #expect(outlines.current == 0)
    #expect(outlines.lineWidth(of: 0) == outlines.lineWidth + 1)
    #expect(outlines.lineWidth(of: 1) == outlines.lineWidth)
    #expect(outlines.shownOutlines == [0])
    #expect(images.panes[.b]?.outlines.current == 0)
  }

  @Test func outlinesMoveWithTheImageWithoutDrawingAnew() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    let outlines = left.outlines
    controller.selectNextChange(nil)
    outlines.displayIfNeeded()
    let layers = try #require(outlines.layer?.sublayers)
    // A halo and a line for each change, whose borders the graphics card draws.
    #expect(layers.count == 4)
    let before = outlines.shownRect(of: 0)
    for _ in 1...10 {
      let origin = left.visibleOrigin
      left.scrollView.contentView.scroll(to: CGPoint(x: origin.x + 1, y: origin.y + 1))
      outlines.displayIfNeeded()
    }
    #expect(outlines.shownRect(of: 0).minX < before.minX)
    let after = try #require(outlines.layer?.sublayers)
    #expect(after.count == layers.count && zip(after, layers).allSatisfy { $0 === $1 })
    #expect(outlines.layer?.contents == nil && after.allSatisfy { $0.contents == nil })
  }

  @Test func outlinesTakeTheColorOfTheirSideAndAreWiderWithIncreasedContrast() async throws {
    let options = DisplayOptions(increasesContrast: true, reducesMotion: true)
    let (_, images, _) = try await Self.comparedWindow(options: options)
    let colors = ImageColors(options)
    for role in [Role.a, .b] {
      let outlines = try #require(images.panes[role]?.outlines)
      #expect(outlines.lineWidth == 2)
      #expect(Self.isSame(outlines.lineColor, colors.outlineColor(for: role)))
    }
  }

  @Test(arguments: Look.all)
  func outlinesStandOutOnAnyImageWithTheirHalo(look: Look) async throws {
    let options = DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true)
    let (_, images, _) = try await Self.comparedWindow(options: options)
    for role in [Role.a, .b] {
      let outlines = try #require(images.panes[role]?.outlines)
      outlines.appearance = look.appearance
      outlines.needsDisplay = true
      outlines.displayIfNeeded()
      // The halo and the line of the first outline, in the colors the layers draw.
      let layers = try #require(outlines.layer?.sublayers)
      let halo = try #require(layers[0].borderColor.flatMap(NSColor.init(cgColor:)))
      let line = try #require(
        layers[1].borderColor.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB))
      // The line lies on the halo, the halo on the image: on an image of the color of the side,
      // and on the blue of an icon below the outline of A, the halo alone gives the line an
      // edge, a mark of at least 3:1.
      for content in [line, NSColor(srgbRed: 0.23, green: 0.49, blue: 0.85, alpha: 1)] {
        let surface = Contrast.over(halo, content)
        let ratio = Contrast.ratio(line, surface)
        #expect(ratio >= 3, "\(role) on \(content): \(ratio)")
      }
    }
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
    let folder = try SampleImages.folder()
    let collection = FileCollection(files: [
      CollectedFile(
        old: SessionFile(url: old, label: "logo.png"),
        new: SessionFile(url: new, label: "logo.png"),
        difftool: DifftoolContext(path: "logo.png", filePosition: FilePosition(number: 1, count: 2))
      ),
      try SampleCollections.file(
        "notes.txt", old: "one\n", new: "two\n", number: 2, count: 2, in: folder),
    ])
    let controller = try await Windows.controller(
      for: collection, options: DisplayOptions(reducesMotion: true, navigatesWithKeyboard: true))
    let window = try #require(controller.window)
    defer { window.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    let images = try #require(controller.phase.images)
    let right = try #require(images.panes[.b])
    window.recalculateKeyViewLoop()
    window.makeFirstResponder(right)
    try press(SessionCommand.tab, in: controller)
    #expect(window.firstResponder !== right)
    #expect(window.firstResponder !== images.panes[.a])
  }

  @Test func newImageBesideAnEmptyPaneHasNoOtherPaneToMoveTo() async throws {
    let folder = try SampleImages.folder()
    let (_, new) = try SampleImages.pair(in: folder)
    let controller = try await SampleImages.controller(old: URL(filePath: "/dev/null"), new: new)
    #expect(!controller.canPerform(.nextPane))
    #expect(!controller.canPerform(.nextChange))
    #expect(controller.toolbarCount == .nothing)
  }

  @Test func swapSidesPutsEachImageOnTheOtherSideAndKeepsTheFocus() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let window = try #require(controller.window)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(controller.canPerform(.swapSides))
    #expect(left.convert(left.bounds, to: nil).minX < right.convert(right.bounds, to: nil).minX)

    controller.swapSides(nil)
    #expect(controller.presentation.arrangement.leadingRole == .b)
    #expect(right.convert(right.bounds, to: nil).minX < left.convert(left.bounds, to: nil).minX)
    #expect(window.firstResponder === left)
    #expect(
      Self.isSame(left.outlines.lineColor, ImageColors(DisplayOptions()).outlineColor(for: .a)))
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
    #expect(resized.phase.images?.panes[.a]?.outlines.areas.isEmpty == true)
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

  /// Where the area of outline `index` of `pane` stands on the screen, worked out through the
  /// window rather than as VoiceOver asks for it.
  private static func screenFrame(ofOutline index: Int, in pane: ImagePaneView) -> CGRect {
    let outlines = pane.outlines
    let inWindow = outlines.convert(outlines.shownRect(of: index), to: nil)
    return pane.window?.convertToScreen(inWindow) ?? .null
  }

  @Test func changesStandForVoiceOverWhereTheirOutlinesStandOnTheScreen() async throws {
    let (controller, images, _) = try await Self.comparedWindow()
    let left = try #require(images.panes[.a])
    let elements = try #require(left.accessibilityChildren() as? [ImageChangeElement])
    func expectInPlace(_ moment: String) {
      for element in elements {
        let expected = Self.screenFrame(ofOutline: element.index, in: left)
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
    #expect(children[0].accessibilityFrame() == Self.screenFrame(ofOutline: 0, in: left))

    let rotor = try #require(left.accessibilityCustomRotors().first)
    #expect(rotor.label == "Changes")
    let delegate = try #require(rotor.itemSearchDelegate)
    let parameters = NSAccessibilityCustomRotor.SearchParameters()
    parameters.searchDirection = .next
    let first = try #require(delegate.rotor(rotor, resultFor: parameters))
    #expect(first.customLabel == "Change 1 of 2, 40 by 32 pixels, center")
    // VoiceOver lands on the change itself, framed where its outline stands.
    let element = try #require(first.targetElement as? ImageChangeElement)
    #expect(element.index == 0 && element === children[0])
    #expect(element.accessibilityFrame() == Self.screenFrame(ofOutline: 0, in: left))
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

  @Test func jumpGlidesUnlessTheUserAsksForLessMotionAndScrollingStopsIt() async throws {
    let (moving, images, _) = try await Self.comparedWindow(options: DisplayOptions())
    let window = try #require(moving.window)
    window.orderFront(nil)
    defer { window.close() }
    let left = try #require(images.panes[.a])
    let fitted = left.magnification

    moving.selectNextChange(nil)
    let glide = try #require(images.glide)
    #expect(glide.isGliding)
    #expect(glide.start.magnification == fitted)
    #expect(glide.end.center == CGPoint(x: Self.middle.midX, y: Self.middle.midY))
    glide.finish()
    #expect(!glide.isGliding)
    #expect(left.magnification == glide.end.magnification)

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
    still.selectNextChange(nil)
    #expect(stillImages.glide == nil)
    #expect(stillImages.panes[.a]?.magnification == glide.end.magnification)
  }
}
