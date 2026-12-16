/// The pixels in which two images of the same size differ, area by area: one bit for each pixel
/// of each changed area, and nothing outside the areas, in which no pixel differs.
///
/// The areas are those that the comparison steps through, so the pixels and the areas cannot
/// tell different stories: every changed pixel lies in an area, and every area holds one.
package struct ChangedPixels: Sendable, Hashable {
  /// The pixels of one changed area.
  package struct Area: Sendable, Hashable {
    /// Where the area lies, its top-left corner on the corner of a cell of eight pixels.
    package let rect: PixelRect

    /// The number of cells across the area.
    let columns: Int

    /// One word per cell of the area, row by row, as in ``PixelMask``.
    let words: [UInt64]
  }

  /// The changed areas with their pixels, from top to bottom and, at the same height, from left
  /// to right.
  package let areas: [Area]

  /// How much each pixel of the images differs, from which the changed pixels at any tolerance
  /// follow.
  package let differences: PixelDifferences

  /// Where the changed areas lie.
  package var rects: [PixelRect] {
    areas.map(\.rect)
  }

  /// Whether the pixel at column `x` and row `y` differs.
  package func contains(x: Int, y: Int) -> Bool {
    areas.contains { area in
      let rect = area.rect
      guard rect.x <= x, x < rect.x + rect.width, rect.y <= y, y < rect.y + rect.height else {
        return false
      }
      let column = (x - rect.x) / PixelMask.side
      let row = (y - rect.y) / PixelMask.side
      return area.words[row * area.columns + column] & PixelMask.bit(x: x, y: y) != 0
    }
  }

  /// The number of pixels that differ.
  package var count: Int {
    areas.reduce(0) { sum, area in
      area.words.reduce(sum) { $0 + $1.nonzeroBitCount }
    }
  }

  /// The bytes the bits of the pixels take: one bit for each pixel of the areas, rounded to
  /// whole cells.
  package var byteCount: Int {
    areas.reduce(0) { $0 + $1.words.count * MemoryLayout<UInt64>.size }
  }

  /// The pixels of area `index` on a grid `factor` times coarser than the pixels, aligned with
  /// the top-left corner of the image: each square of `factor` by `factor` pixels that holds a
  /// changed pixel is one byte of 255, every other square a byte of 0.
  ///
  /// Shown so that one square takes at least one pixel of the display, every changed pixel stays
  /// visible however far the image is zoomed out.
  ///
  /// - Precondition: `factor` is a power of two.
  package func coverage(of index: Int, poolingBy factor: Int) -> PixelCoverage {
    precondition(factor > 0 && factor & (factor - 1) == 0, "The factor is a power of two")
    let area = areas[index]
    let rect = area.rect
    let firstColumn = rect.x / factor
    let firstRow = rect.y / factor
    let width = (rect.x + rect.width + factor - 1) / factor - firstColumn
    let height = (rect.y + rect.height + factor - 1) / factor - firstRow
    var bytes = [UInt8](repeating: 0, count: width * height)
    let side = PixelMask.side
    for (index, word) in area.words.enumerated() where word != 0 {
      let cellX = rect.x + index % area.columns * side
      let cellY = rect.y + index / area.columns * side
      if factor >= side {
        // A cell lies within one square, as both start on multiples of eight.
        bytes[(cellY / factor - firstRow) * width + cellX / factor - firstColumn] = .max
        continue
      }
      var remaining = word
      while remaining != 0 {
        let bit = remaining.trailingZeroBitCount
        remaining &= remaining - 1
        let x = (cellX + bit % side) / factor - firstColumn
        let y = (cellY + bit / side) / factor - firstRow
        bytes[y * width + x] = .max
      }
    }
    return PixelCoverage(
      rect: PixelRect(x: firstColumn, y: firstRow, width: width, height: height), factor: factor,
      bytes: bytes)
  }
}

/// The changed pixels of an area on a coarser grid, as ``ChangedPixels/coverage(of:poolingBy:)``
/// makes them.
package struct PixelCoverage: Sendable, Hashable {
  /// Where the squares lie, in squares from the top-left corner of the image.
  package let rect: PixelRect

  /// How many pixels across and down one square stands for.
  package let factor: Int

  /// One byte per square, row by row: 255 where a pixel changed, else 0.
  package let bytes: [UInt8]
}
