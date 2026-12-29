/// Comparing bytes eight at a time.
extension UnsafeRawBufferPointer {
  /// The eight bytes from `offset` on, the first of them lowest.
  @inline(__always)
  func word(at offset: Int) -> UInt64 {
    UInt64(littleEndian: loadUnaligned(fromByteOffset: offset, as: UInt64.self))
  }

  /// How many bytes from `start` on are the same as in `other`, which has as many bytes.
  func equalCount(with other: UnsafeRawBufferPointer, from start: Int = 0) -> Int {
    var offset = start
    while offset + 8 <= count {
      let difference = word(at: offset) ^ other.word(at: offset)
      if difference != 0 {
        return offset + difference.trailingZeroBitCount / 8 - start
      }
      offset += 8
    }
    while offset < count, self[offset] == other[offset] {
      offset += 1
    }
    return offset - start
  }

  /// How many bytes before the end are the same as in `other`, which has as many bytes.
  func equalCountAtEnd(with other: UnsafeRawBufferPointer) -> Int {
    var end = count
    while end >= 8 {
      let difference = word(at: end - 8) ^ other.word(at: end - 8)
      if difference != 0 {
        return count - end + difference.leadingZeroBitCount / 8
      }
      end -= 8
    }
    while end > 0, self[end - 1] == other[end - 1] {
      end -= 1
    }
    return count - end
  }
}
