import Foundation
import MergeModel
import RandomTestSupport
import Testing

/// How often random edits of a draft met the cases that only some inputs have.
struct DraftCoverage: CustomStringConvertible {
  var edits = 0
  var editsOnFreeRows = 0
  var editsOfALastLineWithoutEnding = 0
  var editsInMixedFiles = 0
  var editsAtHeldPlaces = 0
  var otherReadings = 0
  var filesInUTF8Instead = 0
  var liningsUp = 0
  var rowsLinedUp = 0
  var comparisons = 0
  var joinedSteps = 0
  var emptySteps = 0
  var stepsUndone = 0
  var stepsRedone = 0

  var description: String {
    "edits \(edits), on free rows \(editsOnFreeRows), of a last line without ending "
      + "\(editsOfALastLineWithoutEnding), in mixed files \(editsInMixedFiles), at held places "
      + "\(editsAtHeldPlaces), reading CR otherwise \(otherReadings), in UTF-8 instead "
      + "\(filesInUTF8Instead), lined up \(liningsUp) moving rows \(rowsLinedUp), compared "
      + "\(comparisons), joined steps \(joinedSteps), empty \(emptySteps), undone \(stepsUndone), "
      + "redone \(stepsRedone)"
  }
}

/// A draft under random edits, undo, redo and comparisons, with the text that each of them leads
/// to, and the checks after every step.
struct DraftTrial {
  /// A step of undo or redo with the text before and after it.
  private struct Entry {
    var step: ComparisonDraft.Step
    var before: ExpectedText
    var after: ExpectedText

    /// Where the insertion point stood before the edit.
    var placeBefore: ComparisonDraft.Position

    /// Where the insertion point stood after the edit.
    var placeAfter: ComparisonDraft.Position
  }

  private let input: RandomComparisonInput
  private let session: Session
  private var panes: DraftPanes
  private var expected: Session.Inputs<ExpectedText>

  /// The last places that the draft gave on each side, the latest at the end; edits since may have
  /// changed the text there.
  private var held: Session.Inputs<[ComparisonDraft.Position]>
  private var undoStack: [Entry] = []
  private var redoStack: [Entry] = []
  private var log: String
  private(set) var coverage: DraftCoverage

  /// Opens `input`; `name` tells it from others in a failure.
  init(_ input: RandomComparisonInput, named name: String, coverage: DraftCoverage) async throws {
    self.input = input
    self.coverage = coverage
    session = try await input.session()
    panes = DraftPanes(session)
    expected = Session.Inputs(a: ExpectedText(session, .a), b: ExpectedText(session, .b))
    held = Session.Inputs(
      a: [panes.draft.position(atRow: 0, column: 0, on: .a)],
      b: [panes.draft.position(atRow: 0, column: 0, on: .b)])
    log = "\(name): \(input)"
  }

  /// What a failure shows.
  private var context: Comment { "\(log)" }

  /// Edits, takes an edit back or does it again, and now and then leaves the place or compares the
  /// files.
  mutating func takeRandomStep(using generator: inout SplitMix64) async throws {
    switch Int.random(in: 0..<10, using: &generator) {
    case 0 where !undoStack.isEmpty, 1 where !undoStack.isEmpty:
      try undo()
    case 2 where !redoStack.isEmpty, 3 where !redoStack.isEmpty:
      try redo()
    default:
      try edit(using: &generator)
    }
    if Int.random(in: 0..<4, using: &generator) == 0 {
      try lineUp()
    }
    if Int.random(in: 0..<4, using: &generator) == 0 {
      try await compare()
    }
  }

  /// Takes every edit back, which gives the files as they were, and does every edit again.
  mutating func undoAndRedoEverything() throws {
    for file in files where file.encoding == .utf8 {
      coverage.filesInUTF8Instead +=
        session.inputs.values.contains { $0.label == file.label && $0.encoding != .utf8 } ? 1 : 0
    }
    while !redoStack.isEmpty { try redo() }
    let edited = files.map(\.bytes)
    while !undoStack.isEmpty { try undo() }
    #expect(files.map(\.bytes) == session.inputs.values.map(\.bytes), context)
    while !redoStack.isEmpty { try redo() }
    #expect(files.map(\.bytes) == edited, context)
  }

  /// The files of both sides as they stand.
  private var files: [SourceFile] { Side.allCases.map(panes.draft.file(on:)) }

