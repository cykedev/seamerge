package import Foundation
import ImageIO
package import TextIO
import UniformTypeIdentifiers

/// The image in a file, told apart from text and from other binary files.
///
/// Reading a file as an image decodes none of its pixels; that happens only when two images are
/// compared, so an image of any size can be described.
package struct ImageFile: Sendable {
  /// Where the pixels of an image come from.
  enum Content: Sendable, Hashable {
    /// The image at `index` of a file that ImageIO reads.
    case raster(index: Int)

    /// An SVG document, drawn at the size of the image.
    case svg
  }

  /// What the file tells about its image.
  package let info: ImageInfo

  /// The bytes of the file.
  package let bytes: Data

  /// How the shown image is decoded from `bytes`.
  let content: Content

  /// Reads `file` as an image, or returns `nil` for text and for a file that is no image.
  ///
  /// Text comes first: a file that TextIO reads as text is never an image, whatever its name.
  /// A binary file is an image if ImageIO recognizes a type in its content and can create the
  /// image it shows: the first frame of an animation, the largest of several images. A file
  /// whose header is broken is no image, and neither is a file whose structure ends too early,
  /// as ``ImageContainer`` checks it; a JPEG cut short in its coded data fails to decode
  /// instead. Textures for the GPU, such as KTX and PVR, are no images.
  package init?(file: LoadedFile) {
    guard file.isBinary else { return nil }
    self.init(rasterBytes: file.bytes)
  }

  private init?(rasterBytes bytes: Data) {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
      let typeIdentifier = CGImageSourceGetType(source),
      let format = UTType(typeIdentifier as String)
    else { return nil }
    let count = CGImageSourceGetCount(source)
    guard count > 0, !Self.textureFormats.contains(format.identifier) else { return nil }
    let composition = Self.composition(of: source, count: count)
    let index = composition.shownIndex
    guard !ImageContainer.isCutShort(bytes, format: format, imageIndex: index) else { return nil }
    // The status of the source says "complete" for a file cut short as soon as its type is
    // known; only creating the image tells whether there is one.
    guard let image = CGImageSourceCreateImageAtIndex(source, index, options) else { return nil }
    let properties = Self.properties(of: source, at: index)
    let orientation =
      (properties[kCGImagePropertyOrientation as String] as? UInt32)
      .flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
    let storedSize = PixelSize(width: image.width, height: image.height)
    info = ImageInfo(
      format: format,
      pixelSize: orientation.isQuarterTurn
        ? PixelSize(width: storedSize.height, height: storedSize.width) : storedSize,
      scale: 1,
      fileSize: bytes.count,
      colorProfile: properties[kCGImagePropertyProfileName as String] as? String
        ?? image.colorSpace?.name.map { $0 as String },
      bitsPerComponent: properties[kCGImagePropertyDepth as String] as? Int
        ?? image.bitsPerComponent,
      hasAlpha: properties[kCGImagePropertyHasAlpha as String] as? Bool ?? image.alphaInfo.hasAlpha,
      orientation: orientation,
      composition: composition
    )
    self.bytes = bytes
    content = .raster(index: index)
  }

  /// The formats of textures for the GPU, which ImageIO reads but which are no images to look at
  /// and whose files are not checked for an end that comes too early.
  private static let textureFormats: Set<String> = [
    "org.khronos.ktx", "org.khronos.ktx2", "org.khronos.astc", "public.pvr",
  ]

  /// How the `count` images of `source` relate to each other.
  ///
  /// The frames of an animation carry a delay in the dictionary of their format; images without
  /// one are a set, of which the largest is shown.
  private static func composition(of source: CGImageSource, count: Int) -> ImageInfo.Composition {
    guard count > 1 else { return .single }
    let frameDelays: [(format: CFString, delay: CFString)] = [
      (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFDelayTime),
      (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGDelayTime),
      (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPDelayTime),
      (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSDelayTime),
    ]
    let first = properties(of: source, at: 0)
    let isAnimation = frameDelays.contains { format, delay in
      (first[format as String] as? [String: Any])?[delay as String] != nil
    }
    if isAnimation { return .animation(frameCount: count) }

    var largest = (index: 0, area: -1)
    for index in 0..<count {
      let properties = properties(of: source, at: index)
      let width = properties[kCGImagePropertyPixelWidth as String] as? Int ?? 0
      let height = properties[kCGImagePropertyPixelHeight as String] as? Int ?? 0
      let area = width.multipliedReportingOverflow(by: height)
      if !area.overflow, area.partialValue > largest.area {
        largest = (index, area.partialValue)
      }
    }
    return .imageSet(imageCount: count, shownIndex: largest.index)
  }

  /// The properties of the image at `index` of `source`, empty if it has none.
  private static func properties(of source: CGImageSource, at index: Int) -> [String: Any] {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    return CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [String: Any] ?? [:]
  }
}

extension ImageInfo.Composition {
  /// The index of the image in the file that is shown and compared.
  var shownIndex: Int {
    switch self {
    case .single, .animation: 0
    case .imageSet(_, let shownIndex): shownIndex
    }
  }
}

extension CGImagePropertyOrientation {
  /// Whether turning the stored pixels upright swaps their width and height.
  var isQuarterTurn: Bool {
    switch self {
    case .left, .leftMirrored, .right, .rightMirrored: true
    case .up, .upMirrored, .down, .downMirrored: false
    @unknown default: false
    }
  }
}

extension CGImageAlphaInfo {
  /// Whether pixels in this layout have an alpha channel.
  fileprivate var hasAlpha: Bool {
    switch self {
    case .none, .noneSkipFirst, .noneSkipLast: false
    default: true
    }
  }
}
