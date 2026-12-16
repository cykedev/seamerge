import AppKit
import ImageCompare
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// The highlights above two images in a window: in Highlight, on the newer image a translucent
/// overlay over exactly the changed pixels, as strong as each changed, and a dot on a change too
/// small to see; in every view, the spotlight on the changes with a rim around the current one,
/// and View ▸ Spotlight Changes, which shows the images as they are.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageHighlightTests {
  /// Pixels of an image of 640 by 480 that change, from the top left: a cluster in the middle,
  /// a lone pixel, and a pair at the bottom right.
  private static let changed: Set<[Int]> = [
    [320, 240], [321, 240], [322, 241], [320, 243], [325, 247], [100, 60], [600, 450],
    [601, 450],
  ]

  /// Two images of `width` by `height` pixels in light gray, whose newer one has the pixels of
  /// `changed` dark.
  private static func pixelPair(
    width: Int = 640, height: Int = 480, changed: Set<[Int]> = changed
  ) throws -> (old: URL, new: URL) {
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
      for pixel in changed {
        // The origin lies at the bottom left.
        $0.fill(CGRect(x: pixel[0], y: height - 1 - pixel[1], width: 1, height: 1))
      }
    }
    return (old, new)
  }

  /// The window of the pair, once their pixels are compared and the masks drawn.
  private static func window(
    width: Int = 640, height: Int = 480, changed: Set<[Int]> = changed,
    options: DisplayOptions = DisplayOptions(reducesMotion: true)
  ) async throws -> (SessionWindowController, ImagePanes) {
    let (old, new) = try pixelPair(width: width, height: height, changed: changed)
    let controller = try await SampleImages.controller(old: old, new: new, options: options)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    controller.showHighlight(nil)
    try await waitForMasks(of: images)
    return (controller, images)
  }

  /// Whether `first` and `second` look the same in the light and the dark appearance.
  private static func isSame(_ first: NSColor, _ second: NSColor) -> Bool {
    [Look.light, .dark].allSatisfy { look in
      first.resolved(in: look.appearance) == second.resolved(in: look.appearance)
    }
  }

  /// Draws the highlights of `images` and waits for their masks.
  private static func waitForMasks(of images: ImagePanes) async throws {
    for pane in images.panes.values {
      pane.layoutSubtreeIfNeeded()
      pane.highlight.displayIfNeeded()
      await pane.highlight.waitForMasks()
    }
  }

  /// The squares of the overlay of `highlight` that cover a pixel, in squares of its grid from
  /// the top left of the image, and the color they are drawn in.
  private static func overlaidSquares(of highlight: ChangeHighlightView) throws -> (
    squares: Set<[Int]>, colors: Set<[UInt8]>
  ) {
    var squares: Set<[Int]> = []
    var colors: Set<[UInt8]> = []
    for index in highlight.areas.indices {
      let mask = try #require(highlight.mask(of: index))
      let image = mask.image
      var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      let context = try #require(
        CGContext(
          data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width * 4, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      let side = mask.frame.width / CGFloat(image.width)
      for y in 0..<image.height {
        for x in 0..<image.width where bytes[(y * image.width + x) * 4 + 3] > 0 {
          let offset = (y * image.width + x) * 4
          colors.insert(Array(bytes[offset..<offset + 4]))
          squares.insert([
            Int(mask.frame.minX / side) + x, Int(mask.frame.minY / side) + y,
          ])
        }
      }
    }
    return (squares, colors)
  }

  /// The newer image of a comparison lays the overlay over exactly its changed pixels, in one
  /// color; the older one has none.
  @Test func overlayCoversExactlyTheChangedPixelsOfTheNewerImage() async throws {
    let (controller, images) = try await Self.window()
    controller.actualSize(nil)
    try await Self.waitForMasks(of: images)
    let newer = try #require(images.panes[.b]?.highlight)
    #expect(newer.maskGrid == MaskGrid(factor: 1))
    let (squares, colors) = try Self.overlaidSquares(of: newer)
    #expect(squares == Self.changed)
    #expect(colors.count == 1)
    let older = try #require(images.panes[.a]?.highlight)
    #expect(!older.showsOverlay && older.shownMasks.isEmpty && older.shownDots.isEmpty)
    #expect(older.mask(of: 0) == nil)
  }

  /// Fitted far below its actual size, every changed pixel still takes a square of its own of at
  /// least one pixel of the display.
  @Test func zoomedOutEveryChangedPixelKeepsAPixelOfTheDisplay() async throws {
    let changed: Set<[Int]> = [[1_601, 1_201], [37, 2_390], [3_199, 0]]
    let (controller, images) = try await Self.window(width: 3_200, height: 2_400, changed: changed)
    let highlight = try #require(images.panes[.b]?.highlight)
    let scale = try #require(controller.window?.backingScaleFactor)
    let displayPixelsPerPixel = highlight.imageFrame.width / 3_200 * scale
    let factor = try #require(highlight.maskGrid?.factor)
    #expect(factor > 1)
    #expect(CGFloat(factor) * displayPixelsPerPixel >= 1)
    #expect(CGFloat(factor) * displayPixelsPerPixel < 2)
    #expect(
      try Self.overlaidSquares(of: highlight).squares
        == Set(
          changed.map {
            [$0[0] / factor, $0[1] / factor]
          }))
  }

  @Test func changesTooSmallToSeeHaveADotUntilTheZoomShowsThem() async throws {
    let changed: Set<[Int]> = [[1_601, 1_201], [1_602, 1_201]]
    let (controller, images) = try await Self.window(width: 3_200, height: 2_400, changed: changed)
    let highlight = try #require(images.panes[.b]?.highlight)
    // The dot stands in place of the overlay, on the newer image only.
    #expect(images.panes[.a]?.highlight.shownDots.isEmpty == true)
    #expect(highlight.shownDots == [0])
    #expect(highlight.shownMasks.isEmpty)

    controller.actualSize(nil)
    controller.selectNextChange(nil)
    #expect(highlight.shownDots.isEmpty)
    #expect(highlight.shownMasks == [0])
  }

  /// The spotlight opens the shade over every change in view, and the rim marks the current
  /// one; openings that touch make one.
  @Test func everyChangeIsLitAndTheCurrentOneHasARim() async throws {
    let (controller, images) = try await Self.window()
    let left = try #require(images.panes[.a]?.highlight)
    let right = try #require(images.panes[.b]?.highlight)
    for highlight in [left, right] {
      #expect(highlight.showsShade && highlight.rimFrame == nil)
      #expect(highlight.spotlightOpenings.count == images.changes?.areas.count)
      for (index, opening) in highlight.spotlightOpenings.enumerated() {
        #expect(opening.insetBy(dx: 5, dy: 5).contains(highlight.shownRect(of: index)))
      }
    }

    controller.selectNextChange(nil)
    for highlight in [left, right] {
      let rim = try #require(highlight.rimFrame)
      #expect(rim.insetBy(dx: 5, dy: 5).contains(highlight.shownRect(of: 0)))
    }
    controller.selectNextChange(nil)
    let rim = try #require(left.rimFrame)
    #expect(rim.contains(left.shownRect(of: 1)) && !rim.intersects(left.shownRect(of: 0)))
    // Scrolling keeps the rim: the change stays current.
    try #require(images.panes[.b]).scrollView.contentView.scroll(to: CGPoint(x: 1, y: 1))
    #expect(left.rimFrame != nil)
  }

  /// The rim fades in as a change becomes current, and appears at once with Reduce Motion.
  @Test func rimFadesInUnlessTheUserAsksForLessMotion() async throws {
    let (moving, images) = try await Self.window(options: DisplayOptions())
    moving.selectNextChange(nil)
    #expect(images.panes[.b]?.highlight.isRimFadingIn == true)

    let (still, stillImages) = try await Self.window()
    still.selectNextChange(nil)
    #expect(stillImages.panes[.b]?.highlight.rimFrame != nil)
    #expect(stillImages.panes[.b]?.highlight.isRimFadingIn == false)
  }

  /// Spotlight Changes, on as the window opens, takes the spotlight and the rim away in every
  /// view, and the footer and the View menu show and switch it.
  @Test func spotlightChangesSwitchesTheSpotlightInEveryView() async throws {
    let (controller, images) = try await Self.window()
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let item = NSMenuItem(
      title: "", action: SessionCommand.toggleChangeSpotlight.action, keyEquivalent: "")
    #expect(SessionCommand.toggleChangeSpotlight.title == "Spotlight Changes")
    #expect(SessionCommand.groups(in: .view).contains { $0.contains(.toggleChangeSpotlight) })
    // One word for one thing: Highlight is the view, and Highlight Syntax colors text.
    let highlighting = SessionCommand.groups(in: .view).joined().filter {
      $0.title.contains("Highlight")
    }
    #expect(highlighting.contains(.showHighlight))
    #expect(Set(highlighting).isSubset(of: [.showHighlight, .toggleSyntaxHighlighting]))
    // Its symbol marks an area rather than reading as a pen that edits.
    #expect(ImageView.highlight.symbolName == "square.dashed.inset.filled")
    for view in ImageView.allCases {
      #expect(NSImage(systemSymbolName: view.symbolName, accessibilityDescription: nil) != nil)
    }
    #expect(controller.validateUserInterfaceItem(item) && item.state == .on)
    let button = controller.content.footer.imageSpotlightButton
    #expect(!button.isHidden && button.state == .on)
    #expect(button.toolTip == SessionCommand.toggleChangeSpotlight.help)
    controller.selectNextChange(nil)

    controller.toggleChangeSpotlight(nil)
    #expect(announcements.last == "Spotlight Changes, off")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .off)
    #expect(button.state == .off)
    for pane in images.panes.values {
      #expect(!pane.highlight.showsShade && pane.highlight.rimFrame == nil)
    }
    // Highlight keeps its overlay; the spotlight is what goes.
    #expect(images.panes[.b]?.highlight.shownMasks.isEmpty == false)
    for view in [SessionCommand.showSideBySide, .showSwipe, .showToggle] {
      _ = NSApp.sendAction(view.action, to: controller, from: nil)
      #expect(images.panes.values.allSatisfy { !$0.highlight.showsShade })
    }

    controller.toggleChangeSpotlight(nil)
    #expect(announcements.last == "Spotlight Changes, on")
    let shown = try #require(images.panes[images.shownInColumn]?.highlight)
    #expect(shown.showsShade && shown.rimFrame != nil)
  }

  /// Side by Side shows both images without the overlay and the dots, under the spotlight.
  @Test func sideBySideShowsTheImagesWithoutTheOverlay() async throws {
    let (controller, images) = try await Self.window()
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let item = NSMenuItem(title: "", action: SessionCommand.showHighlight.action, keyEquivalent: "")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .on)

    controller.showSideBySide(nil)
    #expect(announcements.last == "Side by Side")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .off)
    #expect(!controller.layout.showsSingleColumn)
    for pane in images.panes.values {
      #expect(!pane.highlight.showsOverlay && pane.highlight.shownDots.isEmpty)
      #expect(pane.highlight.shownMasks.isEmpty && pane.highlight.showsShade)
    }

    controller.showHighlight(nil)
    #expect(images.panes[.b]?.highlight.showsOverlay == true)
  }

  @Test func highlightActsOnlyWhereImagesAreCompared() async throws {
    #expect(SessionCommand.groups(in: .view).contains { $0.contains(.showHighlight) })
    #expect(SessionCommand.showHighlight.title == "Highlight")
    #expect(SessionCommand.showHighlight.keyEquivalent(in: .diff)?.key == "2")
    #expect(SessionCommand.showHighlight.keyEquivalent(in: .merge) == nil)
    let (controller, _) = try await Self.window()
    #expect(controller.canPerform(.showSideBySide) && controller.canPerform(.showHighlight))

    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    #expect(!text.canPerform(.showHighlight) && !text.canPerform(.showSideBySide))

    let folder = try SampleImages.folder()
    let (_, new) = try SampleImages.pair(in: folder)
    let added = try await SampleImages.controller(old: URL(filePath: "/dev/null"), new: new)
    #expect(!added.canPerform(.showHighlight) && added.canPerform(.showSideBySide))
  }

  @Test func highlightsMoveWithTheImageWithoutDrawingAnew() async throws {
    let (controller, images) = try await Self.window()
    let left = try #require(images.panes[.b])
    controller.actualSize(nil)
    controller.selectNextChange(nil)
    try await Self.waitForMasks(of: images)
    let highlight = left.highlight
    let layers = highlight.areaSublayers
    let contents = layers.map { $0.contents as AnyObject? }
    let before = highlight.shownRect(of: 0)
    for _ in 1...10 {
      let origin = left.visibleOrigin
      left.scrollView.contentView.scroll(to: CGPoint(x: origin.x + 1, y: origin.y + 1))
      highlight.displayIfNeeded()
    }
    #expect(highlight.shownRect(of: 0).minX < before.minX)
    let after = highlight.areaSublayers
    #expect(after.count == layers.count && zip(after, layers).allSatisfy { $0 === $1 })
    // The masks keep their images; the view itself draws nothing.
    #expect(zip(after, contents).allSatisfy { ($0.contents as AnyObject?) === $1 })
    #expect(highlight.layer?.contents == nil)
  }

  /// The overlay is one strong magenta: over a real edit at three fifths of its strength, which on
  /// the backgrounds of typical interfaces, light and dark, stands out by at least 2:1 and changes
  /// the hue; over the slightest difference still strong enough to move a channel by more than a
  /// seventh of its range, so that no changed pixel disappears; a dot stands out from its ring by
  /// 3:1.
  @Test(arguments: Look.all)
  func overlayStandsOutOnTypicalBackgroundsAndDotsOnTheirRing(look: Look) async throws {
    let options = DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true)
    let colors = ImageColors(options)
    let strong = colors.changedPixels.withAlphaComponent(
      CGFloat(colors.overlayOpacity.opacity(ofCode: 255)))
    let faint = colors.changedPixels.withAlphaComponent(
      CGFloat(colors.overlayOpacity.opacity(ofCode: 1)))
    for gray in [1, 0.93, 0.12, 0] as [CGFloat] {
      let background = NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1)
      let ratio = Contrast.ratio(Contrast.over(strong, background), background)
      #expect(ratio >= 2, "\(look.name) on \(gray): \(ratio)")
      let tinted = try #require(Contrast.over(faint, background).usingColorSpace(.sRGB))
      let shift = max(
        abs(tinted.redComponent - gray), abs(tinted.greenComponent - gray),
        abs(tinted.blueComponent - gray))
      #expect(shift >= 0.15, "\(look.name) faint on \(gray): \(shift)")
    }
    let halo = try #require(Contrast.resolve(colors.halo, in: look.appearance))
    let dot = try #require(Contrast.resolve(colors.changedPixels, in: look.appearance))
    #expect(Contrast.ratio(dot, halo) >= 3, "\(look.name) dot")
  }

  /// The overlay grows with the difference, from its weakest over the least to its strongest over
  /// half the range and more, and is stronger throughout with increased contrast.
  @Test func overlayGrowsWithTheDifferenceAndWithIncreasedContrast() async throws {
    let standard = ImageColors(DisplayOptions())
    let increased = ImageColors(DisplayOptions(increasesContrast: true))
    let opacity = standard.overlayOpacity
    #expect(opacity.opacity(ofCode: 1) == opacity.weakest)
    #expect(opacity.opacity(ofCode: OverlayOpacity.fullCode) == opacity.strongest)
    #expect(opacity.opacity(ofCode: 255) == opacity.strongest)
    #expect(opacity.opacity(ofCode: 40) > opacity.opacity(ofCode: 10))
    #expect(opacity.weakest >= 0.2 && opacity.strongest >= 0.5)
    #expect(increased.overlayOpacity.weakest > opacity.weakest)
    #expect(increased.overlayOpacity.strongest > opacity.strongest)
    let (_, images) = try await Self.window()
    let newer = try #require(images.panes[.b]?.highlight)
    #expect(Self.isSame(newer.overlayColor, standard.changedPixels))
    #expect(newer.overlayOpacity == standard.overlayOpacity)
  }

  /// Over a slight change the overlay is faint, over a strong one strong: counted pixel by pixel,
  /// each square lays the opacity of its difference.
  @Test func overlayIsAsStrongAsEachPixelChanged() async throws {
    let folder = try SampleImages.folder()
    func image(named name: String, slight: CGFloat, strong: CGFloat) throws -> URL {
      try SampleImages.write(width: 200, height: 100, named: name, in: folder) {
        $0.setFillColor(CGColor(gray: 0.5, alpha: 1))
        $0.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        $0.setFillColor(CGColor(gray: slight, alpha: 1))
        $0.fill(CGRect(x: 16, y: 40, width: 16, height: 16))
        $0.setFillColor(CGColor(gray: strong, alpha: 1))
        $0.fill(CGRect(x: 160, y: 40, width: 16, height: 16))
      }
    }
    // A slight lightening on the left, black turned white on the right.
    let controller = try await SampleImages.controller(
      old: try image(named: "old.png", slight: 0.5, strong: 0),
      new: try image(named: "new.png", slight: 0.52, strong: 1), view: .highlight)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.actualSize(nil)
    try await Self.waitForMasks(of: images)
    let highlight = try #require(images.panes[.b]?.highlight)
    let opacity = ImageColors(DisplayOptions(reducesMotion: true)).overlayOpacity
    var alphas: [Int: Int] = [:]
    for index in highlight.areas.indices {
      let mask = try #require(highlight.mask(of: index))
      for alpha in try Self.alphas(of: mask.image) where alpha > 0 {
        alphas[alpha, default: 0] += 1
      }
    }
    // Two squares of 16 by 16 pixels, one faint and one strong.
    #expect(alphas.values.reduce(0, +) == 2 * 16 * 16)
    #expect(alphas.count == 2)
    let (faint, strong) = (alphas.keys.min() ?? 0, alphas.keys.max() ?? 0)
    #expect(abs(faint - Int(opacity.weakest * 255)) <= 8, "faint \(faint)")
    #expect(abs(strong - Int(opacity.strongest * 255)) <= 2, "strong \(strong)")
  }

  /// The opacity of each pixel of `image`, from 0 to 255, row by row.
  private static func alphas(of image: CGImage) throws -> [Int] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: image.width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return stride(from: 3, to: bytes.count, by: 4).map { Int(bytes[$0]) }
  }

  /// At its actual size, an image of 2880 by 1800 pixels that changed nearly everywhere keeps a
  /// square of its overlay per pixel, a byte each, within the budget of the overlays.
  @Test func overlayStaysPixelExactAtActualSizeWithinItsBudget() async throws {
    let folder = try SampleImages.folder()
    func image(_ gray: CGFloat, named name: String) throws -> URL {
      try SampleImages.write(width: 2880, height: 1800, named: name, in: folder) {
        $0.setFillColor(CGColor(gray: 0.5, alpha: 1))
        $0.fill(CGRect(x: 0, y: 0, width: 2880, height: 1800))
        $0.setFillColor(CGColor(gray: gray, alpha: 1))
        $0.fill(CGRect(x: 40, y: 40, width: 2800, height: 1720))
      }
    }
    let controller = try await SampleImages.controller(
      old: try image(0.2, named: "old.png"), new: try image(0.8, named: "new.png"),
      view: .highlight)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.actualSize(nil)
    try await Self.waitForMasks(of: images)
    let highlight = try #require(images.panes[.b]?.highlight)
    #expect(highlight.areas.count == 1)
    let mask = try #require(highlight.mask(of: 0))
    // One square per pixel, one byte per square.
    #expect(mask.frame.width == CGFloat(mask.image.width))
    #expect(mask.image.bitsPerPixel == 8)
    #expect(mask.image.width * mask.image.height <= MaskGrid.maximumSquares)
  }

  /// Changes that together would take more than the budget are drawn on a coarser grid, all on
  /// the same one.
  @Test func overlaysBeyondTheBudgetTakeACoarserGrid() {
    let side = 4000
    let large = [
      PixelRect(x: 0, y: 0, width: side, height: side),
      PixelRect(x: side, y: 0, width: side / 2, height: side),
    ]
    #expect(MaskGrid(factor: 1).bounded(for: [large[0]]).factor == 1)
    let bounded = MaskGrid(factor: 1).bounded(for: large)
    #expect(bounded.factor == 2)
    let squares = large.reduce(0) { $0 + MaskGrid.squares(of: $1, factor: bounded.factor) }
    #expect(squares <= MaskGrid.maximumSquares)
  }

  /// The overlays take no more memory than their areas at the grid of the zoom: a square per
  /// pixel at most, only over the changed areas.
  @Test func overlaysTakeOnlyTheirAreasAtTheGridOfTheZoom() async throws {
    let changed: Set<[Int]> = [[1_000, 1_000], [1_015, 1_009]]
    let (controller, images) = try await Self.window(width: 3_200, height: 2_400, changed: changed)
    let highlight = try #require(images.panes[.b]?.highlight)
    let pixels = try #require(images.changes?.pixels)
    #expect(pixels.byteCount == 2 * 2 * 8)
    let fitted = try #require(highlight.mask(of: 0)?.image)
    let factor = try #require(highlight.maskGrid?.factor)
    #expect(factor > 1)
    #expect(fitted.width <= 16 / factor + 1 && fitted.height <= 16 / factor + 1)

    controller.actualSize(nil)
    try await Self.waitForMasks(of: images)
    let actual = try #require(highlight.mask(of: 0)?.image)
    // The area of 16 by 16 pixels around both, at one square per pixel.
    #expect(actual.width == 16 && actual.height == 16)

    // Zoomed in, the display magnifies the same squares.
    controller.zoomIn(nil)
    controller.zoomIn(nil)
    try await Self.waitForMasks(of: images)
    let zoomed = try #require(highlight.mask(of: 0)?.image)
    #expect(zoomed.width == 16 && zoomed.height == 16)
  }

  @Test func gridKeepsASquareOnOneToTwoPixelsOfTheDisplayZoomedOut() {
    #expect(MaskGrid(displayPixelsPerPixel: 0.01).factor == 128)
    #expect(MaskGrid(displayPixelsPerPixel: 0.3).factor == 4)
    #expect(MaskGrid(displayPixelsPerPixel: 0.5).factor == 2)
    #expect(MaskGrid(displayPixelsPerPixel: 1).factor == 1)
    #expect(MaskGrid(displayPixelsPerPixel: 16).factor == 1)
  }

  /// In a merge, A and B each lay the overlay over what they changed in the base.
  @Test func eachSideOfAMergeShowsWhatItChangedInTheBase() async throws {
    let files = try ImageMerges.write(in: try SampleImages.folder())
    let controller = try await ImageMerges.controller(files)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    #expect(controller.canPerform(.showHighlight) && !controller.canPerform(.showSwipe))
    // A merge opens Side by Side, as it has no Swipe.
    #expect(controller.shownImageView == .sideBySide)
    controller.showHighlight(nil)
    #expect(images.panes[.base]?.highlight.pixels == nil)
    #expect(images.panes[.a]?.highlight.showsOverlay == true)
    #expect(images.panes[.b]?.highlight.showsOverlay == true)
    #expect(images.panes[.a]?.highlight.pixels != images.panes[.b]?.highlight.pixels)
  }
}
