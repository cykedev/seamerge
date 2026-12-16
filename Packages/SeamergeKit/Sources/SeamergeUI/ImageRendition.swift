import CoreGraphics
import Foundation
import ImageCompare

/// The pixels of an image as a pane draws them: upright, at the size the zoom needs, never
/// larger than the image itself.
///
/// A pane decodes no more pixels than it shows, so a photo of 50 megapixels fitted in a pane
/// takes a few megabytes; only zooming in decodes more, in steps of whole powers of two, so that
/// zooming in and out a little decodes nothing anew.
struct ImageRendition: Sendable {
  /// The pixels, upright.
  let image: CGImage

  /// The longest side that was asked for, in pixels: the image is that large at most.
  let longestSide: Int

  /// The longest side a rendition takes to show an image of `pixelSize` at `magnification` on a
  /// display with `backingScale` pixels per point: the pixels of the display it covers, rounded
  /// up to a power of two and no more than the image has.
  static func longestSide(
    toShow pixelSize: PixelSize, at magnification: CGFloat, backingScale: CGFloat
  ) -> Int {
    let full = max(pixelSize.width, pixelSize.height)
    let shown = CGFloat(full) * magnification * backingScale
    guard shown < CGFloat(full) else { return full }
    let power = Int(pow(2, ceil(log2(max(shown, 1)))))
    return min(max(power, minimumSide), full)
  }

  /// Decodes `image` with its longest side at most `longestSide` pixels, away from the main
  /// actor; `nil` if it cannot be decoded.
  @concurrent
  static func make(of image: ShownImage, longestSide: Int) async -> ImageRendition? {
    image.file.displayImage(longestSide: longestSide).map {
      ImageRendition(image: $0, longestSide: longestSide)
    }
  }

  /// The smallest rendition worth making, in pixels of its longest side.
  private static let minimumSide = 64
}
