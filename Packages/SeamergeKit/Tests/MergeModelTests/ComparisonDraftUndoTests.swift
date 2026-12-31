import Foundation
import MergeModel
import Testing

/// Taking edits of a comparison back and doing them again.
struct ComparisonDraftUndoTests {
  @Test func typingOnAFreeRowTakenBackFreesTheRow() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\nthree\n")
    let step = try #require(panes.type("two", at: (row: 1, column: 0)).step)

    let undone = panes.takeBack(step)
    #expect(panes.rowsOfB == ["one", nil, "three"])
    #expect(panes.text(on: .b) == "one\nthree\n")
    #expect(undone.insertionPoint == .freeRow(above: 1))

    let redone = panes.takeBack(try #require(undone.step))
    #expect(panes.rowsOfB == ["one", "two", "three"])
    #expect(redone.insertionPoint == .line(1, column: 3))
  }

  @Test func aLineBreakTakenBackTakesTheRowsBack() async throws {
    var panes = try await DraftPanes("one\ntwo\n", "one\ntwo\n")
    let step = try #require(panes.type("\n", at: (row: 0, column: 1)).step)
    #expect(panes.rowsOfA == ["one", nil, "two"])

    let undone = panes.takeBack(step)

    #expect(panes.rowsOfA == ["one", "two"])
    #expect(panes.rowsOfB == ["one", "two"])
    #expect(undone.insertionPoint == .line(0, column: 1))
  }

  @Test func typingThatGoesOnIsOneStep() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\nthree")
    var run: ComparisonDraft.Step?
    var place = (row: 1, column: 0)
    for text in ["t", "w", "o", "\n", "a", "b"] {
      let edit = panes.type(text, at: place)
      let step = try #require(edit.step)
      if let begun = run {
        let joined: ComparisonDraft.Step = try #require(begun.coalesced(with: step))
        run = joined
      } else {
        run = step
      }
      place = panes.draft.place(of: edit.insertionPoint, on: .b)
    }
    #expect(panes.text(on: .b) == "one\ntwo\nabthree")

