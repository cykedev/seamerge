import Foundation
import UniformTypeIdentifiers

/// The structure around the pixels of an image file, checked for an end that comes too early.
///
/// ImageIO decodes many formats cut short in their pixel data without a word, as an image whose
/// missing part is empty, so two different files cut short can look the same. Most containers
/// tell where their data lies, so a file cut short is found without decoding anything.
///
/// Checked are PNG, HEIF and AVIF, BMP, TIFF, Photoshop and ICO. A JPEG is checked up to its
/// first scan; its decoder says whether the coded data was complete. Other formats are not
/// checked.
enum ImageContainer {
  /// Whether `bytes`, a file of `format`, ends before its structure says the image at
  /// `imageIndex` does.
  ///
  /// The check is lenient where a decoder would still show the whole image: bytes after the last
  /// box of a HEIF file that are no box, or a JPEG without the marker that ends it, do not count.
  static func isCutShort(_ bytes: Data, format: UTType, imageIndex: Int) -> Bool {
    bytes.withUnsafeBytes { buffer in
      let file = FileBytes(buffer)
      let isComplete: Bool =
        if format == .png {
          file.pngReachesItsEnd()
        } else if format == .jpeg {
          file.jpegHeaderIsComplete()
        } else if file.count >= 8, buffer[4..<8].elementsEqual("ftyp".utf8) {
          file.boxesFit()
        } else if format == .bmp {
          file.bitmapHoldsItsRows()
        } else if format == .tiff {
          file.tiffHoldsItsImage(imageIndex: imageIndex)
        } else if format.identifier == "com.adobe.photoshop-image" {
          file.photoshopHoldsItsSections()
        } else if format == .ico {
          file.iconHoldsItsImage(imageIndex: imageIndex)
        } else {
          true
        }
      return !isComplete
    }
  }
}

/// The bytes of a file, read with bounds checks.
struct FileBytes {
  /// The bytes.
  let bytes: UnsafeRawBufferPointer

  /// The number of bytes.
  var count: Int { bytes.count }

  init(_ bytes: UnsafeRawBufferPointer) {
    self.bytes = bytes
  }

  /// Whether `length` bytes from `offset` lie in the file.
  func contains(_ offset: Int, length: Int) -> Bool {
    offset >= 0 && length >= 0 && offset <= count && length <= count - offset
  }

  /// The unsigned integer of `length` bytes, at most 8, at `offset`, or `nil` beyond the end.
  func integer(at offset: Int, length: Int, bigEndian: Bool) -> Int? {
    guard length <= 8, contains(offset, length: length) else { return nil }
    let field = bytes[offset..<offset + length]
    let ordered = bigEndian ? Array(field) : field.reversed()
    return ordered.reduce(0) { $0 << 8 | Int($1) }
  }

  /// Whether the bytes at `offset` are `text` in ASCII.
  func has(_ text: String, at offset: Int) -> Bool {
    contains(offset, length: text.utf8.count)
      && bytes[offset..<offset + text.utf8.count].elementsEqual(text.utf8)
  }
}
