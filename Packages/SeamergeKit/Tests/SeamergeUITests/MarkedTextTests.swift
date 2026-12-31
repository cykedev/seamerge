import AppKit
import MergeModel
import PaneKit
import RandomTestSupport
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

  /// A merge whose conflicts, shown as previews, stand between other blocks, or at both ends.
  enum Merge: CaseIterable, CustomTestStringConvertible {
    case conflictsBetweenBlocks, conflictsAtBothEnds

    var testDescription: String { "\(self)" }

    var session: Session {
      get async throws {
        switch self {
        case .conflictsBetweenBlocks: try await EditingFixture.nineBlocks()
        case .conflictsAtBothEnds:
          try await SampleMerges.merge(
            base: "x0\nu1\nu2\nx3\n", a: "A0\nu1\nu2\nA3\n", b: "B0\nu1\nu2\nB3\n")
        }
      }
    }
  }

  /// Whatever is selected, composing a text leaves the result as typing it does, and one step of
  /// undo takes back both what was selected and what was composed.
  ///
  /// A composition that is called off leaves the selection deleted, which is one step too.
  @Test(arguments: Merge.allCases, [UInt64(1), 2])
  func composingOverASelectionEqualsTypingOverIt(merge: Merge, seed: UInt64) async throws {
    var generator = SplitMix64(seed: seed)
    let undoManager = UndoManager()
    let controller = try Windows.controller(for: try await merge.session, undoManager: undoManager)
    defer { controller.window?.close() }
    let textView = try controller.resultTextView
    let loaded = try Outcome(of: controller)
    let length = textView.string.utf16.count
    for _ in 0..<40 {
      let start = Int.random(in: 0...length, using: &generator)
      let selection = NSRange(start..<Int.random(in: start...length, using: &generator))

      /// Makes `inputs` over the selection, each an event of its own, takes the outcome back with
      /// one step of undo and returns it.
      func outcome(of inputs: [() -> Void]) throws -> Outcome {
        // Which end of a preview a selection within it goes to depends on where it was before.
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.setSelectedRange(selection)
        for input in inputs {
          input()
          controller.endEvent()
        }
        #expect(!textView.hasMarkedText())
        let outcome = try Outcome(of: controller)
        try controller.checkResultIsShownAsModelled("\(selection)")
        if undoManager.canUndo {
          undoManager.undo()
          controller.endEvent()
        }
        #expect(!undoManager.canUndo, "\(selection)")
        #expect(try Outcome(of: controller) == loaded, "\(selection)")
        return outcome
      }
      func insert(_ text: String) {
        textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
      }

      let typed = try outcome(of: [{ insert("火") }])
      let composed = try outcome(of: [
        { Self.mark("k", in: textView) }, { Self.mark("ka", in: textView) }, { insert("火") },
      ])
      #expect(composed == typed, "\(selection)")
      let deleted = try outcome(of: [{ insert("x") }, { textView.deleteBackward(nil) }])
      let calledOff = try outcome(of: [
        { Self.mark("k", in: textView) }, { Self.mark("", in: textView) },
      ])
      #expect(calledOff == deleted, "\(selection)")
    }
  }

  /// What an input leaves of the result.
  private struct Outcome: Equatable {
    var texts: [String]
    var states: [Segment.State]

    @MainActor
    init(of controller: SessionWindowController) throws {
      texts = try controller.segmentTexts
      states = try controller.segmentStates
    }
  }

  /// Marks `text` at the insertion point, as an input method does while it composes.
  private static func mark(_ text: String, in textView: NSTextView) {
    textView.setMarkedText(
      text, selectedRange: NSRange(location: text.utf16.count, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
  }
}
