import AppKit
import PaneKit

/// The colors of an image pane, made from the background of text and the system's gray so that
/// they follow the appearance and the contrast setting.
struct ImageColors {
  /// The background of the pane, around the image and below the squares of the checkerboard.
  let checkerboardBackground = NSColor.textBackgroundColor

  /// The squares of the checkerboard behind the transparent parts of an image: the system's gray,
  /// faint on the background of text, a little stronger with increased contrast.
  let checkerboardSquare: NSColor

  /// The colors with `options`.
  init(_ options: DisplayOptions) {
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
