import Foundation

/// The zoom of an image pane: how many points of the pane one pixel of the image takes, and the
/// steps that Zoom In and Zoom Out take between the sizes.
///
/// The pane lays out the image one point per pixel and magnifies that, so a magnification of 1
/// draws a pixel as a point. Actual Size draws a pixel of the image on a pixel of the display,
/// which is a magnification of 1 divided by the scale of the display. The steps double and halve
/// the actual size, so that every step at or above it draws each pixel of the image as a whole
/// number of pixels of the display.
struct ImageZoom: Equatable {
  /// The pixels of the display per point.
  let backingScale: CGFloat

  /// The magnification at which the images fit in their panes, or at which small images stand
  /// at eight times their actual size, whichever is smaller.
  let fitMagnification: CGFloat

  /// The zoom of images of `pixelSizes` in panes of `paneSize` points, on a display with
  /// `backingScale` pixels per point: the images share one magnification, at which the largest
  /// fits.
  ///
  /// An image of no width or height is left out; without any, the fit is the actual size.
  init(pixelSizes: [CGSize], paneSize: CGSize, backingScale: CGFloat) {
    self.backingScale = backingScale
    let actualSize = 1 / backingScale
    let fits = pixelSizes.filter { $0.width > 0 && $0.height > 0 }.map { size in
      min(paneSize.width / size.width, paneSize.height / size.height)
    }
    // A hair below the exact fit, so that the scroll view, which works the fit out again from
    // the size of the frame, never rounds it past the room and shows a scroller.
    let fit = fits.min().map { $0 * (1 - Self.fitRounding) } ?? actualSize
    fitMagnification = max(min(fit, actualSize * Self.largestFitFactor), .leastNormalMagnitude)
  }

  /// The share of the fit that it stays below the exact fit, too small to see.
  private static let fitRounding: CGFloat = 1e-6

  /// The magnification of Actual Size: a pixel of the image on a pixel of the display.
  var actualSize: CGFloat { 1 / backingScale }

  /// The largest magnification, at which a pixel of the image takes 32 pixels of the display.
  var maximumMagnification: CGFloat { actualSize * Self.largestFactor }

  /// The smallest magnification: a quarter of the fit or of the actual size, whichever is
  /// smaller, so that one can zoom out a little beyond either.
  var minimumMagnification: CGFloat { min(fitMagnification, actualSize) / 4 }

  /// The step that Zoom In takes from `magnification`: the next actual size doubled or halved
  /// a whole number of times, or `nil` at the largest magnification.
  func zoomedIn(from magnification: CGFloat) -> CGFloat? {
    let step = (log2(magnification / actualSize) + Self.tolerance).rounded(.down) + 1
    let next = actualSize * pow(2, step)
    return next <= maximumMagnification * (1 + Self.tolerance) ? next : nil
  }

  /// The step that Zoom Out takes from `magnification`: the previous actual size doubled or
  /// halved a whole number of times, or `nil` at the smallest magnification.
  func zoomedOut(from magnification: CGFloat) -> CGFloat? {
    let step = (log2(magnification / actualSize) - Self.tolerance).rounded(.up) - 1
    let next = actualSize * pow(2, step)
    return next >= minimumMagnification * (1 - Self.tolerance) ? next : nil
  }

  /// The magnification for a jump to a change that fills the room at `filling`: the step of
  /// Zoom In and Zoom Out at or below it, so that the pixels stay whole, at most eight times the
  /// actual size, so that a small change keeps what lies around it in view, but never smaller
  /// than the fit.
  func magnification(showingAtMost filling: CGFloat) -> CGFloat {
    let step = (log2(filling / actualSize) + Self.tolerance).rounded(.down)
    let stepped = actualSize * pow(2, step)
    return max(min(stepped, actualSize * Self.largestJumpFactor), fitMagnification)
  }

  /// Whether `magnification` shows each pixel of the image on a pixel of a display with
  /// `backingScale` pixels per point or larger, where the image is drawn with sharp pixels rather
  /// than smoothed.
  static func showsSharpPixels(at magnification: CGFloat, backingScale: CGFloat) -> Bool {
    magnification * backingScale >= 1 - tolerance
  }

  /// Whether `magnification` is `other` but for rounding.
  static func isSame(_ magnification: CGFloat, as other: CGFloat) -> Bool {
    abs(magnification - other) <= other * tolerance
  }

  /// How much larger than its actual size a small image gets when it is fitted.
  private static let largestFitFactor: CGFloat = 8

  /// The magnification for a jump to a change too small to see: the step of Zoom In at or above
  /// `needed`, so that the pixels stay whole, but no larger than the step at or below `cap`, nor
  /// than eight times the actual size, and never smaller than `current`.
  func magnification(showingAtLeast needed: CGFloat, atMost cap: CGFloat, from current: CGFloat)
    -> CGFloat
  {
    let step = (log2(needed / actualSize) - Self.tolerance).rounded(.up)
    let stepped = actualSize * pow(2, step)
    return max(min(stepped, magnification(showingAtMost: cap)), current)
  }

  /// How much larger than its actual size a jump to a change shows an image at most.
  private static let largestJumpFactor: CGFloat = 8

  /// How much larger than its actual size an image gets at most.
  private static let largestFactor: CGFloat = 32

  /// The part of a magnification that counts as rounding.
  private static let tolerance: CGFloat = 0.001
}
