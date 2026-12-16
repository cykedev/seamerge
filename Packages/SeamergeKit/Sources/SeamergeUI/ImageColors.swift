import AppKit
import MergeModel
import PaneKit

/// The colors of an image pane, made from the background of text, the system's gray and the
/// colors of the sides, so that they follow the appearance and the contrast setting.
struct ImageColors {
  /// The background of the pane, around the image and below the squares of the checkerboard.
  let checkerboardBackground = NSColor.textBackgroundColor

  /// The squares of the checkerboard behind the transparent parts of an image: the system's gray,
  /// faint on the background of text, a little stronger with increased contrast.
  let checkerboardSquare: NSColor

  /// The width of the inner line of the outline of a change: a hairline, two points with
  /// increased contrast.
  let outlineWidth: CGFloat

  /// The theme whose colors of the sides the outlines take.
  private let theme: Theme

  /// The color of the inner line of the outline of a change on the side of `role`: the color of
  /// the symbols of the side.
  func outlineColor(for role: Role) -> NSColor {
    theme.symbolColor(for: role.colorRole)
  }

  /// The colors with `options`.
  init(_ options: DisplayOptions) {
    theme = options.theme
    outlineWidth = WindowMetrics.changeOutlineWidth(increasesContrast: options.increasesContrast)
    let strength = options.increasesContrast ? Self.squareStrength * 2 : Self.squareStrength
    checkerboardSquare = NSColor(name: nil) { appearance in
      let background = NSColor.textBackgroundColor.resolved(in: appearance)
      let gray = NSColor.systemGray.resolved(in: appearance)
      return background.blended(withFraction: strength, of: gray) ?? background
    }
  }

  /// How much of the system's gray the squares take over the background of text.
  private static let squareStrength: CGFloat = 0.12
}
