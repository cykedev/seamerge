/// The blocks of a file by their hash, which finds those that occur once.
///
/// Two blocks whose hashes agree in the bits that are kept count as the same block. A block found
/// by its hash is therefore only likely to be the one sought; the bytes tell.
struct BlockIndex {
  /// The most blocks an index holds: those take 64 MB.
  static let maximumCount = 1 << 22

  /// Marks the number of a block that occurs again.
  private static let repeatedMark: UInt64 = 1 << 31

  /// A hash table with open addressing.
  ///
  /// An entry holds 32 bits of a hash above the number of its block plus one; zero is an empty
  /// place.
  private var entries: [UInt64]

  /// How far to shift a mixed hash for its place in the table.
  private let placeShift: Int

  /// An index with room for `count` blocks, at least half of whose places stay empty.
  init(count: Int) {
    precondition(count <= Self.maximumCount, "The index of so many blocks takes too much memory")
    let bitCount = max(4, Int.bitWidth - (2 * count - 1).leadingZeroBitCount)
    entries = [UInt64](repeating: 0, count: 1 << bitCount)
    placeShift = UInt64.bitWidth - bitCount
  }

  /// Adds the block `number` with `hash`.
  @inline(__always)
  mutating func insert(_ hash: UInt64, number: Int) {
    let mixed = Self.mixed(hash)
    let kept = mixed & 0xFFFF_FFFF
    var place = Int(truncatingIfNeeded: mixed >> UInt64(placeShift))
    while entries[place] != 0 {
      if entries[place] >> 32 == kept {
        entries[place] |= Self.repeatedMark
        return
      }
      place = (place + 1) & (entries.count - 1)
    }
    entries[place] = kept << 32 | UInt64(number + 1)
  }

  /// The number of the block with `hash` if it occurs once.
  @inline(__always)
  func uniqueBlock(_ hash: UInt64) -> Int? {
    let mixed = Self.mixed(hash)
    let kept = mixed & 0xFFFF_FFFF
    var place = Int(truncatingIfNeeded: mixed >> UInt64(placeShift))
    while entries[place] != 0 {
      let entry = entries[place]
      if entry >> 32 == kept {
        return entry & Self.repeatedMark == 0 ? Int(entry & 0xFFFF_FFFF) - 1 : nil
      }
      place = (place + 1) & (entries.count - 1)
    }
    return nil
  }

  /// `hash` with its bits spread, since the low bits of a rolling hash hardly depend on the first
  /// bytes of its block.
  @inline(__always)
  private static func mixed(_ hash: UInt64) -> UInt64 {
    (hash ^ (hash >> 32)) &* 0xD6E8_FEB8_6659_FD93
  }
}
