import AppKit
import PaneKit

/// The colors of an image pane, made from the background of text and the system's gray, so that
/// they follow the appearance and the contrast setting, the one color of changed pixels, and
/// whether the light around the current change and the navigator fade.
struct ImageColors {
  /// The background of the pane, around the image and below the squares of the checkerboard.
  let checkerboardBackground = NSColor.textBackgroundColor

  /// The squares of the checkerboard behind the transparent parts of an image: the system's gray,
  /// faint on the background of text, a little stronger with increased contrast.
  let checkerboardSquare: NSColor

  /// The overlay of the changed pixels and the dots of small changes: one strong magenta for every
  /// change on every side, which few images use, so that it stands out from most content.
  let changedPixels = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)

  /// How much of its color the overlay lays over a changed pixel, by how much it changed: a third
  /// as much over a slight difference, so that the pixel below shows through, as over a real
  /// edit; stronger with increased contrast.
  let overlayOpacity: OverlayOpacity

  /// The shade of the spotlight over the image around its changes: black, faint enough that the
  /// whole image stays readable, a little stronger with increased contrast.
  let shade: NSColor

  /// The edge around the dots of small changes and the line of the divider: the background of
  /// text, so that they stand out from any content.
  let halo = NSColor.textBackgroundColor

  /// The rim around the current change: the accent color the user chose, which marks it among
  /// the other changes in the light.
  let currentChangeRim = NSColor.controlAccentColor

  /// The line of the divider between two images in a single column: the color of labels.
  let dividerLine = NSColor.labelColor

  /// Whether the spotlight and the rim around the current change fade in; they appear at once
  /// when the user asks for less motion.
  let fadesInTheCurrentChange: Bool

  /// The shade of the navigator over the parts of the image out of view: black, so that the part
  /// in view stands out, stronger with increased contrast.
  let navigatorShade: NSColor

  /// The line around the part of the image in view in the navigator: the color of labels, on the
  /// background of text as its edge, as the line of the divider.
  let navigatorViewLine = NSColor.labelColor

  /// The edge of the navigator against the image below it: the system's separator, which grows
  /// stronger with increased contrast.
  let navigatorBorder = NSColor.separatorColor

  /// Whether the navigator fades in and out; it appears and disappears at once when the user asks
  /// for less motion.
  let fadesTheNavigator: Bool

  /// The colors with `options`, whose spotlight dims the image around its changes by `dimming` and
  /// whose overlay lays `highlightOpacity` over a real edit, both as Settings has them, and more
  /// with increased contrast.
  init(
    _ options: DisplayOptions, dimming: CGFloat = UserSettings.standardImageDimming,
    highlightOpacity: CGFloat = UserSettings.standardImageHighlightOpacity
  ) {
    fadesInTheCurrentChange = !options.reducesMotion
    fadesTheNavigator = !options.reducesMotion
    navigatorShade = NSColor.black.withAlphaComponent(
      options.increasesContrast
        ? Self.navigatorShadeOpacity.increased
        : Self.navigatorShadeOpacity.standard)
    let opacity = OverlayOpacity(strongest: Float(highlightOpacity))
    overlayOpacity = options.increasesContrast ? opacity.withIncreasedContrast : opacity
    shade = NSColor.black.withAlphaComponent(
      options.increasesContrast
        ? max(dimming, min(dimming + Self.shadeContrastStep, Self.mostShadeWithIncreasedContrast))
        : dimming)
    let strength = options.increasesContrast ? Self.squareStrength * 2 : Self.squareStrength
    checkerboardSquare = NSColor(name: nil) { appearance in
      let background = NSColor.textBackgroundColor.resolved(in: appearance)
      let gray = NSColor.systemGray.resolved(in: appearance)
      return background.blended(withFraction: strength, of: gray) ?? background
    }
  }

  /// The colors with `options` and the dimming and the opacity of the highlight that `settings`
  /// have.
  @MainActor
  init(settings: UserSettings, options: DisplayOptions) {
    self.init(
      options, dimming: settings.imageDimming, highlightOpacity: settings.imageHighlightOpacity)
  }

  /// How much of the system's gray the squares take over the background of text.
  private static let squareStrength: CGFloat = 0.12

  /// The opacity of the shade of the navigator, and with increased contrast.
  private static let navigatorShadeOpacity: (standard: CGFloat, increased: CGFloat) = (0.3, 0.45)

  /// How much more the spotlight dims with increased contrast: the same step at any dimming, so
  /// that a light dimming gains as much as the standard one.
  private static let shadeContrastStep: CGFloat = 0.1

  /// The most the spotlight dims with increased contrast, so that the image around the changes
  /// stays readable.
  static let mostShadeWithIncreasedContrast: CGFloat = 0.7
}
