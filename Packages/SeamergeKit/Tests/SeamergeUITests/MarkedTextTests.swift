import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Commands, undo, a reload, a switch of the comparison and closing the window while an input
/// method still marks text in the result, as during the composition of a syllable or after a dead
/// key: the marked text counts as typed, and the change goes on from there.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct MarkedTextTests {
  /// What changes the result.
  enum Change: CaseIterable, CustomTestStringConvertible {
    case useA, resolveAll, undo, reload

    var testDescription: String { "\(self)" }

    /// Whether the change takes the marked text away: undo as the last thing typed, and a reload
    /// as something the file does not hold.
    var removesTypedText: Bool { self == .undo || self == .reload }

    @MainActor
    func perform(in files: LongFiles) async throws {
      switch self {
      case .useA:
        files.controller.presentation.setCurrentBlock(0)
        await files.perform(.useA)
      case .resolveAll: await files.perform(.resolveAllWithA)
      case .undo: await files.undo()
      case .reload: try await files.write(LongFiles.text([97: "written elsewhere"]))
      }
    }
  }

  @Test(arguments: Change.allCases, ["line 4", "line 99", "line 153"])
  func markedTextCountsAsTyped(change: Change, line: String) async throws {
    let files = try await LongFiles(.mergetool)
    let result = try files.controller.mergeResult
    let textView = try files.controller.resultTextView
    let row = try files.resultRow(of: line)
    let loaded = textView.string
    textView.setSelectedRange(
      NSRange(location: result.textRange(ofRows: row..<row + 1).location, length: 0))
    Self.mark("ka", in: textView)
    files.controller.endEvent()
    let typed = textView.string
    try #require(typed.contains("ka\(line)\n") && textView.hasMarkedText())

    try await change.perform(in: files)

    #expect(!textView.hasMarkedText())
    #expect(textView.string.contains("ka\(line)\n") == !change.removesTypedText)
    try files.check("changed")
    if change != .undo {
      await files.undo()
      #expect(textView.string == typed)
      try files.check("undone")
      await files.undo()
    }
    #expect(textView.string == loaded)
    #expect(!files.undoManager.canUndo)
    try files.check("typing undone")
  }

  /// A switch of the comparison and its undo show another session, whose result may have other
  /// lines: compared exactly, the line that differs only in whitespace is a conflict.
  @Test(arguments: [ComparisonMode.exact, .ignoreAllWhitespace], ["u0", "A1", "u6", "u8"])
  func markedTextStaysAsTheComparisonSwitches(mode: ComparisonMode, line: String) async throws {
    for decides in [false, true] {
      let undoManager = UndoManager()
      let controller = try Windows.controller(
        for: try await SampleMerges.merge(
          base: "u0\nx1\nu2\nu3 x\nu4\nx5\nu6\nu7\nu8\n",
          a: "u0\nA1\nu2\nu3  x\nu4\nA5\nu6\nu7\nu8\n",
          b: "u0\nx1\nu2\nu3   x\nu4\nB5\nu6\nu7\nu8\n"), undoManager: undoManager)
      defer { controller.window?.close() }
      if decides {
        controller.perform(.resolveAllWithA)
        controller.endEvent()
      }
      let textView = try controller.resultTextView
      let start = (textView.string as NSString).range(of: line).location
      textView.setSelectedRange(NSRange(location: start, length: 0))
      Self.mark("ka", in: textView)
      controller.endEvent()
      let typed = textView.string
      // As after a command that goes to another change, which leaves the insertion point.
      let current = controller.presentation.changes.blocks.count - 1
      controller.presentation.setCurrentBlock(current)

      await controller.switchComparison(to: ComparisonOptions(mode: mode))
      controller.endEvent()
      #expect((textView.string == typed) == (mode != .exact))
      #expect(textView.string.contains("ka\(line)"))
      #expect(!textView.hasMarkedText())
      if mode != .exact {
        #expect(controller.presentation.currentBlock == current)
      }
      try controller.checkResultIsShownAsModelled("switched")
      undoManager.undo()
      await controller.comparisonSwitcher.bringingBack?.value
      controller.endEvent()

      #expect(textView.textLayoutManager != nil)
      #expect(!textView.hasMarkedText())
      #expect(textView.string == typed)
      try controller.checkResultIsShownAsModelled("switched back")
      undoManager.undo()
      #expect(!textView.string.contains("ka"))
      try controller.checkResultIsShownAsModelled("typing undone")
    }
  }

  /// Ending the composition moves the insertion point, which the current block does not follow.
  @Test func currentBlockStaysAsThePanesShowTheirLinesAnew() async throws {
    let controller = try Windows.controller(for: try await EditingFixture.nineBlocks())
    let textView = try controller.resultTextView
    textView.setSelectedRange((textView.string as NSString).range(of: "A1"))
    Self.mark("ka", in: textView)
    controller.presentation.setCurrentBlock(2)

    controller.perform(.toggleBase)

    #expect(!textView.hasMarkedText())
    #expect(controller.presentation.currentBlock == 2)
    try controller.checkResultIsShownAsModelled()
  }

  @Test func windowClosesWhileTextIsMarked() async throws {
    let controller = try Windows.controller(for: try await EditingFixture.nineBlocks())
    let textView = try controller.resultTextView
    Self.mark("ka", in: textView)

    controller.window?.close()

    #expect(!textView.hasMarkedText())
    #expect(textView.string.isEmpty)
  }

  /// Marks `text` at the insertion point, as an input method does while it composes.
  private static func mark(_ text: String, in textView: NSTextView) {
    textView.setMarkedText(
      text, selectedRange: NSRange(location: text.utf16.count, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
  }
}
