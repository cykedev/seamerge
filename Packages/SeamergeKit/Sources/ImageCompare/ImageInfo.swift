package import ImageIO
package import UniformTypeIdentifiers

/// What can be told about an image file without decoding its pixels.
package struct ImageInfo: Sendable, Hashable {
  /// How the images in a file relate to each other, and which of them is shown and compared.
  package enum Composition: Sendable, Hashable {
    /// The file holds one image.
    case single

    /// The file is an animation; its first frame is shown.
    case animation(frameCount: Int)

    /// The file holds several images, such as the sizes of an icon; the largest is shown.
    ///
    /// `shownIndex` is the index of the largest image in the file, the first of them if several
    /// are equally large.
    case imageSet(imageCount: Int, shownIndex: Int)
  }

  /// The format of the file, recognized from its content rather than its name.
  package let format: UTType

  /// The size of the image as shown and compared: upright, after the rotation of `orientation`.
  package let pixelSize: PixelSize

  /// The pixels of the compared image per unit of the file's own size.
  ///
  /// A raster file has 1; an SVG document is drawn and compared at twice its size, so it has 2.
  package let scale: Int

  /// The length of the file in bytes.
  package let fileSize: Int

  /// The name of the color profile the file embeds or names, if it has one.
  package let colorProfile: String?

  /// The number of bits of each color channel as the file stores it.
  package let bitsPerComponent: Int

  /// Whether the image has an alpha channel.
  package let hasAlpha: Bool

  /// How the stored pixels are turned to stand upright, as in Finder and Preview.
  package let orientation: CGImagePropertyOrientation

  /// How many images the file holds and which of them is shown.
  package let composition: Composition
}
