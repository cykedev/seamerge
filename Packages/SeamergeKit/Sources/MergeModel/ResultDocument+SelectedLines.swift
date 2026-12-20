public import Foundation

extension ResultDocument {
  /// The lines of `role` that the segment of a block takes, if it takes them only in part,
  /// counted from the first line of `role` in the block; `nil` if it takes all of them or none.
  ///
  /// Inputs that share a toggle share its lines.
  ///
  /// - Precondition: `block` belongs to the session, and `role` takes part in it.
  public func takenLines(of role: Role, in block: Block) -> IndexSet? {
    let segment = segments[index(of: block)]
    let toggle = SegmentTexts.toggle(for: role, among: toggles(in: block))
    return segment.takenLines[toggle.roles[0]]
  }

  /// Whether the segments of the blocks in `selection` take every one of the selected lines of
  /// `role` already, so that the lines can only be taken out.
  ///
  /// Lines of blocks that are unchanged, and lines that `role` does not have in a block, do not
  /// count; without any other lines, nothing is taken.
  ///
  /// - Parameter selection: Lines of `role` by block, each counted from the first line of
  ///   `role` in the block.
  /// - Precondition: The blocks belong to the session, and `role` takes part in them.
  public func takesAllLines(_ selection: [Block: IndexSet], of role: Role) -> Bool {
    var hasLines = false
    for (block, selected) in selection {
      guard let lines = choosableLines(selected, of: role, in: block) else { continue }
      hasLines = true
      let index = index(of: block)
      let segment = segments[index]
      let toggle = SegmentTexts.toggle(for: role, among: toggles(in: block))
      guard segment.state != .open, segment.sources.contains(role) else { return false }
      let taken =
        segment.takenLines[toggle.roles[0]] ?? IndexSet(0..<lineCount(of: role, in: block))
      guard taken.contains(integersIn: lines) else { return false }
    }
    return hasLines
  }

  /// Whether ``planRemovingLines(_:of:)`` would change anything, told without making the text
  /// of any block: a selected line is taken in a block that may give it up.
  ///
  /// A block may give up its lines unless they are the last it takes and it is no conflict.
  ///
  /// - Parameter selection: Lines of `role` by block, each counted from the first line of
  ///   `role` in the block.
  /// - Precondition: The blocks belong to the session, and `role` takes part in them.
  public func canRemoveLines(_ selection: [Block: IndexSet], of role: Role) -> Bool {
    selection.contains { block, selected in
      guard let lines = choosableLines(selected, of: role, in: block) else { return false }
      let segment = segments[index(of: block)]
      let toggles = toggles(in: block)
      let toggle = SegmentTexts.toggle(for: role, among: toggles)
      let switchedOn = SegmentTexts.toggles(switchedOnBy: segment.sources, among: toggles)
      guard segment.state != .open, switchedOn.contains(toggle) else { return false }
      let taken =
        segment.takenLines[toggle.roles[0]] ?? IndexSet(0..<lineCount(of: role, in: block))
      guard !taken.intersection(lines).isEmpty else { return false }
      return !taken.subtracting(lines).isEmpty || switchedOn.count > 1
        || block.kind == .conflict
    }
  }

  /// The number of lines of `role` that the segment of a block takes: some, all, or none while
  /// the toggle of `role` is off or the block is an open conflict.
  ///
  /// - Precondition: `block` belongs to the session, and `role` takes part in it.
  public func takenLineCount(of role: Role, in block: Block) -> Int {
    let segment = segments[index(of: block)]
    let toggle = SegmentTexts.toggle(for: role, among: toggles(in: block))
    guard segment.state != .open, Set(segment.sources).isSuperset(of: toggle.roles) else {
      return 0
    }
    return segment.takenLines[toggle.roles[0]]?.count ?? lineCount(of: role, in: block)
  }

