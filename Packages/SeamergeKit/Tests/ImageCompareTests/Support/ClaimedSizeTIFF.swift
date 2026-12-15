import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// TIFF files whose header claims a size that their pixels do not fill, as a broken or hostile
/// file may.
enum ClaimedSizeTIFF {
  /// A TIFF of 16 by 16 pixels, compressed with deflate, whose header claims `width` by
  /// `height`; `variant` changes a pixel, so that files of different variants differ.
  static func claiming(width: UInt16, height: UInt16, variant: Int = 0) throws -> Data {
    let image = try TestImages.gray(width: 16, height: 16, red: variant == 0 ? [] : [[0, 0]])
    let file = try TestImages.file(
      [image], as: .tiff,
      imageProperties: [[kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 8]]])
    var bytes = [UInt8](file)
    let littleEndian = bytes[0] == UInt8(ascii: "I")
    func integer(at offset: Int, length: Int) -> Int {
      let field = bytes[offset..<offset + length]
      return (littleEndian ? field.reversed() : Array(field)).reduce(0) { $0 << 8 | Int($1) }
    }
    let directory = integer(at: 4, length: 4)
    for entry in 0..<integer(at: directory, length: 2) {
      let offset = directory + 2 + entry * 12
      let value: UInt16
      switch integer(at: offset, length: 2) {
      case 256: value = width
      case 257: value = height
      default: continue
      }
      // A size of type SHORT, which is how ImageIO writes the size of a small image.
      try #require(integer(at: offset + 2, length: 2) == 3)
      let stored = littleEndian ? value.littleEndian : value.bigEndian
      withUnsafeBytes(of: stored) { bytes.replaceSubrange(offset + 8..<offset + 10, with: $0) }
    }
    return Data(bytes)
  }
}
