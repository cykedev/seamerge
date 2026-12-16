import Foundation
import MergeModel

/// The merge of an image as its window holds it: which file the user chose as the result, a side
/// or the base, which one was written to the file that Git reads, and the stamp of that file as
/// the window knows it.
///
/// Images have no lines to merge, so the result is one of the files as a whole, and the merge
/// has one conflict, open until a file is chosen.
struct ImageMergeChoice {
  /// The merge, with its files and the file that Git reads.
  let merge: BinaryMerge

  /// The file chosen as the result, or `nil` while the conflict is open.
  var chosen: Role?

  /// The file whose bytes were written last, or `nil` before the first time.
  private(set) var written: Role?

  /// The stamp of the file that Git reads as the window knows it: as it found, wrote or let
  /// stand it last, which tells a change by another app from its own writing.
  var outputStamp: FileStamp?

  /// The merge of `merge`, its conflict open, with the size and date of the file that Git reads
  /// as it is now; the digest of its bytes follows away from the main actor.
  init(merge: BinaryMerge) {
    self.merge = merge
    outputStamp = FileStamp.quick(merge.output)
  }

  /// The files that can be chosen, from left to right: A, the base if the merge has one, and B.
  var roles: [Role] {
    merge.base == nil ? [.a, .b] : [.a, .base, .b]
  }

  /// Whether the file that Git reads lacks the choice: until it is written, a merge counts as
  /// unsaved, as one of text does.
  var isEdited: Bool {
    written == nil || written != chosen
  }

  /// Notes that the file of `role` was written to the file that Git reads, which `stamp`
  /// stamps now.
  mutating func noteWritten(_ role: Role, stamp: FileStamp?) {
    written = role
    outputStamp = stamp
  }
}