    let undone = panes.takeBack(try #require(run))
    #expect(panes.text(on: .b) == "one\nthree")
    panes.takeBack(try #require(undone.step))
    #expect(panes.text(on: .b) == "one\ntwo\nabthree")
  }

  @Test func editsFarApartJoinIntoOneStep() async throws {
    let file = (0..<8).map { "line \($0)\n" }.joined()
    var panes = try await DraftPanes(file, file)
    let first = try #require(panes.type("X\n", at: (row: 6, column: 0)).step)
    let second = try #require(panes.type("Y", at: (row: 1, column: 0)).step)
    let third = try #require(
      panes.replace(from: (row: 3, column: 0), to: (row: 6, column: 1), with: "Z").step)
    let edited = panes.text(on: .b)

    let joined = try #require(first.coalesced(with: second)?.coalesced(with: third))
    let undone = panes.takeBack(joined)

    #expect(panes.text(on: .b) == file)
    #expect(panes.rowsOfB == panes.rowsOfDraft(on: .b))
    #expect(undone.changes.rows.b.count > 1)
    panes.takeBack(try #require(undone.step))
    #expect(panes.text(on: .b) == edited)
  }

  @Test func editsOfDifferentSidesDoNotJoin() async throws {
    var panes = try await DraftPanes("one\n", "one\n")
    let onA = try #require(panes.type("X", at: (row: 0, column: 0), on: .a).step)
    let onB = try #require(panes.type("X", at: (row: 0, column: 0), on: .b).step)

    #expect(onA.coalesced(with: onB) == nil)
    #expect(onA.side == .a)
  }

  @Test func aStepAppliesToTheComparisonMadeSince() async throws {
    var panes = try await DraftPanes("one\ntwo", "one\ntwo")
    // The empty last line after the line break is no line of the file.
    let step = try #require(panes.type("\n", at: (row: 1, column: 3)).step)

    var later = DraftPanes(
      try await Session.diff(old: panes.draft.file(on: .a), new: panes.draft.file(on: .b)))
    #expect(later.rowsOfB == ["one", "two"])
    later.takeBack(step)

    #expect(later.text(on: .b) == "one\ntwo")
  }

  @Test func aStepAppliesWhereTheSameTextIsReadAsOtherLines() async throws {
    // In the exact mode, a CR ends a line only in a file without an LF.
    var panes = try await DraftPanes("one\n", "one\rtwo\nthree\r")
    #expect(panes.draft.lineCount(on: .b) == 2)
    let step = try #require(panes.delete(.forward, at: (row: 0, column: 7)).step)
    #expect(panes.text(on: .b) == "one\rtwothree\r")
    #expect(panes.linesOfB == ["one", "twothree"])

    var later = DraftPanes(
      try await Session.diff(old: panes.draft.file(on: .a), new: panes.draft.file(on: .b)))
    #expect(later.linesOfB == ["one", "twothree"])
    let undone = later.takeBack(step)
    #expect(later.text(on: .b) == "one\rtwo\nthree\r")

    later.takeBack(try #require(undone.step))
    #expect(later.text(on: .b) == "one\rtwothree\r")
  }

  @Test func redoOfALineBreakAtTheEndOfTheFileGoesToTheNewLine() async throws {
    var panes = try await DraftPanes("one\ntwo", "one\ntwo")
    let edit = panes.type("\n", at: (row: 1, column: 3))
    #expect(edit.insertionPoint == .line(2, column: 0))

    let undone = panes.takeBack(try #require(edit.step))
    #expect(undone.insertionPoint == .line(1, column: 3))
    #expect(panes.rowsOfB == ["one", "two"])
    let redone = panes.takeBack(try #require(undone.step))

    #expect(redone.insertionPoint == .line(2, column: 0))
    #expect(panes.rowsOfB == ["one", "two", ""])
    panes.type("three", at: redone.insertionPoint)
    #expect(panes.text(on: .b) == "one\ntwo\nthree")
  }

  @Test(arguments: [
    ("a\u{301}", "e\u{301}"), ("\u{1F469}\u{200D}\u{1F4BB}", "\u{1F468}\u{200D}\u{1F4BB}"),
    ("\u{E4}", "\u{124}"),
  ])
  func undoPutsTheInsertionPointBehindAWholeCharacter(old: String, new: String) async throws {
    // The two end in the same bytes, which are only a part of what the user sees as a character.
    let text = "x\(old)y\n"
    var panes = try await DraftPanes(text, text)
    let end = 1 + old.utf16.count
    let edit = panes.replace(from: (row: 0, column: 1), to: (row: 0, column: end), with: new)

    let undone = panes.takeBack(try #require(edit.step))
    #expect(undone.insertionPoint == .line(0, column: end))
    let redone = panes.takeBack(try #require(undone.step))
    #expect(redone.insertionPoint == .line(0, column: 1 + new.utf16.count))
  }

  @Test func typingDeletedInTheSameRunLeavesAnEmptyStep() async throws {
    var panes = try await DraftPanes("one\ntwo\nthree\n", "one\nthree\n")
    let typed = panes.type("x", at: (row: 1, column: 0))
    let deleted = panes.replace(from: (row: 1, column: 0), to: (row: 1, column: 1), with: "")
    let typedAgain = panes.type("two", at: (row: 1, column: 0))
    #expect(try !joined([typed]).isEmpty)
    #expect(try !joined([typed, deleted, typedAgain]).isEmpty)

    let inALine = panes.type("X", at: (row: 0, column: 2))
    let deletedAtOnce = panes.delete(.backward, at: (row: 0, column: 3))
    let run = try joined([inALine, deletedAtOnce])
    #expect(run.isEmpty)
    let undone = panes.takeBack(run)
    #expect(undone.insertionPoint == deletedAtOnce.insertionPoint)
    #expect(undone.changes.rows.b.isEmpty)
  }

  /// The steps of `edits`, one after the other, as one.
  private func joined(_ edits: [ComparisonDraft.Edit]) throws -> ComparisonDraft.Step {
    let steps = edits.compactMap(\.step)
    let first = try #require(steps.first)
    return try #require(
      steps.dropFirst().reduce(Optional(first)) { $0?.coalesced(with: $1) })
  }

  @Test func aJoinedStepRemembersTheEncodingBeforeItsFirstEdit() async throws {
    let text = "\u{201C}w\u{201D}\n"
    let bytes = try #require(text.data(using: .windowsCP1252))
    var draft = ComparisonDraft(
      try await Session.diff(
        old: SourceFile(text), new: SourceFile(bytes: bytes, label: "new")))
    let end = ComparisonDraft.Position.line(0, column: 3)
    let first = draft.replace(end..<end, with: "\u{2713}", on: .b)

    // The comparison made meanwhile knows the file only in UTF-8.
    var later = ComparisonDraft(
      try await Session.diff(old: draft.file(on: .a), new: draft.file(on: .b)))
    let place = first.insertionPoint
    let second = later.replace(place..<place, with: "x", on: .b)
    _ = later.takeBack(try joined([first, second]))

    #expect(later.file(on: .b).bytes == bytes)
  }

  @Test func undoOfTypingInTheNewLastLineKeepsTheLine() async throws {
    var panes = try await DraftPanes("one\ntwo", "one\ntwo")
    let place = panes.type("\n", at: (row: 1, column: 3)).insertionPoint
    let typed = panes.type("x", at: place)

    let undone = panes.takeBack(try #require(typed.step))

    #expect(undone.insertionPoint == .line(2, column: 0))
    #expect(panes.rowsOfB == ["one", "two", ""])
    panes.type("y", at: undone.insertionPoint)
    #expect(panes.text(on: .b) == "one\ntwo\ny")
  }

  @Test(arguments: [("hel", "l"), ("    ", " "), ("hel", "lo"), ("", "\n")])
  func undoOfTypingGoesWhereTheTypingBegan(line: String, typed: String) async throws {
    // What was typed is the same as the text around it, so the text alone does not tell the place.
    let text = line + "\n\nend\n"
    var panes = try await DraftPanes(text, text)
    let edit = panes.type(typed, at: (row: 0, column: line.utf16.count))

    let undone = panes.takeBack(try #require(edit.step))
    #expect(undone.insertionPoint == .line(0, column: line.utf16.count))

    let redone = panes.takeBack(try #require(undone.step))
    #expect(redone.insertionPoint == edit.insertionPoint)
  }

  @Test func undoOfADeletionGoesWhereTheInsertionPointStood() async throws {
    var panes = try await DraftPanes("hell\n", "hell\n")

    let backward = panes.delete(.backward, at: (row: 0, column: 4))
    #expect(
      panes.takeBack(try #require(backward.step)).insertionPoint == .line(0, column: 4))
    let forward = panes.delete(.forward, at: (row: 0, column: 2))
    #expect(
      panes.takeBack(try #require(forward.step)).insertionPoint == .line(0, column: 2))
    let selection = panes.replace(from: (row: 0, column: 1), to: (row: 0, column: 3), with: "l")
    #expect(
      panes.takeBack(try #require(selection.step)).insertionPoint == .line(0, column: 3))
  }

  @Test func undoOfARunGoesWhereTheRunBegan() async throws {
    var panes = try await DraftPanes("aaaa\n", "aaaa\n")
    let edits = (2..<5).map { panes.type("a", at: (row: 0, column: $0)) }

    let undone = panes.takeBack(try joined(edits))

    #expect(undone.insertionPoint == .line(0, column: 2))
  }

  @Test func aStepOfAnotherTextIsRefused() async {
    // The step brings an LF back, which changes what a CR means in the text it is applied to.
    await #expect(processExitsWith: .failure) {
      var other = try await DraftPanes("", "a\r\nb\r")
      let edit = other.replace(from: (row: 0, column: 0), to: (row: 1, column: 1), with: "x")
      var panes = try await DraftPanes("", "y\r")
      if let step = edit.step { panes.takeBack(step) }
    }
  }

  @Test func aStepThatOnlyBringsTextBackIsRefusedByATextOfAnotherLength() async {
    await #expect(processExitsWith: .failure) {
      var other = try await DraftPanes("", "a\nb\n")
      let edit = other.replace(from: (row: 0, column: 0), to: (row: 1, column: 0), with: "")
      var panes = try await DraftPanes("", "bb\n")
      if let step = edit.step { panes.takeBack(step) }
    }
  }
}
