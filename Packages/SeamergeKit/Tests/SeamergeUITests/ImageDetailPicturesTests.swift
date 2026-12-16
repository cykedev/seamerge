import AppKit
import Testing

@testable import SeamergeUI

/// Draws the pictures of the details of a comparison of images: the navigator of a zoomed
/// screenshot in every look, in Swipe and in the smallest window, the overlay as strong as each
/// pixel changed, and an icon at a new size aligned at the centers.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageDetailPicturesTests {
  /// A screenshot of 2400 by 1600 pixels, a window with a sidebar and lines of text, whose newer
  /// version changed in five small places far apart.
  private static func screenshots() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    func screen(_ context: CGContext, changed: Bool) {
      context.setFillColor(CGColor(gray: 0.97, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
      context.setFillColor(CGColor(gray: 0.9, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 480, height: 1600))
      context.setFillColor(CGColor(gray: 0.82, alpha: 1))
      context.fill(CGRect(x: 0, y: 1500, width: 2400, height: 100))
      for row in 0..<36 {
        let y = 1420 - row * 38
        context.setFillColor(CGColor(gray: 0.35, alpha: 1))
        context.fill(CGRect(x: 560, y: y, width: 600 + (row * 137) % 1100, height: 14))
        context.setFillColor(CGColor(gray: 0.6, alpha: 1))
        context.fill(CGRect(x: 40, y: y, width: 260 + (row * 53) % 140, height: 14))
      }
      guard changed else { return }
      context.setFillColor(CGColor(srgbRed: 0.85, green: 0.25, blue: 0.2, alpha: 1))
      for spot in [
        CGRect(x: 180, y: 1520, width: 30, height: 22),
        CGRect(x: 2200, y: 1430, width: 60, height: 6),
        CGRect(x: 1300, y: 800, width: 12, height: 12),
        CGRect(x: 700, y: 120, width: 200, height: 4),
        CGRect(x: 2100, y: 200, width: 24, height: 24),
      ] {
        context.fill(spot)
      }
    }
    return (
      try SampleImages.write(width: 2400, height: 1600, named: "old.png", in: folder) {
        screen($0, changed: false)
      },
      try SampleImages.write(width: 2400, height: 1600, named: "new.png", in: folder) {
        screen($0, changed: true)
      }
    )
  }

  /// A smooth picture of 800 by 500 pixels whose newer version took a slight veil on the left, a
  /// stronger one in the middle and a red label on the right.
  private static func photos() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    func photo(_ context: CGContext, edited: Bool) {
      for y in stride(from: 0, to: 500, by: 4) {
        for x in stride(from: 0, to: 800, by: 4) {
          let ripple = sin(Double(x) / 30) * cos(Double(y) / 22)
          context.setFillColor(
            CGColor(
              srgbRed: 0.35 + Double(x) / 2000 + ripple * 0.08, green: 0.5 + Double(y) / 1500,
              blue: 0.75 - Double(x) / 2500 - ripple * 0.05, alpha: 1))
          context.fill(CGRect(x: x, y: y, width: 4, height: 4))
        }
      }
      guard edited else { return }
      context.setFillColor(CGColor(gray: 1, alpha: 0.03))
      context.fill(CGRect(x: 60, y: 190, width: 140, height: 120))
      context.setFillColor(CGColor(gray: 1, alpha: 0.25))
      context.fill(CGRect(x: 330, y: 190, width: 140, height: 120))
      context.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.15, alpha: 1))
      context.fill(CGRect(x: 600, y: 220, width: 140, height: 60))
    }
    return (
      try SampleImages.write(width: 800, height: 500, named: "old.png", in: folder) {
        photo($0, edited: false)
      },
      try SampleImages.write(width: 800, height: 500, named: "new.png", in: folder) {
        photo($0, edited: true)
      }
    )
  }

  /// An app icon of 256 pixels, and the same icon in a canvas of 320 pixels with a badge.
  private static func icons() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    func icon(_ context: CGContext, side: Int, badge: Bool) {
      let inset = CGFloat(side - 224) / 2
      let square = CGRect(x: inset, y: inset, width: 224, height: 224)
      context.saveGState()
      context.addPath(
        CGPath(roundedRect: square, cornerWidth: 50, cornerHeight: 50, transform: nil))
      context.clip()
      context.setFillColor(CGColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1))
      context.fill(square)
      context.setFillColor(CGColor(gray: 1, alpha: 0.92))
      context.fill(CGRect(x: square.midX - 64, y: square.midY - 8, width: 128, height: 16))
      context.fill(CGRect(x: square.midX - 8, y: square.midY - 64, width: 16, height: 128))
      context.restoreGState()
      guard badge else { return }
      context.setFillColor(CGColor(srgbRed: 0.95, green: 0.3, blue: 0.25, alpha: 1))
      context.fillEllipse(
        in: CGRect(x: square.maxX - 52, y: square.maxY - 52, width: 44, height: 44))
    }
    return (
      try SampleImages.write(width: 256, height: 256, named: "old.png", in: folder) {
        icon($0, side: 256, badge: false)
      },
      try SampleImages.write(width: 320, height: 320, named: "new.png", in: folder) {
        icon($0, side: 320, badge: true)
      }
    )
  }

  /// Draws the window of `files` in `view`, in `look` with `options` at `size`, or its least size
  /// for `nil`, once the images are compared, after `prepare`, once they are decoded, with the
  /// navigators awake.
  private static func picture(
    of files: (old: URL, new: URL), view: ImageView, look: Look, options: DisplayOptions,
    size: CGSize? = CGSize(width: 1000, height: 640), named name: String,
    prepare: (SessionWindowController) -> Void = { _ in }
  ) async throws {
    let controller = try await SampleImages.controller(
      old: files.old, new: files.new, label: "Screens/Window.png", options: options, view: view)
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    window.contentView?.layoutSubtreeIfNeeded()
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    prepare(controller)
    images.glide?.finish()
    window.contentView?.layoutSubtreeIfNeeded()
    for pane in images.panes.values {
      await pane.waitForRendition()
      pane.highlight.displayIfNeeded()
      await pane.highlight.waitForMasks()
    }
    images.updateNavigators()
    for navigator in images.navigators where navigator.isAllowed {
      navigator.wake()
    }
    controller.stateDidChange()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }

  /// Zooms the screenshots to their actual size and jumps to their second change, which brings
  /// the navigator up with its marks.
  private static func zoomIn(_ controller: SessionWindowController) {
    controller.actualSize(nil)
    controller.phase.images?.showChange(1, focused: nil, glides: false)
  }

  @Test(arguments: Look.all)
  func navigatorIsPicturedInEveryLook(look: Look) async throws {
    try await Self.picture(
      of: try Self.screenshots(), view: .sideBySide, look: look,
      options: DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true),
      named: "navigator-\(look.name)", prepare: Self.zoomIn)
  }

  @Test(arguments: [Look.light, .dark])
  func navigatorIsPicturedInSwipe(look: Look) async throws {
    try await Self.picture(
      of: try Self.screenshots(), view: .swipe, look: look,
      options: DisplayOptions(reducesMotion: true), named: "navigator-swipe-\(look.name)",
      prepare: Self.zoomIn)
  }

  @Test func navigatorIsPicturedWithoutColorWithReducedTransparencyAndSmallest() async throws {
    let standard = CGSize(width: 1000, height: 640)
    let cases: [(name: String, options: DisplayOptions, size: CGSize?)] = [
      (
        "without-color", DisplayOptions(differentiatesWithoutColor: true, reducesMotion: true),
        standard
      ),
      (
        "reduced-transparency", DisplayOptions(reducesTransparency: true, reducesMotion: true),
        standard
      ),
      ("smallest", DisplayOptions(reducesMotion: true), nil),
    ]
    for (name, options, size) in cases {
      try await Self.picture(
        of: try Self.screenshots(), view: .sideBySide, look: .light, options: options, size: size,
        named: "navigator-\(name)-light", prepare: Self.zoomIn)
    }
  }

  @Test(arguments: Look.all)
  func overlayStrengthIsPicturedInEveryLook(look: Look) async throws {
    try await Self.picture(
      of: try Self.photos(), view: .highlight, look: look,
      options: DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true),
      named: "strength-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func iconAtANewSizeIsPicturedAlignedAtItsTopLeftCornerAndAtItsCenter(look: Look) async throws {
    for (alignment, command) in [
      ("top-left", SessionCommand.alignTopLeftCorners), ("center", .alignCenters),
    ] {
      try await Self.picture(
        of: try Self.icons(), view: .sideBySide, look: look,
        options: DisplayOptions(reducesMotion: true), named: "alignment-\(alignment)-\(look.name)"
      ) { controller in
        if command == .alignCenters {
          controller.alignCenters(nil)
        }
      }
    }
  }

  @Test(arguments: [Look.light, .dark])
  func iconAtANewSizeIsPicturedCenteredInSwipe(look: Look) async throws {
    try await Self.picture(
      of: try Self.icons(), view: .swipe, look: look, options: DisplayOptions(reducesMotion: true),
      named: "alignment-center-swipe-\(look.name)"
    ) { controller in
      controller.alignCenters(nil)
    }
  }
}
