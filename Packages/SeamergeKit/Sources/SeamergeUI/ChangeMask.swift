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

/// How much of its color the overlay lays over a changed pixel, by how much the pixel changed:
/// faint over a slight difference, as of a compression, and strong over a real edit, but never so
/// faint that a changed pixel disappears.
struct OverlayOpacity: Hashable, Sendable {
  /// The opacity over the least difference.
  let weakest: Float

  /// The opacity over a difference of ``fullCode`` or more.
  let strongest: Float

  /// The opacity of the overlay as it shows by default: a fifth over a slight difference, so that
  /// the pixel below shows through, and three fifths over a real edit.
  static let standard = OverlayOpacity(strongest: 0.6)

  /// The standard opacity of the overlay with increased contrast.
  static let increased = standard.withIncreasedContrast

  /// The opacity that lays `strongest` over a real edit and a third of it over the least
  /// difference, so that a stronger or fainter overlay keeps telling slight from strong.
  init(strongest: Float) {
    self.init(weakest: strongest / 3, strongest: strongest)
  }

  private init(weakest: Float, strongest: Float) {
    self.weakest = weakest
    self.strongest = strongest
  }

  /// This opacity with increased contrast: stronger by the same step over every difference, so
  /// that the faintest overlay gains as much as the strongest, but never beyond
  /// ``mostWithIncreasedContrast``.
  var withIncreasedContrast: OverlayOpacity {
    func increased(_ opacity: Float) -> Float {
      max(opacity, min(opacity + Self.contrastStep, Self.mostWithIncreasedContrast))
    }
    return OverlayOpacity(weakest: increased(weakest), strongest: increased(strongest))
  }

  /// How much more opaque the overlay lies with increased contrast.
  private static let contrastStep: Float = 0.15

  /// The most opaque the overlay lies with increased contrast, so that the changed pixel still
  /// shows through; as opaque as the strongest setting without it.
  static let mostWithIncreasedContrast: Float = 0.9

  /// The code of ``PixelDifferences`` from which on the overlay is at its strongest: a channel
  /// that moved by half its range, as a real edit does.
  static let fullCode: UInt8 = 128

  /// The opacity over a pixel whose difference has `code`, from 1 to 255: growing evenly from
  /// ``weakest`` to ``strongest`` up to ``fullCode``.
  func opacity(ofCode code: UInt8) -> Float {
    let share = Float(min(max(code, 1), Self.fullCode) - 1) / Float(Self.fullCode - 1)
    return weakest + (strongest - weakest) * share
  }
}

/// The overlay of the changed pixels of one area: each square of the grid that holds a changed
/// pixel in the color of changed pixels, as opaque as its strongest pixel changed, every other
/// square clear.
///
/// The image takes a byte per square, the coverage of the area as it is, so that the overlay
/// costs no more than the squares it shows: the same bytes are an index into a palette that holds
/// only the color, and the soft mask that sets how much of it each square lays.
struct ChangeMask: Sendable {
  /// The image of the overlay, a pixel for each square.
  let image: CGImage

  /// Where the image lies, in pixels of the image it lies over.
  let frame: CGRect

  /// Draws the overlay of area `index` of `pixels` on `grid`, which ``MaskGrid/bounded(for:)``
  /// chose for all areas, in `color`, red, green and blue in sRGB, at `opacity`, or `nil` if it
  /// cannot be drawn.
  static func make(
    of pixels: ChangedPixels, area index: Int, on grid: MaskGrid, color: [UInt8],
    opacity: OverlayOpacity
  ) -> ChangeMask? {
    let factor = grid.factor
    let coverage = pixels.coverage(of: index, poolingBy: factor)
    let width = coverage.rect.width
    // A soft mask of gray is the opacity of each square: 0 leaves it clear, 255 lays the full
    // color.
    var strengths = [UInt8](repeating: 0, count: 256)
    for code in 1...255 {
      let opacity = min(max(opacity.opacity(ofCode: UInt8(code)), 0), 1)
      strengths[code] = UInt8((opacity * 255).rounded())
    }
    let bytes = Data(coverage.bytes.lazy.map { strengths[Int($0)] })
    let palette = [UInt8]((0..<256).flatMap { _ in color.prefix(3) })
    guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
      let space = CGColorSpace(indexedBaseSpace: sRGB, last: 255, colorTable: palette),
      let provider = CGDataProvider(data: bytes as CFData),
      let colored = CGImage(
        width: width, height: coverage.rect.height, bitsPerComponent: 8, bitsPerPixel: 8,
        bytesPerRow: width, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent),
      let mask = CGImage(
        width: width, height: coverage.rect.height, bitsPerComponent: 8, bitsPerPixel: 8,
        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent),
      let image = colored.masking(mask)
    else { return nil }
    let side = CGFloat(factor)
    return ChangeMask(
      image: image,
      frame: CGRect(
        x: CGFloat(coverage.rect.x) * side, y: CGFloat(coverage.rect.y) * side,
        width: CGFloat(width) * side, height: CGFloat(coverage.rect.height) * side))
  }
}
