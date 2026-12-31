import TextBasics

/// Where the blocks of a session lie on the row grid.
///
/// Each block takes as many rows as its longest range has lines and starts on the same row in
/// every pane. Within a block, a pane shows its own lines first and fills the remaining rows
/// with filler rows, which belong to no line. Lookups in either direction take logarithmic time.
struct BlockRows: Sendable {
  /// The blocks, which cover every input completely and in order.
  let blocks: [Block]

  /// The first row of each block, followed by the number of rows.
  let starts: [Int]

  /// Lays out `blocks`, whose IDs are their positions.
  init(blocks: [Block]) {
    var starts = [0]
    starts.reserveCapacity(blocks.count + 1)
    for block in blocks {
      starts.append(starts[starts.count - 1] + block.rowCount)
    }
    self.blocks = blocks
    self.starts = starts
  }

  /// The number of rows.
  var rowCount: Int { starts[starts.count - 1] }

  /// The number of lines of the input of `role`.
  func lineCount(in role: Role) -> Int {
    blocks.last?.lines(in: role).upperBound ?? 0
  }

  /// The rows of a block.
  ///
  /// - Precondition: `block` is one of the blocks the grid was laid out for.
  func rows(of block: Block) -> Range<Int> {
    precondition(blocks.indices.contains(block.id), "Block \(block.id) is not on the grid")
    return starts[block.id]..<starts[block.id + 1]
  }

  /// The block that a row belongs to.
  ///
  /// - Precondition: `row` lies within `0..<rowCount`.
  func block(atRow row: Int) -> Block {
    precondition((0..<rowCount).contains(row), "Row \(row) is out of range")
    return blocks[blocks.indices.lastIndex(holding: { starts[$0] <= row })]
  }

  /// The line of the input of `role` that a row shows, or `nil` for a filler row.
  ///
  /// - Precondition: `row` lies within `0..<rowCount`.
  func line(atRow row: Int, in role: Role) -> Int? {
    let block = block(atRow: row)
    let lines = block.lines(in: role)
    let offset = row - starts[block.id]
    return offset < lines.count ? lines.lowerBound + offset : nil
  }

  /// The row that shows a line of the input of `role`.
  ///
  /// - Precondition: `line` lies within `0..<lineCount(in: role)`.
  func row(ofLine line: Int, in role: Role) -> Int {
    precondition((0..<lineCount(in: role)).contains(line), "Line \(line) is out of range")
    // Blocks without lines in this input start where the next block does, so the last block
    // starting at or before the line is the one that contains it.
    let index = blocks.indices.lastIndex(holding: { blocks[$0].lines(in: role).lowerBound <= line })
    return starts[index] + line - blocks[index].lines(in: role).lowerBound
  }

  /// The number of lines of the input of `role` that lie above `row`, which may be the end of
  /// the rows.
  func lineCount(above row: Int, in role: Role) -> Int {
    guard row < rowCount else { return lineCount(in: role) }
    let block = block(atRow: row)
    let lines = block.lines(in: role)
    return min(lines.lowerBound + row - starts[block.id], lines.upperBound)
  }
}
