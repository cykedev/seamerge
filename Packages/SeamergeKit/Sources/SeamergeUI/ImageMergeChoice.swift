import MergeModel

/// The merge of an image as its window holds it: which file the user chose as the result, a side
/// or the base.
///
/// Images have no lines to merge, so the result is one of the files as a whole, and the merge
/// has one conflict, open until a file is chosen.
struct ImageMergeChoice {
  /// The merge, with its files and the file that Git reads.
  let merge: BinaryMerge

  /// The file chosen as the result, or `nil` while the conflict is open.
  var chosen: Role?

  /// The merge of `merge`, its conflict open.
  init(merge: BinaryMerge) {
    self.merge = merge
  }

  /// The files that can be chosen, from left to right: A, the base if the merge has one, and B.
  var roles: [Role] {
    merge.base == nil ? [.a, .b] : [.a, .base, .b]
  }
}
