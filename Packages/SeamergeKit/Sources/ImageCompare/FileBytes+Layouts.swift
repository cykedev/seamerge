/// The containers whose header says where the pixels lie and how many bytes they take: BMP, TIFF,
/// Photoshop and ICO.
extension FileBytes {
  /// Whether a BMP file holds the rows its header describes, or, for compressed pixels, the
  /// length it declares.
  func bitmapHoldsItsRows() -> Bool {
    guard let pixelOffset = integer(at: 10, length: 4, bigEndian: false),
      let headerSize = integer(at: 14, length: 4, bigEndian: false)
    else { return false }
    let width: Int?
    let height: Int?
    let bitsPerPixel: Int?
    let compression: Int?
    if headerSize == 12 {
      // The header of OS/2 and early Windows: 16-bit sizes, never compressed.
      width = integer(at: 18, length: 2, bigEndian: false)
      height = integer(at: 20, length: 2, bigEndian: false)
      bitsPerPixel = integer(at: 24, length: 2, bigEndian: false)
      compression = 0
    } else {
      width = integer(at: 18, length: 4, bigEndian: false).map(Self.signed32)
      height = integer(at: 22, length: 4, bigEndian: false).map(Self.signed32)
      bitsPerPixel = integer(at: 28, length: 2, bigEndian: false)
      compression = integer(at: 30, length: 4, bigEndian: false)
    }
    guard let width, let height, let bitsPerPixel, let compression else { return false }
    // Uncompressed, with or without masks of the channels: rows padded to 4 bytes; a negative
    // height stores the rows from the top.
    guard [0, 3, 6].contains(compression) else {
      let fileSize = integer(at: 2, length: 4, bigEndian: false) ?? 0
      return fileSize <= count
    }
    let rowBytes = (abs(width) * bitsPerPixel + 31) / 32 * 4
    let (size, overflow) = rowBytes.multipliedReportingOverflow(by: abs(height))
    return !overflow && contains(pixelOffset, length: size)
  }

  /// Whether a TIFF file holds the values of every entry of the directory of the image at
  /// `imageIndex`, such as its color profile, and every strip or tile of it, the directories
  /// counted along their chain.
  ///
  /// BigTIFF and directories that the chain does not reach are left to the decoder.
  func tiffHoldsItsImage(imageIndex: Int) -> Bool {
    let bigEndian = has("MM", at: 0)
    guard integer(at: 2, length: 2, bigEndian: bigEndian) == 42,
      var directory = integer(at: 4, length: 4, bigEndian: bigEndian)
    else { return true }
    for _ in 0..<imageIndex {
      guard let entryCount = integer(at: directory, length: 2, bigEndian: bigEndian),
        let next = integer(at: directory + 2 + entryCount * 12, length: 4, bigEndian: bigEndian)
      else { return false }
      guard next != 0 else { return true }
      directory = next
    }
    guard let entryCount = integer(at: directory, length: 2, bigEndian: bigEndian),
      contains(directory + 2, length: entryCount * 12)
    else { return false }

    var values: [Int: [Int]] = [:]
    for entry in 0..<entryCount {
      let field = directory + 2 + entry * 12
      guard let tag = integer(at: field, length: 2, bigEndian: bigEndian),
        tiffValuesFit(atField: field, bigEndian: bigEndian)
      else { return false }
      if [273, 279, 324, 325].contains(tag) {
        guard let list = tiffValues(atField: field, bigEndian: bigEndian) else { return false }
        values[tag] = list
      }
    }
    // Strip offsets and their byte counts, or tile offsets and theirs.
    for (offsetsTag, countsTag) in [(273, 279), (324, 325)] {
      guard let offsets = values[offsetsTag], let byteCounts = values[countsTag] else { continue }
      guard offsets.count == byteCounts.count,
        zip(offsets, byteCounts).allSatisfy({ contains($0, length: $1) })
      else { return false }
    }
    return true
  }

