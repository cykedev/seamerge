import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Where undo and redo of the result take the window: to what they changed if none of it is in
/// view, and nowhere otherwise; and which block is current after them.
@MainActor
@Suite struct UndoPlaceTests {
  /// What a user does at the top of the result.
  enum Step: CaseIterable {
    case typing, useA, useSelectedLines, resolveManually
  }

  @Test(arguments: Step.allCases)
  func undoAndRedoShowWhatTheyChangedOutOfView(step: Step) async throws {
    let (controller, conflict) = try await Self.longMerge()
    let result = try controller.mergeResult
    try Self.take(step, at: conflict, in: controller)
    let changed = step == .typing ? 0..<1 : result.content.blocks[conflict].rows

    Self.scroll(result, toRow: Self.lineCount - 20)
    try #require(!result.showsWhole(rows: changed))
    controller.sessionUndoManager.undo()
    #expect(result.showsWhole(rows: changed.lowerBound..<changed.lowerBound + 1), "undo")
    try Self.checkPanesFollow(in: controller)

    Self.scroll(result, toRow: Self.lineCount - 20)
    controller.sessionUndoManager.redo()
    #expect(result.showsWhole(rows: changed.lowerBound..<changed.lowerBound + 1), "redo")
    try Self.checkPanesFollow(in: controller)
  }

  @Test(arguments: Step.allCases)
  func undoAndRedoMoveNothingWhereTheChangeIsInView(step: Step) async throws {
    let (controller, conflict) = try await Self.longMerge()
    let result = try controller.mergeResult
    try Self.take(step, at: conflict, in: controller)
    let row = step == .typing ? 0 : result.content.blocks[conflict].rows.lowerBound
    // Not where a jump would put it.
    Self.scroll(result, toRow: max(row - 1, 0))
    let offsets = Windows.panes(of: controller).map(Windows.scrollOffset(of:))

    controller.sessionUndoManager.undo()
    #expect(Windows.panes(of: controller).map(Windows.scrollOffset(of:)) == offsets, "undo")
    controller.sessionUndoManager.redo()
    #expect(Windows.panes(of: controller).map(Windows.scrollOffset(of:)) == offsets, "redo")
  }

