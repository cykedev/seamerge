import Foundation
import MergeModel
import RandomTestSupport
import Testing
import TextBasics

/// Taking over the text of the result file that another app changed: only what differs is
/// replaced, and only the blocks where it does count as edited.
///
/// In ``MergeFixture/nineBlocks()``, every block is a line; blocks 3 and 7 are conflicts.
struct FileTextTests {
  /// The nine blocks with block 3 decided for A and block 7 for B.
  private static func decided() async throws -> ResultBuffer {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    buffer.perform(buffer.document.planChoosing([.a], in: buffer.blocks[3]))
    buffer.perform(buffer.document.planChoosing([.b], in: buffer.blocks[7]))
    try #require(buffer.text == "u0\nA1\nu2\nA3\nu4\nB5\nu6\nY7\nu8\n")
    return buffer
  }

  /// The numbers of the blocks edited by hand.
  private static func editedBlocks(of buffer: ResultBuffer) -> [Int] {
    buffer.blocks.filter { buffer.document.segment(for: $0).state == .edited }.map(\.id)
  }

  @Test func onlyTheBlocksOfChangedLinesAreEdited() async throws {
    var buffer = try await Self.decided()
    let before = buffer.document.segments

    try buffer.takeOver("u0\nA1\n  u2\nA3\nu4\nB5;\nu6\nY7\nu8\n")

    #expect(buffer.text == "u0\nA1\n  u2\nA3\nu4\nB5;\nu6\nY7\nu8\n")
    #expect(Self.editedBlocks(of: buffer) == [2, 5])
    for index in [0, 1, 3, 4, 6, 7, 8] {
      #expect(buffer.document.segments[index] == before[index])
    }
    buffer.checkInvariants()
    buffer.undo()
    #expect(buffer.document.segments == before)
  }

  @Test func sameTextIsNoStep() async throws {
    let buffer = try await Self.decided()
    #expect(try buffer.document.planTakingOver(buffer.text, replacing: buffer.text).plan.isEmpty)
  }

  /// Every line is the same, so the format of the result alone decides how the lines end.
  @Test func textWithOtherLineEndingsIsNoStep() async throws {
    let buffer = try await Self.decided()
    let text = buffer.text.replacing("\n", with: "\r\n")
    let takeover = try buffer.document.planTakingOver(text, replacing: buffer.text)
    #expect(takeover.plan.isEmpty && takeover.changeCount == 0)
  }

  /// An open conflict is resolved and takes nothing: nobody knows which of the lines that the file
  /// has in its place are its own, so they belong to the block after it, as if typed there.
  @Test(arguments: ["", "mine\n", "<<<<<<< b\nB3\n=======\nA3\n>>>>>>> a\n"])
  func linesInPlaceOfAnOpenConflictBelongToTheBlockAfterIt(lines: String) async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    let before = buffer.document.segments

    try buffer.takeOver("u0\nA1\nu2\n\(lines)u4\nB5\nu6\nu8\n")

