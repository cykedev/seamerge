/// A place in two files side by side: how many bytes of each lie before it.
///
/// Every cell of the rows of a comparison has a place of its own, which stays the same however
/// wide the rows are; a cell that is empty on one side lies at the next byte there.
package struct BytePlace: Sendable, Hashable, Comparable {
  /// The offset of the next byte of the old file.
  package var old: Int

  /// The offset of the next byte of the new file.
  package var new: Int

  /// The place before the byte at `old` of the old file and that at `new` of the new one.
  package init(old: Int, new: Int) {
    self.old = old
    self.new = new
  }

  /// The place as it is with the old and the new file the other way round.
  package var swapped: BytePlace {
    BytePlace(old: new, new: old)
  }

  /// Whether fewer bytes lie before `lhs`: from one cell to the next, a byte of at least one file
  /// comes to those before, and none goes.
  package static func < (lhs: BytePlace, rhs: BytePlace) -> Bool {
    lhs.old + lhs.new < rhs.old + rhs.new
  }
}