  private mutating func edit(using generator: inout SplitMix64) throws {
    let side: Side = Int.random(in: 0..<4, using: &generator) == 0 ? .a : .b
    let before = expected[side]
    let edit: ComparisonDraft.Edit
    let start: RandomEdit.Place
    var staysInItsLine = false
    if Int.random(in: 0..<6, using: &generator) == 0,
      let position = held[side].randomElement(using: &generator)
    {
      let place = panes.draft.place(of: position, on: side)
      let text = ["h", "\n", "h\n"].randomElement(using: &generator) ?? "h"
      let action = RandomEdit(
        typing: text, atRow: place.row, column: place.column, in: panes, on: side)
      log += "\n\(action) on \(side), held as \(position)"
      start = action.insertionPoint
      edit = panes.type(text, at: position, on: side)
      expect(on: side) { action.carryOut(on: &$0) }
      coverage.editsAtHeldPlaces += 1
    } else {
      let action = RandomEdit(in: panes, on: side, using: &generator)
      log += "\n\(action) on \(side)"
      coverage.count(action, in: panes, on: side)
      start = action.insertionPoint
      edit = action.carryOut(on: &panes, side: side)
      expect(on: side) { action.carryOut(on: &$0) }
      staysInItsLine =
        action.staysInItsLine && !before.hasLineWithoutBytes
        && before.breaksAtCR == expected[side].breaksAtCR
    }
    try check(edit, on: side)
    if staysInItsLine {
      let changes = edit.changes.rows
      #expect((side == .a ? changes.b : changes.a).isEmpty, context)
      #expect((side == .a ? changes.a : changes.b).allSatisfy { $0.rows.count == 1 }, context)
    }
    coverage.otherReadings += before.breaksAtCR != expected[side].breaksAtCR ? 1 : 0

    guard let step = edit.step else {
      #expect(before.bytes == expected[side].bytes, context)
      return
    }
    #expect(!step.isEmpty, context)
    redoStack = []
    let placeBefore: ComparisonDraft.Position =
      start.isFree
      ? .freeRow(above: start.linesAbove) : .line(start.linesAbove, column: start.column)
    if let last = undoStack.last, Int.random(in: 0..<2, using: &generator) == 0,
      let joined = last.step.coalesced(with: step)
    {
      coverage.joinedSteps += 1
      undoStack.removeLast()
      if joined.isEmpty {
        #expect(last.before.bytes == expected[side].bytes, context)
        coverage.emptySteps += 1
      } else {
        undoStack.append(
          Entry(
            step: joined, before: last.before, after: expected[side],
            placeBefore: last.placeBefore, placeAfter: edit.insertionPoint))
      }
    } else {
      undoStack.append(
        Entry(
          step: step, before: before, after: expected[side], placeBefore: placeBefore,
          placeAfter: edit.insertionPoint))
    }
  }

  private mutating func undo() throws {
    guard var entry = undoStack.popLast() else { return }
    log += "\nundo on \(entry.step.side)"
    let side = entry.step.side
    let reading = expected[side].breaksAtCR
    let undone = panes.takeBack(entry.step)
    expect(on: side) {
      $0 = entry.before
      // Only the insertion point keeps an empty line behind the last line ending.
      if entry.placeBefore != .line($0.lines.count - 1, column: 0) { $0.dropLineWithoutBytes() }
    }
    try check(undone, on: side)
    checkPlace(undone.insertionPoint, isStillAt: entry.placeBefore, on: side)
    coverage.stepsUndone += 1
    coverage.otherReadings += reading != expected[side].breaksAtCR ? 1 : 0
    entry.step = try #require(undone.step, context)
    redoStack.append(entry)
  }

  private mutating func redo() throws {
    guard var entry = redoStack.popLast() else { return }
    log += "\nredo on \(entry.step.side)"
    let side = entry.step.side
    let redone = panes.takeBack(entry.step)
    expect(on: side) { $0 = entry.after }
    try check(redone, on: side)
    checkPlace(redone.insertionPoint, isStillAt: entry.placeAfter, on: side)
    coverage.stepsRedone += 1
    entry.step = try #require(redone.step, context)
    undoStack.append(entry)
  }

  private mutating func lineUp() throws {
    log += "\nline up"
    let rows = panes.rowsOfB
    panes.lineUp()
    coverage.liningsUp += 1
    coverage.rowsLinedUp += rows == panes.rowsOfB ? 0 : 1
    expected.a.dropLineWithoutBytes()
    expected.b.dropLineWithoutBytes()
    try check()
  }

