import AppKit
import Testing

@testable import SeamergeUI

/// Draws the pictures of a comparison of two images: in every look, without color, with reduced
/// transparency, in the smallest window, zoomed to their actual size, at their current change,
/// side by side, in Toggle, in Swipe, and with a tolerance.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImagePicturesTests {
  /// An icon of 256 pixels with transparent corners, whose newer version has a red dot.
  private static func icons() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    func icon(_ context: CGContext, dot: Bool) {
      let square = CGRect(x: 16, y: 16, width: 224, height: 224)
      context.addPath(
        CGPath(roundedRect: square, cornerWidth: 48, cornerHeight: 48, transform: nil))
      context.clip()
      let colors = [
        CGColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1),
        CGColor(srgbRed: 0.1, green: 0.2, blue: 0.5, alpha: 1),
      ]
      if let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
        locations: [0, 1])
      {
        context.drawLinearGradient(
          gradient, start: CGPoint(x: 0, y: 240), end: CGPoint(x: 0, y: 16), options: [])
      }
      context.setFillColor(CGColor(gray: 1, alpha: 0.9))
      context.fill(CGRect(x: 64, y: 120, width: 128, height: 16))
      context.fill(CGRect(x: 120, y: 64, width: 16, height: 128))
      if dot {
        context.setFillColor(CGColor(srgbRed: 0.9, green: 0.25, blue: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: 176, y: 176, width: 40, height: 40))
      }
    }
    return (
      try SampleImages.write(width: 256, height: 256, named: "old.png", in: folder) {
        icon($0, dot: false)
      },
      try SampleImages.write(width: 256, height: 256, named: "new.png", in: folder) {
        icon($0, dot: true)
      }
    )
  }

  /// Draws the window of the icons in `look` with `options` and `settings` at `size`, or its
  /// least size for `nil`, once the images are compared, after `prepare`, once they are decoded.
  private static func picture(
    look: Look, options: DisplayOptions, settings: UserSettings = .exactImages(),
    size: CGSize? = CGSize(width: 1000, height: 640), named name: String,
    prepare: (SessionWindowController) -> Void = { _ in }
  ) async throws {
    let (old, new) = try icons()
    let controller = try await SampleImages.controller(
      old: old, new: new, label: "Assets/AppIcon.png", options: options, settings: settings,
      view: .swipe)
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    window.contentView?.layoutSubtreeIfNeeded()
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    prepare(controller)
    // A tolerance applies to the changes away from the main actor.
    await images.waitForTolerance()
    images.glide?.finish()
    window.contentView?.layoutSubtreeIfNeeded()
    for pane in images.panes.values {
      await pane.waitForRendition()
      pane.highlight.displayIfNeeded()
      await pane.highlight.waitForMasks()
    }
    controller.stateDidChange()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }

  @Test(arguments: Look.all)
  func imagesArePicturedInEveryLook(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      named: "images-\(look.name)")
  }

  /// The spotlight and the highlight at the ends of what Settings offer: dimming 10 % and 60 %,
  /// and the magenta at 30 % and 90 % over a real edit.
  @Test(arguments: Look.all, [false, true])
  func imagesArePicturedWithTheLookOfSettings(look: Look, isStrong: Bool) async throws {
    let settings = UserSettings.exactImages()
    settings.imageDimming = isStrong ? 0.6 : 0.1
    settings.imageHighlightOpacity = isStrong ? 0.9 : 0.3
    let strength = isStrong ? "strongest" : "faintest"
    let options = DisplayOptions(increasesContrast: look.increasesContrast)
    try await Self.picture(
      look: look, options: options, settings: settings,
      named: "images-settings-spotlight-\(strength)-\(look.name)")
    try await Self.picture(
      look: look, options: options, settings: settings,
      named: "images-settings-highlight-\(strength)-\(look.name)"
    ) { controller in
      controller.showHighlight(nil)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedWithoutColor(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(differentiatesWithoutColor: true),
      named: "images-without-color-\(look.name)")
  }

  @Test func imagesArePicturedWithReducedTransparency() async throws {
    try await Self.picture(
      look: .light, options: DisplayOptions(reducesTransparency: true),
      named: "images-reduced-transparency-light")
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedInTheSmallestWindow(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), size: nil, named: "images-smallest-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedAtTheirActualSize(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "images-actual-size-\(look.name)"
    ) { controller in
      controller.actualSize(nil)
      controller.zoomIn(nil)
      controller.zoomIn(nil)
    }
  }

  @Test(arguments: Look.all)
  func imagesArePicturedAtTheirCurrentChange(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      named: "images-current-change-\(look.name)"
    ) { controller in
      controller.phase.images?.showChange(0, focused: nil, glides: false)
    }
  }

  @Test(arguments: Look.all)
  func imagesArePicturedInToggle(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      named: "images-toggle-\(look.name)"
    ) { controller in
      controller.showToggle(nil)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedInToggleShowingTheOtherSide(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "images-toggle-other-side-\(look.name)"
    ) { controller in
      controller.showToggle(nil)
      controller.showOtherSide(nil)
    }
  }

  @Test func toggleIsPicturedWithoutColorWithReducedTransparencyAndSmallest() async throws {
    let standard = CGSize(width: 1000, height: 640)
    let cases: [(name: String, options: DisplayOptions, size: CGSize?)] = [
      ("without-color", DisplayOptions(differentiatesWithoutColor: true), standard),
      ("reduced-transparency", DisplayOptions(reducesTransparency: true), standard),
      ("smallest", DisplayOptions(), nil),
    ]
    for (name, options, size) in cases {
      try await Self.picture(
        look: .light, options: options, size: size, named: "images-toggle-\(name)-light"
      ) { controller in
        controller.showToggle(nil)
      }
    }
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedSideBySide(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "images-side-by-side-\(look.name)"
    ) { controller in
      controller.showSideBySide(nil)
      controller.phase.images?.showChange(0, focused: nil, glides: false)
    }
  }

  @Test(arguments: Look.all)
  func imagesArePicturedInSwipe(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      named: "images-swipe-\(look.name)"
    ) { controller in
      controller.showToggle(nil)
      controller.showSwipe(nil)
      controller.window?.makeFirstResponder(controller.phase.images?.divider?.handle)
    }
  }

  @Test func swipeIsPicturedWithoutColorWithReducedTransparencyAndSmallest() async throws {
    let standard = CGSize(width: 1000, height: 640)
    let cases: [(name: String, options: DisplayOptions, size: CGSize?)] = [
      ("without-color", DisplayOptions(differentiatesWithoutColor: true), standard),
      ("reduced-transparency", DisplayOptions(reducesTransparency: true), standard),
      ("smallest", DisplayOptions(), nil),
    ]
    for (name, options, size) in cases {
      try await Self.picture(
        look: .light, options: options, size: size, named: "images-swipe-\(name)-light"
      ) { controller in
        controller.showToggle(nil)
        controller.showSwipe(nil)
      }
    }
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedWithATolerance(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "images-tolerance-\(look.name)"
    ) { controller in
      controller.showHighlight(nil)
      for _ in 1...5 {
        controller.increaseTolerance(nil)
      }
    }
  }

  @Test(arguments: Look.all)
  func imagesArePicturedInHighlight(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "images-highlight-\(look.name)"
    ) { controller in
      controller.showHighlight(nil)
      controller.phase.images?.showChange(0, focused: nil, glides: false)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func imagesArePicturedWithoutTheSpotlight(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "images-without-spotlight-\(look.name)"
    ) { controller in
      controller.toggleChangeSpotlight(nil)
    }
  }
}
