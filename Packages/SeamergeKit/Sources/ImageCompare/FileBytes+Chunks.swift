import Foundation

/// The containers made of chunks, boxes or segments that follow each other: PNG, ISO base media
/// files such as HEIF, and JPEG.
extension FileBytes {
  /// Whether the chunks of a PNG file fit in it and lead to the chunk that ends the image.
  func pngReachesItsEnd() -> Bool {
    var offset = 8
    while let length = integer(at: offset, length: 4, bigEndian: true) {
      // Length, type, content, and a checksum of 4 bytes.
      guard contains(offset, length: 12 + length) else { return false }
      if has("IEND", at: offset + 4) { return true }
      offset += 12 + length
    }
    return false
  }

  /// Whether every box that an ISO base media file, such as HEIF, declares at its top level fits
  /// in it.
  ///
  /// Bytes after the last box that do not start with a size and a type of four letters are no
  /// box and are left alone.
  func boxesFit() -> Bool {
    var offset = 0
    while let size = integer(at: offset, length: 4, bigEndian: true),
      let type = integer(at: offset + 4, length: 4, bigEndian: true),
      Self.isBoxType(type)
    {
      switch size {
      case 0:
        // The last box extends to the end of the file.
        return true
      case 1:
        // The size follows the type in 64 bits.
        guard let largeSize = integer(at: offset + 8, length: 8, bigEndian: true),
          largeSize >= 16, contains(offset, length: largeSize)
        else { return false }
        offset += largeSize
      default:
        guard size >= 8, contains(offset, length: size) else { return false }
        offset += size
      }
    }
    return true
  }

  /// Whether the segments of a JPEG file before its first scan fit in it.
  ///
  /// The coded data of the scan has no length; the decoder says whether it was complete.
  func jpegHeaderIsComplete() -> Bool {
    var offset = 2
    while offset < count {
      guard bytes[offset] == 0xFF, let marker = integer(at: offset + 1, length: 1, bigEndian: true)
      else {
        // Not a segment where one belongs: left to the decoder.
        return true
      }
      if marker == 0xFF {
        offset += 1
        continue
      }
      guard let length = integer(at: offset + 2, length: 2, bigEndian: true),
        contains(offset + 2, length: length)
      else { return false }
      if marker == 0xDA { return true }
      offset += 2 + length
    }
    return false
  }

  /// Whether `type`, four bytes read as one integer, is four letters, digits or spaces, as the
  /// type of a box is.
  private static func isBoxType(_ type: Int) -> Bool {
    (0..<4).allSatisfy { index in
      let byte = UInt8(truncatingIfNeeded: type >> (index * 8))
      return byte == 0x20 || (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte)
        || (0x61...0x7A).contains(byte)
    }
  }
}
