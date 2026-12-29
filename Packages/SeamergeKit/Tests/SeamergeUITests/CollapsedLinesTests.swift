import AppKit
import MergeModel
import PaneKit
import RandomTestSupport
import SessionStorageTestSupport
import Testing

@testable import SeamergeUI
@testable import SessionStorage

/// Everything that puts other lines into a pane while its unchanged lines are collapsed, as they
/// are in every new window: the bars go along with the lines, and none of them hides a line that
/// was worked on.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct CollapsedLinesTests {
  typealias Kind = LongFiles.Kind
  typealias Rewriting = LongFiles.Rewriting

  // MARK: Files that another app changes

  @Test(arguments: Kind.merges, Rewriting.allCases)
  func resultReloadedFromItsFileCollapsesWhatStayedTheSame(
    kind: Kind, rewriting: Rewriting
  ) async throws {
    let files = try await LongFiles(kind)
    let loaded = try files.controller.presentation.mergeResult.text
    let runCount = try files.controller.mergeResult.collapsedRuns.count
    let conflictCount = try files.controller.presentation.mergeResult.document.openConflictCount

    try await files.write(rewriting.text)
    #expect(try files.controller.presentation.mergeResult.text == rewriting.text)
    // The lines in place of each open conflict belong to the block after it, whose run opens; the
    // other runs stay.
    if rewriting == .asLong {
      #expect(try files.controller.mergeResult.collapsedRuns.count == runCount - conflictCount)
    }
    try files.check("reloaded")

    await files.undo()
    #expect(try files.controller.presentation.mergeResult.text == loaded)
    try files.check("undone")

    await files.redo()
    #expect(try files.controller.presentation.mergeResult.text == rewriting.text)
    try files.check("redone")

    await files.undo()
    await files.perform(.collapseUnchangedLines)
    #expect(try !files.controller.mergeResult.collapsedRuns.isEmpty)
    try files.check("collapsed again")
    await files.redo()
    try files.check("redone while collapsed")
  }

  @Test(arguments: Kind.merges, Rewriting.allCases)
  func resultReloadedWhileTheInsertionPointIsAtItsEnd(
    kind: Kind, rewriting: Rewriting
  ) async throws {
    let files = try await LongFiles(kind)
    let textView = try files.controller.resultTextView
    let row = try files.resultRow(of: "line 152")
    textView.setSelectedRange(try files.controller.mergeResult.textRange(ofRows: row..<row + 1))

    try await files.write(rewriting.text)
    #expect(files.controller.window?.firstResponder === textView)
    try files.check("reloaded")
    await files.undo()
    try files.check("undone")
    await files.redo()
    try files.check("redone")
  }

  @Test(arguments: [(20, 10), (199, 150), (200, 150), (201, 150), (500, 400)])
  func conflictFileReloadedWithItsMarkersCollapsesItsLinesAnew(
    lineCount: Int, lastConflict: Int
  ) async throws {
    let files = try await LongFiles(.conflictFile)
    let loaded = try files.controller.presentation.mergeResult.text

    try await files.write(LongFiles.conflictText(lineCount: lineCount, lastConflict: lastConflict))
    #expect(try !files.controller.mergeResult.collapsedRuns.isEmpty)
    try files.check("reloaded")
    await files.undo()
    #expect(try files.controller.presentation.mergeResult.text == loaded)
    try files.check("undone")
    await files.redo()
    try files.check("redone")
  }

  @Test(arguments: LineArrangement.allCases, Rewriting.allCases)
  func comparedFileThatChangesAgainAndAgainIsShownAsItIs(
    arrangement: LineArrangement, rewriting: Rewriting
  ) async throws {
    let files = try await LongFiles(.comparison)
    files.controller.show(arrangement)
    let presentation = files.controller.presentation
    let texts = [rewriting.text, LongFiles.text([60: "changed"]), "", LongFiles.b]
    for text in texts {
      try await files.write(text)
      #expect(presentation.changes.session.inputs.b.text == text)
      try files.check("\(text.count) characters")
    }
    for _ in texts {
      await files.undo()
      try files.check("undone")
    }
    for _ in texts {
      await files.redo()
      try files.check("redone")
    }
  }

  @Test(
    arguments: [LineArrangement.aligned, .connected], [Rewriting.empty, .oneLineLess, .muchLonger])
  func sideOfAMergeThatChangesIsMergedAnew(
    arrangement: LineArrangement, rewriting: Rewriting
  ) async throws {
    for name in ["base.txt", "a.txt", "b.txt"] {
      let files = try await LongFiles(.mergetool)
      files.controller.show(arrangement)
      await files.perform(.useA)
      try await files.write(rewriting.text, to: files.folder.appending(path: name))
      try files.check("\(name) reloaded")
      await files.undo()
      try files.check("\(name) undone")
      await files.redo()
      try files.check("\(name) redone")
    }
  }

  // MARK: Decisions

  @Test(arguments: Kind.merges, [LineArrangement.aligned, .connected])
  func everyDecisionAtOnceAndBack(kind: Kind, arrangement: LineArrangement) async throws {
    let files = try await LongFiles(kind)
    files.controller.show(arrangement)
    let commands: [SessionCommand] = [
      .resolveAllWithA, .reopenAllConflicts, .resolveAllWithB,
    ]
    for command in commands {
      await files.perform(command)
      try files.check("\(command)")
    }
    await files.controller.resetEveryDecision()
    files.controller.endEvent()
    try files.check("reset")
    while files.undoManager.canUndo {
      await files.undo()
      try files.check("undone")
    }
    while files.undoManager.canRedo {
      await files.redo()
      try files.check("redone")
    }
  }

  /// Without a base, the lines that both sides share are a change of both, which can be decided
  /// as well.
  @Test(arguments: Kind.merges)
  func everyBlockThatTakesNothingAndBack(kind: Kind) async throws {
    let files = try await LongFiles(kind)
    let presentation = files.controller.presentation
    for block in presentation.changes.blocks.indices {
      presentation.setCurrentBlock(block)
      await files.perform(.useNone)
      try files.check("block \(block)")
    }
    while files.undoManager.canUndo {
      await files.undo()
      try files.check("undone")
    }
  }

  @Test(arguments: Kind.merges)
  func decisionsAfterAReload(kind: Kind) async throws {
    let files = try await LongFiles(kind)
    try await files.write(Rewriting.muchShorter.text)
    for command in [SessionCommand.useA, .useNone, .resolveAllWithB, .reopenAllConflicts] {
      await files.perform(command)
      try files.check("\(command)")
    }
    await files.controller.resetEveryDecision()
    files.controller.endEvent()
    try files.check("reset")
    #expect(files.prompts.discardedHandwritingCounts.isEmpty == false)
    while files.undoManager.canUndo {
      await files.undo()
      try files.check("undone")
    }
  }

  // MARK: Typing

  /// The first and the last visible lines around each bar, those before the bar at the end of the
  /// file among them.
  nonisolated static let linesBesideBars = [
    "line 4", "line 6", "line 97", "line 99", "line 151", "line 153",
  ]

  @Test(arguments: linesBesideBars, Input.allCases)
  func manyLinesPutInBesideABar(line: String, input: Input) async throws {
    let files = try await LongFiles(.mergetool)
    let result = try files.controller.mergeResult
    let row = try files.resultRow(of: line)
    let range = try #require(Range(result.textRange(ofRows: row..<row + 1)))
    let text = input == .deleteBackward ? "" : LongFiles.text(lineCount: 300)

    try files.controller.type(text, over: range, with: input)
    files.controller.endEvent()
    try files.check("typed")
    await files.undo()
    try files.check("undone")
    await files.redo()
    try files.check("redone")
  }

  @Test(arguments: linesBesideBars)
  func linesDeletedBesideABar(line: String) async throws {
    let files = try await LongFiles(.mergetool)
    let result = try files.controller.mergeResult
    let row = try files.resultRow(of: line)
    // The line with its line break.
    let start = result.textRange(ofRows: row..<row + 1).location
    let range = start..<start + line.utf16.count + 1

    try files.controller.type("", over: range, with: .deleteBackward)
    files.controller.endEvent()
    #expect(try !files.controller.presentation.mergeResult.text.contains("\n\(line)\n"))
    try files.check("deleted")
    await files.undo()
    try files.check("undone")
    await files.redo()
    try files.check("redone")
  }

  /// The run that was typed beside opens in every pane, and the line that is typed in stays where
  /// it is, also below the bar; the panes above stand beside the result again.
  @Test(arguments: linesBesideBars, [LineArrangement.aligned, .connected])
  func lineTypedInStaysInPlaceAsItsRunOpens(
    line: String, arrangement: LineArrangement
  ) async throws {
    let files = try await LongFiles(.mergetool)
    files.controller.show(arrangement)
    let result = try files.controller.mergeResult
    let row = try files.resultRow(of: line)
    let textView = try files.controller.resultTextView
    textView.setSelectedRange(result.textRange(ofRows: row..<row + 1))
    textView.scrollRangeToVisible(textView.selectedRange())
    files.controller.window?.contentView?.layoutSubtreeIfNeeded()
    let runCount = result.collapsedRuns.count
    func place() -> CGFloat {
      result.verticalSpan(ofRows: row..<row + 1).lowerBound - Windows.scrollOffset(of: result)
    }
    let before = place()

    textView.insertText("typed", replacementRange: NSRange(location: NSNotFound, length: 0))
    files.controller.window?.contentView?.layoutSubtreeIfNeeded()

    #expect(abs(place() - before) < 1)
    let panes = Windows.panes(of: files.controller)
    #expect(panes.allSatisfy { $0.collapsedRuns.count == runCount - 1 })
    let reading = CGPoint(x: 0, y: Theme.readingLine * result.documentView.visibleRect.height)
    let gridRow = files.controller.presentation.gridRow(
      ofRow: result.hit(at: reading).row, in: result)
    for (_, pane) in files.controller.layout.sourcePanes {
      let hit = files.controller.presentation.gridRow(ofRow: pane.hit(at: reading).row, in: pane)
      #expect(abs(hit - gridRow) <= 1)
    }
    try files.check()
  }

  /// A run that the user opened and then worked in has no sign to collapse it, and stays open.
  @Test func openedRunThatWasWorkedInCollapsesNoMore() async throws {
    let files = try await LongFiles(.mergetool)
    let presentation = files.controller.presentation
    let run = try #require(presentation.collapsed.runs.last)
    presentation.collapsed.expand(run)
    presentation.showCollapsedRuns()
    let panes = Windows.panes(of: files.controller)
    #expect(panes.allSatisfy { $0.expandedRuns.count == 1 })
    let first = try files.resultRow(of: "line 160")
    let range = try files.controller.mergeResult.textRange(ofRows: first..<first + 20)

    try files.controller.type(
      "", over: range.location..<range.upperBound, with: .deleteBackward)
    files.controller.endEvent()

    #expect(panes.allSatisfy { $0.expandedRuns.isEmpty })
    let pane = try files.controller.mergeResult
    presentation.pane(pane, didAskToCollapse: CollapsedRun(rows: first..<first + 1))
    try files.check()
  }

  /// The window takes over a change that it did not hear of beforehand in two steps, and may show
  /// its runs between them; every pane has the same runs afterwards, whether it did or not.
  @Test(arguments: [true, false])
  func linesThatGoWithoutAnnouncement(showsRunsBetweenTheSteps: Bool) async throws {
    let files = try await LongFiles(.mergetool)
    let result = try files.controller.mergeResult
    let row = try files.resultRow(of: "line 151")
    let line = result.textRange(ofRows: row..<row + 1)
    let runCount = result.collapsedRuns.count
    files.undoManager.registerUndo(withTarget: files.controller) { _ in }
    files.controller.endEvent()

    result.documentView.textStorage?.replaceCharacters(
      in: NSRange(location: line.location, length: line.length + 1), with: "")
    if showsRunsBetweenTheSteps {
      files.controller.presentation.showCollapsedRuns()
      #expect(result.collapsedRuns.count == runCount - 1)
    }
    // The history of undo ends once the window has shown the result anew.
    while files.undoManager.canUndo, !Task.isCancelled {
      await Task.yield()
    }
    try files.check()
  }

  /// Reload shows the text of the file at the place that the user looked at.
  @Test func reloadLeavesTheLineAtTheTopOfTheResultInPlace() async throws {
    let files = try await LongFiles(.mergetool)
    let result = try files.controller.mergeResult
    result.documentView.scroll(CGPoint(x: 0, y: result.documentView.frame.height))
    let lineAtTheTop = {
      let row = result.hit(at: CGPoint(x: 0, y: 1)).row
      return (result.documentView.string as NSString).substring(
        with: result.textRange(ofRows: row..<row + 1))
    }
    let line = lineAtTheTop()
    // The first bar lies above.
    try #require(files.resultRow(of: line) >= 97)

    try await files.write(Rewriting.asLong.text)
    #expect(lineAtTheTop() == line)
    try files.controller.checkResultIsShownAsModelled()
  }

  @Test(arguments: Input.allCases)
  func everythingReplaced(input: Input) async throws {
    let files = try await LongFiles(.mergetool)
    await files.perform(.resolveAllWithA)
    await files.perform(.showAllLines)
    let length = try files.controller.mergeResult.documentView.string.utf16.count
    let text = input == .deleteBackward ? "" : LongFiles.text(lineCount: 30)

    try files.controller.type(text, over: 0..<length, with: input)
    files.controller.endEvent()
    // The pane shows no row after the line break at the end of the file, which stays.
    #expect(try files.controller.presentation.mergeResult.text == text + "\n")
    try files.check("replaced")
    await files.perform(.collapseUnchangedLines)
    try files.check("collapsed")
    await files.undo()
    await files.perform(.collapseUnchangedLines)
    try files.check("undone and collapsed")
    await files.redo()
    try files.check("redone while collapsed")
  }

  /// What replaces or removes a selection.
  enum SelectionEdit: CaseIterable, CustomTestStringConvertible {
    case typing, deleteBackward, cut, paste

    var testDescription: String { "\(self)" }

    /// Edits the selection of `textView` as the user does.
    @MainActor
    func perform(in textView: NSTextView) {
      switch self {
      case .typing: textView.insertText("x", replacementRange: textView.selectedRange())
      case .deleteBackward: textView.deleteBackward(nil)
      // Cut deletes so, once the text is on the clipboard, which belongs to the user.
      case .cut: textView.delete(nil)
      case .paste:
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("x", forType: .string)
        textView.readSelection(from: pasteboard)
      }
    }
  }

  /// An edit of a selection that takes in several bars opens each of them first, so that nothing
  /// goes unseen, and leaves the others; the same edit then changes the text.
  @Test(arguments: SelectionEdit.allCases, [nil, "line 151"])
  func selectionOverSeveralBarsIsEditedOnceTheyAreOpen(
    edit: SelectionEdit, lastLine: String?
  ) async throws {
    let files = try await LongFiles(.mergetool)
    await files.perform(.resolveAllWithA)
    let result = try files.controller.mergeResult
    try #require(result.collapsedRuns.count == 3)
    let text = result.documentView.string
    let end = try lastLine.map { line in
      let row = try files.resultRow(of: line)
      return result.textRange(ofRows: row..<row + 1).upperBound
    }
    let selection = NSRange(location: 0, length: end ?? text.utf16.count)
    let textView = try files.controller.resultTextView
    textView.setSelectedRange(selection)

    edit.perform(in: textView)
    files.controller.endEvent()
    #expect(result.documentView.string == text)
    #expect(result.collapsedRuns.count == (lastLine == nil ? 0 : 1))
    #expect(textView.selectedRange() == selection)
    try files.check("opened")

    textView.setSelectedRange(selection)
    edit.perform(in: textView)
    files.controller.endEvent()
    let isInsertion = edit == .typing || edit == .paste
    #expect(
      result.documentView.string
        == (text as NSString).replacingCharacters(in: selection, with: isInsertion ? "x" : ""))
    try files.check("edited")
    await files.undo()
    #expect(result.documentView.string == text)
    try files.check("undone")
  }

  /// Selecting, typing, expanding and collapsing in any order, in a window as it opens.
  @Test(arguments: [121, 122, 123] as [UInt64])
  func randomWorkInCollapsedLines(seed: UInt64) async throws {
    var generator = SplitMix64(seed: seed)
    let files = try await LongFiles(.mergetool)
    let presentation = files.controller.presentation
    let result = try files.controller.mergeResult
    let textView = try files.controller.resultTextView
    for step in 0..<40 {
      let length = result.documentView.string.utf16.count
      let action = Int.random(in: 0..<10, using: &generator)
      switch action {
      case 0..<5:
        // Often everything or from bar to bar, else a few characters.
        let start = Int.random(in: 0...length, using: &generator)
        let end =
          Bool.random(using: &generator) ? start + 3 : Int.random(in: 0...length, using: &generator)
        let isEverything = Int.random(in: 0..<4, using: &generator) == 0
        textView.setSelectedRange(
          isEverything
            ? NSRange(0..<length) : NSRange(min(start, end)..<min(max(start, end), length)))
        SelectionEdit.allCases.randomElement(using: &generator)?.perform(in: textView)
      case 5:
        if let run = result.collapsedRuns.randomElement(using: &generator) {
          presentation.pane(result, didAskToExpand: run)
        }
      case 6:
        if let run = result.expandedRuns.randomElement(using: &generator) {
          presentation.pane(result, didAskToCollapse: run)
        }
      case 7: await files.perform(.collapseUnchangedLines)
      default: files.undoManager.canUndo ? await files.undo() : await files.redo()
      }
      files.controller.endEvent()
      try files.check("seed \(seed), step \(step), action \(action)")
    }
  }

  @Test(arguments: ["line 17", "line "], ["", "one\ntwo\nthree"])
  func matchesBehindBarsReplacedAllAtOnce(needle: String, replacement: String) async throws {
    try await FindPasteboard.preserving {
      let files = try await LongFiles(.mergetool)
      let window = try #require(files.controller.window)
      defer { window.close() }
      let driver = SearchDriver(files.controller)
      #expect(try driver.send(.findAndReplace))
      // Lines 170 to 179 lie behind the last bar, and others behind each.
      try driver.type(needle)
      await driver.waitForMatches { driver.search.matches.contains { $0.row > 160 } }
      try driver.typeReplacement(replacement)
      #expect(try driver.send(.replaceAll))
      files.controller.endEvent()
      #expect(try !files.controller.presentation.mergeResult.text.contains("line 17"))
      try files.check("replaced")
      await files.undo()
      try files.check("undone")
    }
  }

  // MARK: Earlier work

  @Test func workPutBackIntoAMergeThatCollapsesItsLines() async throws {
    for rewriting in Rewriting.allCases {
      let work = WorkFolder()
      let left = try await LongFiles(.mergetool, work: work)
      try await left.write(rewriting.text)
      work.timer.fire()
      await left.controller.workKeeper?.lastOperation?.value
      let inputs = left.controller.presentation.changes.session.inputs
      let kept = try #require(try await work.work(of: inputs))

      let restored = try await LongFiles(.mergetool, work: work)
      restored.controller.restore(EarlierWork(key: MergeKey(inputs), work: kept))
      restored.controller.endEvent()
      #expect(try restored.controller.presentation.mergeResult.text == rewriting.text)
      try restored.check("\(rewriting) restored")
      await restored.undo()
      try restored.check("\(rewriting) undone")
    }
  }

  // MARK: Views

  /// What changes how a window shows its lines.
  enum Switch: CaseIterable, CustomTestStringConvertible {
    case comparisonMode, arrangement, lineWrapping, ignoredChanges, invisibles, hiddenBase
    case maximizedResult, swappedSides, allLines

    var testDescription: String { "\(self)" }

    /// Switches over in `files` and back, with `check` after each step.
    @MainActor
    func perform(in files: LongFiles, check: (Comment) throws -> Void) async throws {
      let controller = files.controller
      switch self {
      case .comparisonMode:
        for mode in [ComparisonMode.exact, .ignoreAllWhitespace, .ignoreWhitespaceAmount] {
          await controller.switchComparison(to: ComparisonOptions(mode: mode))
          controller.endEvent()
          try check("\(mode)")
        }
        for _ in 0..<2 {
          await files.undo()
          try check("mode undone")
        }
      case .arrangement:
        for arrangement in LineArrangement.allCases + [.aligned] {
          controller.show(arrangement)
          try check("\(arrangement)")
        }
      default:
        let commands: [SessionCommand] =
          switch self {
          case .lineWrapping: [.toggleLineWrapping, .toggleLineWrapping]
          case .ignoredChanges: [.toggleIgnoredChanges, .toggleIgnoredChanges]
          case .invisibles: [.toggleInvisibles, .toggleInvisibles]
          case .hiddenBase: [.toggleBase, .toggleBase]
          case .maximizedResult: [.toggleResultMaximized, .toggleResultMaximized]
          case .swappedSides: [.swapSides, .swapSides]
          default: [.showAllLines, .collapseUnchangedLines]
          }
        for command in commands where controller.canPerform(command) {
          await files.perform(command)
          try check("\(command)")
        }
      }
    }
  }

  @Test(arguments: Kind.allCases, Switch.allCases)
  func viewSwitchedBeforeAndRightAfterAReload(kind: Kind, view: Switch) async throws {
    for rewriting in [Rewriting.empty, .muchLonger] {
      let files = try await LongFiles(kind)
      try await view.perform(in: files) { try files.check("\($0), before") }
      try await files.write(rewriting.text)
      try await view.perform(in: files) { try files.check("\($0), \(rewriting)") }
      while files.undoManager.canUndo {
        await files.undo()
        try files.check("\(rewriting) undone")
      }
    }
  }

  /// A window that wraps its lines counts those of every row, which follow each change as well.
  @Test(arguments: Kind.allCases, [LineArrangement.aligned, .connected])
  func reloadWhileLinesWrap(kind: Kind, arrangement: LineArrangement) async throws {
    let files = try await LongFiles(kind)
    files.controller.show(arrangement)
    await files.perform(.toggleLineWrapping)
    let long = String(repeating: "word ", count: 200)
    for text in [LongFiles.text([5: long, 190: long], lineCount: 210), "\(long)\n", ""] {
      try await files.write(text)
      try files.check("\(text.count) characters")
    }
    while files.undoManager.canUndo {
      await files.undo()
      try files.check("undone")
    }
  }

  // MARK: Copies in a comparison

  @Test(arguments: LineArrangement.allCases)
  func copiesOfChangesAndAReloadAfterThem(arrangement: LineArrangement) async throws {
    let files = try await LongFiles(.comparison)
    files.controller.show(arrangement)
    files.controller.presentation.setCurrentBlock(0)
    for command in [SessionCommand.copyToRight, .copyAllChangesToRight]
    where files.controller.canPerform(command) {
      await files.perform(command)
      try files.check("\(command)")
    }
    try await files.write(Rewriting.muchShorter.text)
    try files.check("reloaded")
    while files.undoManager.canUndo {
      await files.undo()
      try files.check("undone")
    }
    while files.undoManager.canRedo {
      await files.redo()
      try files.check("redone")
    }
  }
}
