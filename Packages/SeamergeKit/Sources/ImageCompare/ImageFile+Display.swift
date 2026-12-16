package import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import os

extension ImageFile {
  /// The shown image of the file as a view draws it: upright, with its longest side at most
  /// `longestSide` pixels, and never larger than the image itself; `nil` if it cannot be
  /// decoded or drawn.
  ///
  /// Only as many pixels are decoded as asked for: a raster image through the thumbnail of
  /// ImageIO, made from the image itself rather than from a thumbnail the file may hold; an SVG
  /// document drawn at that size in sRGB with 8 bits per channel, as it is compared. A file cut
  /// short in its pixel data may give the part that ImageIO decodes; ``decodesInFull()`` tells.
  /// Decoding takes time in proportion to the image: call this off the main actor.
  package func displayImage(longestSide: Int) -> CGImage? {
    switch content {
    case .raster(let index):
      let options = [kCGImageSourceShouldCache: false] as CFDictionary
      guard let source = CGImageSourceCreateWithData(bytes as CFData, options) else {
        Self.logger.error("Cannot read the image to show it")
        return nil
      }
      let thumbnailOptions: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: longestSide,
        kCGImageSourceShouldCacheImmediately: true,
      ]
      guard
        let image = CGImageSourceCreateThumbnailAtIndex(
          source, index, thumbnailOptions as CFDictionary)
      else {
        Self.logger.error("Cannot decode the image at index \(index) to show it")
        return nil
      }
      return image
    case .svg:
      let size = info.pixelSize
      let scale = min(1, CGFloat(longestSide) / CGFloat(max(size.width, size.height)))
      let drawn = PixelSize(
        width: max(Int((CGFloat(size.width) * scale).rounded()), 1),
        height: max(Int((CGFloat(size.height) * scale).rounded()), 1))
      do {
        return try SVGDrawing.image(of: bytes, size: drawn)
      } catch {
        Self.logger.error(
          "Cannot draw the SVG document to show it: \(String(describing: error), privacy: .public)")
        return nil
      }
    }
  }

  /// Whether the pixels of the shown image decode in full, as comparing the image needs them.
  ///
  /// Some decoders, such as that of JPEG, find the data cut short only while decoding the whole
  /// image, which this does once at the stored depth: call it off the main actor, and only for
  /// an image that is not compared, which finds the same.
  ///
  /// With `subsampled`, for an image too large to decode in full, a JPEG is decoded at an eighth
  /// of its width and height, which still reads all of its coded data and finds a cut as
  /// surely; a format whose structure reading the file checked already, as ``ImageContainer``
  /// does, is not decoded at all, and neither is any other format, which then counts as whole.
  package func decodesInFull(subsampled: Bool = false) -> Bool {
    switch content {
    case .raster(let index):
      if subsampled, info.format != .jpeg { return true }
      var options: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
      if subsampled {
        options[kCGImageSourceSubsampleFactor] = Self.subsampleFactor
      }
      guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
        CGImageSourceCreateImageAtIndex(source, index, options as CFDictionary) != nil,
        CGImageSourceGetStatusAtIndex(source, index) == .statusComplete
      else {
        Self.logger.error("The image at index \(index) does not decode in full")
        return false
      }
      return true
    case .svg:
      return displayImage(longestSide: Self.probeSide) != nil
    }
  }

  /// How much smaller in width and height a JPEG too large to decode in full is decoded to find
  /// a cut in its coded data, the most that its decoder supports.
  private static let subsampleFactor = 8

  /// The longest side of the drawing that tells whether an SVG document draws.
  private static let probeSide = 64

  private static let logger = Logger(subsystem: "app.eiden.seamerge", category: "ImageCompare")
}