  @Test func undoOfADecisionOfManyBlocksStaysWhereOneOfThemIsInView() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks(lineCount: 400))
    let result = try controller.mergeResult
    controller.perform(.resolveAllWithA)
    controller.endEvent()
    Self.scroll(result, toRow: 200)
    let offset = Windows.scrollOffset(of: result)
    let current = controller.presentation.currentBlock
    controller.sessionUndoManager.undo()
    #expect(Windows.scrollOffset(of: result) == offset)
    #expect(controller.presentation.currentBlock == current)
    controller.sessionUndoManager.redo()
    #expect(Windows.scrollOffset(of: result) == offset)
    #expect(controller.presentation.currentBlock == current)
  }

  /// A step that changed the decision of one block near the top, whose text stayed, and the text
  /// of another one far below.
  @Test func undoOfSeveralBlocksStaysWhereABlockWithNothingButAnotherDecisionIsInView()
    async throws
  {
    let prompts = PromptRecorder()
    prompts.resetsAnyway = true
    let (controller, change) = try await Self.longMerge(
      conflictRows: [350], rowDeletedByA: 30, prompts: prompts)
    let result = try controller.mergeResult
    // A deleted the line, so that taking nothing leaves the result as it was.
    controller.presentation.setCurrentBlock(change)
    controller.perform(.useNone)
    controller.endEvent()
    try #require(controller.sessionUndoManager.canUndo)
    try Self.take(.useA, at: change + 1, in: controller)
    await controller.resetEveryDecision()
    controller.endEvent()

    Self.scroll(result, toRow: 29)
    let offset = Windows.scrollOffset(of: result)
    controller.sessionUndoManager.undo()
    #expect(controller.presentation.result?.document.openConflictCount == 0)
    #expect(Windows.scrollOffset(of: result) == offset)
    // With neither in view, the first of them comes into view.
    Self.scroll(result, toRow: 150)
    controller.sessionUndoManager.redo()
    #expect(result.showsWhole(rows: result.content.blocks[change].rows))
  }

  /// What a user does in the first of two conflicts.
  enum BlockStep: CaseIterable {
    case useA, useBase, useNone, useSelectedLines, resolveManually, typing, typingOfTheSameLength
  }

  @Test(arguments: BlockStep.allCases)
  func blockOfAStepIsCurrentAfterUndoAndRedo(step: BlockStep) async throws {
    let (controller, first) = try await Self.longMerge(conflictRows: [30, 350])
    let result = try controller.mergeResult
    let presentation = controller.presentation
    var announcements: [String] = []
    switch step {
    case .useA: try Self.take(.useA, at: first, in: controller)
    case .useSelectedLines: try Self.take(.useSelectedLines, at: first, in: controller)
    case .resolveManually: try Self.take(.resolveManually, at: first, in: controller)
    case .useBase, .useNone:
      presentation.setCurrentBlock(first)
      controller.perform(step == .useBase ? .useBase : .useNone)
      controller.endEvent()
    case .typing, .typingOfTheSameLength:
      try Self.take(.resolveManually, at: first, in: controller)
      let start = try controller.resultTextView.selectedRange().location
      try controller.type("x", over: start..<start + 1, with: .insertText)
      controller.endEvent()
      if step == .typing {
        try controller.type("yz", over: start..<start, with: .insertText)
        controller.endEvent()
      }
    }

    for isUndo in [true, false] {
      presentation.jump(to: first + 1)
      try #require(presentation.currentBlock == first + 1)
      presentation.announce = { announcements.append($0) }
      if isUndo {
        controller.sessionUndoManager.undo()
      } else {
        controller.sessionUndoManager.redo()
      }
      #expect(presentation.currentBlock == first)
      #expect(Windows.panes(of: controller).allSatisfy { $0.currentBlock == first })
      #expect(!controller.canPerform(.previousChange))
      #expect(controller.canPerform(.nextChange))
      let place = try #require(presentation.spokenPlace(ofBlock: first))
      #expect(announcements.last?.hasSuffix(". \(place)") == true, "\(announcements)")
      let row = result.content.blocks[first].rows.lowerBound
      #expect(result.showsWhole(rows: row..<row))
    }
  }

  /// The last lines of the merge, which take nothing and so have no row in the result.
  @Test func blockWithoutRowsAtTheEndIsCurrentAfterUndoAndRedo() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: "x\none\ntwo\ny\n", a: "A\none\ntwo\nA\n", b: "B\none\ntwo\nB\n"))
    let presentation = controller.presentation
    presentation.setCurrentBlock(1)
    controller.perform(.useNone)
    controller.endEvent()
    for isUndo in [true, false] {
      presentation.setCurrentBlock(0)
      if isUndo {
        controller.sessionUndoManager.undo()
      } else {
        controller.sessionUndoManager.redo()
      }
      #expect(presentation.currentBlock == 1)
    }
  }

  /// Use A taken by mistake, undone and replaced by Use B with three keys.
  ///
  /// Use A goes on to the next conflict, in view with the first or far below it, and Undo comes
  /// back to the first, so that Use B decides that one.
  @Test(arguments: [36, 350])
  func wrongDecisionIsUndoneAndTakenAnew(nextConflictRow: Int) async throws {
    let (controller, first) = try await Self.longMerge(conflictRows: [30, nextConflictRow])
    let result = try controller.mergeResult
    let presentation = controller.presentation
    presentation.jump(to: first)
    controller.perform(.useA)
    controller.endEvent()
    try #require(presentation.currentBlock == first + 1, "Use A goes on to the next conflict")
    let offset = Windows.scrollOffset(of: result)

    controller.sessionUndoManager.undo()
    controller.endEvent()
    if nextConflictRow == 36 {
      #expect(Windows.scrollOffset(of: result) == offset, "Some of it is in view: nothing moves")
    } else {
      #expect(result.showsWhole(rows: result.content.blocks[first].rows))
    }
    controller.perform(.useB)
    controller.endEvent()

    let blocks = presentation.changes.blocks
    #expect(try controller.segmentTexts[blocks[first].id] == "from B 0\nfrom B 1\nfrom B 2\n")
    #expect(try controller.segmentStates[blocks[first + 1].id] == .open)
  }

  /// The number of lines of the merge.
  private static let lineCount = 400

  /// A window of a merge of 400 lines with a conflict of three lines on each side at each of
  /// `conflictRows`, by default a single one near the top, and a line that only A deleted at
  /// `rowDeletedByA`, if any, with the index of the first block.
  private static func longMerge(
    conflictRows: [Int] = [30], rowDeletedByA: Int? = nil,
    prompts: PromptRecorder = PromptRecorder()
  ) async throws -> (SessionWindowController, first: Int) {
    let base = (0..<lineCount).map { "line \($0)" }
    func text(_ name: String) -> String {
      var lines = base
      for row in conflictRows {
        lines.replaceSubrange(row..<row + 3, with: (0..<3).map { "from \(name) \($0)" })
      }
      if name == "A", let rowDeletedByA {
        lines.remove(at: rowDeletedByA)
      }
      return lines.joined(separator: "\n") + "\n"
    }
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: base.joined(separator: "\n") + "\n", a: text("A"), b: text("B")),
      prompts: prompts)
    controller.presentation.showAllRows()
    return (controller, 0)
  }

  private static func take(
    _ step: Step, at conflict: Int, in controller: SessionWindowController
  ) throws {
    controller.presentation.setCurrentBlock(conflict)
    switch step {
    case .typing:
      try controller.type("typed ", over: 0..<0, with: .insertText)
    case .useA:
      controller.perform(.useA)
    case .useSelectedLines:
      let a = try #require(controller.layout.sourcePane(.a))
      let row = a.content.blocks[conflict].rows.lowerBound + 1
      controller.window?.makeFirstResponder(a.documentView)
      a.documentView.setSelectedRange(a.textRange(ofRows: row..<row + 1))
      controller.perform(.useSelectedLines)
    case .resolveManually:
      controller.perform(.resolveManually)
    }
    controller.endEvent()
    try #require(controller.sessionUndoManager.canUndo)
  }

  /// Scrolls `pane` so that `row` is its first.
  private static func scroll(_ pane: PaneView, toRow row: Int) {
    pane.documentView.scroll(CGPoint(x: 0, y: CGFloat(row) * pane.theme.rowHeight))
  }

  /// Checks that the panes above the result are near its top too, as the result is.
  private static func checkPanesFollow(in controller: SessionWindowController) throws {
    let a = try #require(controller.layout.sourcePane(.a))
    #expect(a.rowAtReadingLine.row < 100, "The panes above follow the result")
  }
}