    #expect(buffer.text == "u0\nA1\nu2\n\(lines)u4\nB5\nu6\nu8\n")
    #expect(buffer.text(of: buffer.blocks[3]).isEmpty)
    #expect(buffer.text(of: buffer.blocks[4]) == "\(lines)u4\n")
    #expect(Self.editedBlocks(of: buffer) == (lines.isEmpty ? [] : [4]))
    #expect(buffer.document.openConflictCount == 0)
    for index in [0, 1, 2, 5, 6, 8] {
      #expect(buffer.document.segments[index] == before[index])
    }
    buffer.undo()
    #expect(buffer.document.segments == before)
    #expect(buffer.document.openConflictCount == 2)
  }

  /// A decision about a conflict that was open as the file was taken over adds the lines of the
  /// decision and takes none away, wherever the file changed.
  @Test(arguments: [
    // The line before the conflict, and the one after it, alone and with lines in its place.
    "u0\nA1\n  u2\nu4\nB5\nu6\nu8\n", "u0\nA1\nu2\n  u4\nB5\nu6\nu8\n",
    "u0\nA1\n  u2\nmine\nu4\nB5\nu6\nu8\n", "u0\nA1\nu2\nmine\n  u4\nB5\nu6\nu8\n",
    // Every line, as after a formatter that indents otherwise.
    "  u0\n  A1\n  u2\n  A3\n  u4\n  B5\n  u6\n  Y7\n  u8\n",
  ])
  func decisionAfterwardsTakesNoLineOfTheFileAway(fileText: String) async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    try buffer.takeOver(fileText)

    for (block, line) in [(3, "B3\n"), (7, "Y7\n")] {
      buffer.perform(buffer.document.planChoosing([.b], in: buffer.blocks[block]))
      let range = buffer.document.range(of: buffer.blocks[block])
      #expect(buffer.text(of: buffer.blocks[block]) == line)
      var rest = buffer.text
      rest.replaceUTF16Range(range, with: "")
      #expect(rest == fileText)
      buffer.checkInvariants()
      buffer.undo()
      #expect(buffer.text == fileText)
    }
  }

  /// Lines that changed together belong to an unchanged block among theirs, so that deciding a
  /// conflict beside it anew leaves them.
  @Test func linesOfSeveralBlocksBelongToTheUnchangedOne() async throws {
    var buffer = try await Self.decided()

    try buffer.takeOver("u0\nA1\nu2\n  A3\n  u4\nB5\nu6\nY7\nu8\n")

    #expect(buffer.text(of: buffer.blocks[3]).isEmpty)
    #expect(buffer.text(of: buffer.blocks[4]) == "  A3\n  u4\n")
    buffer.perform(buffer.document.planChoosing([.b], in: buffer.blocks[3]))
    #expect(buffer.text == "u0\nA1\nu2\nB3\n  A3\n  u4\nB5\nu6\nY7\nu8\n")
  }

  /// A merge of files whose first line is the conflict, as long files of everyday work.
  private static func conflictInTheFirstLine() async throws -> ResultBuffer {
    let rest = (2...200).map { "line \($0)\n" }.joined()
    let session = try await merge(base: "one\n" + rest, a: "A 1\n" + rest, b: "B 1\n" + rest)
    try #require(session.blocks.map(\.kind) == [.conflict, .unchanged])
    return ResultBuffer(session)
  }

  /// What a file holds after it was empty belongs to an unchanged block, not to the conflict that
  /// comes first, also if the conflict was decided meanwhile.
  ///
  /// The file may be empty for a while, as while a slow command writes it, and a reload then takes
  /// the whole result away.
  @Test(arguments: [nil, Role.b, .a])
  func textAfterAnEmptyFileBelongsToAnUnchangedBlock(decision: Role?) async throws {
    var buffer = try await Self.conflictInTheFirstLine()
    let fileText = "B 1\n" + (2...200).map { "line \($0)\n" }.joined()

    try buffer.takeOver("")
    #expect(buffer.text.isEmpty)
    if let decision {
      buffer.perform(buffer.document.planChoosing([decision], in: buffer.blocks[0]))
    }
    try buffer.takeOver(fileText)
    #expect(buffer.text == fileText)

    buffer.perform(buffer.document.planChoosing([], in: buffer.blocks[0]))
    #expect(buffer.text.hasSuffix((2...200).map { "line \($0)\n" }.joined()))
    buffer.perform(buffer.document.planChoosing([.b], in: buffer.blocks[0]))
    #expect(buffer.text.hasSuffix((2...200).map { "line \($0)\n" }.joined()))
    buffer.checkInvariants()
  }

  /// The same holds where a second conflict, decided as the file has it, keeps its lines: the
  /// first one alone has text in the place of the others.
  @Test func textAfterAnEmptyFileBelongsToAnUnchangedBlockBesideTwoDecidedConflicts() async throws {
    let rest = (2...200).map { "line \($0)\n" }.joined()
    func text(_ side: String) -> String { "\(side) 1\n\(rest)\(side) 201\n\(rest)" }
    var buffer = try await ResultBuffer(merge(base: text("O"), a: text("A"), b: text("B")))
    try #require(
      buffer.blocks.map(\.kind) == [.conflict, .unchanged, .conflict, .unchanged])

    for fileText in [
      "B 1\n\(rest)A 201\n\(rest)", "A 1\n\(rest)B 201\n\(rest)",
    ] {
      try buffer.takeOver("")
      for index in [0, 2] {
        buffer.perform(buffer.document.planChoosing([.b], in: buffer.blocks[index]))
      }
      try buffer.takeOver(fileText)
      #expect(buffer.text == fileText)

      for index in [0, 2] {
        #expect(["", "B 1\n", "B 201\n"].contains(buffer.text(of: buffer.blocks[index])))
      }
      buffer.checkInvariants()
    }
  }

  /// A changed line of a decided conflict stays with it, wherever other blocks have text.
  @Test func changedLineOfADecidedConflictStaysWithIt() async throws {
    var buffer = try await Self.decided()

    try buffer.takeOver("u0\nA1\nu2\n  A3\nu4\nB5\nu6\nY7\nu8\n")

    #expect(buffer.text(of: buffer.blocks[3]) == "  A3\n")
    #expect(Self.editedBlocks(of: buffer) == [3])
  }

  /// Without a base, no block is unchanged: the lines that both sides share take the place of
  /// one.
  @Test func linesOfSeveralBlocksBelongToSharedLinesWithoutABase() async throws {
    var buffer = try await ResultBuffer(merge(base: nil, a: "A1\ns2\n", b: "B1\ns2\n"))
    try #require(buffer.blocks.map(\.kind) == [.conflict, .changedInBoth])
    buffer.perform(buffer.document.planChoosing([.a], in: buffer.blocks[0]))

    try buffer.takeOver("  A1\n  s2\n")

    #expect(buffer.segmentTexts == ["", "  A1\n  s2\n"])
  }

  /// A merge of nothing but a conflict has no other block for the text.
  @Test func textBelongsToTheConflictOfAMergeWithoutOtherBlocks() async throws {
    var buffer = try await ResultBuffer(merge(base: nil, a: "A1\n", b: "B1\n"))
    try #require(buffer.blocks.map(\.kind) == [.conflict])

    try buffer.takeOver("mine\n")

    #expect(buffer.segmentTexts == ["mine\n"])
  }

  /// The pane lays out its text once for every replacement, so a file with thousands of changed
  /// lines makes no more than some hundreds of them; the blocks are none the less exact.
  @Test func manyChangesAreMadeInFewReplacements() async throws {
    let lines = (1...6000).map { "line \($0)\n" }
    let sideLines = lines.enumerated().map { $0 == 4000 ? "side\n" : $1 }
    var buffer = try await ResultBuffer(
      merge(base: lines.joined(), a: sideLines.joined(), b: lines.joined()))
    let before = buffer.document.segments
    let fileText = sideLines.enumerated().map { $0 % 4 == 1 ? "  \($1)" : $1 }.joined()

    let takeover = try buffer.document.planTakingOver(fileText, replacing: buffer.text)
    #expect(takeover.changeCount == 1500)
    #expect(takeover.plan.replacements.count <= 500)

    buffer.perform(takeover.plan)
    #expect(buffer.text == fileText)
    #expect(buffer.document.segments.map(\.state) == [.edited, .auto, .edited])
    #expect(buffer.segmentTexts[1] == "side\n")
    buffer.undo()
    #expect(buffer.document.segments == before)
  }

  /// The end of a file may gain or lose its line break, also together with lines after it.
  @Test(arguments: [
    ("x\ny\n", "x\ny"), ("x\ny", "x\ny\n"), ("x\ny", "x\r\ny\r\n"), ("x\ny", "x\ny\nz\n"),
    ("x\ny\nz\n", "x\ny"), ("x\ny\n", ""), ("", "x"), ("x\ry\r", "x\r\ny"), ("x\ry\r", "x\n\n"),
    ("y\n\n", "x\r\r"),
  ])
  func lastLineEndsAsInTheFile(text: String, fileText: String) async throws {
    var buffer = try await ResultBuffer(merge(base: text, a: text, b: text))
    guard !buffer.blocks.isEmpty else { return }

    try buffer.takeOver(fileText)

    #expect(try Self.written(buffer.text) == Self.written(fileText))
    buffer.checkInvariants()
  }

  /// The bytes of a result file with `text`.
  private static func written(_ text: String) throws -> Data {
    try ResultFormat(encoding: .utf8, writesByteOrderMark: false, lineEnding: .lf).encode(text)
  }

  @Test func randomFileTextsAreTakenOverAndUndone() async throws {
    let seed: UInt64 = 118
    var generator = SplitMix64(seed: seed)
    for round in 0..<3_000 {
      let input = RandomMergeInput(using: &generator)
      var buffer = try await ResultBuffer(input.session(mode: .exact, strategy: .optimal))
      // Without a block, no text belongs to the merge.
      guard !buffer.blocks.isEmpty else { continue }
      for _ in 0..<Int.random(in: 0...4, using: &generator) {
        let block = buffer.blocks[Int.random(in: 0..<buffer.blocks.count, using: &generator)]
        switch Int.random(in: 0..<4, using: &generator) {
        case 0: buffer.perform(buffer.document.planChoosing([.a], in: block))
        case 1: buffer.perform(buffer.document.planChoosing([.b, .a], in: block))
        case 2: buffer.perform(buffer.document.planChoosing([], in: block))
        default:
          let length = buffer.text.utf16.count
          let start = Int.random(in: 0...length, using: &generator)
          buffer.type("t\n", replacing: start..<min(start + 2, length))
        }
      }
      // Now and then another app empties the file first, and the user goes on meanwhile.
      let startText = buffer.text
      if Int.random(in: 0..<4, using: &generator) == 0 {
        try buffer.takeOver("")
        if Bool.random(using: &generator) {
          let block = buffer.blocks[Int.random(in: 0..<buffer.blocks.count, using: &generator)]
          buffer.perform(buffer.document.planChoosing([.b], in: block))
        }
      }
      let before = (text: buffer.text, segments: buffer.document.segments)
      let fileText = Self.edited(startText, using: &generator)
      let context = Comment(
        rawValue: "seed \(seed), round \(round), \(input), \(before) to \([fileText])")

      let stepCount = buffer.undoStack.count
      try buffer.takeOver(fileText)
      guard buffer.checkInvariants(context) else { return }
      try #require(try Self.written(buffer.text) == Self.written(fileText), context)
      if !(before.text + fileText).unicodeScalars.contains("\r") {
        try #require(buffer.text == fileText, context)
      }
      try #require(buffer.document.openConflictCount == 0, context)
      let after = (text: buffer.text, segments: buffer.document.segments)
      // A block that is not edited has the text and the decision it had.
      for index in before.segments.indices
      where after.segments[index].state != .edited && before.segments[index].state != .open {
        try #require(after.segments[index] == before.segments[index], context)
      }

      // A decision changes its own block alone, and takes away nothing of the file where a
      // conflict was open or the result was empty, unless the merge is nothing but conflicts.
      let isAllConflicts = buffer.blocks.allSatisfy { $0.kind == .conflict }
      let wasEmpty = before.text.isEmpty
      let decided = Int.random(in: 0..<buffer.blocks.count, using: &generator)
      let block = buffer.blocks[decided]
      try #require(
        isAllConflicts || block.kind != .conflict || buffer.text(of: block).isEmpty
          || !wasEmpty && before.segments[decided].state != .open, context)
      let others = Self.split(buffer.text, around: buffer.document.range(of: block))
      let decision = buffer.document.planChoosing(
        Bool.random(using: &generator) ? [.b] : [.a], in: block)
      if !decision.isEmpty {
        buffer.perform(decision)
        let othersAfter = Self.split(buffer.text, around: buffer.document.range(of: block))
        try #require(Self.isSame(othersAfter, others), context)
        buffer.undo()
        try #require(buffer.text == after.text, context)
      }

      guard buffer.undoStack.count > stepCount else { continue }
      buffer.undo()
      try #require(buffer.undoStack.count == stepCount, context)
      try #require(buffer.text == before.text, context)
      try #require(buffer.document.segments == before.segments, context)
      buffer.redo()
      try #require(buffer.text == after.text, context)
      try #require(buffer.document.segments == after.segments, context)
    }
  }

  /// The text before and after `range`.
  private static func split(
    _ text: String, around range: Range<Int>
  ) -> (before: String, after: String) {
    (
      text.utf16Substring(0..<range.lowerBound),
      text.utf16Substring(range.upperBound..<text.utf16.count)
    )
  }

  /// Whether the text around a block is the same, but for the line ending that comes to follow
  /// the last line of an input, or goes, as text after it does.
  private static func isSame(
    _ first: (before: String, after: String), _ second: (before: String, after: String)
  ) -> Bool {
    func isSame(_ first: String, _ second: String) -> Bool {
      first == second
        || ["\n", "\r\n", "\r"].contains { first + $0 == second || second + $0 == first }
    }
    return isSame(first.before, second.before) && isSame(first.after, second.after)
  }

  /// `text` as another app may leave it: up to three lines changed, added or removed, and often
  /// with other line endings, also of several kinds.
  private static func edited(_ text: String, using generator: inout SplitMix64) -> String {
    var lines = text.split(omittingEmptySubsequences: false) { $0.isNewline }.map(String.init)
    for _ in 0..<Int.random(in: 0...3, using: &generator) {
      let position = Int.random(in: 0..<lines.count, using: &generator)
      switch Int.random(in: 0..<3, using: &generator) {
      case 0: lines[position] = "  " + lines[position]
      case 1: lines.insert("l1", at: position)
      default:
        if lines.count > 1 {
          lines.remove(at: position)
        }
      }
    }
    let kinds = [["\n"], ["\r\n"], ["\r"], ["\n", "\r\n", "\r"]]
    let lineEndings = kinds.randomElement(using: &generator)
    return lines.dropLast().map { line in
      line + (lineEndings?.randomElement(using: &generator) ?? "\n")
    }.joined() + (lines.last ?? "")
  }
}

extension ResultBuffer {
  /// Takes over `fileText`, the text of the result file, as one step of undo.
  fileprivate mutating func takeOver(_ fileText: String) throws {
    perform(try document.planTakingOver(fileText, replacing: text).plan)
  }
}
