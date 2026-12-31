import Foundation
import TextBasics

/// Bytes of a text and the bytes that took their place.
///
/// A replacement says nothing about lines, since the same bytes may be read as other lines later: in
/// the exact mode, a CR ends a line only in a file without an LF.
struct ByteReplacement: Sendable, Hashable {
  /// Where the replaced bytes start in the text before.
  var oldStart: Int

  /// The replaced bytes, none where text was inserted.
  var old: Data

  /// Where the new bytes start in the text after.
  var newStart: Int

  /// The new bytes, none where text was removed.
  var new: Data

  /// Where the replaced bytes end in the text before.
  var oldEnd: Int { oldStart + old.count }

  /// Where the new bytes end in the text after.
  var newEnd: Int { newStart + new.count }

  /// The change that takes this one back.
  var inverse: ByteReplacement {
    ByteReplacement(oldStart: newStart, old: new, newStart: oldStart, new: old)
  }
}

extension [ByteReplacement] {
  /// Adds `later`, a change of the text after these, so that the changes together lead from the
  /// text before to the text after `later`.
  ///
  /// The changes are in order, and each refers to the text before and after all of them. Those that
  /// `later` overlaps or touches become one with it, so that typing on in a line takes no more
  /// memory than the line.
  mutating func join(_ later: ByteReplacement) {
    let first = partitioningIndex { $0.newEnd >= later.oldStart }
    let end = partitioningIndex { $0.newStart > later.oldEnd }
    var joined = later
    if first < end {
      let (head, tail) = (self[first], self[end - 1])
      let kept = (
        before: head.new.prefix(Swift.max(later.oldStart - head.newStart, 0)),
        after: tail.new.suffix(Swift.max(tail.newEnd - later.oldEnd, 0))
      )
      joined.newStart = Swift.min(head.newStart, later.oldStart)
      joined.new = Data(kept.before + later.new + kept.after)
      joined.oldStart = head.oldStart + joined.newStart - head.newStart
      // Beside and between the earlier changes, the text before is what `later` replaced itself.
      joined.old = Data()
      var position = joined.newStart
      for change in self[first..<end] {
        joined.old += later.old(from: position, to: change.newStart) + change.old
        position = change.newEnd
      }
      joined.old += later.old(from: position, to: later.oldEnd)
    } else if first > 0 {
      joined.oldStart += self[first - 1].oldEnd - self[first - 1].newEnd
    }
    replaceSubrange(first..<end, with: [joined])
    for index in indices[(first + 1)...] {
      self[index].newStart += later.new.count - later.old.count
    }
  }
}

extension ByteReplacement {
  /// The replaced bytes between two offsets in the text before, none if the second comes first.
  fileprivate func old(from start: Int, to end: Int) -> Data {
    start < end ? old.subdata(in: start - oldStart..<end - oldStart) : Data()
  }
}
