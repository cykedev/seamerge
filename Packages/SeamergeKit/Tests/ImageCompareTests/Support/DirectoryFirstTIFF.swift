import Foundation

/// TIFF files written byte by byte with the image directory in front of the pixels, as many
/// programs write them; ImageIO writes the directory after the pixels.
enum DirectoryFirstTIFF {
  /// An uncompressed RGB TIFF of `width` by `height` pixels in one strip, little-endian, whose
  /// channels are noise from `seed`.
  static func noise(width: Int, height: Int, seed: Int) -> Data {
    let entryCount = 9
    // Header, entry count, entries, offset of the next directory.
    let bitsOffset = 8 + 2 + entryCount * 12 + 4
    let pixelOffset = bitsOffset + 6
    let pixelCount = width * height * 3
    let entries: [(tag: UInt16, type: UInt16, count: UInt32, value: UInt32)] = [
      (256, 4, 1, UInt32(width)),
      (257, 4, 1, UInt32(height)),
      // Three values of 8 bits, too many for the entry, so they stand after the directory.
      (258, 3, 3, UInt32(bitsOffset)),
      (259, 3, 1, 1),
      (262, 3, 1, 2),
      (273, 4, 1, UInt32(pixelOffset)),
      (277, 3, 1, 3),
      (278, 4, 1, UInt32(height)),
      (279, 4, 1, UInt32(pixelCount)),
    ]
    var file = Data("II".utf8)
    file.appendLittleEndian(UInt16(42))
    file.appendLittleEndian(UInt32(8))
    file.appendLittleEndian(UInt16(entries.count))
    for entry in entries {
      file.appendLittleEndian(entry.tag)
      file.appendLittleEndian(entry.type)
      file.appendLittleEndian(entry.count)
      // A SHORT that fits stands in the first two bytes of the value.
      if entry.type == 3, entry.count == 1 {
        file.appendLittleEndian(UInt16(entry.value))
        file.appendLittleEndian(UInt16(0))
      } else {
        file.appendLittleEndian(entry.value)
      }
    }
    file.appendLittleEndian(UInt32(0))
    for _ in 0..<3 {
      file.appendLittleEndian(UInt16(8))
    }
    file += (0..<pixelCount).map { index in
      var value = UInt32(truncatingIfNeeded: (index + seed * 7_919) &* 2_654_435_761)
      value ^= value >> 13
      return UInt8(truncatingIfNeeded: value)
    }
    return file
  }
}

extension Data {
  fileprivate mutating func appendLittleEndian<Value: FixedWidthInteger>(_ value: Value) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
}
