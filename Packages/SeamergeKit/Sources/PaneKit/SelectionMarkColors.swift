package import AppKit

/// The colors of the mark of a selected line in the gutter.
package struct SelectionMarkColors {
  /// The fill of the mark.
  package let mark: NSColor

  /// The edge of the mark, where its fill alone may not stand apart from the ground, or `nil`.
  package let rim: NSColor?

  /// The color of the number on the mark.
  package let number: NSColor
}