  /// The plan that takes the selected lines of `role` into their blocks, in addition to what the
  /// blocks take, as a single step.
  ///
  /// The lines of a toggle follow each other in their order in the input, whichever was taken
  /// first. A toggle that was off is switched on with only the selected lines and comes after
  /// the toggles that are on, as switching it on would put it; once every line of a toggle is
  /// taken, it is simply on. Each block is chosen afterwards: an open conflict is resolved, and
  /// text edited by hand gives way to the lines taken.
  ///
  /// Lines of unchanged blocks, and lines that `role` does not have in a block, are left alone.
  ///
  /// - Parameter selection: Lines of `role` by block, each counted from the first line of
  ///   `role` in the block.
  /// - Precondition: The blocks belong to the session, and `role` takes part in them.
  public func planUsingLines(_ selection: [Block: IndexSet], of role: Role) -> EditPlan {
    var decisions: [Int: Segment] = [:]
    for (block, selected) in selection {
      guard let lines = choosableLines(selected, of: role, in: block) else { continue }
      let index = index(of: block)
      let segment = segments[index]
      let toggle = SegmentTexts.toggle(for: role, among: toggles(in: block))
      let key = toggle.roles[0]
      let lineCount = lineCount(of: role, in: block)
      var switchedOn = SegmentTexts.toggles(
        switchedOnBy: segment.sources, among: toggles(in: block))
      var takenLines = segment.takenLines
      var taken = lines
      if switchedOn.contains(toggle) {
        taken.formUnion(takenLines[key] ?? IndexSet(0..<lineCount))
      } else {
        switchedOn = Self.switchingOn(toggle, after: switchedOn)
      }
      takenLines[key] = taken.count == lineCount ? nil : taken
      decisions[index] = Self.chosenSegment(switchedOn, takenLines: takenLines)
    }
    return planRewriting(decisions)
  }

  /// The plan that takes the selected lines of `role` out of their blocks, as a single step.
  ///
  /// A toggle that loses its last line is switched off; a conflict that takes nothing else is
  /// then open again, while in any other block the last toggle stays as it is. Each block that
  /// changes is chosen afterwards, so text edited by hand gives way to the lines left.
  ///
  /// Lines that a block does not take are left alone, as are lines of unchanged blocks.
  ///
  /// - Parameter selection: Lines of `role` by block, each counted from the first line of
  ///   `role` in the block.
  /// - Precondition: The blocks belong to the session, and `role` takes part in them.
  public func planRemovingLines(_ selection: [Block: IndexSet], of role: Role) -> EditPlan {
    var decisions: [Int: Segment] = [:]
    for (block, selected) in selection {
      guard let lines = choosableLines(selected, of: role, in: block) else { continue }
      let index = index(of: block)
      let segment = segments[index]
      let toggle = SegmentTexts.toggle(for: role, among: toggles(in: block))
      let key = toggle.roles[0]
      var switchedOn = SegmentTexts.toggles(
        switchedOnBy: segment.sources, among: toggles(in: block))
      guard segment.state != .open, let position = switchedOn.firstIndex(of: toggle) else {
        continue
      }
      let taken = segment.takenLines[key] ?? IndexSet(0..<lineCount(of: role, in: block))
      let left = taken.subtracting(lines)
      guard left != taken else { continue }
      var takenLines = segment.takenLines
      takenLines[key] = left
      if left.isEmpty {
        switchedOn.remove(at: position)
        takenLines[key] = nil
        if switchedOn.isEmpty {
          guard block.kind == .conflict else { continue }
          decisions[index] = Segment(state: .open)
          continue
        }
      }
      decisions[index] = Self.chosenSegment(switchedOn, takenLines: takenLines)
    }
    return planRewriting(decisions)
  }

  /// The number of lines `role` has in `block`.
  private func lineCount(of role: Role, in block: Block) -> Int {
    block.lines(in: role).count
  }

  /// The lines of `selected` that a segment can take of `role` in `block`, or `nil` if there are
  /// none: the block is unchanged, or `role` has none of the lines.
  private func choosableLines(_ selected: IndexSet, of role: Role, in block: Block) -> IndexSet? {
    guard block.kind != .unchanged else { return nil }
    let lines = selected.intersection(IndexSet(0..<lineCount(of: role, in: block)))
    return lines.isEmpty ? nil : lines
  }
}
