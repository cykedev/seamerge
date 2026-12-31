extension Block {
  /// A block of a comparison that no grid has numbered yet.
  init(_ kind: Kind, a: Range<Int>, b: Range<Int>) {
    self.init(id: 0, kind: kind, base: 0..<0, a: a, b: b)
  }

  /// A changed block of the lines of both files on `rows` of `grid`.
  init(changedRows rows: Range<Int>, of grid: BlockRows) {
    func lines(in role: Role) -> Range<Int> {
      grid.lineCount(
        above: rows.lowerBound, in: role)..<grid.lineCount(
          above: rows.upperBound, in: role)
    }
    self.init(.changed, a: lines(in: .a), b: lines(in: .b))
  }

  /// The part of the block on `rows`, counted from its first row.
  func rows(_ rows: Range<Int>) -> Block {
    func part(of lines: Range<Int>) -> Range<Int> {
      min(
        lines.lowerBound + rows.lowerBound, lines.upperBound)..<min(
          lines.lowerBound + rows.upperBound, lines.upperBound)
    }
    return Block(kind, a: part(of: a), b: part(of: b))
  }

  /// The block with `growth` more lines on `side`.
  func extended(by growth: Int, on side: Side) -> Block {
    switch side {
    case .a: Block(kind, a: a.lowerBound..<a.upperBound + growth, b: b)
    case .b: Block(kind, a: a, b: b.lowerBound..<b.upperBound + growth)
    }
  }

  /// The block with its lines on `side` moved by `distance`.
  func moved(by distance: Int, on side: Side) -> Block {
    switch side {
    case .a: Block(kind, a: a.lowerBound + distance..<a.upperBound + distance, b: b)
    case .b: Block(kind, a: a, b: b.lowerBound + distance..<b.upperBound + distance)
    }
  }

  /// The block at position `id`.
  func numbered(_ id: Int) -> Block {
    Block(id: id, kind: kind, base: base, a: a, b: b)
  }

  /// This block and `next`, the one below it, as one, or `nil` if they are of different kinds or
  /// a line would move to another row.
  ///
  /// Unchanged lines that stand alone, without a line on the other side, as in a comparison with
  /// ignore rules, join only others that do so on the same side.
  func joined(with next: Block) -> Block? {
    guard kind == next.kind,
      next.a.isEmpty || a.count == rowCount, next.b.isEmpty || b.count == rowCount
    else { return nil }
    let isPaired = a.count == b.count && next.a.count == next.b.count
    let standsAlone = a.isEmpty && next.a.isEmpty || b.isEmpty && next.b.isEmpty
    guard kind == .changed || isPaired || standsAlone else { return nil }
    return Block(kind, a: a.lowerBound..<next.a.upperBound, b: b.lowerBound..<next.b.upperBound)
  }
}

extension [Block] {
  /// Appends `block`, the one below the last, as one with it where both are of a kind and that
  /// moves no line to another row.
  mutating func append(joining block: Block) {
    if let joined = last?.joined(with: block) {
      self[count - 1] = joined
    } else {
      append(block)
    }
  }
}
