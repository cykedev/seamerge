import Foundation
import MergeModel
import Testing

/// Typing and deleting in one side of a comparison: what becomes of its text and of the rows.
struct ComparisonDraftEditingTests {
  @Test func typingInALineChangesItsRowAlone() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\ntwo\nthree\n")

    let edit = panes.type("X", at: (row: 1, column: 1))

    #expect(panes.rowsOfB == ["one", "tXwo", "three"])
    #expect(edit.changes.rows.a.isEmpty)
    #expect(edit.changes.rows.b.map(\.rows) == [1..<2])
    #expect(edit.insertionPoint == .line(1, column: 2))
    #expect(panes.text(on: .b) == "one\ntXwo\nthree\n")
  }

  @Test func theFirstCharacterMakesTheFirstFreeRowALine() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\nfour\n")
    #expect(panes.rowsOfB == ["one", nil, nil, "four"])

    let edit = panes.type("t", at: (row: 2, column: 0))

    #expect(panes.rowsOfB == ["one", "t", nil, "four"])
    #expect(edit.changes.rows.a.isEmpty)
    #expect(edit.changes.rows.b.map(\.rows) == [1..<2])
    #expect(edit.insertionPoint == .line(1, column: 1))
    #expect(panes.text(on: .b) == "one\nt\nfour\n")
  }

  @Test func aLineBreakTakesTheFreeRowBelow() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\ntwotwo\nfour\n")
    #expect(panes.rowsOfB == ["one", "twotwo", nil, "four"])

    let edit = panes.type("\n", at: (row: 1, column: 3))

    #expect(panes.rowsOfB == ["one", "two", "two", "four"])
    #expect(panes.rowsOfA == ["one", "two", "three", "four"])
    #expect(edit.changes.rows.a.isEmpty)
    #expect(edit.insertionPoint == .line(2, column: 0))
  }

  @Test func aLineBreakWithoutAFreeRowAddsARowOnBothSides() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\ntwo\nthree\n")

    let edit = panes.type("\n", at: (row: 1, column: 3))

    #expect(panes.rowsOfB == ["one", "two", "", "three"])
    #expect(panes.rowsOfA == ["one", "two", nil, "three"])
    #expect(edit.changes.rows.a.map(\.newRows) == [2..<3])
    #expect(edit.changes.lines.b.map(\.newRows) == [2..<3])
    #expect(edit.changes.lines.a.isEmpty)
    #expect(edit.insertionPoint == .line(2, column: 0))
  }

  @Test func aLineBreakAtTheStartOfALineKeepsTheLineNextToItsPartner() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\ntwo\n")

    let edit = panes.type("\n", at: (row: 1, column: 0))

    #expect(panes.rowsOfB == ["one", "", "two"])
    #expect(panes.rowsOfA == ["one", nil, "two"])
    #expect(edit.insertionPoint == .line(2, column: 0))
  }

  @Test func aLineBreakOnAFreeRowMakesItAnEmptyLineAndGoesOn() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\nfour\n")

    let first = panes.type("\n", at: (row: 1, column: 0))
    #expect(panes.rowsOfB == ["one", "", nil, "four"])
    #expect(first.insertionPoint == .freeRow(above: 2))

    let second = panes.type("\n", at: (row: 2, column: 0))
    #expect(panes.rowsOfB == ["one", "", "", "four"])
    #expect(second.insertionPoint == .line(3, column: 0))
    #expect(panes.text(on: .b) == "one\n\n\nfour\n")
  }

  @Test func severalLinesFillTheFreeRowsAndAddTheRest() async throws {
    var panes = try await DraftPanes("one\ntwo\nfour\n", "one\nfour\n")

    let edit = panes.type("a\r\nb\rc", at: (row: 1, column: 0))

    #expect(panes.rowsOfB == ["one", "a", "b", "c", "four"])
    #expect(panes.rowsOfA == ["one", "two", nil, nil, "four"])
    #expect(edit.insertionPoint == .line(3, column: 1))
    #expect(panes.text(on: .b) == "one\na\nb\nc\nfour\n")
  }

  @Test func deletingBackwardOnAFreeRowGoesToTheLineAbove() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\nfour\n")

    for row in 1...2 {
      let edit = panes.delete(.backward, at: (row: row, column: 0))
      #expect(edit.insertionPoint == .line(0, column: 3))
      #expect(edit.step == nil)
    }
    #expect(panes.text(on: .b) == "one\nfour\n")
  }

  @Test func deletingForwardOnAFreeRowDoesNothing() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\nfour\n")

    for row in 1...2 {
      let edit = panes.delete(.forward, at: (row: row, column: 0))
      #expect(edit.insertionPoint == .freeRow(above: 1))
      #expect(edit.step == nil)
    }
    #expect(panes.rowsOfB == ["one", nil, nil, "four"])
  }

  @Test func deletingAcrossFreeRowsJoinsTheLinesAroundThem() async throws {
    let panes = try await DraftPanes("one\ntwo\nthree\nfour\n", "one\nfour\n")

    var forward = panes
    let fetching = forward.delete(.forward, at: (row: 0, column: 3))
    var backward = panes
    let joining = backward.delete(.backward, at: (row: 3, column: 0))

    for result in [forward, backward] {
      #expect(result.text(on: .b) == "onefour\n")
      #expect(result.rowsOfB == ["onefour", nil, nil, nil])
      #expect(result.rowsOfA == ["one", "two", "three", "four"])
    }
    #expect(fetching.insertionPoint == .line(0, column: 3))
    #expect(joining.insertionPoint == .line(0, column: 3))
  }

  @Test func deletingAtTheEndsOfTheFileDoesNothing() async throws {
    var panes = try await DraftPanes("zero\none\ntwo\n", "one\n")

    #expect(panes.delete(.backward, at: (row: 0, column: 0)).step == nil)
    #expect(panes.delete(.backward, at: (row: 1, column: 0)).step == nil)
    #expect(panes.delete(.forward, at: (row: 1, column: 3)).step == nil)
    #expect(panes.text(on: .b) == "one\n")
  }

  @Test func rowsBelowJoinedLinesStayWhereTheyAre() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\ntwo\nthree\n")

    panes.delete(.backward, at: (row: 1, column: 0))

    #expect(panes.rowsOfB == ["onetwo", nil, "three"])
    #expect(panes.rowsOfA == ["one", "two", "three"])
  }

  @Test func rowsWithoutALineOnEitherSideGo() async throws {
    var panes = try await DraftPanes("one\nfour\n", "one\ntwo\nthree\nfour\n")

    let edit = panes.replace(from: (row: 0, column: 3), to: (row: 2, column: 5), with: "")

    #expect(panes.rowsOfB == ["one", "four"])
    #expect(panes.rowsOfA == ["one", "four"])
    #expect(edit.changes.rows.a.map(\.rows) == [1..<3])
    #expect(panes.changedRows.isEmpty)
  }

  @Test func aSelectionThatEndsOnFreeRowsLeavesTheLineBreaksBeside() async throws {
    let panes = try await DraftPanes("a\nx\nb\ny\nc\n", "a\nb\nc\n")
    #expect(panes.rowsOfB == ["a", nil, "b", nil, "c"])

    var fromLine = panes
    fromLine.replace(from: (row: 0, column: 1), to: (row: 3, column: 0), with: "")
    #expect(fromLine.text(on: .b) == "a\nc\n")

    var toLine = panes
    toLine.replace(from: (row: 1, column: 0), to: (row: 4, column: 0), with: "")
    #expect(toLine.text(on: .b) == "a\nc\n")

    var betweenFreeRows = panes
    let edit = betweenFreeRows.replace(
      from: (row: 1, column: 0), to: (row: 3, column: 0), with: "")
    #expect(betweenFreeRows.text(on: .b) == "a\nc\n")
    #expect(edit.insertionPoint == .freeRow(above: 1))
  }

  @Test(arguments: [("\n", "\n"), ("\r\n", "\r\n"), ("\r", "\r")])
  func aNewLineEndsAsItsNeighborDoes(ending: String, expected: String) async throws {
    let file = ["one", "two"].map { $0 + ending }.joined()
    var panes = try await DraftPanes(file, file)

    panes.type("\nnew\n", at: (row: 0, column: 3))

    #expect(
      panes.text(on: .b)
        == ["one", "new", "", "two"].map { $0 + expected }.joined())
  }

  @Test func linesKeepTheirOwnEndingsInAFileThatMixesThem() async throws {
    let file = "one\r\ntwo\nthree\r\nfour\n"
    var panes = try await DraftPanes(file, file)

    panes.type("X", at: (row: 1, column: 3))
    panes.type("\nnew", at: (row: 2, column: 5))
    panes.replace(from: (row: 0, column: 3), to: (row: 1, column: 4), with: "")

    #expect(panes.text(on: .b) == "one\r\nthree\r\nnew\r\nfour\n")
  }

  @Test func aCarriageReturnNeverJoinsTheLineFeedOfAnEmptyLine() async throws {
    let file = "one\rtwo\n\nthree\n"
    var panes = try await DraftPanes(file, file, mode: .ignoreLineEndings)

    panes.replace(from: (row: 0, column: 3), to: (row: 1, column: 3), with: "")

    #expect(panes.rowsOfB == ["one", nil, "", "three"])
    #expect(panes.text(on: .b) == "one\r\n\nthree\n")
  }

  @Test func theLastLineEndsAsItDidBefore() async throws {
    let panes = try await DraftPanes("one\ntwo", "one\ntwo")

    var typed = panes
    typed.type("X", at: (row: 1, column: 3))
    #expect(typed.text(on: .b) == "one\ntwoX")

    var broken = panes
    let edit = broken.type("\n", at: (row: 1, column: 3))
    #expect(broken.text(on: .b) == "one\ntwo\n")
    #expect(broken.rowsOfB == ["one", "two", ""])
    #expect(edit.insertionPoint == .line(2, column: 0))
    broken.type("three", at: (row: 2, column: 0))
    #expect(broken.text(on: .b) == "one\ntwo\nthree")

    var removed = panes
    removed.replace(from: (row: 0, column: 3), to: (row: 1, column: 3), with: "")
    #expect(removed.text(on: .b) == "one")
  }

  @Test func aFreeRowBelowALastLineWithoutAnEndingTakesTheLastLine() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one")
    // The lines differ in how they end, so that the free row is below both.
    #expect(panes.rowsOfB == ["one", nil])

    panes.type("two", at: (row: 1, column: 0))

    #expect(panes.text(on: .b) == "one\ntwo")
    #expect(panes.rowsOfB == ["one", "two"])
  }

  @Test func anEmptyFileTakesTheLineEndingOfTheOtherOne() async throws {
    var panes = try await DraftPanes("one\r\ntwo\r\n", "")
    #expect(panes.rowsOfB == [nil, nil])

    panes.type("one", at: (row: 0, column: 0))
    #expect(panes.text(on: .b) == "one\r\n")

    var empty = try await DraftPanes("", "")
    let edit = empty.type("a", at: (row: 0, column: 0))
    #expect(empty.text(on: .b) == "a\n")
    #expect(empty.rowsOfB == ["a"])
    #expect(edit.insertionPoint == .line(0, column: 1))
  }

  @Test func everythingMayGo() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\ntwo\n")

    panes.replace(from: (row: 0, column: 0), to: (row: 1, column: 3), with: "", on: .a)

    #expect(panes.text(on: .a) == "\n")
    #expect(panes.rowsOfA == ["", nil])
    panes.type("one", at: (row: 0, column: 0), on: .a)
    #expect(panes.text(on: .a) == "one\n")
  }

  @Test func positionsLeadToTheirRowsAndBack() async throws {
    let draft = try await DraftPanes("one\ntwo\nthree\n", "one\nthree\n").draft

    for row in 0..<3 where row != 1 {
      let position = draft.position(atRow: row, column: 2, on: .b)
      #expect(draft.place(of: position, on: .b) == (row, 2))
    }
    #expect(draft.position(atRow: 1, column: 0, on: .b) == .freeRow(above: 1))
    #expect(draft.place(of: .freeRow(above: 1), on: .b) == (1, 0))
    // No free row above the last line: the end of the line above.
    #expect(draft.place(of: .freeRow(above: 2), on: .b) == (2, 5))
    #expect(draft.place(of: .freeRow(above: 0), on: .b) == (0, 0))
  }

  @Test(arguments: ["\u{1F600}", "e\u{301}"])
  func aHeldPlaceIsNeverWithinACharacter(character: String) async throws {
    var panes = try await DraftPanes("ab\n", "ab\n")
    let held = ComparisonDraft.Position.line(0, column: 1)
    panes.replace(from: (row: 0, column: 0), to: (row: 0, column: 1), with: character)

    #expect(panes.draft.place(of: held, on: .b) == (0, 2))
    panes.type("x", at: held)
    #expect(panes.text(on: .b) == character + "xb\n")
  }

  @Test func aKeyMayDeleteAnAccentAlone() async throws {
    var panes = try await DraftPanes("e\u{301}b\n", "e\u{301}b\n")

    panes.delete(.backward, at: (row: 0, column: 2))

    #expect(panes.text(on: .b) == "eb\n")
  }

  @Test func everyRangeOfPlacesMayBeEdited() async throws {
    // Places in lines and behind characters that are gone by now stand for the nearest ones.
    let panes = try await DraftPanes("one\ntwo\nthree\n", "one\nthree\n")
    var places: [ComparisonDraft.Position] = (0...3).map { .freeRow(above: $0) }
    places += (0...3).flatMap { line in [0, 3, 9].map { .line(line, column: $0) } }

    for start in places {
      #expect(panes.rowsOfB.indices.contains(panes.draft.place(of: start, on: .b).row))
      for end in places where start <= end {
        var draft = panes.draft
        let edit = draft.replace(start..<end, with: "x", on: .b)
        _ = draft.takeBack(try #require(edit.step))
        #expect(draft.file(on: .b).text == "one\nthree\n", "\(start) to \(end)")
        _ = draft.delete(start..<end, .backward, on: .b)
        _ = draft.delete(start..<end, .forward, on: .b)
      }
    }
  }

  @Test func theFileKeepsItsEncodingAndByteOrderMark() async throws {
    let utf16 = "\u{FEFF}one\ntwo\n".data(using: .utf16LittleEndian) ?? Data()
    var draft = ComparisonDraft(
      try await Session.diff(
        old: SourceFile("one\n"), new: SourceFile(bytes: utf16, label: "new")))

    _ = draft.replace(
      .line(0, column: 0)..<ComparisonDraft.Position.line(0, column: 1), with: "\u{2713}",
      on: .b)

    let expected = "\u{FEFF}\u{2713}ne\ntwo\n".data(using: .utf16LittleEndian)
    #expect(draft.file(on: .b).bytes == expected)
    #expect(draft.file(on: .a).bytes == Data("one\n".utf8))
  }

  @Test func aCharacterTheEncodingLacksMakesTheFileUTF8UntilItIsGone() async throws {
    let text = "\u{201C}w\u{201D}\n"
    let bytes = try #require(text.data(using: .windowsCP1252))
    var draft = ComparisonDraft(
      try await Session.diff(
        old: SourceFile(text), new: SourceFile(bytes: bytes, label: "new")))
    #expect(draft.file(on: .b).encoding == .windows1252)

    let edit = draft.replace(
      .line(0, column: 3)..<ComparisonDraft.Position.line(0, column: 3), with: "\u{2713}",
      on: .b)
    #expect(draft.file(on: .b).encoding == .utf8)
    #expect(draft.file(on: .b).text == "\u{201C}w\u{201D}\u{2713}\n")

    // Another comparison knows the file only in UTF-8, the step knows better.
    var later = ComparisonDraft(
      try await Session.diff(old: draft.file(on: .a), new: draft.file(on: .b)))
    _ = later.takeBack(try #require(edit.step))
    #expect(later.file(on: .b).bytes == bytes)
  }

  @Test func aByteOrderMarkNeverComesToStartAFileWithoutOne() async throws {
    var panes = try await DraftPanes("x\n", "one\n\u{FEFF}two\n")

    panes.type("\u{FEFF}", at: (row: 0, column: 0))
    #expect(panes.text(on: .b) == "one\n\u{FEFF}two\n")
    panes.replace(from: (row: 0, column: 0), to: (row: 1, column: 0), with: "")

    #expect(panes.draft.file(on: .b).bytes == Data("two\n".utf8))
  }

  @Test func charactersThatWouldBreakARowShowAsPictures() async throws {
    var panes = try await DraftPanes("one\n", "one\n")

    let edit = panes.type("\u{2028}", at: (row: 0, column: 1))

    #expect(panes.rowsOfB == ["o\u{2424}ne"])
    #expect(panes.text(on: .b) == "o\u{2028}ne\n")
    #expect(edit.insertionPoint == .line(0, column: 2))
  }
}
