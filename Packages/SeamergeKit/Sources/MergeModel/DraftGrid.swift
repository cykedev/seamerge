import TextBasics

/// The blocks of a draft on the row grid, and how they follow an edit without moving a row that
/// the edit does not need.
///
/// An edit gives the rows of its lines a block of their own. The rows above and below stay in
/// their blocks, cut where the edit meets them, so that they keep their places next to each
/// other however the lines of the edit differ.
struct DraftGrid: Sendable {
  /// The blocks on the grid.
  private(set) var rows: BlockRows

  /// The moves whose ends no edit touched.
  private(set) var moves: [Move]

  /// The grid of a comparison with `blocks` and `moves`.
  init(blocks: [Block], moves: [Move]) {
    rows = BlockRows(blocks: blocks)
    self.moves = moves
  }

  /// Follows a replacement of `lines` of the file of `side` by `count` lines, and returns the
  /// rows it reached.
  ///
  /// New lines take the rows of the lines they replace, then the free rows below them, up to the
  /// end of the block they reach that way; only for more lines are rows added on both sides. Rows
  /// that neither side has a line for go.
  mutating func replaceLines(
    _ lines: Range<Int>, with count: Int, on side: Side
  ) -> ReachedRows {
    let editedRows = reachedRows(replacing: lines, with: count, on: side)
    var reached = ReachedRows(in: rows)
    reached.add(editedRows, of: rows)
    let growth = count - lines.count
    let old = Block(changedRows: editedRows, of: rows)
    let edited = old.extended(by: growth, on: side)
    replaceBlocks(
      on: editedRows, with: edited.rowCount > 0 ? [edited] : [],
      movingLinesBelowBy: growth, on: side)
    return reached
  }

  /// The rows that a replacement of `lines` by `count` lines reaches.
  private func reachedRows(
    replacing lines: Range<Int>, with count: Int, on side: Side
  ) -> Range<Int> {
    let role = side.role
    let start: Int
    var end: Int
    if lines.isEmpty {
      start = firstRow(afterLine: lines.lowerBound - 1, on: side)
      end = start
    } else {
      start = rows.row(ofLine: lines.lowerBound, in: role)
      end = firstRow(afterLine: lines.upperBound - 1, on: side)
    }
    var missing = count - (end - start)
    while missing > 0, end < rows.rowCount {
      let block = rows.block(atRow: end)
      let blockRows = rows.rows(of: block)
      let free = max(end, blockRows.lowerBound + block.lines(in: role).count)..<blockRows.upperBound
      guard !free.isEmpty else { break }
      let taken = min(missing, free.count)
      end = free.lowerBound + taken
      missing -= taken
    }
    return start..<end
  }

  /// The IDs of the blocks that are ends of moves.
  private var moveEnds: Set<Int> {
    Set(moves.flatMap { [$0.source.block, $0.destination.block] })
  }

  /// The row below that of `line`, or the first row for the line before the first.
  func firstRow(afterLine line: Int, on side: Side) -> Int {
    line >= 0 ? rows.row(ofLine: line, in: side.role) + 1 : 0
  }

  /// Puts `new` in the place of the blocks on the rows `replaced`, cutting the blocks that reach
  /// beyond them, and moves the lines of `side` below by `growth`.
  ///
  /// Neighboring blocks of a kind are joined where that moves no row; the end of a move stays a
  /// block of its own.
  private mutating func replaceBlocks(
    on replaced: Range<Int>, with new: [Block], movingLinesBelowBy growth: Int,
    on side: Side
  ) {
    let blocks = rows.blocks
    let moveEnds = moveEnds
    var first = blocks.indices.partitioningIndex { rows.starts[$0 + 1] > replaced.lowerBound }
    var end = blocks.indices.partitioningIndex { rows.starts[$0] >= replaced.upperBound }
    end = max(first, end)
    var pieces = new
    if first < blocks.count, rows.starts[first] < replaced.lowerBound {
      pieces.insert(
        blocks[first].rows(0..<replaced.lowerBound - rows.starts[first]), at: 0)
      end = max(end, first + 1)
    }
    if end > first, rows.starts[end] > replaced.upperBound {
      let start = rows.starts[end - 1]
      pieces.append(
        blocks[end - 1].rows(replaced.upperBound - start..<blocks[end - 1].rowCount)
          .moved(by: growth, on: side))
    }
    if first > 0, !moveEnds.contains(first - 1) {
      first -= 1
      pieces.insert(blocks[first], at: 0)
    }
    if end < blocks.count, !moveEnds.contains(end) {
      pieces.append(blocks[end].moved(by: growth, on: side))
      end += 1
    }
    var joined: [Block] = []
    for piece in pieces {
      joined.append(joining: piece)
    }
    let distance = joined.count - (end - first)
    var result = blocks
    result.replaceSubrange(first..<end, with: joined)
    for index in first..<first + joined.count {
      result[index] = result[index].numbered(index)
    }
    if growth != 0 || distance != 0 {
      for index in first + joined.count..<result.count {
        result[index] = result[index].moved(by: growth, on: side).numbered(index)
      }
    }
    rows = BlockRows(blocks: result)
    moves = moves.compactMap { move in
      guard let source = move.source.following(first..<end, by: distance, in: result),
        let destination = move.destination.following(first..<end, by: distance, in: result)
      else { return nil }
      return Move(source: source, destination: destination)
    }
  }
}

extension Move.End {
  /// The end after the blocks `replaced` gave way to `distance` more blocks, or `nil` if it lay in
  /// one of them.
  ///
  /// In a comparison, an end takes the whole block.
  fileprivate func following(
    _ replaced: Range<Int>, by distance: Int, in blocks: [Block]
  ) -> Move.End? {
    guard !replaced.contains(block) else { return nil }
    let index = block < replaced.lowerBound ? block : block + distance
    return Move.End(block: index, role: role, lines: blocks[index].lines(in: role))
  }
}

/// The rows that changes of a grid reached, told by the rows above and below them, which stay the
/// same rows while the grid changes between them.
struct ReachedRows {
  /// The number of rows above the changes.
  private(set) var rowsAbove: Int

  /// The number of rows below the changes.
  private(set) var rowsBelow: Int

  /// No row of `grid`.
  init(in grid: BlockRows) {
    rowsAbove = grid.rowCount
    rowsBelow = grid.rowCount
  }

  /// Adds a change that reached `rows` of `grid`, the grid before that change.
  mutating func add(_ rows: Range<Int>, of grid: BlockRows) {
    rowsAbove = min(rowsAbove, rows.lowerBound)
    rowsBelow = min(rowsBelow, grid.rowCount - rows.upperBound)
  }

  /// Adds the rows that `other` reached after these.
  mutating func add(_ other: ReachedRows) {
    rowsAbove = min(rowsAbove, other.rowsAbove)
    rowsBelow = min(rowsBelow, other.rowsBelow)
  }

  /// The rows on `grid`, the one before the changes or the one after them.
  func rows(of grid: BlockRows) -> Range<Int> {
    rowsAbove..<max(grid.rowCount - rowsBelow, rowsAbove)
  }
}
