import CoreGraphics
import Foundation
import ImageIO

/// The shown image of a file, decoded once and drawn upright in strips into the format in which
/// images are compared: extended linear sRGB, a 32-bit float per channel, premultiplied alpha.
///
/// The format holds every value of a 16-bit or floating-point file exactly; with 16-bit floats,
/// two values one step of 16 bits apart would come out the same.
struct DecodedImage: Sendable {
  /// The bytes of one pixel in the common format: four channels of 32-bit floats.
  static let bytesPerPixel = MemoryLayout<SIMD4<Float>>.stride

  /// The decoded pixels as the file stores them.
  private let image: CGImage

  /// How the stored pixels are turned upright.
  private let orientation: CGImagePropertyOrientation

  /// The size of the upright image.
  let size: PixelSize

  /// Decodes the shown image of `file` and keeps its pixels in memory.
  ///
  /// Drawing a strip of an image that is not kept decodes the whole image again, so each strip
  /// would cost as much as the image.
  ///
  /// - Throws: ``ImageCompareError/undecodableImage`` if the pixels cannot be decoded, or
  ///   ``ImageCompareError/undrawableImage`` if an SVG document cannot be drawn.
  init(_ file: ImageFile) throws(ImageCompareError) {
    switch file.content {
    case .raster(let index):
      let options =
        [
          kCGImageSourceShouldCacheImmediately: true,
          kCGImageSourceShouldAllowFloat: true,
          kCGImageSourceDecodeRequest: kCGImageSourceDecodeToHDR,
        ] as CFDictionary
      // Some decoders find the data cut short only while decoding, and say so in the status.
      guard let source = CGImageSourceCreateWithData(file.bytes as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, index, options),
        CGImageSourceGetStatusAtIndex(source, index) == .statusComplete
      else { throw .undecodableImage }
      self.image = try Self.holdingItsPixels(image)
    case .svg:
      image = try SVGDrawing.image(of: file.bytes, size: file.info.pixelSize)
    }
    orientation = file.info.orientation
    size = file.info.pixelSize
  }

  /// `image` with its decoded pixels in memory of its own, which a tile can be cut from.
  ///
  /// ImageIO keeps the pixels of a decoded image where a crop of it is costly to draw: for a PNG
  /// with 8 bits per channel, tiles drawn at the same time each copied the whole image, and a
  /// HEIF file took seven times the work. Taking the pixels once, and letting the decoded image
  /// go, copies them once. How the stored values read, such as the inverted channels of an
  /// Adobe CMYK JPEG, comes along.
  private static func holdingItsPixels(_ image: CGImage) throws(ImageCompareError) -> CGImage {
    guard let space = image.colorSpace, let pixels = image.dataProvider?.data,
      let provider = CGDataProvider(data: pixels),
      let held = CGImage(
        width: image.width,
        height: image.height,
        bitsPerComponent: image.bitsPerComponent,
        bitsPerPixel: image.bitsPerPixel,
        bytesPerRow: image.bytesPerRow,
        space: space,
        bitmapInfo: image.bitmapInfo,
        provider: provider,
        decode: image.decode,
        shouldInterpolate: image.shouldInterpolate,
        intent: image.renderingIntent
      )
    else { throw .undecodableImage }
    return held
  }

  /// Whether the file stores the image as it is shown, neither turned nor mirrored.
  var isUpright: Bool {
    orientation == .up
  }

  /// Draws the pixels in `columns` and `rows` of the upright image into `pixels` in the common
  /// format, one row of `columns` after the other.
  ///
  /// `scratch` holds as many bytes as `pixels`; it receives the stored pixels first unless the
  /// image is upright, and may be `nil` then.
  ///
  /// - Throws: ``ImageCompareError/undrawableImage`` if the pixels cannot be drawn.
  func draw(
    columns: Range<Int>,
    rows: Range<Int>,
    into pixels: UnsafeMutableRawPointer,
    scratch: UnsafeMutableRawPointer?
  ) throws(ImageCompareError) {
    guard !isUpright, let scratch else {
      precondition(isUpright, "A turned or mirrored image is drawn through scratch memory")
      return try drawStored(columns: columns, rows: rows, into: pixels)
    }
    // Core Graphics draws a turned or mirrored image in floats with a pixel at a corner taken
    // from its neighbor, so the stored pixels are drawn as they are and moved upright here.
    let stored = storedRegion(columns: columns, rows: rows)
    try drawStored(columns: stored.columns, rows: stored.rows, into: scratch)
    let source = scratch.assumingMemoryBound(to: SIMD4<Float>.self)
    let target = pixels.assumingMemoryBound(to: SIMD4<Float>.self)
    for y in rows {
      let targetRow = target + (y - rows.lowerBound) * columns.count - columns.lowerBound
      for x in columns {
        let position = storedPosition(x: x, y: y)
        targetRow[x] =
          source[
            (position.row - stored.rows.lowerBound) * stored.columns.count + position.column
              - stored.columns.lowerBound]
      }
    }
  }

  /// Draws the stored pixels in `columns` and `rows`, counted from the top left, into `pixels`
  /// in the common format, one row of `columns` after the other.
  private func drawStored(
    columns: Range<Int>, rows: Range<Int>, into pixels: UnsafeMutableRawPointer
  ) throws(ImageCompareError) {
    guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
      let context = CGContext(
        data: pixels,
        width: columns.count,
        height: rows.count,
        bitsPerComponent: 32,
        bytesPerRow: columns.count * Self.bytesPerPixel,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      )
    else { throw .undrawableImage }
    // Drawing the whole image into a strip would convert all of it to the common format and keep
    // the conversion; a crop shares the decoded pixels and converts only the strip.
    guard
      let region = image.cropping(
        to: CGRect(
          x: columns.lowerBound, y: rows.lowerBound, width: columns.count, height: rows.count))
    else { throw .undrawableImage }
    context.interpolationQuality = .none
    context.setBlendMode(.copy)
    context.draw(region, in: CGRect(x: 0, y: 0, width: columns.count, height: rows.count))
  }

  /// The stored pixels that hold the upright pixels in `columns` and `rows`.
  private func storedRegion(columns: Range<Int>, rows: Range<Int>)
    -> (columns: Range<Int>, rows: Range<Int>)
  {
    let mirroredColumns = size.width - columns.upperBound..<size.width - columns.lowerBound
    let mirroredRows = size.height - rows.upperBound..<size.height - rows.lowerBound
    return switch orientation {
    case .up: (columns, rows)
    case .upMirrored: (mirroredColumns, rows)
    case .down: (mirroredColumns, mirroredRows)
    case .downMirrored: (columns, mirroredRows)
    case .leftMirrored: (rows, columns)
    case .right: (rows, mirroredColumns)
    case .rightMirrored: (mirroredRows, mirroredColumns)
    case .left: (mirroredRows, columns)
    @unknown default: (columns, rows)
    }
  }

  /// The stored position of the upright pixel at column `x` and row `y`, as the orientation tag
  /// of TIFF and Exif defines it by where the first stored row and column lie.
  private func storedPosition(x: Int, y: Int) -> (column: Int, row: Int) {
    let lastX = size.width - 1
    let lastY = size.height - 1
    return switch orientation {
    case .up: (x, y)
    case .upMirrored: (lastX - x, y)
    case .down: (lastX - x, lastY - y)
    case .downMirrored: (x, lastY - y)
    case .leftMirrored: (y, x)
    case .right: (y, lastX - x)
    case .rightMirrored: (lastY - y, lastX - x)
    case .left: (lastY - y, x)
    @unknown default: (x, y)
    }
  }
}
