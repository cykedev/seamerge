import CoreGraphics
import Foundation
import ImageCompare
import ImageIO
import Testing
import TextIO
import UniformTypeIdentifiers

/// Images made by the tests, so that no file comes from outside.
enum TestImages {
  /// The formats whose files ``ImageCompare`` checks for an end that comes too early by their
  /// structure, and that ImageIO writes.
  static let formatsCheckedByStructure: [UTType] = [
    .png, .heic, .bmp, .tiff, .ico, UTType("com.adobe.photoshop-image") ?? .data,
  ]

  /// The color space of most test images.
  static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)

  /// An image of `width` by `height` pixels whose channels, red, green, blue and alpha, `pixel`
  /// gives for each column and row, counted from the top left.
  ///
  /// The channels are integers of `bitsPerComponent` bits, 8 or 16. With `premultiplied` false,
  /// the color channels are kept apart from alpha, so a fully transparent pixel can have a color.
  static func image(
    width: Int,
    height: Int,
    bitsPerComponent: Int = 8,
    colorSpace: CGColorSpace? = sRGB,
    premultiplied: Bool = true,
    pixel: (_ x: Int, _ y: Int) -> [Int]
  ) throws -> CGImage {
    let bytesPerComponent = bitsPerComponent / 8
    var bytes = Data(count: width * height * 4 * bytesPerComponent)
    bytes.withUnsafeMutableBytes { buffer in
      for y in 0..<height {
        for x in 0..<width {
          for (channel, value) in pixel(x, y).enumerated() {
            let index = (y * width + x) * 4 + channel
            if bitsPerComponent == 16 {
              buffer.storeBytes(
                of: UInt16(value).littleEndian, toByteOffset: index * 2, as: UInt16.self)
            } else {
              buffer[index] = UInt8(value)
            }
          }
        }
      }
    }
    let alpha: CGImageAlphaInfo = premultiplied ? .premultipliedLast : .last
    let byteOrder: CGBitmapInfo = bitsPerComponent == 16 ? .byteOrder16Little : []
    let space = try #require(colorSpace)
    let provider = try #require(CGDataProvider(data: bytes as CFData))
    return try #require(
      CGImage(
        width: width,
        height: height,
        bitsPerComponent: bitsPerComponent,
        bitsPerPixel: bitsPerComponent * 4,
        bytesPerRow: width * 4 * bytesPerComponent,
        space: space,
        bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue | byteOrder.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    )
  }

  /// An image in extended linear sRGB with a 32-bit float per channel, opaque, whose color
  /// channels `pixel` gives; values above 1 are brighter than white.
  static func floatImage(
    width: Int, height: Int, pixel: (_ x: Int, _ y: Int) -> [Float]
  ) throws -> CGImage {
    var values: [Float] = []
    for y in 0..<height {
      for x in 0..<width {
        values += pixel(x, y) + [1]
      }
    }
    let bytes = values.withUnsafeBytes { Data($0) }
    let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
    let provider = try #require(CGDataProvider(data: bytes as CFData))
    return try #require(
      CGImage(
        width: width,
        height: height,
        bitsPerComponent: 32,
        bitsPerPixel: 128,
        bytesPerRow: width * 16,
        space: space,
        bitmapInfo: CGBitmapInfo(
          rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    )
  }

  /// An opaque image of `width` by `height` pixels whose channels are noise from `seed`, so that
  /// its file is about as large as its pixels.
  static func noise(width: Int, height: Int, seed: Int = 0) throws -> CGImage {
    try image(width: width, height: height) { x, y in
      var value = UInt32(truncatingIfNeeded: (y * width + x + seed * 7_919) &* 2_654_435_761)
      value ^= value >> 13
      return [Int(value & 0xFF), Int(value >> 8 & 0xFF), Int(value >> 16 & 0xFF), 255]
    }
  }

  /// A gray, opaque image of `width` by `height` pixels with the pixels in `changed` red.
  static func gray(width: Int, height: Int, red changed: Set<[Int]> = []) throws -> CGImage {
    try image(width: width, height: height) { x, y in
      changed.contains([x, y]) ? [255, 0, 0, 255] : [128, 128, 128, 255]
    }
  }

  /// The file of `type` with `images` in this order, each with its properties, if any.
  static func file(
    _ images: [CGImage],
    as type: UTType,
    fileProperties: [CFString: Any] = [:],
    imageProperties: [[CFString: Any]] = []
  ) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, type.identifier as CFString, images.count, nil))
    CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
    for (index, image) in images.enumerated() {
      let properties = imageProperties.indices.contains(index) ? imageProperties[index] : [:]
      CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    }
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
  }

  /// The PNG file of `image`.
  static func png(_ image: CGImage, properties: [CFString: Any] = [:]) throws -> Data {
    try file([image], as: .png, imageProperties: [properties])
  }

  /// The image that `bytes` hold, read as a file would be.
  static func imageFile(_ bytes: Data) throws -> ImageFile {
    try #require(ImageFile(file: LoadedFile(bytes: bytes)))
  }

  /// A copy of the sRGB profile under another name: the same colors, other bytes.
  static func renamedSRGB() throws -> CGColorSpace {
    var profile = try #require(sRGB?.copyICCData() as Data?)
    // The name is in the description, once in ASCII and once in UTF-16.
    let ascii = Data("sRGB IEC61966-2.1".utf8)
    let utf16 = Data("sRGB IEC61966-2.1".utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] })
    for name in [ascii, utf16] {
      var searched = profile.startIndex..<profile.endIndex
      while let range = profile.range(of: name, in: searched) {
        profile.replaceSubrange(
          range, with: name.map { $0 == UInt8(ascii: "B") ? UInt8(ascii: "b") : $0 })
        searched = range.upperBound..<profile.endIndex
      }
    }
    // The profile ID is a digest of the profile; zero says it was not computed.
    profile.replaceSubrange(84..<100, with: Data(count: 16))
    return try #require(CGColorSpace(iccData: profile as CFData))
  }
}

extension [PixelRect] {
  /// Whether one of the rectangles holds the pixel at column `x` and row `y`.
  func cover(x: Int, y: Int) -> Bool {
    contains { ($0.x..<$0.x + $0.width).contains(x) && ($0.y..<$0.y + $0.height).contains(y) }
  }
}
