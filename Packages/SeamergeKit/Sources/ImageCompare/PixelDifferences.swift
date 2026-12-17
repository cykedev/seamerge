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

  /// The cells, numbered row by row in the grid of the image, in which a pixel differs, in
  /// ascending order once ``sortCells()`` ran.
  private(set) var cells: [Int32] = []

  /// Sixty-four codes per cell of ``cells``, in their order, the pixels of a cell row by row.
  private(set) var codes: [UInt8] = []

  /// The largest code of each cell of ``cells``, in their order, which stands for the whole cell
  /// on a grid as coarse as a cell or coarser.
  private(set) var largestCodes: [UInt8] = []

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
        guard let largest = cell.max(), largest != 0 else { continue }
        cells.append(Int32((tile.firstRow + row) * columns + tile.firstColumn + column))
        codes.append(contentsOf: cell)
        largestCodes.append(largest)
      }
    }
  }

  /// Puts the cells in ascending order, with their codes, as the tiles of a comparison arrive in
  /// any order; the codes of a cell are then found by a binary search, and two comparisons of
  /// the same images are equal.
  mutating func sortCells() {
    guard zip(cells, cells.dropFirst()).contains(where: { $0 > $1 }) else { return }
    let unsorted = cells
    let order = unsorted.indices.sorted { unsorted[$0] < unsorted[$1] }
    let cellArea = PixelMask.side * PixelMask.side
    var sortedCodes: [UInt8] = []
    sortedCodes.reserveCapacity(codes.count)
    for index in order {
      sortedCodes.append(contentsOf: codes[index * cellArea..<(index + 1) * cellArea])
    }
    cells = order.map { unsorted[$0] }
    codes = sortedCodes
    largestCodes = order.map { largestCodes[$0] }
  }

  /// The codes of the pixels of the cell numbered `cell`, row by row, or `nil` where no pixel of
  /// it differs.
  ///
  /// - Precondition: The cells are sorted (``sortCells()``).
  func codes(ofCell cell: Int) -> ArraySlice<UInt8>? {
    guard let index = index(ofCell: cell) else { return nil }
    let cellArea = PixelMask.side * PixelMask.side
    return codes[index * cellArea..<(index + 1) * cellArea]
  }

  /// The largest code of the cell numbered `cell`, or `nil` where no pixel of it differs.
  ///
  /// It is the largest code of the pixels of the cell that count as changed at any tolerance
  /// under which one of them does: a code left out is smaller than every code counted.
  ///
  /// - Precondition: The cells are sorted (``sortCells()``).
  func largestCode(ofCell cell: Int) -> UInt8? {
    index(ofCell: cell).map { largestCodes[$0] }
  }

  /// The place of the cell numbered `cell` in ``cells``, found by a binary search, or `nil`
  /// where no pixel of it differs.
  private func index(ofCell cell: Int) -> Int? {
    var low = 0
    var high = cells.count
    while low < high {
      let middle = (low + high) / 2
      if Int(cells[middle]) < cell {
        low = middle + 1
      } else {
        high = middle
      }
    }
    return low < cells.count && Int(cells[low]) == cell ? low : nil
  }

  /// The bytes the differences take: a byte per pixel of each cell in which a pixel differs, and
  /// its number and largest code.
  package var byteCount: Int {
    codes.count + largestCodes.count + cells.count * MemoryLayout<Int32>.size
  }

  /// How the images differ where a pixel counts as changed only if a channel moves by more than
  /// `tolerance`, from 0 to 1: no visible changes, changes that the tolerance leaves out, or the
  /// changed pixels in at most 50 areas.
  package func changes(tolerance: Float) -> ImageComparison {
    let mask = PixelMask(self, above: Self.threshold(tolerance))
    let changedCells = mask.cells
    guard !changedCells.isEmpty else {
      return cells.isEmpty || tolerance <= 0
        ? .noVisibleChanges : .changesWithinTolerance(tolerance)
    }
    let rects = ChangedAreas.rectangles(of: changedCells, in: size)
    return .changed(ChangedPixels(areas: rects.map(mask.area), differences: self))
  }
}
