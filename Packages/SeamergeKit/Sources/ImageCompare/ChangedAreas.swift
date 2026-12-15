/// The areas in which two images of the same size differ: rectangles on a grid of cells, few
/// enough to be gone through one by one.
enum ChangedAreas {
  /// The side of a cell of the finest grid, in pixels.
  static let cellSize = 8

  /// The largest number of areas; more are joined on a coarser grid.
  static let maximumCount = 50

  /// The areas of the changed cells `cells`, a grid of ``cellSize`` over an image of `size`,
  /// from top to bottom and, at the same height, from left to right.
  ///
  /// Changed cells at most one cell apart, sideways or diagonally, form a group, and each group
  /// is the smallest rectangle of whole cells around it, cut at the edges of the image.
  /// Rectangles that overlap are joined into the one around both. While there are more groups
  /// than ``maximumCount``, the grid is coarsened to cells twice as large.
  static func rectangles(of cells: ChangedCells, in size: PixelSize) -> [PixelRect] {
    var cells = cells
    var cellSize = Self.cellSize
    while true {
      if let groups = groups(of: cells, limit: maximumCount) {
        return joiningOverlaps(groups)
          .map { group in
            let x = group.minColumn * cellSize
            let y = group.minRow * cellSize
            return PixelRect(
              x: x,
              y: y,
              width: min((group.maxColumn + 1) * cellSize, size.width) - x,
              height: min((group.maxRow + 1) * cellSize, size.height) - y
            )
          }
          .sorted { ($0.y, $0.x) < ($1.y, $1.x) }
      }
      cells = cells.coarsened()
      cellSize *= 2
    }
  }

  /// The bounds of the groups of `cells`, or `nil` if there are more than `limit`.
  private static func groups(of cells: ChangedCells, limit: Int) -> [CellBounds]? {
    // Cells are numbered in the order of the sequence, row by row, which is also the order in
    // which the disjoint sets below are built and read.
    var parents: [Int32] = []
    var groupCount = 0
    // The numbers of the cells of the last three rows, by row modulo 3; -1 where unchanged. Of the
    // cells at most one cell apart, only those above and to the left have numbers yet.
    var recent = Array(repeating: Int32(-1), count: 3 * cells.columns)
    var currentRow = -1
    for cell in cells {
      if cell.row != currentRow {
        for row in max(currentRow + 1, cell.row - 2)...cell.row {
          let start = (row % 3) * cells.columns
          recent.replaceSubrange(
            start..<start + cells.columns, with: repeatElement(-1, count: cells.columns))
        }
        currentRow = cell.row
      }

      let number = Int32(parents.count)
      parents.append(number)
      groupCount += 1
      recent[(cell.row % 3) * cells.columns + cell.column] = number
      for row in max(cell.row - 2, 0)...cell.row {
        let lastColumn = row == cell.row ? cell.column - 1 : cell.column + 2
        guard max(cell.column - 2, 0) <= min(lastColumn, cells.columns - 1) else { continue }
        for column in max(cell.column - 2, 0)...min(lastColumn, cells.columns - 1) {
          let neighbor = recent[(row % 3) * cells.columns + column]
          if neighbor >= 0, join(number, neighbor, in: &parents) {
            groupCount -= 1
          }
        }
      }
    }
    guard groupCount <= limit else { return nil }

    var bounds: [Int32: CellBounds] = [:]
    var roots: [Int32] = []
    for (number, cell) in cells.enumerated() {
      let root = root(of: Int32(number), in: &parents)
      if let group = bounds[root] {
        bounds[root] = group.including(cell)
      } else {
        bounds[root] = CellBounds(cell)
        roots.append(root)
      }
    }
    return roots.compactMap { bounds[$0] }
  }

  /// Joins the sets of `first` and `second`; returns whether they were apart.
  private static func join(_ first: Int32, _ second: Int32, in parents: inout [Int32]) -> Bool {
    let firstRoot = root(of: first, in: &parents)
    let secondRoot = root(of: second, in: &parents)
    guard firstRoot != secondRoot else { return false }
    parents[Int(max(firstRoot, secondRoot))] = min(firstRoot, secondRoot)
    return true
  }

  /// The root of the set of `number`, shortening the path to it on the way.
  private static func root(of number: Int32, in parents: inout [Int32]) -> Int32 {
    var root = number
    while parents[Int(root)] != root {
      root = parents[Int(root)]
    }
    var current = number
    while parents[Int(current)] != root {
      let next = parents[Int(current)]
      parents[Int(current)] = root
      current = next
    }
    return root
  }

  /// `groups` with every two that overlap replaced by the one around both, until none overlap.
  private static func joiningOverlaps(_ groups: [CellBounds]) -> [CellBounds] {
    var joined = groups
    var index = 0
    while index < joined.count {
      let current = joined[index]
      if let other = joined.indices.first(where: { $0 != index && joined[$0].overlaps(current) }) {
        joined[min(index, other)] = current.union(joined[other])
        joined.remove(at: max(index, other))
        index = 0
      } else {
        index += 1
      }
    }
    return joined
  }
}

/// The cells, in grid coordinates, that a group of changed cells spans.
private struct CellBounds {
  var minColumn: Int
  var minRow: Int
  var maxColumn: Int
  var maxRow: Int

  /// The bounds of the single cell `cell`.
  init(_ cell: ChangedCells.Cell) {
    minColumn = cell.column
    minRow = cell.row
    maxColumn = cell.column
    maxRow = cell.row
  }

  /// These bounds grown to include `cell`.
  func including(_ cell: ChangedCells.Cell) -> CellBounds {
    union(CellBounds(cell))
  }

  /// The bounds around both these and `other`.
  func union(_ other: CellBounds) -> CellBounds {
    var union = self
    union.minColumn = min(minColumn, other.minColumn)
    union.minRow = min(minRow, other.minRow)
    union.maxColumn = max(maxColumn, other.maxColumn)
    union.maxRow = max(maxRow, other.maxRow)
    return union
  }

  /// Whether these bounds and `other` share a cell.
  func overlaps(_ other: CellBounds) -> Bool {
    minColumn <= other.maxColumn && other.minColumn <= maxColumn
      && minRow <= other.maxRow && other.minRow <= maxRow
  }
}
