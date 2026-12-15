import MergeModel
import Observation
import SwiftUI

/// Which side of a header shows its details in a popover: the header opens them on a click or
/// on its button ⓘ, the window on Show Details, so that the keyboard reaches them too.
@MainActor
@Observable
final class HeaderDetails {
  /// The side whose details show, or `nil` while none do.
  var shownRole: Role?

  /// Whether the popover of `role` shows, as its binding: closing it leaves the popover of
  /// another side that opened meanwhile.
  func isShown(_ role: Role) -> Binding<Bool> {
    Binding(
      get: { self.shownRole == role },
      set: { isShown in
        if isShown {
          self.shownRole = role
        } else if self.shownRole == role {
          self.shownRole = nil
        }
      })
  }
}
