import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Where the toggles of the decision column stand once a command, undo or redo has changed many
/// blocks at once: each beside the first line of its block, before the window is laid out again.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct DecisionPlaceTests {
  @Test(arguments: [true, false], [true, false])
  func togglesStandBesideTheirBlocksAfterManyChangedAtOnce(
    collapsesLines: Bool, wrapsLines: Bool
  ) async throws {
    let controller = try Windows.controller(for: try await Self.merge())
    let result = try controller.mergeResult
    if !collapsesLines {
      controller.perform(.showAllLines)
    }
    controller.presentation.wrapsLines = wrapsLines
    let window = try #require(controller.window)
    window.setContentSize(CGSize(width: 1_200, height: 2_000))
    window.contentView?.layoutSubtreeIfNeeded()
    try #require(result.collapsedRuns.isEmpty == !collapsesLines)
    try Self.checkPlaces(in: controller, "opened")

    for command in [SessionCommand.resolveAllWithA, .reopenAllConflicts, .resolveAllWithB] {
      controller.perform(command)
      try Self.checkPlaces(in: controller, "\(command)")
      controller.endEvent()
    }
    let undoManager = controller.sessionUndoManager
    while undoManager.canUndo {
      undoManager.undo()
      try Self.checkPlaces(in: controller, "undone")
    }
    while undoManager.canRedo {
      undoManager.redo()
      try Self.checkPlaces(in: controller, "redone")
    }
  }

  /// A merge of ten conflicts that take one to three lines of A and none to three of B, some of
  /// them long, with a run of unchanged lines after the third that collapses.
  private static func merge() async throws -> Session {
    var texts = (base: "", a: "", b: "")
    for conflict in 0..<10 {
      let unchanged = (0..<(conflict == 3 ? 40 : 4)).map { "line \(conflict).\($0)\n" }.joined()
      let long = String(repeating: "word ", count: conflict.isMultiple(of: 3) ? 60 : 1)
      texts.base += unchanged + "old \(conflict)\n"
      texts.a +=
        unchanged + (0...conflict % 3).map { "A \(conflict).\($0) \(long)\n" }.joined()
      texts.b += unchanged + (0..<conflict % 4).map { "B \(conflict).\($0) \(long)\n" }.joined()
    }
    return try await SampleMerges.merge(
      base: texts.base + "end\n", a: texts.a + "end\n", b: texts.b + "end\n")
  }

  /// Records an issue unless the rows of the decision column that are in view, and no others,
  /// stand beside the first screen lines of the blocks in view.
  private static func checkPlaces(
    in controller: SessionWindowController, _ comment: Comment,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let result = try controller.mergeResult
    let column = try controller.presentation.mergeDecisionColumn
    let rows = try #require(column.accessibilityChildren() as? [NSView])
    let top = result.documentView.visibleRect.minY
    let rowHeight = result.theme.rowHeight
    let expected = result.content.blocks.map { block in
      let start = result.verticalSpan(ofRows: block.rows).lowerBound - top
      return block.rows.isEmpty ? start : start + rowHeight / 2
    }
    let height = rows.first?.frame.height ?? 0
    let inView = expected.filter { $0 + height / 2 > 0 && $0 - height / 2 < column.bounds.height }
    #expect(rows.count >= 3, comment, sourceLocation: sourceLocation)
    #expect(rows.count == inView.count, comment, sourceLocation: sourceLocation)
    for (row, place) in zip(rows, inView) {
      #expect(abs(row.frame.midY - place) <= 0.5, comment, sourceLocation: sourceLocation)
    }
  }
}
