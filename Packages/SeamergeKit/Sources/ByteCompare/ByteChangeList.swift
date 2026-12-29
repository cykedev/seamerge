/// The changes between two files as they are found, from the first to the last.
///
/// Changes with fewer than ``joinDistance`` equal bytes between them are one: so few equal bytes
/// are mostly chance, and a change that breaks off after every few bytes is hard to read. With
/// many more changes than ``limit``, those further apart join as well, so that the list never
/// takes more than twice its limit, however the files differ.
struct ByteChangeList {
  /// The fewest equal bytes that set two changes apart.
  static let joinDistance = 16

  /// The distance beyond which changes that shift the bytes after them join as well.
  private static let joinDistanceOfShifts = 64 << 10

  /// The most changes once the list is complete.
  let limit: Int

  private(set) var changes: [ByteChange] = []

  /// Whether changes further apart than ``joinDistance`` were joined to keep to the limit.
  private(set) var isCoarse = false

  init(limit: Int) {
    self.limit = limit
  }

  /// Adds `change`, which lies after the changes before it, unless it is empty.
  mutating func add(_ change: ByteChange) {
    guard !change.isEmpty else { return }
    if let last = changes.last,
      change.old.lowerBound - last.old.upperBound < Self.joinDistance
    {
      changes[changes.count - 1] = last.joined(with: change)
      return
    }
    changes.append(change)
    if changes.count >= 2 * limit {
      joinToLimit()
    }
  }

  /// Joins the changes closest to each other until there are at most ``limit``.
  ///
  /// Changes as long in both files join first: the bytes within the joined change still face each
  /// other, so that those that differ can be told one by one.
  mutating func joinToLimit() {
    var distance = Self.joinDistance
    while changes.count > limit {
      isCoarse = true
      distance *= 2
      let joinsShifts = distance > Self.joinDistanceOfShifts
      changes = changes.reduce(into: []) { joined, change in
        if let last = joined.last, change.old.lowerBound - last.old.upperBound < distance,
          joinsShifts || (last.isEven && change.isEven)
        {
          joined[joined.count - 1] = last.joined(with: change)
        } else {
          joined.append(change)
        }
      }
    }
  }
}
