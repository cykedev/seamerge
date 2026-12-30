import AppKit
import GitSupport
import ImageCompare
import ImageIO
import MergeModel
import PaneKit
import SessionStorageTestSupport
import Testing
import UniformTypeIdentifiers

@testable import SeamergeUI

/// A comparison window that shows two images: in place of the panes, fitted, their zoom and
/// scrolling coupled, their size and format in the headers, how they differ in the subtitle, and
/// which commands act on them.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageWindowTests {
  @Test func imagesShowInPlaceOfThePanesFittedAtTheirTopLeftCorners() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(controller.layout.sourcePanes.allSatisfy { $0.pane.isHidden })
    #expect(left.window === controller.window && right.window === controller.window)
    #expect(left.frame.width > 0 && abs(left.frame.width - right.frame.width) <= 1)
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 3200, height: 1600)], paneSize: left.roomForImage,
      backingScale: try #require(controller.window?.backingScaleFactor))
    #expect(images.isFitted)
    // Both panes take the fit of the narrower one, which may be a point narrower.
    #expect(abs(left.magnification / zoom.fitMagnification - 1) < 0.01)
    #expect(left.magnification == right.magnification)
    // The top-left corner of the image stands at the start of the margin.
    #expect(left.visibleOrigin.x <= 0 && left.visibleOrigin.y <= 0)
    #expect(controller.window?.firstResponder === left)
  }

  @Test func fittedImagesStayFittedAsTheWindowGrowsUntilTheUserZooms() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let window = try #require(controller.window)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    let fitted = left.magnification
    window.setContentSize(CGSize(width: 1600, height: 900))
    window.contentView?.layoutSubtreeIfNeeded()
    #expect(left.magnification > fitted)
    #expect(!controller.canPerform(.zoomToFit))

    controller.zoomIn(nil)
    #expect(!images.isFitted)
    let zoomed = left.magnification
    window.setContentSize(WindowMetrics.defaultContentSize)
    window.contentView?.layoutSubtreeIfNeeded()
    #expect(left.magnification == zoomed)
    #expect(controller.canPerform(.zoomToFit))

    controller.zoomToFit(nil)
    #expect(images.isFitted)
    #expect(ImageZoom.isSame(left.magnification, as: fitted))
  }

  @Test func zoomAndScrollingAreCoupledByThePixelsOfTheImages() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 2400, height: 1800, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])

    controller.actualSize(nil)
    let actualSize = 1 / (controller.window?.backingScaleFactor ?? 1)
    #expect(ImageZoom.isSame(left.magnification, as: actualSize))
    #expect(right.magnification == left.magnification)
    left.scrollView.contentView.scroll(to: CGPoint(x: 300, y: 200))
    #expect(right.visibleOrigin == CGPoint(x: 300, y: 200))

    controller.toggleScrollSynchronization(nil)
    #expect(!images.isCoupled)
    left.scrollView.contentView.scroll(to: CGPoint(x: 100, y: 50))
    #expect(right.visibleOrigin == CGPoint(x: 300, y: 200))
    controller.zoomIn(nil)
    #expect(right.magnification == left.magnification / 2)

    controller.toggleScrollSynchronization(nil)
    #expect(right.magnification == left.magnification)
    #expect(right.visibleOrigin == left.visibleOrigin)
  }

  @Test func imagesOfDifferentSizesStandInTheSameScale() async throws {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 400, height: 300, named: "old.png", in: folder) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
    }
    let new = try SampleImages.write(width: 1600, height: 1200, named: "new.png", in: folder) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
    }
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(left.magnification == right.magnification)
    let room = right.roomForImage
    #expect(1600 * right.magnification <= room.width + 0.5)
    await images.waitForComparison()
    #expect(images.outcome == .compared(.sizeChanged))
    controller.stateDidChange()
    #expect(controller.window?.subtitle.hasPrefix("Size changed") == true)
  }

  @Test func headersNameTheSizeAndFormatAndTheSubtitleCountsTheChanges() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 640, height: 480, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    #expect(controller.presentation.headers[.a]?.imageSummary == "640 × 480 · PNG")
    #expect(
      controller.presentation.headers[.b]?.image?.pixelSize == PixelSize(width: 640, height: 480))
    await images.waitForComparison()
    #expect(images.changes?.areas == [PixelRect(x: 8, y: 8, width: 8, height: 8)])
    #expect(controller.window?.subtitle.hasPrefix("1 change") == true)
    let label = try #require(images.panes[.b]?.accessibilityLabel())
    #expect(label.hasSuffix("640 by 480 pixels, PNG"))
    #expect(images.panes[.b]?.accessibilityRole() == .image)
  }

  @Test func newImageStandsOnItsSideBesideAnEmptyPane() async throws {
    let folder = try SampleImages.folder()
    let (_, new) = try SampleImages.pair(in: folder)
    let controller = try await SampleImages.controller(
      old: URL(filePath: "/dev/null"), new: new)
    let images = try #require(controller.phase.images)
    #expect(images.panes[.a]?.image == nil)
    #expect(images.panes[.b]?.image != nil)
    #expect(images.outcome == .notCompared)
    #expect(controller.presentation.headers[.a]?.imageSummary == nil)
    #expect(controller.presentation.headers[.b]?.imageSummary == "64 × 48 · PNG")
    #expect(controller.canPerform(.zoomIn))
  }

  @Test func imageBesideAFileThatIsNoImageCannotBeCompared() async throws {
    let folder = try SampleImages.folder()
    let (old, _) = try SampleImages.pair(in: folder)
    let other = folder.appending(path: "other.bin")
    try Data([0, 1, 2, 3, 0, 0, 7]).write(to: other)
    let sides = await ImageSides.read(
      old: SessionFile(url: old, label: "logo.png"), new: SessionFile(url: other, label: "logo.png")
    )
    #expect(sides == nil)
    let text = folder.appending(path: "text.png")
    try Data("Not an image\n".utf8).write(to: text)
    #expect(
      await ImageSides.read(
        old: SessionFile(url: old, label: "logo.png"),
        new: SessionFile(url: text, label: "logo.png")) == nil)
  }

  @Test func commandsOfImagesActWhereTheyHaveAnEffect() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let workspace = WorkspaceRecorder()
    let controller = try await SampleImages.controller(old: old, new: new, workspace: workspace)
    for command in [
      SessionCommand.zoomIn, .zoomOut, .actualSize, .toggleScrollSynchronization,
      .showSideBySide, .showSwipe, .showToggle, .openInEditor, .showDetails, .toggleFooter,
      .skipRemainingFiles, .swapSides, .nextPane, .previousPane,
    ] {
      #expect(controller.canPerform(command), "\(command)")
    }
    for command in [
      SessionCommand.zoomToFit, .showAsText, .copyToRight, .copyToLeft, .copyAllChangesToRight,
      .find, .findAndReplace, .goToLine, .compareExactly, .toggleInvisibles,
      .toggleLineWrapping, .showAllLines, .collapseUnchangedLines, .toggleSyntaxHighlighting,
      .nextChange, .copyBlock, .save, .showAlignedLines, .showConnectedSides, .showSingleColumn,
    ] {
      #expect(!controller.canPerform(command), "\(command)")
    }
    controller.openInEditor(nil)
    #expect(workspace.openedURLs == [new])
  }

  @Test func footerKeepsTheStateOfWhatDoesNotActOnImages() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let settings = UserSettings.private()
    settings.showsInvisibles = true
    let controller = try await SampleImages.controller(old: old, new: new, settings: settings)
    let footer = controller.content.footer
    let invisibles = try #require(footer.button(of: .invisibles))
    #expect(!invisibles.isEnabled && invisibles.state == .on)
    let wrapping = try #require(footer.button(of: .lineWrapping))
    #expect(!wrapping.isEnabled)
    let sync = try #require(footer.button(of: .scrollSynchronization))
    #expect(sync.isEnabled && sync.state == .on)
  }

  @Test func zoomCommandsSayTheSizeInPercentOfTheActualSize() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    controller.actualSize(nil)
    #expect(images.percentOfActualSize(focused: nil) == 100)
    controller.zoomIn(nil)
    #expect(images.percentOfActualSize(focused: nil) == 200)
    controller.zoomOut(nil)
    controller.zoomOut(nil)
    #expect(images.percentOfActualSize(focused: nil) == 50)
  }

  /// Fitted images fit without a scroller in either pane, also where one pane is a point
  /// narrower than the other and the fit meets its height exactly, with the scrollers always
  /// shown.
  @Test func fittedImagesNeedNoScroller() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 1000, height: 3000, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    for width in [1280, 1279, 1281] as [CGFloat] {
      try #require(controller.window).setContentSize(CGSize(width: width, height: 800))
      for pane in images.panes.values {
        pane.scrollView.scrollerStyle = .legacy
      }
      images.fit()
      controller.window?.contentView?.layoutSubtreeIfNeeded()
      for (role, pane) in images.panes {
        pane.scrollView.tile()
        let size = try #require(pane.frameSize)
        let clip = pane.scrollView.contentView.bounds.size
        #expect(size.width <= clip.width && size.height <= clip.height, "\(role) \(width)")
        #expect(pane.scrollView.verticalScroller?.isHidden != false, "\(role) \(width)")
        #expect(pane.scrollView.horizontalScroller?.isHidden != false, "\(role) \(width)")
      }
    }
  }

  @Test func pixelsAreSharpFromTheActualSizeOnAndSmoothedBelow() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    // The image lies in its frame, the document of the scroll view.
    let layer = try #require(images.panes[.a]?.scrollView.documentView?.subviews.first?.layer)
    #expect(layer.magnificationFilter == .linear)
    #expect(layer.minificationFilter == .trilinear)
    controller.actualSize(nil)
    #expect(layer.magnificationFilter == .nearest)
    controller.zoomIn(nil)
    #expect(layer.magnificationFilter == .nearest)
    controller.zoomOut(nil)
    controller.zoomOut(nil)
    #expect(layer.magnificationFilter == .linear)
  }

  @Test func paneDecodesNoMorePixelsThanItShows() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 4000, height: 3000, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    await left.waitForRendition()
    let backingScale = try #require(controller.window?.backingScaleFactor)
    let shown = try #require(SampleImages.drawnSize(in: left))
    let needed = 4000 * left.magnification * backingScale
    #expect(shown.width >= needed && shown.width < 2 * needed)
    controller.actualSize(nil)
    await left.waitForRendition()
    #expect(SampleImages.drawnSize(in: left) == CGSize(width: 4000, height: 3000))
  }

  @Test func actualSizeIsValidOnlyAtAnotherSize() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    #expect(controller.canPerform(.actualSize))
    controller.actualSize(nil)
    #expect(!controller.canPerform(.actualSize))
    controller.zoomIn(nil)
    #expect(controller.canPerform(.actualSize))
  }

  @Test func switchingTheCouplingFitsTheImagesAnewWhileTheyAreFitted() async throws {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 400, height: 300, named: "old.png", in: folder) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
    }
    let new = try SampleImages.write(width: 1600, height: 1200, named: "new.png", in: folder) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
    }
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(left.magnification == right.magnification)

    controller.toggleScrollSynchronization(nil)
    #expect(images.isFitted)
    // Each image fits its own pane now: the smaller one is shown larger.
    #expect(left.magnification > right.magnification * 3)

    controller.toggleScrollSynchronization(nil)
    #expect(left.magnification == right.magnification)
  }

  @Test func patchOfImagesIsInvalidAsForOtherBinaryFiles() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let changed = try await SampleImages.controller(old: old, new: new)
    let added = try await SampleImages.controller(old: URL(filePath: "/dev/null"), new: new)
    let deleted = try await SampleImages.controller(old: old, new: URL(filePath: "/dev/null"))
    for controller in [changed, added, deleted] {
      #expect(!controller.canPerform(.copyPatch))
      #expect(!controller.canPerform(.exportPatch))
    }
  }

  @Test func imageChangedOnDiskShowsAnew() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    #expect(controller.presentation.headers[.b]?.imageSummary == "64 × 48 · PNG")
    try FileManager.default.removeItem(at: new)
    try SampleImages.write(width: 32, height: 32, named: "new.png", in: folder) {
      $0.setFillColor(.black)
      $0.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    }

    await controller.diskWatch.reloadChangedFiles()

    let images = try #require(controller.phase.images)
    #expect(images.sides.new?.info.pixelSize == PixelSize(width: 32, height: 32))
    #expect(controller.presentation.headers[.b]?.imageSummary == "32 × 32 · PNG")
    #expect(controller.presentation.headers[.a]?.imageSummary == "64 × 48 · PNG")
    await images.waitForComparison()
    #expect(images.outcome == .compared(.sizeChanged))
  }

  @Test func imageCutShortShowsWhyInPlaceOfTheImages() async throws {
    let folder = try SampleImages.folder()
    let draw = { (context: CGContext) in
      for row in 0..<48 {
        for column in 0..<64 {
          context.setFillColor(
            CGColor(
              srgbRed: CGFloat((row * 37 + column * 11) % 256) / 255,
              green: CGFloat((row * 7 + column * 53) % 256) / 255, blue: 0.5, alpha: 1))
          context.fill(CGRect(x: column * 10, y: row * 10, width: 10, height: 10))
        }
      }
    }
    let old = try SampleImages.write(
      width: 640, height: 480, as: .jpeg, named: "old.jpg", in: folder, draw: draw)
    let whole = try SampleImages.write(
      width: 640, height: 480, as: .jpeg, named: "whole.jpg", in: folder, draw: draw)
    let bytes = try Data(contentsOf: whole)
    let new = folder.appending(path: "new.jpg")
    try bytes.prefix(bytes.count * 6 / 10).write(to: new)
    let controller = try await SampleImages.controller(old: old, new: new, label: "photo.jpg")
    let images = try #require(controller.phase.images)

    await images.waitForComparison()
    for pane in images.panes.values {
      await pane.waitForRendition()
    }

    let unavailable = try #require(controller.phase.unavailable)
    #expect(unavailable.reason == .undecodableImage(new))
    #expect(images.isClosed)
    #expect(controller.layout.sourcePanes.allSatisfy { $0.pane.isHidden })
    #expect(!controller.canPerform(.zoomIn))
    // Its bytes are there all the same.
    #expect(controller.showAsItems == ["(Text)", "(Image)", "Hex"])
    try await controller.choose(.hex)
    #expect(controller.showAsItems == ["(Text)", "Image", "✓Hex"])
  }

  @Test func imageOfAnotherSizeCutShortShowsWhyInPlaceOfTheImages() async throws {
    let folder = try SampleImages.folder()
    let draw = { (width: Int, height: Int) in
      { (context: CGContext) in
        for row in 0..<height / 10 {
          for column in 0..<width / 10 {
            context.setFillColor(
              CGColor(
                srgbRed: CGFloat((row * 37 + column * 11) % 256) / 255,
                green: CGFloat((row * 7 + column * 53) % 256) / 255, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: column * 10, y: row * 10, width: 10, height: 10))
          }
        }
      }
    }
    let old = try SampleImages.write(
      width: 640, height: 480, as: .jpeg, named: "old.jpg", in: folder, draw: draw(640, 480))
    let whole = try SampleImages.write(
      width: 800, height: 600, as: .jpeg, named: "whole.jpg", in: folder, draw: draw(800, 600))
    let bytes = try Data(contentsOf: whole)
    let new = folder.appending(path: "new.jpg")
    try bytes.prefix(bytes.count * 6 / 10).write(to: new)
    let controller = try await SampleImages.controller(old: old, new: new, label: "photo.jpg")
    let images = try #require(controller.phase.images)

    await images.waitForComparison()

    let unavailable = try #require(controller.phase.unavailable)
    #expect(unavailable.reason == .undecodableImage(new))
    #expect(controller.window?.subtitle.contains("Size changed") == false)
  }

  @Test func checkerboardMovesWithTheImageWithoutDrawingAnew() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(
      width: 2400, height: 2400, transparentBorder: true, in: folder)
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    controller.actualSize(nil)
    controller.zoomIn(nil)
    left.layoutSubtreeIfNeeded()
    let checkerboard = left.checkerboard
    checkerboard.displayIfNeeded()
    let pattern = checkerboard.patternLayer.backgroundColor
    #expect(pattern != nil)
    var positions: Set<CGFloat> = []
    for step in 1...10 {
      left.scrollView.contentView.scroll(to: CGPoint(x: CGFloat(step) * 13, y: CGFloat(step) * 7))
      checkerboard.displayIfNeeded()
      // Scrolling moves the layer of the pattern; the pattern is not made again.
      #expect(checkerboard.patternLayer.backgroundColor === pattern)
      positions.insert(checkerboard.patternLayer.frame.minX)
    }
    #expect(positions.count > 1)
  }

  @Test func displayOfAnotherScaleFitsAndDecodesAnewAndKeepsTheActualSize() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 3200, height: 1600, in: folder)
    let window = ScaledSessionWindow()
    window.scale = 1
    let controller = try await SampleImages.controller(old: old, new: new, window: window)
    let images = try #require(controller.phase.images)
    let left = try #require(images.panes[.a])
    await left.waitForRendition()
    let fittedAtOne = left.magnification
    let drawnAtOne = try #require(SampleImages.drawnSize(in: left))

    window.scale = 2
    left.viewDidChangeBackingProperties()
    await left.waitForRendition()
    #expect(left.magnification == fittedAtOne)
    #expect(try #require(SampleImages.drawnSize(in: left)).width == drawnAtOne.width * 2)

    controller.actualSize(nil)
    #expect(images.percentOfActualSize(focused: nil) == 100)
    window.scale = 1
    left.viewDidChangeBackingProperties()
    #expect(images.percentOfActualSize(focused: nil) == 100)
    #expect(left.magnification == 1)
  }
}