  /// Whether the sections of a Photoshop file fit in it, and the merged image at its end holds
  /// every row it declares, when its rows are raw or compressed with run lengths.
  func photoshopHoldsItsSections() -> Bool {
    guard let version = integer(at: 4, length: 2, bigEndian: true),
      let channels = integer(at: 12, length: 2, bigEndian: true),
      let height = integer(at: 14, length: 4, bigEndian: true),
      let width = integer(at: 18, length: 4, bigEndian: true),
      let depth = integer(at: 22, length: 2, bigEndian: true)
    else { return false }
    // A large document (version 2) stores some lengths in 8 bytes rather than 4.
    let isLarge = version == 2
    var offset = 26
    // The color mode data, the image resources, and the layers and masks.
    for lengthSize in [4, 4, isLarge ? 8 : 4] {
      guard let length = integer(at: offset, length: lengthSize, bigEndian: true),
        contains(offset + lengthSize, length: length)
      else { return false }
      offset += lengthSize + length
    }
    guard let compression = integer(at: offset, length: 2, bigEndian: true) else { return false }
    offset += 2
    let rows = channels * height
    switch compression {
    case 0:
      let (size, overflow) = ((width * depth + 7) / 8).multipliedReportingOverflow(by: rows)
      return !overflow && contains(offset, length: size)
    case 1:
      let countSize = isLarge ? 4 : 2
      guard contains(offset, length: rows * countSize) else { return false }
      var compressed = 0
      for row in 0..<rows {
        guard let length = integer(at: offset + row * countSize, length: countSize, bigEndian: true)
        else { return false }
        compressed += length
      }
      return contains(offset + rows * countSize, length: compressed)
    default:
      return true
    }
  }

  /// Whether an ICO or CUR file holds the bytes its directory declares for the image at
  /// `imageIndex`.
  func iconHoldsItsImage(imageIndex: Int) -> Bool {
    let entry = 6 + imageIndex * 16
    guard let length = integer(at: entry + 8, length: 4, bigEndian: false),
      let offset = integer(at: entry + 12, length: 4, bigEndian: false)
    else { return false }
    return contains(offset, length: length)
  }

  /// Whether the values of the TIFF directory entry at `field` lie in the file, wherever they
  /// stand; values of a type TIFF does not define are not checked.
  private func tiffValuesFit(atField field: Int, bigEndian: Bool) -> Bool {
    guard let type = integer(at: field + 2, length: 2, bigEndian: bigEndian),
      let valueCount = integer(at: field + 4, length: 4, bigEndian: bigEndian)
    else { return false }
    let size: Int
    switch type {
    case 1, 2, 6, 7: size = 1
    case 3, 8: size = 2
    case 4, 9, 11, 13: size = 4
    case 5, 10, 12, 16, 17, 18: size = 8
    default: return true
    }
    // Values that fit in the 4 bytes of the entry stand there.
    guard valueCount * size > 4 else { return true }
    guard let start = integer(at: field + 8, length: 4, bigEndian: bigEndian) else { return false }
    return contains(start, length: valueCount * size)
  }

  /// The values of type SHORT, LONG or LONG8 of the TIFF directory entry at `field`, or `nil` if
  /// they lie beyond the end of the file or are of another type.
  private func tiffValues(atField field: Int, bigEndian: Bool) -> [Int]? {
    guard let type = integer(at: field + 2, length: 2, bigEndian: bigEndian),
      let valueCount = integer(at: field + 4, length: 4, bigEndian: bigEndian)
    else { return nil }
    let size: Int
    switch type {
    case 3: size = 2
    case 4: size = 4
    case 16: size = 8
    default: return nil
    }
    // Values that fit in the 4 bytes of the entry stand there; others stand where it points.
    let isInline = valueCount * size <= 4
    guard
      let start = isInline
        ? field + 8 : integer(at: field + 8, length: 4, bigEndian: bigEndian),
      contains(start, length: valueCount * size)
    else { return nil }
    return (0..<valueCount).compactMap { index in
      integer(at: start + index * size, length: size, bigEndian: bigEndian)
    }
  }

  /// `value`, the bits of a signed 32-bit integer, as that integer.
  private static func signed32(_ value: Int) -> Int {
    Int(Int32(truncatingIfNeeded: value))
  }
}
