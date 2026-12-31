import MergeModel
import Testing

/// What a draft says about edited lines: at once, once the user leaves the place, and after a
/// comparison of the whole files.
struct ComparisonDraftComparisonTests {
  @Test func aLineLosesItsColorAsSoonAsItIsEqual() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\ntwa\nthree\n")
    #expect(panes.changedRows == [1..<2])

    panes.replace(from: (row: 1, column: 2), to: (row: 1, column: 3), with: "o")
    #expect(panes.changedRows.isEmpty)
    #expect(panes.draft.blocks.count == 1)

    panes.type("X", at: (row: 1, column: 0))
    #expect(panes.changedRows == [1..<2])
  }

  @Test func anEditTakenBackLosesItsColorToo() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\ntwo\n")
    let edit = panes.type("\n", at: (row: 0, column: 1))
    #expect(panes.changedRows == [0..<2])

    panes.takeBack(try #require(edit.step))

    #expect(panes.changedRows.isEmpty)
    #expect(panes.draft.blocks.count == 1)
  }

  @Test func equalLinesOnOtherRowsWaitUntilTheUserLeaves() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\nX\nfour\n")
    #expect(panes.rowsOfB == ["one", "X", nil, "four"])

    panes.replace(from: (row: 1, column: 0), to: (row: 1, column: 1), with: "three")
    #expect(panes.rowsOfB == ["one", "three", nil, "four"])
    #expect(panes.changedRows == [1..<3])

    panes.lineUp()
    #expect(panes.rowsOfB == ["one", nil, "three", "four"])
    #expect(panes.changedRows == [1..<2])
    #expect(panes.draft.hasUncomparedEdits)
  }

  @Test func liningUpReachesTheEqualLinesAroundAnEdit() async throws {
    let old = "a\nb\nc\nd\ne\n"
    var panes = try await DraftPanes(old, "a\nx\ny\nz\ne\n")

    // The lines below come to match the lines above those they are next to.
    panes.replace(from: (row: 1, column: 0), to: (row: 2, column: 1), with: "c\nd")
    #expect(panes.rowsOfB == ["a", "c", "d", "z", "e"])
    panes.lineUp()

    #expect(panes.rowsOfB == ["a", nil, "c", "d", "z", "e"])
    #expect(panes.rowsOfA == ["a", "b", "c", "d", nil, "e"])
  }

  @Test func theComparisonModeDecidesWhatIsEqual() async throws {
    for mode in ComparisonMode.allCases {
      var panes = try await DraftPanes("one two\n", "x\r\n", mode: mode)

      panes.replace(from: (row: 0, column: 0), to: (row: 0, column: 1), with: "one  two")

      let isEqual = mode == .ignoreWhitespaceAmount || mode == .ignoreAllWhitespace
      #expect(panes.changedRows.isEmpty == isEqual, "\(mode)")
    }
  }

  @Test func ignoreRulesDecideWhatIsEqual() async throws {
    let rule = IgnoreRule(name: "Number", pattern: #"# \d+"#)
    var panes = try await DraftPanes(
      "one\nbuild # 1\nthree\n", "one\nbuilt # 2\nthree\n", ignoring: [rule])
    #expect(panes.changedRows == [1..<2])

    panes.replace(from: (row: 1, column: 4), to: (row: 1, column: 5), with: "d")
    #expect(panes.changedRows.isEmpty)

    // A line that the rule matches entirely counts on neither side.
    panes.type("\n# 7", at: (row: 1, column: 9))
    #expect(panes.rowsOfA == ["one", "build # 1", nil, "three"])
    #expect(panes.changedRows.isEmpty)
    try await panes.compare()
    #expect(panes.rowsOfA == ["one", "build # 1", nil, "three"])
    #expect(panes.changedRows.isEmpty)
  }

  @Test func aFileWithCarriageReturnsComparesAsWhenOpened() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\rtwa\r")
    #expect(panes.changedRows == [1..<2])

    panes.replace(from: (row: 1, column: 2), to: (row: 1, column: 3), with: "o")

    #expect(panes.changedRows.isEmpty)
    #expect(panes.text(on: .b) == "one\rtwo\r")
  }

  @Test func moreLinesThanTheLimitCountAsChanged() async throws {
    let few = (0..<2_000).map { "line \($0)\n" }
    let many = few + ["line 2000\n"]
    for (lines, isCompared) in [(few, true), (many, false)] {
      var panes = try await DraftPanes(lines.joined(), "first\nx\n")
      panes.replace(
        from: (row: 0, column: 0), to: (row: 1, column: 1),
        with: lines.dropFirst().joined().dropLast().description)
      // All lines but the first are there, each a row further up than its partner.
      #expect(panes.changedRows == [0..<lines.count])

      panes.lineUp()
      #expect(panes.changedRows == [0..<(isCompared ? 1 : lines.count)])

      try await panes.compare()
      #expect(panes.changedRows == [0..<1])
    }
  }

  @Test func aComparisonOfAnEarlierTextIsNotTaken() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\n")
    #expect(!panes.draft.hasUncomparedEdits)
    panes.type("t", at: (row: 1, column: 0))
    let early = try await panes.draft.compared()
    let edit = panes.type("w", at: (row: 1, column: 1))
    let rows = panes.rowsOfB

    let tookEarly = panes.adopt(early)
    #expect(!tookEarly)
    #expect(panes.rowsOfB == rows)
    #expect(panes.draft.hasUncomparedEdits)

    // The same text again is another version: the edits in between may have moved rows.
    panes.takeBack(try #require(edit.step))
    let tookEarlyAgain = panes.adopt(early)
    #expect(!tookEarlyAgain)
    try await panes.compare()
    #expect(!panes.draft.hasUncomparedEdits)
  }

  @Test func aComparisonOfAnotherDraftIsNotTaken() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\n")
    var other = panes
    panes.type("t", at: (row: 1, column: 0))
    other.type("t", at: (row: 1, column: 0))

    let tookOther = panes.adopt(try await other.draft.compared())
    #expect(!tookOther)
  }

  @Test func liningUpLeavesAComparisonUnderWayValid() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\nx\n")
    panes.replace(from: (row: 1, column: 0), to: (row: 1, column: 1), with: "three")
    let comparison = try await panes.draft.compared()

    panes.lineUp()

    let tookComparison = panes.adopt(comparison)
    #expect(tookComparison)
    #expect(panes.rowsOfB == ["one", nil, "three"])
  }

  @Test func movesStayUntilAnEditTouchesThem() async throws {
    let moved = "a line long enough to count as moved\n"
    var panes = try await DraftPanes(
      moved + "one\ntwo\nthree\n", "one\ntwo\nthree\n" + moved)
    #expect(panes.draft.moves.count == 1)
    let row = try #require(panes.rowsOfB.firstIndex(of: "two"))

    panes.type("\nnew", at: (row: row, column: 3))
    let move = try #require(panes.draft.moves.first)
    let destination = panes.draft.blocks[move.destination.block]
    #expect(move.destination.lines == 4..<5)
    #expect(destination.b == 4..<5 && destination.a.isEmpty)
    panes.lineUp()
    #expect(panes.draft.moves.count == 1)

    let end = panes.draft.rows(of: panes.draft.blocks[move.destination.block]).lowerBound
    panes.type("X", at: (row: end, column: 0))
    #expect(panes.draft.moves.isEmpty)
  }

  @Test func emptyLastLinesNextToEachOtherAreEqual() async throws {
    var panes = try await DraftPanes("one", "one")

    panes.type("\n", at: (row: 0, column: 3), on: .a)
    #expect(panes.changedRows == [0..<1])
    panes.type("\n", at: (row: 0, column: 3), on: .b)

    #expect(panes.rowsOfA == ["one", ""])
    #expect(panes.rowsOfB == ["one", ""])
    #expect(panes.changedRows.isEmpty)
  }

  @Test func aPlaceInTheEmptyLastLineOutlivesTheLine() async throws {
    for adopts in [false, true] {
      var panes = try await DraftPanes("one\ntwo", "one\ntwo")
      let place = panes.type("\n", at: (row: 1, column: 3)).insertionPoint
      #expect(panes.draft.place(of: place, on: .b) == (2, 0))

      if adopts {
        try await panes.compare()
      } else {
        panes.lineUp()
      }

      #expect(panes.rowsOfB == ["one", "two"])
      #expect(panes.draft.place(of: place, on: .b) == (1, 3))
      _ = panes.draft.delete(place..<place, .forward, on: .b)
      panes.type("X", at: place)
      #expect(panes.text(on: .b) == "one\ntwoX\n")
    }
  }

  @Test func theEmptyLastLineBecomesTheFreeRowThere() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\ntwo")
    let place = panes.type("\n", at: (row: 1, column: 3)).insertionPoint
    panes.lineUp()
    #expect(panes.rowsOfB == ["one", "two", nil])

    #expect(panes.draft.place(of: place, on: .b) == (2, 0))
    panes.type("three", at: place)

    #expect(panes.text(on: .b) == "one\ntwo\nthree\n")
    #expect(panes.changedRows.isEmpty)
  }

  @Test func anEmptyLineBehindALineThatEndsInCRIsEqualAtOnce() async throws {
    // The lines between them differ, so that the CR and the LF come together.
    var panes = try await DraftPanes(
      "q\na\rX\n\nz\n", "q\nb\rc\nd\nz\n", mode: .ignoreLineEndings)

    panes.replace(from: (row: 1, column: 0), to: (row: 3, column: 1), with: "a\nY\n")

    #expect(panes.rowsOfB == ["q", "a", "Y", "", "z"])
    #expect(panes.changedRows == [2..<3])
  }

  @Test func linesReadAsTheTextIsAfterUndo() async throws {
    // Without its first line, B has no LF, so that every CR ends a line; with it, none does.
    let file = "a\r\nb\rc\r"
    var panes = try await DraftPanes(file, file)
    let step = try #require(
      panes.replace(from: (row: 0, column: 0), to: (row: 1, column: 0), with: "").step)
    #expect(panes.linesOfB == ["b", "c"])
    try await panes.compare()

    panes.takeBack(step)

    #expect(panes.text(on: .b) == file)
    #expect(panes.linesOfB == ["a", "b\u{240D}c"])
    #expect(panes.changedRows.isEmpty)
    panes.lineUp()
    #expect(panes.changedRows.isEmpty)
  }
}