/// SVG files: as text when they open, drawn as images on Show As > Image for every SVG file of
/// the window, and as text again on Show As > Text.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct DrawingWindowTests {
  @Test func svgFileOpensAsTextAndShowsAsImageOnDemand() async throws {
    let session = try await SampleDiffs.diff(
      old: SampleImages.svg(color: "#3366cc"), new: SampleImages.svg(color: "#cc3366"),
      label: "Icons/dot.svg")
    let controller = try Windows.controller(for: session)
    #expect(controller.phase.images == nil)
    let item = NSMenuItem(title: "", action: SessionCommand.showAsImage.action, keyEquivalent: "")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .off)

    controller.showAsImage(nil)
    await controller.imageDisplay.drawing?.value
    let images = try #require(controller.phase.images)
    #expect(images.sides.old?.isDrawing == true)
    #expect(controller.presentation.headers[.a]?.imageSummary == "40 × 40 · SVG")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .on)
    #expect(controller.canPerform(.zoomIn) && controller.canPerform(.copyPatch))
    await images.waitForComparison()
    guard case .compared(.changed(let pixels)) = images.outcome else {
      Issue.record("The drawings differ in color: \(images.outcome)")
      return
    }
    #expect(pixels.areas.count == 1)

    controller.showAsText(nil)
    #expect(controller.phase.images == nil)
    #expect(controller.layout.sourcePanes.allSatisfy { !$0.pane.isHidden })
    #expect(controller.presentation.headers[.a]?.imageSummary == nil)
    #expect(controller.canPerform(.find) && controller.canPerform(.toggleInvisibles))
  }

  @Test func showAsImageIsInvalidWhileTheSVGFileHasUnsavedChanges() async throws {
    let session = try await WritableComparisons.diff(
      old: Data(SampleImages.svg(color: "#3366cc").utf8),
      new: Data(SampleImages.svg(color: "#cc3366").utf8), oldName: "dot-old.svg",
      newName: "dot.svg")
    let controller = try Windows.controller(for: session)
    #expect(controller.canPerform(.showAsImage))
    controller.copyAllChangesToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    #expect(controller.hasUnsavedChanges)
    #expect(!controller.canPerform(.showAsImage))
    controller.showAsImage(nil)
    #expect(controller.phase.images == nil && controller.hasUnsavedChanges)

    #expect(await controller.saveChangedFiles())
    #expect(controller.canPerform(.showAsImage))
  }

  @Test func drawingWithoutAnImageStaysText() async throws {
    // A document that draws nothing is no image and stays text.
    let empty = #"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>"#
    let session = try await SampleDiffs.diff(
      old: empty + "\n", new: empty + "\n\n", label: "Icons/empty.svg")
    let controller = try Windows.controller(for: session)
    let item = NSMenuItem(title: "", action: SessionCommand.showAsImage.action, keyEquivalent: "")
    controller.showAsImage(nil)
    await controller.imageDisplay.drawing?.value
    #expect(controller.phase.images == nil)
    #expect(controller.validateUserInterfaceItem(item) && item.state == .off)
  }

  @Test func showAsImageActsOnlyOnSVGFiles() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    #expect(!controller.canPerform(.showAsImage))
    #expect(SessionCommand.zoomToFit.keyEquivalent(in: .diff)?.key == "9")
    #expect(SessionCommand.showAsImage.keyEquivalent(in: .diff) == nil)
    #expect(!controller.canPerform(.zoomToFit))
  }

  /// Two images open as images wherever a comparison opens from, in Swipe; an image and a text
  /// file cannot be compared, as before.
  @Test func imagesOpenAsImagesAndAnImageWithTextCannotBeCompared() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let controller = try await SessionWindowController.openDiff(
      old: SessionFile(url: old, label: "old.png"), new: SessionFile(url: new, label: "new.png"),
      mode: .exact, context: SessionContext(), undoManager: UndoManager(),
      settings: .private())
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    #expect(images.panes[.a]?.image != nil && images.panes[.b]?.image != nil)
    #expect(controller.shownImageView == .swipe)

    // The window of files that cannot be compared does not decide again: only openDiff reads
    // files as images, once.
    let unavailable = try await SessionWindowController(
      unavailable: UnavailableComparison(
        old: SessionFile(url: old, label: "old.png"), new: SessionFile(url: new, label: "new.png"),
        reason: .binaryFile(old)),
      context: SessionContext(), undoManager: UndoManager(), settings: .private())
    defer { unavailable.window?.close() }
    #expect(unavailable.phase.images == nil && unavailable.phase.unavailable != nil)

    let text = folder.appending(path: "notes.txt")
    try Data("text\n".utf8).write(to: text)
    let bytes = try await SessionWindowController.openDiff(
      old: SessionFile(url: old, label: "old.png"), new: SessionFile(url: text, label: "notes"),
      mode: .exact, context: SessionContext(), undoManager: UndoManager(),
      settings: .private())
    defer { bytes.window?.close() }
    #expect(bytes.phase.images == nil && bytes.phase.hex != nil)
  }

  /// Three images chosen to merge in the welcome window, which names no file to save to, are
  /// declined with the reason and the way to merge images, not called files that are no text;
  /// git mergetool, which names one, merges them as before.
  @Test func imagesToMergeWithoutAResultSayWhereImagesAreMerged() async throws {
    let files = try ImageMerges.write(in: try SampleImages.folder())
    let work = WorkFolder()
    let label = files.output.lastPathComponent
    func file(_ url: URL?) throws -> SessionFile {
      SessionFile(url: try #require(url), label: label)
    }
    await #expect(throws: SessionLoadingError.imageMergeWithoutResult) {
      _ = try await SessionWindowController.openMerge(
        base: try file(files.base), a: try file(files.a), b: try file(files.b),
        mode: .windowDefault, context: SessionContext(), resultFile: nil,
        undoManager: UndoManager(),
        settings: .private(), workStore: work.store)
    }
    let error = SessionLoadingError.imageMergeWithoutResult
    #expect(error.errorDescription == "Images can be merged only from git mergetool.")
    #expect(error.recoverySuggestion?.contains("compare") == true)
    #expect(try work.fileNames.isEmpty)

    // With a file to save to, as git mergetool names it, the images are no text, as before,
    // which opens the window that takes a side as a whole.
    let fromGit = await #expect(throws: SessionLoadingError.self) {
      _ = try await SessionWindowController.openMerge(
        base: try file(files.base), a: try file(files.a), b: try file(files.b),
        mode: .windowDefault, context: SessionContext(resultURL: files.output),
        resultFile: FoundResultFile(at: files.output), undoManager: UndoManager(),
        settings: .private(), workStore: work.store)
    }
    #expect(Self.isBinaryFile(fromGit))
    // A text file beside images is no merge of images.
    let text = files.output.deletingLastPathComponent().appending(path: "notes.txt")
    try Data("text\n".utf8).write(to: text)
    let withText = await #expect(throws: SessionLoadingError.self) {
      _ = try await SessionWindowController.openMerge(
        base: SessionFile(url: text, label: label), a: try file(files.a), b: try file(files.b),
        mode: .windowDefault, context: SessionContext(), resultFile: nil,
        undoManager: UndoManager(),
        settings: .private(), workStore: work.store)
    }
    #expect(Self.isBinaryFile(withText))
  }

  /// Whether `error` says that a file is no text.
  private static func isBinaryFile(_ error: SessionLoadingError?) -> Bool {
    if case .binaryFile = error { true } else { false }
  }
}
