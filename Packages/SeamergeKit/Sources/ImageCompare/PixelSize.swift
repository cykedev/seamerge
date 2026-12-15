/// The width and height of an image in pixels.
package struct PixelSize: Sendable, Hashable {
  /// The number of columns.
  package var width: Int

  /// The number of rows.
  package var height: Int

  /// Creates a size of `width` columns and `height` rows.
  package init(width: Int, height: Int) {
    self.width = width
    self.height = height
  }
}
