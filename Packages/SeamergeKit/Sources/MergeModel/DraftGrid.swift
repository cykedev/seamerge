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

  /// The parts of the files that edits reached since they were lined up, in order and apart: the
  /// lines of both that lay on the rows of an edit.
  private var editedParts: [Block] = []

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
  ///
  /// - Parameter dividing: The blocks to make of a block that holds the lines of both files on
  ///   the rows of the edit, line next to line, without moving a line to another row.
  mutating func replaceLines(
    _ lines: Range<Int>, with count: Int, on side: Side, dividing: (Block) -> [Block]
  ) -> ReachedRows {
    let editedRows = reachedRows(replacing: lines, with: count, on: side)
    var reached = ReachedRows(in: rows)
    reached.add(editedRows, of: rows)
    let growth = count - lines.count
    let old = Block(changedRows: editedRows, of: rows)
    let edited = old.extended(by: growth, on: side)
    replaceBlocks(
      on: editedRows, with: edited.rowCount > 0 ? dividing(edited) : [],
      movingLinesBelowBy: growth, on: side)
    noteEdit(of: old, movingLinesBelowBy: growth, on: side)
    return reached
  }

  /// Lines up the parts of the files that edits reached, each from the equal lines above it to
  /// the equal lines below it, and returns the rows it reached.
  ///
  /// - Parameter comparing: The blocks that line up the lines of a block, or `nil` to leave them
  ///   as they are.
  mutating func lineUpEditedParts(comparing: (Block) -> [Block]?) -> ReachedRows {
    var reached = ReachedRows(in: rows)
    // From the last to the first, so that the rows of those still to come stay where they are.
    for part in editedParts.reversed() {
      let partRows = rowsBetweenEqualLines(around: part)
      guard !partRows.isEmpty,
        let blocks = comparing(Block(changedRows: partRows, of: rows))
      else { continue }
      reached.add(partRows, of: rows)
      replaceBlocks(on: partRows, with: blocks)
    }
    editedParts = []
    return reached
  }

  /// The rows of `part` and of the changes next to it.
  ///
  /// The ends of a move stay out unless an edit reached them, since only a comparison of the
  /// whole files tells what moved.
  private func rowsBetweenEqualLines(around part: Block) -> Range<Int> {
    let moveEnds = moveEnds
    func isDifference(_ block: Block) -> Bool {
      !moveEnds.contains(block.id)
        && (block.kind == .changed || block.a.isEmpty || block.b.isEmpty)
    }
    var start = row(below: part.a.lowerBound, part.b.lowerBound)
    var end = row(below: part.a.upperBound, part.b.upperBound)
    while start > 0, case let block = rows.block(atRow: start - 1), isDifference(block) {
      start = rows.rows(of: block).lowerBound
    }
    while end < rows.rowCount, case let block = rows.block(atRow: end), isDifference(block) {
      end = rows.rows(of: block).upperBound
    }
    return start..<end
  }

  /// The row below the first `countInA` lines of A and the first `countInB` lines of B, which lie
  /// on the same rows.
  private func row(below countInA: Int, _ countInB: Int) -> Int {
    let blocks = rows.blocks
    let index = blocks.partitioningIndex {
      $0.a.upperBound > countInA || $0.b.upperBound > countInB
    }
    guard index < blocks.count else { return rows.rowCount }
    return rows.starts[index]
      + max(countInA - blocks[index].a.lowerBound, countInB - blocks[index].b.lowerBound)
  }

  /// Takes the lines `old`, among which an edit moved those of `side` below it by `growth`, into
  /// ``editedParts``, together with the parts they overlap or touch.
  private mutating func noteEdit(
    of old: Block, movingLinesBelowBy growth: Int, on side: Side
  ) {
    var edited = old
    var above: [Block] = []
    var below: [Block] = []
    for part in editedParts {
      if part.a.upperBound < old.a.lowerBound || part.b.upperBound < old.b.lowerBound {
        above.append(part)
      } else if part.a.lowerBound > old.a.upperBound || part.b.lowerBound > old.b.upperBound {
        below.append(part.moved(by: growth, on: side))
      } else {
        edited = Block(
          .changed,
          a: min(
            edited.a.lowerBound, part.a.lowerBound)..<max(
              edited.a.upperBound, part.a.upperBound),
          b: min(
            edited.b.lowerBound, part.b.lowerBound)..<max(
              edited.b.upperBound, part.b.upperBound))
      }
    }
    editedParts = above + [edited.extended(by: growth, on: side)] + below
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
    on replaced: Range<Int>, with new: [Block], movingLinesBelowBy growth: Int = 0,
    on side: Side = .a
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

  /// Every row.
  static let all = ReachedRows(rowsAbove: 0, rowsBelow: 0)

  private init(rowsAbove: Int, rowsBelow: Int) {
    self.rowsAbove = rowsAbove
    self.rowsBelow = rowsBelow
  }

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
