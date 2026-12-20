import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Use Selected Lines from the keyboard: Shift-Down Arrow and Shift-Up Arrow select whole lines
/// of the current block in the pane of an input, and 7 takes them as Command-7 does; elsewhere
/// the keys do what they did before.
@MainActor
@Suite struct LineSelectionKeyTests {
  /// A conflict of five import lines on each side between two unchanged lines.
  static let base = "top\nimport a\nimport b\nimport c\nimport d\nimport e\nend\n"
  static let a = "top\nimport Auth\nimport b\nimport c\nimport d\nimport e\nend\n"
  static let b = "top\nimport a2\nimport b2\nimport c2\nimport d2\nimport e2\nend\n"

  /// A window of the merge of the import lists with its conflict current, and the conflict.
  private static func imports(
    b: String = Self.b, options: DisplayOptions = DisplayOptions()
  ) async throws -> (SessionWindowController, Int) {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(base: base, a: a, b: b), options: options)
    let blocks = controller.presentation.changes.blocks
    let conflicts = blocks.indices.filter { blocks[$0].kind == .conflict }
    try #require(conflicts.count == 1)
    controller.presentation.setCurrentBlock(conflicts[0])
    return (controller, conflicts[0])
  }

  /// Gives the pane of `role` the focus, as Tab does in block mode.
  private static func focus(
    _ role: Role, in controller: SessionWindowController
  ) throws -> PaneView {
    let pane = try #require(controller.layout.sourcePane(role))
    try #require(controller.window).makeFirstResponder(pane.documentView)
    return pane
  }

  /// Presses `arrow` with Shift, as the keyboard sends it.
  private static func shift(_ arrow: String, in controller: SessionWindowController) throws {
    try press(arrow, modifiers: [.shift, .function, .numericPad], in: controller)
  }

  /// The lines of the file selected in `pane`, by block.
  private static func selected(in pane: PaneView) -> [Int: IndexSet] {
    pane.selectedLinesByBlock
  }

  @Test func linesOfBothSidesAreTakenWithTheKeyboardAloneAndUndoneStepByStep() async throws {
    let (controller, conflict) = try await Self.imports()
    let block = controller.presentation.changes.blocks[conflict]
    try press("\t", in: controller)
    try press("\t", in: controller)
    let b = try #require(controller.layout.sourcePane(.b))
    #expect(controller.window?.firstResponder === b.documentView)

    try Self.shift(SessionCommand.downArrow, in: controller)
    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(Self.selected(in: b) == [conflict: IndexSet(integersIn: 1..<3)])
    try press("7", in: controller)
    controller.endEvent()
    #expect(try controller.segmentTexts[block.id] == "import a2\nimport b2\n")
    #expect(try controller.segmentStates[block.id] == .chosen)

    let a = try Self.focus(.a, in: controller)
    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(Self.selected(in: a) == [conflict: IndexSet(integer: 1)])
    try press("7", in: controller)
    controller.endEvent()
    #expect(try controller.segmentTexts[block.id] == "import a2\nimport b2\nimport Auth\n")
    #expect(controller.presentation.currentBlock == conflict)

    controller.sessionUndoManager.undo()
    #expect(try controller.segmentTexts[block.id] == "import a2\nimport b2\n")
    try controller.checkResultIsShownAsModelled()
  }

  @Test func shiftDownArrowGrowsFromTheFirstLineAndStopsAtTheLastOfTheBlock() async throws {
    let (controller, conflict) = try await Self.imports()
    let b = try Self.focus(.b, in: controller)
    let first = b.content.blocks[conflict].rows.lowerBound

    for count in 1...5 {
      try Self.shift(SessionCommand.downArrow, in: controller)
      #expect(Self.selected(in: b) == [conflict: IndexSet(integersIn: 1..<1 + count)])
    }
    let whole = b.documentView.selectedRange()
    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(b.documentView.selectedRange() == whole)
    // Whole lines: from the start of the first to past the line feed of the last.
    #expect(whole.location == b.textRange(ofRows: first..<first + 1).location)
    #expect(NSMaxRange(whole) == b.textRange(ofRows: first + 5..<first + 6).location)

    // Back up, it shrinks toward the first line, down to none, and stops there.
    for count in (0..<5).reversed() {
      try Self.shift(SessionCommand.upArrow, in: controller)
      let expected = count == 0 ? [:] : [conflict: IndexSet(integersIn: 1..<1 + count)]
      #expect(Self.selected(in: b) == expected)
    }
    let caret = b.documentView.selectedRange()
    #expect(caret == NSRange(location: b.textRange(ofRows: first..<first + 1).location, length: 0))
    try Self.shift(SessionCommand.upArrow, in: controller)
    #expect(b.documentView.selectedRange() == caret)
  }

  @Test func shiftUpArrowFirstGrowsFromTheLastLineUpward() async throws {
    let (controller, conflict) = try await Self.imports()
    let a = try Self.focus(.a, in: controller)

    try Self.shift(SessionCommand.upArrow, in: controller)
    try Self.shift(SessionCommand.upArrow, in: controller)
    #expect(Self.selected(in: a) == [conflict: IndexSet(integersIn: 4..<6)])
    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(Self.selected(in: a) == [conflict: IndexSet(integer: 5)])
  }

  @Test func selectionWithinTheBlockGrowsAndOtherSelectionsStartAnew() async throws {
    let (controller, conflict) = try await Self.imports()
    let b = try Self.focus(.b, in: controller)
    let rows = b.content.blocks[conflict].rows
    // The mouse selected the line before the block and its first four lines.
    b.documentView.setSelectedRange(b.textRange(ofRows: rows.lowerBound - 1..<rows.lowerBound + 4))

    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(Self.selected(in: b) == [conflict: IndexSet(integer: 1)])

    // Within the block, the selection of the third and fourth line grows by the fifth.
    b.documentView.setSelectedRange(b.textRange(ofRows: rows.lowerBound + 2..<rows.lowerBound + 4))
    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(Self.selected(in: b) == [conflict: IndexSet(integersIn: 3..<6)])
  }

  /// Two conflicts, one line each, with unchanged lines between them.
  private static func twoConflicts() async throws -> (SessionWindowController, [Int]) {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: "1\nx\n2\n3\n4\ny\n5\n", a: "1\nxa\n2\n3\n4\nya\n5\n",
        b: "1\nxb\n2\n3\n4\nyb\n5\n"))
    let blocks = controller.presentation.changes.blocks
    let conflicts = blocks.indices.filter { blocks[$0].kind == .conflict }
    try #require(conflicts.count == 2)
    controller.presentation.setCurrentBlock(conflicts[0])
    return (controller, conflicts)
  }

  @Test func jumpLetsGoOfTheLinesTheKeysSelectedSoThatSevenTakesNothing() async throws {
    let (controller, conflicts) = try await Self.twoConflicts()
    let a = try Self.focus(.a, in: controller)
    try Self.shift(SessionCommand.downArrow, in: controller)
    #expect(controller.canPerform(.useSelectedLines))

    try press("n", in: controller)
    #expect(controller.presentation.currentBlock == conflicts[1])

    #expect(a.documentView.selectedRange().length == 0)
    #expect(!controller.canPerform(.useSelectedLines))
    try press("7", in: controller)
    controller.endEvent()
    #expect(try controller.presentation.mergeResult.document.openConflictCount == 2)
  }

  @Test func jumpKeepsASelectionMadeWithTheMouse() async throws {
    let (controller, conflicts) = try await Self.twoConflicts()
    let a = try Self.focus(.a, in: controller)
    let row = a.content.blocks[conflicts[0]].rows.lowerBound
    let mouse = a.textRange(ofRows: row..<row + 1)
    a.documentView.setSelectedRange(mouse)

    try press("n", in: controller)

    #expect(controller.presentation.currentBlock == conflicts[1])
    #expect(a.documentView.selectedRange() == mouse)
    #expect(controller.canPerform(.useSelectedLines))
  }

  @Test func fillerRowsArePassedOverAndNeverSelected() async throws {
    // B has two lines where A has five, so that B's pane fills the block with three rows.
    let (controller, conflict) = try await Self.imports(b: "top\nimport x\nimport y\nend\n")
    let b = try Self.focus(.b, in: controller)
    try #require(b.content.blocks[conflict].rows.count == 5)

    for _ in 0..<4 {
      try Self.shift(SessionCommand.downArrow, in: controller)
    }
    #expect(Self.selected(in: b) == [conflict: IndexSet(integersIn: 1..<3)])
    let selection = b.documentView.selectedRange()
    let lastLine = b.content.blocks[conflict].rows.lowerBound + 1
    #expect(NSMaxRange(selection) == NSMaxRange(b.textRange(ofRows: lastLine..<lastLine + 1)) + 1)
  }

  @Test func sideWithoutLinesInTheBlockHasNothingToSelect() async throws {
    // B removed the lines of the conflict that A changed.
    let (controller, conflict) = try await Self.imports(b: "top\nend\n")
    let b = try Self.focus(.b, in: controller)
    let before = b.documentView.selectedRange()

    try Self.shift(SessionCommand.downArrow, in: controller)

    #expect(b.documentView.selectedRange() == before)
    #expect(Self.selected(in: b)[conflict] == nil)
  }

  @Test func emptyLineIsSelectedWhole() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: "top\nx\ny\nend\n", a: "top\n\nya\nend\n", b: "top\nxb\nyb\nend\n"))
    let blocks = controller.presentation.changes.blocks
    let conflict = try #require(blocks.indices.first { blocks[$0].kind == .conflict })
    controller.presentation.setCurrentBlock(conflict)
    _ = try Self.focus(.a, in: controller)

    try Self.shift(SessionCommand.downArrow, in: controller)
    try press("7", in: controller)
    controller.endEvent()

    #expect(try controller.segmentTexts[blocks[conflict].id] == "\n")
  }

  @Test(arguments: [false, true])
  func sevenAndCommandSevenTakeTheSameLines(withCommand: Bool) async throws {
    let (controller, conflict) = try await Self.imports()
    let block = controller.presentation.changes.blocks[conflict]
    _ = try Self.focus(.b, in: controller)
    try Self.shift(SessionCommand.downArrow, in: controller)
    try Self.shift(SessionCommand.downArrow, in: controller)

    if withCommand {
      let keys = try #require(SessionCommand.useSelectedLines.keyEquivalent(in: .merge))
      #expect(keys.key == "7" && keys.modifiers == .command)
      let menu = NSMenu()
      let item = NSMenuItem(
        title: SessionCommand.useSelectedLines.title,
        action: SessionCommand.useSelectedLines.action,
        keyEquivalent: keys.key)
      item.keyEquivalentModifierMask = keys.modifiers
      item.target = controller
      menu.addItem(item)
      let window = try #require(controller.window)
      #expect(menu.performKeyEquivalent(with: try event("7", modifiers: .command, in: window)))
    } else {
      try press("7", in: controller)
    }
    controller.endEvent()

    #expect(try controller.segmentTexts[block.id] == "import a2\nimport b2\n")
    #expect(controller.sessionUndoManager.undoMenuItemTitle == "Undo Use Selected Lines")
    // Pressed again on lines all taken, it takes them out, as the menu item then says.
    try press("7", in: controller)
    controller.endEvent()
    #expect(try controller.segmentStates[block.id] == .open)
  }

  @Test func shiftArrowsGoToTheTextWhileVoiceOverRuns() async throws {
    let (controller, _) = try await Self.imports(
      options: DisplayOptions(reducesMotion: true, runsVoiceOver: true))
    let window = try #require(controller.window)
    defer { window.close() }
    let b = try Self.focus(.b, in: controller)
    b.documentView.setSelectedRange(NSRange(location: 2, length: 0))

    // The keys go on to the text, which selects as any text does, from the insertion point;
    // block mode neither selects whole lines nor takes them.
    for arrow in [SessionCommand.downArrow, SessionCommand.upArrow] {
      let key = try event(arrow, modifiers: [.shift, .function, .numericPad], in: window)
      #expect(!controller.handleKeyDown(key))
      #expect(b.documentView.selectedRange() == NSRange(location: 2, length: 0))
    }
  }

  @Test func shiftArrowsBesideTheResultAndInAComparisonDoNothing() async throws {
    let (controller, conflict) = try await Self.imports()
    let window = try #require(controller.window)
    let result = try controller.mergeResult
    let column = try #require(controller.presentation.decisionColumn)
    window.makeFirstResponder(column)
    #expect(controller.isInBlockMode)
    let text = result.documentView.string
    let resultSelection = result.documentView.selectedRange()
    for arrow in [SessionCommand.downArrow, SessionCommand.upArrow] {
      let key = try event(arrow, modifiers: [.shift, .function, .numericPad], in: window)
      #expect(controller.handleKeyDown(key))
    }
    #expect(window.firstResponder === column)
    #expect(result.documentView.string == text)
    #expect(result.documentView.selectedRange() == resultSelection)
    #expect(controller.presentation.currentBlock == conflict)

    let diff = try Windows.controller(for: try await SampleDiffs.greeting())
    let diffWindow = try #require(diff.window)
    let left = try #require(diff.layout.sourcePanes.first?.pane)
    diffWindow.makeFirstResponder(left.documentView)
    let before = left.documentView.selectedRange()
    let current = diff.presentation.currentBlock
    for arrow in [SessionCommand.downArrow, SessionCommand.upArrow] {
      let key = try event(arrow, modifiers: [.shift, .function, .numericPad], in: diffWindow)
      #expect(diff.handleKeyDown(key))
    }
    #expect(left.documentView.selectedRange() == before)
    #expect(diff.presentation.currentBlock == current)
  }

  @Test func shiftArrowsInTheTextOfTheResultSelectAsInAnyText() async throws {
    let (controller, _) = try await Self.imports()
    let window = try #require(controller.window)
    controller.enterTextMode()
    let key = try event(
      SessionCommand.downArrow, modifiers: [.shift, .function, .numericPad], in: window)
    #expect(!controller.handleKeyDown(key))
  }
}
