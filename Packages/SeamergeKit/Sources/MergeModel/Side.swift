/// One of the two sides of a session, A or B, which every session has; the base is no side.
public enum Side: Sendable, Hashable, CaseIterable {
  /// A: the incoming side of a merge, or the older file of a comparison.
  case a

  /// B: the own side of a merge, or the newer file of a comparison.
  case b

  /// The side that `role` names, or `nil` for the base.
  public init?(_ role: Role) {
    switch role {
    case .base: return nil
    case .a: self = .a
    case .b: self = .b
    }
  }

  /// The role of the input on this side.
  public var role: Role {
    switch self {
    case .a: .a
    case .b: .b
    }
  }

  /// The other side.
  public var other: Side {
    switch self {
    case .a: .b
    case .b: .a
    }
  }
}
