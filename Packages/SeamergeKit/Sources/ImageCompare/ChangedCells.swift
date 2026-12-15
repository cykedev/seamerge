/// The cells of a square grid over an image in which pixels differ.
///
/// As a sequence, the changed cells row by row from the top left.
struct ChangedCells: Sendable, Hashable, Sequence {
  /// A cell of the grid.
  struct Cell: Hashable {
    /// The number of cells to the left of it.
    var column: Int

    /// The number of cells above it.
    var row: Int
  }

  /// The number of cells across.
  let columns: Int

  /// The number of cells down.
  let rows: Int

  /// One bit per cell, row by row.
  private var words: [UInt64]

  /// A grid of `columns` by `rows` cells, none of them changed.
  init(columns: Int, rows: Int) {
    self.columns = columns
    self.rows = rows
    words = Array(repeating: 0, count: (columns * rows + 63) / 64)
  }

  /// Whether no cell is changed.
  var isEmpty: Bool {
    words.allSatisfy { $0 == 0 }
  }

  /// Whether the cell at `column` and `row` is changed.
  func contains(column: Int, row: Int) -> Bool {
    let index = row * columns + column
    return words[index / 64] & (1 << (index % 64)) != 0
  }

  /// Marks the cell at `column` and `row` as changed.
  mutating func insert(column: Int, row: Int) {
    let index = row * columns + column
    words[index / 64] |= 1 << (index % 64)
  }

  /// Marks the cells changed in `other` as changed, too.
  ///
  /// - Precondition: Both grids have the same size.
  mutating func formUnion(_ other: ChangedCells) {
    precondition(columns == other.columns && rows == other.rows, "The grids differ in size")
    for index in words.indices {
      words[index] |= other.words[index]
    }
  }

  /// The grid of cells twice as large, each changed where one of the four it covers is.
  func coarsened() -> ChangedCells {
    var coarse = ChangedCells(columns: (columns + 1) / 2, rows: (rows + 1) / 2)
    for cell in self {
      coarse.insert(column: cell.column / 2, row: cell.row / 2)
    }
    return coarse
  }

  func makeIterator() -> Iterator {
    Iterator(cells: self)
  }

  /// Goes through the changed cells row by row from the top left.
  struct Iterator: IteratorProtocol {
    fileprivate let cells: ChangedCells
    private var wordIndex = 0
    private var remaining: UInt64

    fileprivate init(cells: ChangedCells) {
      self.cells = cells
      remaining = cells.words.first ?? 0
    }

    mutating func next() -> Cell? {
      while remaining == 0 {
        wordIndex += 1
        guard wordIndex < cells.words.count else { return nil }
        remaining = cells.words[wordIndex]
      }
      let index = wordIndex * 64 + remaining.trailingZeroBitCount
      remaining &= remaining - 1
      return Cell(column: index % cells.columns, row: index / cells.columns)
    }
  }
}
