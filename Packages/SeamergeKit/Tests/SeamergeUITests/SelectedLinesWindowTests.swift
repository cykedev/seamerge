import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Use Selected Lines in the window: which selection it reads, when it is valid and what it is
/// called, what it does to the result, and what it says.
@MainActor
@Suite struct SelectedLinesWindowTests {
  /// A conflict of five import lines on each side between two unchanged lines.
  static let base = "top\nimport a\nimport b\nimport c\nimport d\nimport e\nend\n"
  static let a = "top\nimport Auth\nimport b\nimport c\nimport d\nimport e\nend\n"
  static let b = "top\nimport a2\nimport b2\nimport c2\nimport d2\nimport e2\nend\n"

  /// A window of the merge of the import lists, with the announcements it makes.
  private static func imports() async throws -> (SessionWindowController, Announcements) {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(base: base, a: a, b: b))
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    return (controller, announcements)
  }

  @Test func linesSelectedInASideGoIntoTheirBlockWhichIsThenChosen() async throws {
    let (controller, announcements) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let b = try #require(controller.layout.sourcePane(.b))
    #expect(!controller.canPerform(.useSelectedLines))

    // From the middle of the second line of the block to the middle of the third.
    try Self.select(rows: 1..<3, ofBlock: conflict, in: b, of: controller, from: 3, to: 4)
    #expect(controller.canPerform(.useSelectedLines))
    #expect(Self.title(of: .useSelectedLines, in: controller) == "Use Selected Lines")
    controller.perform(.useSelectedLines)

    let block = controller.presentation.changes.blocks[conflict]
    #expect(try controller.segmentTexts[block.id] == "import b2\nimport c2\n")
    #expect(try controller.segmentStates[block.id] == .chosen)
    #expect(announcements.texts.last?.hasPrefix("Used 2 lines of B.") == true)
    #expect(controller.sessionUndoManager.undoMenuItemTitle == "Undo Use Selected Lines")
    try controller.checkResultIsShownAsModelled()
  }

  @Test func linesOfBothSidesTakeTheTintOfTheirSideInTheOrderTaken() async throws {
    let (controller, _) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let a = try #require(controller.layout.sourcePane(.a))
    let b = try #require(controller.layout.sourcePane(.b))

    try Self.select(rows: 1..<3, ofBlock: conflict, in: b, of: controller)
    controller.perform(.useSelectedLines)
    try Self.select(rows: 0..<1, ofBlock: conflict, in: a, of: controller)
    controller.perform(.useSelectedLines)

    let block = controller.presentation.changes.blocks[conflict]
    #expect(try controller.segmentTexts[block.id] == "import b2\nimport c2\nimport Auth\n")
    let result = try controller.mergeResult
    let rows = result.content.blocks[conflict].rows
    #expect(rows.map { result.content.rowTints[$0] } == [.tinted(.b), .tinted(.b), .tinted(.a)])
    try controller.checkResultIsShownAsModelled()
  }

  @Test func linesAllTakenAlreadyAreTakenOutUnderTheOtherName() async throws {
    let (controller, announcements) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let b = try #require(controller.layout.sourcePane(.b))
    try Self.select(rows: 1..<3, ofBlock: conflict, in: b, of: controller)
    controller.perform(.useSelectedLines)
    controller.endEvent()

    #expect(Self.title(of: .useSelectedLines, in: controller) == "Remove Selected Lines")
    controller.perform(.useSelectedLines)
    controller.endEvent()

    #expect(
      try controller.segmentStates[controller.presentation.changes.blocks[conflict].id] == .open)
    #expect(announcements.texts.last?.hasPrefix("Removed 2 lines of B.") == true)
    #expect(controller.sessionUndoManager.undoMenuItemTitle == "Undo Remove Selected Lines")
    controller.sessionUndoManager.undo()
    #expect(
      try controller.segmentTexts[controller.presentation.changes.blocks[conflict].id]
        == "import b2\nimport c2\n")
  }

  @Test func selectionStaysOnTheBlockAfterTakingLinesOfAnOpenConflict() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: "1\nx\n2\n3\n4\ny\n5\n", a: "1\nxa\n2\n3\n4\nya\n5\n", b: "1\nxb\n2\n3\n4\nyb\n5\n"))
    let conflicts = controller.presentation.changes.blocks.indices.filter {
      controller.presentation.changes.blocks[$0].kind == .conflict
    }
    try #require(conflicts.count == 2)
    controller.presentation.setCurrentBlock(conflicts[0])
    let a = try #require(controller.layout.sourcePane(.a))

    try Self.select(rows: 0..<1, ofBlock: conflicts[0], in: a, of: controller)
    controller.perform(.useSelectedLines)

    #expect(controller.presentation.currentBlock == conflicts[0])
  }

  @Test func linesOfSeveralBlocksAreTakenAsOneStep() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: "1\nx\n2\n3\n4\ny\n5\n", a: "1\nxa\n2\n3\n4\nya\n5\n", b: "1\nxb\n2\n3\n4\nyb\n5\n"))
    let a = try #require(controller.layout.sourcePane(.a))
    let window = try #require(a.documentView.window)
    window.makeFirstResponder(a.documentView)
    a.documentView.setSelectedRange(
      NSRange(location: 0, length: (a.documentView.string as NSString).length))

    controller.perform(.useSelectedLines)

    #expect(try controller.presentation.mergeResult.text == "1\nxa\n2\n3\n4\nya\n5\n")
    controller.sessionUndoManager.undo()
    #expect(try controller.presentation.mergeResult.document.openConflictCount == 2)
  }

  @Test func fillerRowsAndRowsOfAnotherSideCountForNothing() async throws {
    // B has two lines where A has five, so that B's pane fills the block with three rows.
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: Self.base, a: Self.a, b: "top\nimport x\nimport y\nend\n"))
    let conflict = try Self.conflict(in: controller)
    let b = try #require(controller.layout.sourcePane(.b))
    let rows = b.content.blocks[conflict].rows
    try #require(rows.count == 5)

    try Self.select(rows: 0..<5, ofBlock: conflict, in: b, of: controller)
    controller.perform(.useSelectedLines)

    let block = controller.presentation.changes.blocks[conflict]
    #expect(try controller.segmentTexts[block.id] == "import x\nimport y\n")
    // Every line of B is taken, which is taking B.
    #expect(try controller.presentation.mergeResult.document.takenLines(of: .b, in: block) == nil)
    try Self.select(rows: 3..<5, ofBlock: conflict, in: b, of: controller)
    #expect(!controller.canPerform(.useSelectedLines))
  }

  @Test func commandIsInvalidWhereItWouldDoNothing() async throws {
    let (controller, _) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let a = try #require(controller.layout.sourcePane(.a))
    let window = try #require(a.documentView.window)

    // Unchanged text above the conflict.
    window.makeFirstResponder(a.documentView)
    a.documentView.setSelectedRange(NSRange(location: 0, length: 2))
    #expect(!controller.canPerform(.useSelectedLines))

    // A caret without a selection.
    let start = a.textRange(ofRows: a.content.blocks[conflict].rows).location
    a.documentView.setSelectedRange(NSRange(location: start, length: 0))
    #expect(!controller.canPerform(.useSelectedLines))

    // A selection in the result.
    let result = try controller.mergeResult
    window.makeFirstResponder(result.documentView)
    result.documentView.setSelectedRange(
      NSRange(location: 0, length: (result.documentView.string as NSString).length))
    #expect(!controller.canPerform(.useSelectedLines))
  }

  @Test func sideThatRemovedTheLinesHasNoneToTake() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(base: Self.base, a: "top\nend\n", b: Self.b))
    let conflict = try Self.conflict(in: controller)
    let a = try #require(controller.layout.sourcePane(.a))

    try Self.select(
      rows: 0..<a.content.blocks[conflict].rows.count, ofBlock: conflict, in: a, of: controller)

    #expect(!controller.canPerform(.useSelectedLines))
  }

  @Test func commandIsInvalidInAComparisonOfTwoFiles() async throws {
    let controller = try Windows.controller(
      for: try await SampleDiffs.diff(old: "a\nb\nc\n", new: "a\nx\nc\n"))
    let pane = controller.layout.sourcePanes[0].pane
    try #require(pane.documentView.window).makeFirstResponder(pane.documentView)
    pane.documentView.setSelectedRange(
      NSRange(location: 0, length: (pane.documentView.string as NSString).length))

    #expect(!controller.canPerform(.useSelectedLines))
  }

  @Test func contextMenuOfASideOffersTheSelectedLinesFirst() async throws {
    let (controller, _) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let b = try #require(controller.layout.sourcePane(.b))
    try Self.select(rows: 1..<3, ofBlock: conflict, in: b, of: controller)
    let result = try controller.mergeResult
    // The focus goes elsewhere; the menu acts on the pane it opens on. The gutter of that pane
    // marks nothing meanwhile, since the menu bar and the keys would take no lines of it; the
    // menu stands at the selection it takes.
    try #require(result.documentView.window).makeFirstResponder(result.documentView)
    #expect(Self.markedRows(in: b).isEmpty)

    let menu = controller.contextMenu(
      for: PaneHit(row: b.content.blocks[conflict].rows.lowerBound + 1, block: conflict), in: b)

    let first = try #require(menu.items.first)
    #expect(first.title == "Use Selected Lines")
    #expect(first.keyEquivalent.isEmpty)
    NSApplication.shared.sendAction(try #require(first.action), to: first.target, from: first)
    let block = controller.presentation.changes.blocks[conflict]
    #expect(try controller.segmentTexts[block.id] == "import b2\nimport c2\n")
  }

  @Test func announcementCountsTheLinesThatWereNotTakenYet() async throws {
    let (controller, announcements) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let b = try #require(controller.layout.sourcePane(.b))
    try Self.select(rows: 1..<3, ofBlock: conflict, in: b, of: controller)
    controller.perform(.useSelectedLines)
    controller.endEvent()

    try Self.select(rows: 1..<4, ofBlock: conflict, in: b, of: controller)
    controller.perform(.useSelectedLines)

    #expect(announcements.texts.last?.hasPrefix("Used 1 line of B.") == true)
  }

  @Test func contextMenuOutsideTheSelectionIsAboutTheBlockUnderThePointer() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.merge(
        base: "1\nx\n2\n3\n4\ny\n5\n", a: "1\nxa\n2\n3\n4\nya\n5\n", b: "1\nxb\n2\n3\n4\nyb\n5\n"))
    let blocks = controller.presentation.changes.blocks
    let conflicts = blocks.indices.filter { blocks[$0].kind == .conflict }
    try #require(conflicts.count == 2)
    let a = try #require(controller.layout.sourcePane(.a))
    try Self.select(rows: 0..<1, ofBlock: conflicts[0], in: a, of: controller)
    let selection = a.documentView.selectedRange()
    // A secondary click makes the block under the pointer current, as the pane does.
    controller.presentation.setCurrentBlock(conflicts[1])

    let menu = controller.contextMenu(
      for: PaneHit(row: a.content.blocks[conflicts[1]].rows.lowerBound, block: conflicts[1]),
      in: a)

    #expect(!menu.items.contains { $0.action == SessionCommand.useSelectedLines.action })
    #expect(menu.items.first?.title == "Use Version of a.txt")
    #expect(a.documentView.selectedRange() == selection)
  }

  /// With lines selected in A and in B, only the pane whose selection the command takes marks.
  ///
  /// That is the pane with the focus, or that had it last. The marks follow the focus, and with
  /// the focus in the result, where the command takes nothing, none remain.
  @Test func gutterMarksOnlyTheLinesThatTheCommandTakesNow() async throws {
    let (controller, _) = try await Self.imports()
    let conflict = try Self.conflict(in: controller)
    let a = try #require(controller.layout.sourcePane(.a))
    let b = try #require(controller.layout.sourcePane(.b))
    let result = try #require(controller.layout.resultPane)
    let window = try #require(controller.window)
    let firstOfA = a.content.blocks[conflict].rows.lowerBound
    let firstOfB = b.content.blocks[conflict].rows.lowerBound
    try Self.select(rows: 0..<1, ofBlock: conflict, in: a, of: controller)
    try Self.select(rows: 1..<3, ofBlock: conflict, in: b, of: controller)

    #expect(controller.selectedLines?.role == .b)
    #expect(Self.markedRows(in: b) == IndexSet(integersIn: firstOfB + 1..<firstOfB + 3))
    #expect(Self.markedRows(in: a).isEmpty)

    window.makeFirstResponder(a.documentView)
    #expect(controller.selectedLines?.role == .a)
    #expect(Self.markedRows(in: a) == IndexSet(integer: firstOfA))
    #expect(Self.markedRows(in: b).isEmpty)

    window.makeFirstResponder(result.documentView)
    #expect(controller.selectedLines == nil)
    #expect(Self.markedRows(in: a).isEmpty)
    #expect(Self.markedRows(in: b).isEmpty)

    // Away from the panes, the command takes the lines of the pane that had the focus last.
    window.makeFirstResponder(a.documentView)
    window.makeFirstResponder(nil)
    #expect(controller.selectedLines?.role == .a)
    #expect(Self.markedRows(in: a) == IndexSet(integer: firstOfA))
    #expect(Self.markedRows(in: b).isEmpty)
  }

  /// The rows of `pane` whose line numbers the gutter marks.
  private static func markedRows(in pane: PaneView) -> IndexSet {
    pane.selectedLineRows(within: 0...pane.content.lineNumbers.count - 1)
  }

  /// The index of the only conflict among the changed blocks of the window.
  private static func conflict(in controller: SessionWindowController) throws -> Int {
    let blocks = controller.presentation.changes.blocks
    let conflicts = blocks.indices.filter { blocks[$0].kind == .conflict }
    try #require(conflicts.count == 1)
    return conflicts[0]
  }

  /// Gives `pane` the focus and selects `rows` of block `block` there, from `start` UTF-16
  /// units into the first row to `end` units into the last, or the whole rows.
  private static func select(
    rows: Range<Int>, ofBlock block: Int, in pane: PaneView, of controller: SessionWindowController,
    from start: Int = 0, to end: Int? = nil
  ) throws {
    let first = pane.content.blocks[block].rows.lowerBound
    let whole = pane.textRange(ofRows: first + rows.lowerBound..<first + rows.upperBound)
    let last = pane.textRange(ofRows: first + rows.upperBound - 1..<first + rows.upperBound)
    let upper = end.map { last.location + $0 } ?? NSMaxRange(whole)
    try #require(pane.documentView.window).makeFirstResponder(pane.documentView)
    pane.documentView.setSelectedRange(
      NSRange(location: whole.location + start, length: upper - whole.location - start))
  }

  /// The title that the menu item of `command` shows now.
  private static func title(
    of command: SessionCommand, in controller: SessionWindowController
  ) -> String {
    let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
    _ = controller.validateUserInterfaceItem(item)
    return item.title
  }
}

/// What the window said to VoiceOver, in order.
@MainActor
private final class Announcements {
  var texts: [String] = []
}
