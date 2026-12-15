/// A rectangle of pixels in an image, measured from its top left corner.
package struct PixelRect: Sendable, Hashable {
  /// The column of the left edge.
  package var x: Int

  /// The row of the top edge.
  package var y: Int

  /// The number of columns.
  package var width: Int

  /// The number of rows.
  package var height: Int

  /// Creates the rectangle whose top left pixel is at column `x` and row `y`.
  package init(x: Int, y: Int, width: Int, height: Int) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }
}
