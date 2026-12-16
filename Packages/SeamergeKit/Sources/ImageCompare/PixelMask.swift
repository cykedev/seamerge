/// One bit for each pixel of an image, set where two images differ, kept as a grid of square
/// cells of ``ChangedAreas/cellSize`` pixels with one 64-bit word per cell.
///
/// Bit `row * 8 + column` of a word stands for the pixel at `column` and `row` within its cell,
/// from the top left, so a cell without a change is a word of zero.
struct PixelMask: Sendable {
  /// The number of cells across.
  let columns: Int

  /// The number of cells down.
  let rows: Int

  /// One word per cell, row by row.
  private(set) var words: [UInt64]

  /// A mask over an image of `size` with no pixel set.
  init(size: PixelSize) {
    columns = (size.width + Self.side - 1) / Self.side
    rows = (size.height + Self.side - 1) / Self.side
    words = Array(repeating: 0, count: columns * rows)
  }

  /// The side of a cell in pixels: eight, so that a cell fills a word.
  static let side = 8

  /// The bit of the pixel at `x` and `y` of an image within the word of its cell.
  static func bit(x: Int, y: Int) -> UInt64 {
    1 << UInt64((y % side) * side + x % side)
  }

  /// The pixels of `differences` that differ by more than `threshold`, a code of
  /// ``PixelDifferences``.
  init(_ differences: PixelDifferences, above threshold: UInt8) {
    self.init(size: differences.size)
    let cellArea = Self.side * Self.side
    for (number, cell) in differences.cells.enumerated() {
      var word: UInt64 = 0
      let start = number * cellArea
      for bit in 0..<cellArea where differences.codes[start + bit] > threshold {
        word |= 1 << UInt64(bit)
      }
      words[Int(cell)] = word
    }
  }

  /// The cells in which a pixel is set.
  var cells: ChangedCells {
    var cells = ChangedCells(columns: columns, rows: rows)
    for (index, word) in words.enumerated() where word != 0 {
      cells.insert(column: index % columns, row: index / columns)
    }
    return cells
  }

  /// The pixels set within `rect`, whose top-left corner lies on the corner of a cell.
  func area(_ rect: PixelRect) -> ChangedPixels.Area {
    let firstColumn = rect.x / Self.side
    let firstRow = rect.y / Self.side
    let areaColumns = (rect.width + Self.side - 1) / Self.side
    let areaRows = (rect.height + Self.side - 1) / Self.side
    var areaWords: [UInt64] = []
    areaWords.reserveCapacity(areaColumns * areaRows)
    for row in firstRow..<firstRow + areaRows {
      let start = row * columns + firstColumn
      areaWords.append(contentsOf: words[start..<start + areaColumns])
    }
    return ChangedPixels.Area(rect: rect, columns: areaColumns, words: areaWords)
  }
}

/// The differences of the pixels of one tile of an image: a code of ``PixelDifferences`` for
/// each pixel of the cells the tile covers, cell by cell, row by row, or none where no pixel of
/// the tile differs.
struct TileDifferences: Sendable {
  /// The column of the first cell of the tile in the grid of the image.
  let firstColumn: Int

  /// The row of the first cell of the tile in the grid of the image.
  let firstRow: Int

  /// The number of cells across the tile.
  let columns: Int

  /// The number of cells down the tile.
  let rows: Int

  /// Sixty-four codes per cell, the pixels of the cell row by row, or none if no pixel differs.
  var codes: [UInt8]
}
