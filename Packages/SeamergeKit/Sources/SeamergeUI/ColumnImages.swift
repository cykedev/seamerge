import MergeModel

/// What the single column shows of two images: the image of one side, or both across a divider
/// that the user moves, A on its left and B on its right.
enum ColumnImages: Hashable {
  /// The image of the side of the role.
  case side(Role)

  /// Both images, across the divider.
  case divider
}
