import PaneKit
import SwiftUI

extension View {
  /// Draws the line that shows that the pane below a header has the keyboard focus, `width`
  /// thick at the bottom edge of the header in the color of the focus rings of the system, or
  /// nothing for `nil`.
  ///
  /// The line is the same above every pane, the inputs, the result and the single column, so
  /// that the focus shows also where no current block is in view, and without color.
  func focusLine(width: CGFloat?) -> some View {
    overlay(alignment: .bottom) {
      if let width {
        Rectangle()
          .fill(Color(nsColor: Theme.focusIndicatorColor))
          .frame(height: width)
          .accessibilityHidden(true)
      }
    }
  }
}
