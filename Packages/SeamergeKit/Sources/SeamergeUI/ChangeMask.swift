import CoreGraphics
import Foundation
import ImageCompare

/// The grid on which the overlay of the changed pixels of an image is drawn at a zoom: one square
/// per pixel from the actual size on, which the display magnifies with sharp edges, and zoomed
/// out squares of several pixels, so that a square takes at least one pixel of the display and a
/// single changed pixel stays visible however far the image is zoomed out.
struct MaskGrid: Hashable {
  /// How many pixels of the image across and down one square stands for: a power of two.
  let factor: Int

  /// The grid for an image that shows `displayPixelsPerPixel` pixels of the display for each of
  /// its own.
  init(displayPixelsPerPixel: CGFloat) {
    let shown = max(displayPixelsPerPixel, .leastNormalMagnitude)
    factor = shown < 1 ? 1 << Int(ceil(log2(1 / shown) - 1e-9)) : 1
  }

  /// The grid with `factor` pixels per square.
  init(factor: Int) {
    self.factor = factor
  }

  /// The most squares that the overlays of all areas of an image take together, a byte each:
  /// 16 MB.
  ///
  /// Changes that would take more are drawn on a coarser grid; an image of 16 megapixels that
  /// changed everywhere still shows a square per pixel from its actual size on.
  static let maximumSquares = 16 << 20

  /// The grid on which `areas` take at most ``maximumSquares`` together: this one, or the next
  /// coarser one that does.
  func bounded(for areas: [PixelRect]) -> MaskGrid {
    var factor = self.factor
    while areas.reduce(0, { $0 + Self.squares(of: $1, factor: factor) }) > Self.maximumSquares {
      factor *= 2
    }
    return MaskGrid(factor: factor)
  }

  /// The squares that the overlay of `area` takes with `factor` pixels per square, at most: its
  /// rectangle on the grid, with a square more on each side where it does not start on one.
  static func squares(of area: PixelRect, factor: Int) -> Int {
    (area.width / factor + 2) * (area.height / factor + 2)
  }
}

/// The overlay of the changed pixels of one area: each square of the grid that holds a changed
/// pixel in the color of changed pixels, every other square clear; the layer that shows it lays
/// it over the image at the opacity of the overlay.
///
/// The image takes a byte per square: an index into a palette of the clear and the color, the
/// coverage of the area as it is, so that the overlay costs no more than the squares it shows.
struct ChangeMask: Sendable {
  /// The image of the overlay, a pixel for each square.
  let image: CGImage

  /// Where the image lies, in pixels of the image it lies over.
  let frame: CGRect

  /// Draws the overlay of area `index` of `pixels` on `grid`, which ``MaskGrid/bounded(for:)``
  /// chose for all areas, in `color`, red, green and blue in sRGB, or `nil` if it cannot be
  /// drawn.
  static func make(of pixels: ChangedPixels, area index: Int, on grid: MaskGrid, color: [UInt8])
    -> ChangeMask?
  {
    let factor = grid.factor
    let coverage = pixels.coverage(of: index, poolingBy: factor)
    let width = coverage.rect.width
    // Index 0, an uncovered square, is masked out; every other index is the color.
    var palette = [UInt8](repeating: 0, count: 256 * 3)
    for entry in 1..<256 {
      palette.replaceSubrange(entry * 3..<entry * 3 + 3, with: color.prefix(3))
    }
    guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
      let space = CGColorSpace(indexedBaseSpace: sRGB, last: 255, colorTable: palette),
      let provider = CGDataProvider(data: Data(coverage.bytes) as CFData),
      let indexed = CGImage(
        width: width, height: coverage.rect.height, bitsPerComponent: 8, bitsPerPixel: 8,
        bytesPerRow: width, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent),
      let image = indexed.copy(maskingColorComponents: [0, 0])
    else { return nil }
    let side = CGFloat(factor)
    return ChangeMask(
      image: image,
      frame: CGRect(
        x: CGFloat(coverage.rect.x) * side, y: CGFloat(coverage.rect.y) * side,
        width: CGFloat(width) * side, height: CGFloat(coverage.rect.height) * side))
  }
}