  private mutating func compare() async throws {
    log += "\ncompare"
    try await panes.compare()
    expected.a.dropLineWithoutBytes()
    expected.b.dropLineWithoutBytes()
    let fresh = try await Session.diff(
      old: SourceFile(bytes: expected.a.bytes, label: ""),
      new: SourceFile(bytes: expected.b.bytes, label: ""), mode: input.mode, ignoring: input.rules)
    // An encoding without a mark may be recognized as another one after an edit; the draft knows
    // the file's.
    if fresh.inputs.values.map(\.text) == files.map(\.text) {
      #expect(panes.draft.blocks == fresh.blocks, context)
      #expect(panes.draft.moves == fresh.moves, context)
      coverage.comparisons += 1
    }
    try check()
  }

  private mutating func expect(on side: Side, _ change: (inout ExpectedText) -> Void) {
    switch side {
    case .a: change(&expected.a)
    case .b: change(&expected.b)
    }
  }

  /// Checks everything after `edit` of `side`, whose insertion point the window holds from then on.
  private mutating func check(_ edit: ComparisonDraft.Edit, on side: Side) throws {
    switch side {
    case .a: held.a = held.a.suffix(2) + [edit.insertionPoint]
    case .b: held.b = held.b.suffix(2) + [edit.insertionPoint]
    }
    try check()
    checkPlace(edit.insertionPoint, on: side)
    checkEditedRows(edit)
  }

  /// Checks the text of both sides byte for byte, the rows of the panes and the blocks.
  private func check() throws {
    for side in Side.allCases {
      #expect(panes.draft.file(on: side).bytes == expected[side].bytes, context)
      #expect(panes.lines(on: side) == expected[side].shownLines, context)
    }
    checkRows()
    try checkBlocks()
    checkHeldPlaces()
  }

