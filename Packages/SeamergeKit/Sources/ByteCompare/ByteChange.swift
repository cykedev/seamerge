/// A stretch in which two files differ; before, between and after the changes of a comparison,
/// the files are the same.
package struct ByteChange: Sendable, Hashable {
  /// The offsets of the bytes in the old file; empty where bytes were inserted.
  package var old: Range<Int>

  /// The offsets of the bytes in the new file; empty where bytes were removed.
  package var new: Range<Int>

  /// The change of the bytes at `old` to those at `new`.
  package init(old: Range<Int>, new: Range<Int>) {
    self.old = old
    self.new = new
  }

  /// Whether the change is as long in both files, so that the bytes after it keep their distance
  /// and those within it can be compared one by one.
  package var isEven: Bool { old.count == new.count }

  /// Whether the change holds no byte of either file.
  var isEmpty: Bool { old.isEmpty && new.isEmpty }

  /// The change moved by `distance` in both files.
  func moved(by distance: Int) -> ByteChange {
    ByteChange(
      old: old.lowerBound + distance..<old.upperBound + distance,
      new: new.lowerBound + distance..<new.upperBound + distance)
  }

  /// One change from the start of this one to the end of `later`.
  func joined(with later: ByteChange) -> ByteChange {
    ByteChange(
      old: old.lowerBound..<later.old.upperBound, new: new.lowerBound..<later.new.upperBound)
  }
}
