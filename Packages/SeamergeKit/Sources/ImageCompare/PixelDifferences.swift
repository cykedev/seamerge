/// How much each pixel of two images of the same size differs, kept only for the cells of eight
/// by eight pixels in which a pixel differs at all: a byte per pixel of those cells, and nothing
/// for the rest of the image.
///
/// A byte is 0 for a pixel that is the same, and from 1 to 255 for one that differs, growing with
/// the difference on a scale close to the encoding of sRGB; so a tolerance is a threshold on the
/// bytes, and the changes at any tolerance follow from them without comparing the images again.
package struct PixelDifferences: Sendable, Hashable {
  /// The size of the images.
  package let size: PixelSize

  /// The cells, numbered row by row in the grid of the image, in which a pixel differs.
  private(set) var cells: [Int32] = []

  /// Sixty-four codes per cell of ``cells``, in their order, the pixels of a cell row by row.
  private(set) var codes: [UInt8] = []

  /// No differences yet over images of `size`.
  init(size: PixelSize) {
    self.size = size
  }

  /// The code of a pixel that differs by `difference`: from 1 for the least difference to 255
  /// for a difference of the whole range or more.
  static func code(_ difference: Float) -> UInt8 {
    guard difference.isFinite else { return .max }
    return 1 + UInt8(min(max(difference, 0), 1) * 254)
  }

  /// The largest code that `tolerance`, from 0 to 1, leaves out: 0 for an exact comparison.
  static func threshold(_ tolerance: Float) -> UInt8 {
    tolerance <= 0 ? 0 : 1 + UInt8(min(tolerance, 1) * 254)
  }

  /// Takes the codes of `tile`, keeping only its cells in which a pixel differs.
  mutating func insert(_ tile: TileDifferences) {
    guard !tile.codes.isEmpty else { return }
    let side = PixelMask.side
    let cellArea = side * side
    let columns = (size.width + side - 1) / side
    for row in 0..<tile.rows {
      for column in 0..<tile.columns {
        let start = (row * tile.columns + column) * cellArea
        let cell = tile.codes[start..<start + cellArea]
        guard cell.contains(where: { $0 != 0 }) else { continue }
        cells.append(Int32((tile.firstRow + row) * columns + tile.firstColumn + column))
        codes.append(contentsOf: cell)
      }
    }
  }

  /// The bytes the differences take: a byte per pixel of each cell in which a pixel differs.
  package var byteCount: Int {
    codes.count + cells.count * MemoryLayout<Int32>.size
  }

  /// How the images differ where a pixel counts as changed only if a channel moves by more than
  /// `tolerance`, from 0 to 1: no visible changes, or the changed pixels in at most 50 areas.
  package func changes(tolerance: Float) -> ImageComparison {
    let mask = PixelMask(self, above: Self.threshold(tolerance))
    let changedCells = mask.cells
    guard !changedCells.isEmpty else { return .noVisibleChanges }
    let rects = ChangedAreas.rectangles(of: changedCells, in: size)
    return .changed(ChangedPixels(areas: rects.map(mask.area), differences: self))
  }
}
