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

  /// How much of its color the overlay lays over a changed pixel, by how much it changed: a fifth
  /// over a slight difference, so that the pixel below shows through, and three fifths over a real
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

  /// The colors with `options`.
  init(_ options: DisplayOptions) {
    fadesInTheCurrentChange = !options.reducesMotion
    fadesTheNavigator = !options.reducesMotion
    navigatorShade = NSColor.black.withAlphaComponent(
      options.increasesContrast
        ? Self.navigatorShadeOpacity.increased
        : Self.navigatorShadeOpacity.standard)
    overlayOpacity = options.increasesContrast ? .increased : .standard
    shade = NSColor.black.withAlphaComponent(
      options.increasesContrast ? Self.shadeOpacity.increased : Self.shadeOpacity.standard)
    let strength = options.increasesContrast ? Self.squareStrength * 2 : Self.squareStrength
    checkerboardSquare = NSColor(name: nil) { appearance in
      let background = NSColor.textBackgroundColor.resolved(in: appearance)
      let gray = NSColor.systemGray.resolved(in: appearance)
      return background.blended(withFraction: strength, of: gray) ?? background
    }
  }

  /// How much of the system's gray the squares take over the background of text.
  private static let squareStrength: CGFloat = 0.12

  /// The opacity of the shade of the navigator, and with increased contrast.
  private static let navigatorShadeOpacity: (standard: CGFloat, increased: CGFloat) = (0.3, 0.45)

  /// The opacity of the shade of the spotlight, and with increased contrast.
  private static let shadeOpacity: (standard: CGFloat, increased: CGFloat) = (0.25, 0.35)
}
