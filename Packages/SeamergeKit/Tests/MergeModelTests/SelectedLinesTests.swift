import Foundation
import MergeModel
import Testing

/// Taking some lines of a version into a block, and how the other commands treat such a choice.
struct SelectedLinesTests {
  /// A conflict of five lines on each side between two unchanged lines.
  static let importsBase = "top\nimport a\nimport b\nimport c\nimport d\nimport e\nend\n"
  static let importsA = "top\nimport a1\nimport b1\nimport c1\nimport d1\nimport e1\nend\n"
  static let importsB = "top\nimport a2\nimport b2\nimport c2\nimport d2\nimport e2\nend\n"

  @Test func someLinesOfASideChooseTheBlockWithJustThoseLines() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)

    buffer.perform(buffer.document.planUsingLines([conflict: [1, 3]], of: .b))

    #expect(buffer.text(of: conflict) == "import b2\nimport d2\n")
    let segment = buffer.document.segment(for: conflict)
    #expect(segment.state == .chosen)
    #expect(segment.sources == [.b])
    #expect(buffer.document.takenLines(of: .b, in: conflict) == [1, 3])
    #expect(buffer.document.takenLines(of: .a, in: conflict) == nil)
    #expect(buffer.document.openConflictCount == 0)
    buffer.checkInvariants()
  }

  @Test func linesOfTheBaseAndOfASideCanBeTakenAlike() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)

    buffer.perform(buffer.document.planUsingLines([conflict: [2]], of: .base))
    #expect(buffer.text(of: conflict) == "import c\n")
    #expect(buffer.document.segment(for: conflict).sources == [.base])

    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))
    #expect(buffer.text(of: conflict) == "import c\nimport a1\n")
    #expect(buffer.document.lineOrigins(of: buffer.text).map(\.roles) == [[.base], [.a]])
  }

  @Test func sidesFollowEachOtherInTheOrderTheirLinesWereFirstTaken() async throws {
    var bThenA = try await Self.imports()
    let conflict = try Self.conflict(in: bThenA)
    let start = bThenA.document.range(of: conflict).lowerBound
    bThenA.perform(bThenA.document.planUsingLines([conflict: [1, 3]], of: .b))
    bThenA.perform(bThenA.document.planUsingLines([conflict: [0]], of: .a))

    #expect(bThenA.text(of: conflict) == "import b2\nimport d2\nimport a1\n")
    let origins = bThenA.document.lineOrigins(of: bThenA.text)
    #expect(origins.map(\.roles) == [[.b], [.b], [.a]])
    #expect(origins.map(\.range.lowerBound) == [start, start + 10, start + 20])
    #expect(bThenA.document.segment(for: conflict).sources == [.b, .a])

    var aThenB = try await Self.imports()
    aThenB.perform(aThenB.document.planUsingLines([conflict: [0]], of: .a))
    aThenB.perform(aThenB.document.planUsingLines([conflict: [1, 3]], of: .b))

    #expect(aThenB.text(of: conflict) == "import a1\nimport b2\nimport d2\n")
    #expect(aThenB.document.lineOrigins(of: aThenB.text).map(\.roles) == [[.a], [.b], [.b]])
  }

  @Test func lineTakenLaterGoesToItsPlaceAmongTheLinesOfItsSide() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [3]], of: .b))
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))

    buffer.perform(buffer.document.planUsingLines([conflict: [1]], of: .b))

    #expect(buffer.text(of: conflict) == "import b2\nimport d2\nimport a1\n")
    #expect(buffer.document.takenLines(of: .b, in: conflict) == [1, 3])
  }

  @Test func takingEveryLineOfASideIsTakingTheSide() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [0, 1]], of: .b))

    buffer.perform(buffer.document.planUsingLines([conflict: [2, 3, 4]], of: .b))

    #expect(buffer.document.takenLines(of: .b, in: conflict) == nil)
    #expect(buffer.document.planChoosing([.b], in: conflict).isEmpty)
  }

  @Test func sidesThatShareAToggleShareItsLines() async throws {
    let session = try await merge(base: Self.importsBase, a: Self.importsA, b: Self.importsA)
    var buffer = ResultBuffer(session)
    let changed = try #require(buffer.blocks.first { $0.kind == .changedInBoth })

    #expect(buffer.document.takesAllLines([changed: [4]], of: .b))
    buffer.perform(buffer.document.planRemovingLines([changed: [0, 1, 2, 3]], of: .b))

    #expect(buffer.text(of: changed) == "import e1\n")
    #expect(buffer.document.segment(for: changed).sources == [.a, .b])
    #expect(buffer.document.takenLines(of: .a, in: changed) == [4])
    #expect(buffer.document.takenLines(of: .b, in: changed) == [4])
    #expect(buffer.document.segment(for: changed).state == .chosen)
  }

  @Test func someLinesOfABlockThatOnlyOneSideChangedCanBeTaken() async throws {
    let session = try await merge(base: Self.importsBase, a: Self.importsBase, b: Self.importsB)
    var buffer = ResultBuffer(session)
    let changed = try #require(buffer.blocks.first { $0.kind == .changedInB })

    buffer.perform(buffer.document.planUsingLines([changed: [1]], of: .base))
    buffer.perform(buffer.document.planRemovingLines([changed: [1]], of: .b))

    #expect(buffer.text(of: changed) == "import a2\nimport c2\nimport d2\nimport e2\nimport b\n")
    #expect(buffer.document.segment(for: changed).state == .chosen)
    #expect(buffer.document.takenLines(of: .b, in: changed) == [0, 2, 3, 4])
    #expect(buffer.document.takenLines(of: .base, in: changed) == [1])
  }

  @Test func toggleOfASideTakenInPartTakesAllItsLinesAndKeepsItsPlace() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [1]], of: .b))
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))

    buffer.perform(buffer.document.planToggling(.b, in: conflict))

    #expect(
      buffer.text(of: conflict)
        == "import a2\nimport b2\nimport c2\nimport d2\nimport e2\nimport a1\n")
    #expect(buffer.document.takenLines(of: .b, in: conflict) == nil)
    #expect(buffer.document.takenLines(of: .a, in: conflict) == [0])

    buffer.perform(buffer.document.planToggling(.b, in: conflict))
    #expect(buffer.text(of: conflict) == "import a1\n")

    buffer.undo()
    buffer.undo()
    #expect(buffer.text(of: conflict) == "import b2\nimport a1\n")
    #expect(buffer.document.takenLines(of: .b, in: conflict) == [1])
  }

  @Test func switchingOnAnotherToggleKeepsTheLinesTaken() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))

    buffer.perform(buffer.document.planToggling(.b, in: conflict))

    #expect(
      buffer.text(of: conflict)
        == "import a1\nimport a2\nimport b2\nimport c2\nimport d2\nimport e2\n")
    #expect(buffer.document.takenLines(of: .a, in: conflict) == [0])
  }

  @Test func choosingSourcesReplacesEveryChoiceOfLines() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))
    #expect(!buffer.document.planChoosing([.a], in: conflict).isEmpty)

    buffer.perform(buffer.document.planChoosing([.a, .b], in: conflict))

    #expect(buffer.document.takenLines(of: .a, in: conflict) == nil)
    #expect(buffer.document.segment(for: conflict).sources == [.a, .b])

    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .b))
    buffer.perform(buffer.document.planResolvingOpenConflicts(with: [.a]))
    #expect(buffer.document.takenLines(of: .b, in: conflict) == nil)
  }

  @Test func typingEditsTheBlockAndKeepsTheLinesTakenOnShow() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [1]], of: .b))
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))
    let start = buffer.document.range(of: conflict).lowerBound

    buffer.type("// ", at: start)

    let segment = buffer.document.segment(for: conflict)
    #expect(segment.state == .edited)
    #expect(buffer.document.takenLines(of: .b, in: conflict) == [1])
    #expect(buffer.document.lineOrigins(of: buffer.text).map(\.roles) == [[], [.a]])

    buffer.perform(buffer.document.planToggling(.a, in: conflict))
    #expect(
      buffer.text(of: conflict)
        == "import b2\nimport a1\nimport b1\nimport c1\nimport d1\nimport e1\n")
    buffer.undo()
    #expect(buffer.text(of: conflict) == "// import b2\nimport a1\n")
  }

  @Test func resettingDiscardsTheLinesTaken() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [1]], of: .b))
    #expect(buffer.document.canReset(conflict))

    buffer.perform(buffer.document.planResetting(conflict))
    #expect(buffer.document.segment(for: conflict).state == .open)
    #expect(buffer.document.takenLines(of: .b, in: conflict) == nil)

    buffer.undo()
    buffer.perform(buffer.document.planResettingConflicts())
    #expect(buffer.document.segment(for: conflict).state == .open)
    #expect(buffer.text == buffer.document.initialText)

    buffer.undo()
    buffer.perform(buffer.document.planResettingAll())
    #expect(!buffer.document.canResetAll)
    buffer.undo()
    #expect(buffer.text(of: conflict) == "import b2\n")
    buffer.redo()
    #expect(buffer.text == buffer.document.initialText)
  }

  @Test func takingLinesIsASingleStepThatUndoesAndRedoes() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    let loaded = buffer.text
    buffer.perform(buffer.document.planUsingLines([conflict: [1, 2]], of: .b))
    let taken = buffer.text

    buffer.undo()
    #expect(buffer.text == loaded)
    #expect(buffer.document.segment(for: conflict).state == .open)

    buffer.redo()
    #expect(buffer.text == taken)
    #expect(buffer.document.takenLines(of: .b, in: conflict) == [1, 2])
    buffer.checkInvariants()
  }

  @Test func removingLinesTakesThemOutAndTheLastOneReopensTheConflict() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [1, 3]], of: .b))
    #expect(buffer.document.takesAllLines([conflict: [1]], of: .b))
    #expect(!buffer.document.takesAllLines([conflict: [1, 2]], of: .b))

    buffer.perform(buffer.document.planRemovingLines([conflict: [1]], of: .b))
    #expect(buffer.text(of: conflict) == "import d2\n")

    buffer.perform(buffer.document.planRemovingLines([conflict: [3]], of: .b))
    #expect(buffer.document.segment(for: conflict).state == .open)
    #expect(buffer.text == buffer.document.initialText)
  }

  @Test func removingLinesOfAWholeSideLeavesTheOthers() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    buffer.perform(buffer.document.planChoosing([.a, .b], in: conflict))
    #expect(buffer.document.takesAllLines([conflict: [0, 4]], of: .a))

    buffer.perform(buffer.document.planRemovingLines([conflict: [0, 1, 2, 3, 4]], of: .a))

    #expect(buffer.document.segment(for: conflict).sources == [.b])
    #expect(buffer.document.takenLines(of: .b, in: conflict) == nil)
  }

  @Test func theLastLinesOfABlockThatIsNoConflictCannotBeTakenOut() async throws {
    let session = try await merge(base: Self.importsBase, a: Self.importsBase, b: Self.importsB)
    let document = ResultDocument(session: session)
    let changed = try #require(document.session.blocks.first { $0.kind == .changedInB })

    #expect(document.planRemovingLines([changed: [0, 1, 2, 3, 4]], of: .b).isEmpty)
    #expect(!document.planRemovingLines([changed: [0]], of: .b).isEmpty)
  }

  @Test func countAndEffectOfTakingLinesOutAreToldWithoutAPlan() async throws {
    var buffer = try await Self.imports()
    let conflict = try Self.conflict(in: buffer)
    #expect(buffer.document.takenLineCount(of: .b, in: conflict) == 0)
    #expect(!buffer.document.canRemoveLines([conflict: [1]], of: .b))

    buffer.perform(buffer.document.planUsingLines([conflict: [1, 3]], of: .b))
    #expect(buffer.document.takenLineCount(of: .b, in: conflict) == 2)
    #expect(buffer.document.canRemoveLines([conflict: [1, 3]], of: .b))
    #expect(!buffer.document.canRemoveLines([conflict: [0]], of: .b))

    buffer.perform(buffer.document.planToggling(.b, in: conflict))
    #expect(buffer.document.takenLineCount(of: .b, in: conflict) == 5)

    let session = try await merge(base: Self.importsBase, a: Self.importsBase, b: Self.importsB)
    let changed = ResultDocument(session: session)
    let block = try #require(changed.session.blocks.first { $0.kind == .changedInB })
    #expect(!changed.canRemoveLines([block: [0, 1, 2, 3, 4]], of: .b))
    #expect(changed.canRemoveLines([block: [0]], of: .b))
  }

  @Test func linesOutsideAChangedBlockOrItsLinesAreLeftAlone() async throws {
    let document = try await ResultDocument(session: Self.imports().document.session)
    let blocks = document.session.blocks
    let unchanged = try #require(blocks.first { $0.kind == .unchanged })
    let conflict = try #require(blocks.first { $0.kind == .conflict })

    #expect(document.planUsingLines([unchanged: [0]], of: .a).isEmpty)
    #expect(document.planUsingLines([conflict: [7]], of: .a).isEmpty)
    #expect(document.planUsingLines([conflict: []], of: .a).isEmpty)
    #expect(!document.takesAllLines([unchanged: [0]], of: .a))
    #expect(document.planRemovingLines([conflict: [0]], of: .a).isEmpty)

    let removal = try await merge(
      base: Self.importsBase, a: "top\nend\n", b: Self.importsB)
    let removing = ResultDocument(session: removal)
    let removed = try #require(removing.session.blocks.first { $0.kind == .conflict })
    #expect(removing.planUsingLines([removed: [0]], of: .a).isEmpty)
    #expect(!removing.planUsingLines([removed: [0]], of: .b).isEmpty)
  }

  @Test func linesOfSeveralBlocksAreTakenInOneStep() async throws {
    let session = try await merge(
      base: "1\nx\n2\n3\n4\ny\n5\n", a: "1\nxa\n2\n3\n4\nya\n5\n", b: "1\nxb\n2\n3\n4\nyb\n5\n")
    var buffer = ResultBuffer(session)
    let conflicts = buffer.blocks.filter { $0.kind == .conflict }
    try #require(conflicts.count == 2)

    buffer.perform(
      buffer.document.planUsingLines([conflicts[0]: [0], conflicts[1]: [0]], of: .a))

    #expect(buffer.text == "1\nxa\n2\n3\n4\nya\n5\n")
    #expect(buffer.undoStack.count == 1)
    #expect(buffer.document.openConflictCount == 0)
  }

  @Test func lastLineOfAFileGetsALineEndingWhenLinesFollowIt() async throws {
    let session = try await merge(base: "top\nx", a: "top\ny\nz", b: "top\nw")
    var buffer = ResultBuffer(session)
    let conflict = try #require(buffer.blocks.first { $0.kind == .conflict })

    buffer.perform(buffer.document.planUsingLines([conflict: [1]], of: .a))
    #expect(buffer.text == "top\nz")

    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .b))
    #expect(buffer.text == "top\nz\nw")
    #expect(buffer.document.lineOrigins(of: buffer.text).map(\.roles) == [[.a], [.b]])
    buffer.checkInvariants()
  }

  /// The five lines of B in the conflict of the import lists.
  static let fiveLinesOfB = "import a2\nimport b2\nimport c2\nimport d2\nimport e2\n"

  /// The merge of the three import lists.
  static func imports() async throws -> ResultBuffer {
    ResultBuffer(try await merge(base: importsBase, a: importsA, b: importsB))
  }

  /// The conflict of the merge in `buffer`, which the test expects to be the only one.
  static func conflict(in buffer: ResultBuffer) throws -> Block {
    let conflicts = buffer.blocks.filter { $0.kind == .conflict }
    try #require(conflicts.count == 1)
    return conflicts[0]
  }
}
