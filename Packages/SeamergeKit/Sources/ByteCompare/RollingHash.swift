/// A hash of a block of bytes that moves on by one byte without reading the block again.
struct RollingHash {
  /// An odd number with well mixed bits, by which the hash is multiplied for each byte.
  private static let factor: UInt64 = 0x9E37_79B9_7F4A_7C15

  /// How many bytes a block has.
  let blockLength: Int

  /// What the first byte of a block has been multiplied by once the next byte comes.
  private let factorOfLeavingByte: UInt64

  init(blockLength: Int) {
    self.blockLength = blockLength
    factorOfLeavingByte = (0..<blockLength).reduce(1) { product, _ in product &* Self.factor }
  }

  /// The hash of the block of `bytes` that begins at `start`.
  @inline(__always)
  func hash(of bytes: UnsafeRawBufferPointer, at start: Int) -> UInt64 {
    var hash: UInt64 = 0
    for offset in start..<start + blockLength {
      hash = hash &* Self.factor &+ Self.value(bytes[offset])
    }
    return hash
  }

  /// The hash of the block one byte after the one that `hash` is of, at `start` in `bytes`.
  @inline(__always)
  func moved(_ hash: UInt64, in bytes: UnsafeRawBufferPointer, from start: Int) -> UInt64 {
    hash &* Self.factor &+ Self.value(bytes[start + blockLength])
      &- Self.value(bytes[start]) &* factorOfLeavingByte
  }

  /// What `byte` adds to a hash; never zero, so that zeros count as well.
  @inline(__always)
  private static func value(_ byte: UInt8) -> UInt64 {
    UInt64(byte) &+ 1
  }
}
