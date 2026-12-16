import MergeModel

/// Which panes a session window shows and where: the inputs side by side from left to right,
/// and below them the result, which only a merge has.
///
/// A merge shows A, Base and B, as far as they take part, above its result; a merge that takes
/// one side as a whole, such as of an image, has no result below. A comparison of two files
/// shows the older file on the left and the newer one on the right, and nothing below; Swap
/// Sides puts them the other way round. The changes read from left to right either way, so that
/// a block the left side lacks is an insertion.
struct PaneArrangement: Equatable {
  /// The side on the left.
  private(set) var leadingSide = Side.a

  /// The side on the right.
  private(set) var trailingSide = Side.b

  /// Whether the base takes part, between the sides.
  private let hasBase: Bool

  /// Whether the inputs are the sides of a merge, which keep their places.
  private let isMerge: Bool

  /// Whether the result stands below the inputs.
  let showsResult: Bool

  /// The arrangement a new window has for `session`; a merge that `takesASideAsAWhole` shows no
  /// result.
  init(session: Session, takesASideAsAWhole: Bool = false) {
    switch session.kind {
    case .merge:
      hasBase = session.inputs.base != nil
      isMerge = true
      showsResult = !takesASideAsAWhole
    case .diff:
      hasBase = false
      isMerge = false
      showsResult = false
    }
  }

  /// The inputs from left to right.
  var sourceRoles: [Role] {
    hasBase
      ? [leadingSide.role, .base, trailingSide.role] : [leadingSide.role, trailingSide.role]
  }

  /// Whether the two sides can change places, as in a comparison of two files.
  var canSwapSides: Bool {
    !isMerge
  }

  /// Whether the two files can show in a single column, as those of a comparison can.
  var offersSingleColumn: Bool {
    !isMerge
  }

  /// Puts the left side on the right and the right side on the left.
  ///
  /// - Precondition: The sides can change places.
  mutating func swapSides() {
    precondition(canSwapSides, "Only the sides of a comparison change places")
    swap(&leadingSide, &trailingSide)
  }

  /// The side the changes of a comparison read from, the one on the left; `nil` for a merge,
  /// whose sides change the base.
  var origin: Role? {
    isMerge ? nil : leadingRole
  }

  /// The input on the left.
  var leadingRole: Role {
    leadingSide.role
  }

  /// The input on the right.
  var trailingRole: Role {
    trailingSide.role
  }
}