  /// Checks that the panes, which change only the rows the draft names, show what it says.
  private func checkRows() {
    for side in Side.allCases {
      #expect(panes.rows(on: side) == panes.rowsOfDraft(on: side), context)
      #expect(panes.lines(on: side) == panes.linesOfDraft(on: side), context)
    }
    #expect(
      !zip(panes.rowsOfA, panes.rowsOfB).contains { $0 == nil && $1 == nil }, context)
  }

  /// Checks that the blocks cover both files and tell the truth: with the lines of A in unchanged
  /// blocks and those of B in changed ones, they make the text of B.
  private func checkBlocks() throws {
    let draft = panes.draft
    var next = (a: 0, b: 0)
    var madeOfBoth: [String] = []
    let (a, b) = (expected.a, expected.b)
    for (index, block) in draft.blocks.enumerated() {
      #expect(block.id == index, context)
      #expect(!block.a.isEmpty || !block.b.isEmpty, context)
      #expect(block.a.lowerBound == next.a && block.b.lowerBound == next.b, context)
      next = (block.a.upperBound, block.b.upperBound)
      try #require(next.a <= a.lines.count && next.b <= b.lines.count, context)
      let standsAlone = block.a.isEmpty || block.b.isEmpty
      if block.kind == .unchanged, !standsAlone {
        #expect(block.a.count == block.b.count, context)
        madeOfBoth += a.comparedLines(block.a, by: session)
      } else {
        if block.kind == .unchanged {
          // Only lines the rules match entirely stand alone, and one that holds no byte.
          let lines =
            a.comparedLines(block.a, by: session) + b.comparedLines(block.b, by: session)
          #expect(lines.allSatisfy { $0.isEmpty || $0.hasPrefix("\u{0}") }, context)
        }
        madeOfBoth += b.comparedLines(block.b, by: session)
      }
    }
    #expect(next == (a.lines.count, b.lines.count), context)
    #expect(madeOfBoth == b.comparedLines(0..<b.lines.count, by: session), context)
  }

  /// Checks that lines next to each other on the rows that `edit` changed count as unchanged as
  /// soon as they are equal.
  private func checkEditedRows(_ edit: ComparisonDraft.Edit) {
    let draft = panes.draft
    for change in edit.changes.rows.a + edit.changes.rows.b {
      for row in change.newRows {
        guard let a = draft.line(atRow: row, on: .a), let b = draft.line(atRow: row, on: .b)
        else { continue }
        let block = draft.blocks.first { draft.rows(of: $0).contains(row) }
        let lines = [expected.a.lines[a], expected.b.lines[b]]
        // The comparison that ignores line endings counts CRLF and the end of a text as different.
        let differInCRLFAtTheEnd =
          session.options.mode == .ignoreLineEndings
          && lines.contains { $0.suffix(2) == [0x0D, 0x0A] }
          && lines.contains { !$0.isEmpty && $0.last != 0x0D && $0.last != 0x0A }
        let areEqual =
          !differInCRLFAtTheEnd
          && expected.a.comparedLines(a..<a + 1, by: session)
            == expected.b.comparedLines(b..<b + 1, by: session)
        #expect((block?.kind == .unchanged) == areEqual, "row \(row), \(context)")
      }
    }
  }

  /// Checks that the insertion point is a place that the pane shows, that the place leads back to
  /// it, and that it lies in no character that the user sees as one.
  private func checkPlace(
    _ position: ComparisonDraft.Position, on side: Side
  ) {
    let place = panes.draft.place(of: position, on: side)
    let rows = panes.rows(on: side)
    guard !rows.isEmpty else {
      #expect(place == (0, 0), context)
      return
    }
    guard rows.indices.contains(place.row) else {
      Issue.record("Row \(place.row) is no row, \(context)")
      return
    }
    #expect(place.column <= (rows[place.row] ?? "").utf16.count, context)
    #expect(
      panes.draft.position(atRow: place.row, column: place.column, on: side) == position,
      context)
    if case .line(let line, let column) = position {
      checkIsBetweenCharacters(column, ofLine: line, on: side)
    }
  }

  /// Checks that no character that the user sees as one spans `column` of `line`.
  private func checkIsBetweenCharacters(_ column: Int, ofLine line: Int, on side: Side) {
    let text = expected[side].text(ofLine: line)
    let index = text.utf16.index(text.startIndex, offsetBy: column)
    #expect(String.Index(index, within: text) != nil, "column \(column), \(context)")
  }

  /// Checks that undo or redo gave the place `expected`, where the insertion point stood at the same
  /// text before.
  private func checkPlace(
    _ position: ComparisonDraft.Position, isStillAt expected: ComparisonDraft.Position,
    on side: Side
  ) {
    let text = self.expected[side]
    /// The text before and behind the place: a free row that came or went is no text.
    func offset(of position: ComparisonDraft.Position) -> Int {
      switch position {
      case .freeRow(let line):
        return text.lines.prefix(line).reduce(0) { $0 + $1.count }
      case .line(let line, let column):
        let content = text.text(ofLine: line)
        var index = content.utf16.index(content.startIndex, offsetBy: column)
        if String.Index(index, within: content) == nil { index = content.index(after: index) }
        return offset(of: .freeRow(above: line)) + content.utf8[..<index].count
      }
    }
    if case .freeRow(let line) = position, offset(of: expected) != offset(of: position) {
      // The end of the text stands for a free row that is there now.
      #expect(line == text.lines.count && expected == endOfText(on: side), context)
    } else if case .freeRow(let line) = expected, offset(of: expected) != offset(of: position) {
      // An empty line behind the last line ending counted above the free row, and is gone.
      #expect(line >= text.lines.count && position == endOfText(on: side), context)
    } else {
      #expect(offset(of: position) == offset(of: expected), context)
    }
  }

  /// The end of the last line of `side`.
  private func endOfText(on side: Side) -> ComparisonDraft.Position {
    let text = expected[side]
    guard let last = text.lines.indices.last else { return .freeRow(above: 0) }
    return .line(last, column: text.text(ofLine: last).utf16.count)
  }

  /// Checks that the places that the draft gave last lead to rows that the panes show, whatever
  /// happened since.
  private func checkHeldPlaces() {
    for (side, position) in held.a.map({ (Side.a, $0) }) + held.b.map({ (Side.b, $0) }) {
      let place = panes.draft.place(of: position, on: side)
      let rows = panes.rows(on: side)
      guard rows.indices.contains(place.row) else {
        #expect(rows.isEmpty && place == (0, 0), context)
        continue
      }
      #expect(place.column <= (rows[place.row] ?? "").utf16.count, context)
      if let line = panes.draft.line(atRow: place.row, on: side) {
        checkIsBetweenCharacters(place.column, ofLine: line, on: side)
      }
    }
  }
}

extension DraftCoverage {
  /// Counts `edit`, about to be made in `panes`.
  mutating func count(_ edit: RandomEdit, in panes: DraftPanes, on side: Side) {
    edits += 1
    let rows = panes.rows(on: side)
    if rows.isEmpty || rows[edit.start.row] == nil { editsOnFreeRows += 1 }
    let file = panes.draft.file(on: side)
    if edit.end.row == rows.count - 1, let last = file.text?.unicodeScalars.last,
      last != "\n", last != "\r"
    {
      editsOfALastLineWithoutEnding += 1
    }
    let text = (file.text ?? "").replacing("\r\n", with: "\u{1}")
    if ["\u{1}", "\n", "\r"].count(where: { text.contains($0) }) > 1 { editsInMixedFiles += 1 }
  }
}
