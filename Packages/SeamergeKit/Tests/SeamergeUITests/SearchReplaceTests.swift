import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Replacing in the result through Find and Replace: the edits pass through the result document
/// as typing does, never touch a preview, and each replacement is one step of undo with its
/// name, after which typing starts a step of its own.
///
/// The finder keeps its search text on the find pasteboard of the system, which every app
/// shares; each test puts back what it held, whether the test passes or not.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SearchReplaceTests {
  /// The window of the merge of nine blocks with an undo manager that groups nothing by itself,
  /// so that only the window can join edits into one step, and the find bar open for replacing.
  private static func window() async throws -> (SessionWindowController, SearchDriver) {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let controller = try Windows.controller(
      for: try await EditingFixture.nineBlocks(), undoManager: undoManager)
    let driver = SearchDriver(controller)
    #expect(try driver.send(.findAndReplace))
    return (controller, driver)
  }

  /// Searches for `needle`, waits for `count` matches and puts `replacement` into the field for
  /// replacing.
  private static func prepare(
    _ driver: SearchDriver, replacing needle: String, matches count: Int, with replacement: String
  ) async throws {
    try driver.type(needle)
    await driver.waitForMatches(count: count)
    try driver.typeReplacement(replacement)
  }

  /// Replaces every `needle` in the result of `controller` as the finder does, all at once or,
  /// with `oneByOne`, each on its own.
  private static func replace(
    _ needle: String, with replacement: String, in controller: SessionWindowController,
    oneByOne: Bool = false
  ) throws {
    let search = controller.presentation.search
    search.scope = .pane(try controller.mergeResult)
    let matches = search.string.ranges(of: needle).map { NSRange($0, in: search.string) }
    try #require(!matches.isEmpty)
    try FindPasteboard.holding(needle) {
      for ranges in oneByOne ? matches.reversed().map({ [$0] }) : [matches] {
        try #require(
          search.shouldReplaceCharacters(
            inRanges: ranges.map { NSValue(range: $0) }, with: ranges.map { _ in replacement }))
        for range in ranges.reversed() {
          search.replaceCharacters(in: range, with: replacement)
        }
        search.didReplaceCharacters()
      }
    }
  }

  /// What the user types into the find bar goes into the file or is searched for as typed.
  @Test func spacesTypedIntoTheFindBarStayAsTyped() async throws {
    try await FindPasteboard.preserving {
      let (controller, driver) = try await Self.window()
      let window = try #require(controller.window)
      defer { window.close() }
      try await Self.prepare(driver, replacing: "B", matches: 1, with: "")
      PeriodSubstitution.turnedOn {
        PeriodSubstitution.press("Q  R", handle: window.sendEvent)
      }
      #expect(try driver.replaceField.currentEditor()?.string == "Q  R")
      #expect(try driver.send(.replaceAll))
      #expect(try controller.segmentTexts[5] == "Q  R5\n")

      // The finder goes on to hear of each key in the field for searching.
      try driver.type("")
      PeriodSubstitution.turnedOn {
        PeriodSubstitution.press("Q  R", handle: window.sendEvent)
      }
      #expect(try driver.searchField.currentEditor()?.string == "Q  R")
      await driver.waitForMatches(count: 1)
    }
  }

  @Test func replaceAllIsOneStepOfUndoNamedAfterItAndNeverTouchesAPreview() async throws {
    try await FindPasteboard.preserving {
      let (controller, driver) = try await Self.window()
      let window = try #require(controller.window)
      defer { window.close() }
      let undoManager = controller.sessionUndoManager
      let sources = Windows.panes(of: controller).dropLast().map(\.documentView.string)

      // "B" stands in block 5, taken from B, and in the preview of the conflict of block 3.
      try await Self.prepare(driver, replacing: "B", matches: 1, with: "Q")
      #expect(try driver.send(.replaceAll))
      var texts = try controller.segmentTexts
      #expect(texts[3] == "A3\nB3\n")
      #expect(texts[5] == "Q5\n")
      #expect(try controller.segmentStates[3] == .open)
      #expect(undoManager.undoActionName == "Replace All")
      // Nothing is left to replace until the search finds something again.
      #expect(!controller.canPerform(.replaceAll))
      // The finder searches the changed text anew; only the preview holds "B" now.
      await driver.waitForMatches(count: 0)

      try await Self.prepare(driver, replacing: "u", matches: 5, with: "v")
      #expect(try driver.send(.replaceAll))
      let replaced = try controller.presentation.mergeResult.text
      #expect(
        replaced == "v0\nA1\nv2\nA3\nB3\nv4\nQ5\nv6\n\(EditingFixture.removalNote)\nY7\nv8\n")
      #expect(try controller.segmentStates[3] == .open)
      #expect(Windows.panes(of: controller).dropLast().map(\.documentView.string) == sources)
      try controller.checkResultIsShownAsModelled()
      #expect(undoManager.undoActionName == "Replace All")

      undoManager.undo()
      texts = try controller.segmentTexts
      #expect(
        texts.joined()
          == EditingFixture.loadedText.replacingOccurrences(of: "B5", with: "Q5"))
      #expect(undoManager.redoActionName == "Replace All")
      try controller.checkResultIsShownAsModelled()
      undoManager.undo()
      #expect(try controller.presentation.mergeResult.text == EditingFixture.loadedText)
      #expect(!undoManager.canUndo)
      undoManager.redo()
      #expect(try controller.segmentTexts[5] == "Q5\n")
      #expect(undoManager.undoActionName == "Replace All")
    }
  }

  /// Showing the result takes in all of its lines, so a replacement of thousands of matches shows
  /// it once: the window has the result as it was until the last match is replaced.
  @Test func resultIsShownOnceTheLastMatchIsReplaced() async throws {
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let controller = try Windows.controller(
      for: try await EditingFixture.nineBlocks(), undoManager: undoManager)
    let presentation = controller.presentation
    let pane = try controller.mergeResult
    let text = pane.documentView.string

    undoManager.beginUndoGrouping()
    presentation.paneSearchWillReplace(presentation.search)
    // From the last match to the first, as the finder replaces.
    for (match, replacement) in [("u8", "v8"), ("u4", "v4"), ("u0", "v0\nnew")] {
      let range = try #require(Range((pane.documentView.string as NSString).range(of: match)))
      pane.documentView.setSelectedRange(NSRange(range))
      pane.documentView.insertText(replacement, replacementRange: NSRange(range))
    }
    #expect(try presentation.mergeResult.text == EditingFixture.loadedText)
    presentation.paneSearch(presentation.search, didReplaceAll: true)
    undoManager.endUndoGrouping()

    #expect(
      try presentation.mergeResult.text
        == "v0\nnew\nA1\nu2\nA3\nB3\nv4\nB5\nu6\n\(EditingFixture.removalNote)\nY7\nv8\n")
    #expect(try controller.segmentStates[3] == .open)
    // The text is no longer held for replacements, where each look at it goes through all of it.
    let shown = try presentation.mergeResult
    #expect(shown.resultText == ResultText(shown.text))
    try controller.checkResultIsShownAsModelled("replaced")
    undoManager.undo()
    #expect(pane.documentView.string == text)
    #expect(try presentation.mergeResult.text == EditingFixture.loadedText)
    try controller.checkResultIsShownAsModelled("undone")
    #expect(!undoManager.canUndo)
  }

  /// The line at the top of the result stays there, whatever comes out from behind the bars above
  /// it and however many lines the replacements add there; the panes above stand beside it.
  @Test(arguments: [
    ("line ", "x", "x97"), ("9", "", "line 7"), ("line 1", "x", "line 97"),
    ("line 1", "one\ntwo", "line 97"),
  ])
  func lineAtTheTopStaysThere(
    needle: String, replacement: String, expected: String
  ) async throws {
    let files = try await LongFiles(.mergetool)
    let result = try files.controller.mergeResult
    let row = try files.resultRow(of: "line 97")
    func lineAtTheTop() -> String {
      files.controller.window?.contentView?.layoutSubtreeIfNeeded()
      let row = result.hit(at: CGPoint(x: 0, y: 1)).row
      return (result.documentView.string as NSString).substring(
        with: result.textRange(ofRows: row..<row + 1))
    }
    result.documentView.scroll(
      CGPoint(x: 0, y: result.verticalSpan(ofRows: row..<row + 1).lowerBound))
    try #require(lineAtTheTop() == "line 97")

    try Self.replace(needle, with: replacement, in: files.controller)

    #expect(lineAtTheTop() == expected)
    let presentation = files.controller.presentation
    let reading = CGPoint(x: 0, y: Theme.readingLine * result.documentView.visibleRect.height)
    let gridRow = presentation.gridRow(ofRow: result.hit(at: reading).row, in: result)
    for (_, pane) in files.controller.layout.sourcePanes {
      #expect(abs(presentation.gridRow(ofRow: pane.hit(at: reading).row, in: pane) - gridRow) <= 1)
    }
    files.controller.endEvent()
  }

  /// The block of the insertion point becomes current, wherever the matches lie, and both are as
  /// replacing the matches one by one leaves them.
  @Test(arguments: ["u", "8"])
  func insertionPointKeepsItsBlockCurrent(needle: String) async throws {
    let session = try await EditingFixture.nineBlocks()
    // The changed block of each row that the insertion point can stand in, which are those outside
    // the previews of the open conflicts, if the row lies in one.
    let blocks: KeyValuePairs<Int, Int?> = [
      0: nil, 1: 0, 2: nil, 5: nil, 6: 2, 7: nil, 10: nil,
    ]
    for (row, block) in blocks {
      let places = try [true, false].map { oneByOne in
        let controller = try Windows.controller(for: session)
        let textView = try controller.resultTextView
        let line = try controller.mergeResult.textRange(ofRows: row..<row + 1)
        textView.setSelectedRange(NSRange(location: line.upperBound, length: 0))
        // As after a command that goes to another change, which leaves the insertion point.
        let other = row < 5 ? 3 : 0
        controller.presentation.setCurrentBlock(other)
        try Self.replace(needle, with: "v\nw", in: controller, oneByOne: oneByOne)
        #expect(
          controller.presentation.currentBlock == block ?? other, "insertion point in row \(row)")
        return textView.selectedRange()
      }
      #expect(places[0] == places[1], "insertion point in row \(row)")
    }
  }

  /// Text that an input method still marks stays marked as the focus moves to the find bar; it
  /// counts as typed, and the replacement is a step of its own after it.
  @Test(arguments: [true, false])
  func markedTextStaysAsTypedOnceMatchesAreReplaced(oneByOne: Bool) async throws {
    let controller = try Windows.controller(for: try await EditingFixture.nineBlocks())
    let undoManager = controller.sessionUndoManager
    let textView = try controller.resultTextView
    textView.setSelectedRange(NSRange(location: 0, length: 0))
    textView.setMarkedText(
      "ka", selectedRange: NSRange(location: 2, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    controller.endEvent()
    controller.window?.makeFirstResponder(nil)
    try #require(textView.hasMarkedText())

    try Self.replace("u", with: "v", in: controller, oneByOne: oneByOne)
    controller.endEvent()

    let typed = "ka" + EditingFixture.loadedText
    #expect(!textView.hasMarkedText())
    #expect(try controller.presentation.mergeResult.text == typed.replacing("u", with: "v"))
    try controller.checkResultIsShownAsModelled("replaced")
    undoManager.undo()
    #expect(try controller.presentation.mergeResult.text == typed)
    undoManager.undo()
    #expect(try controller.presentation.mergeResult.text == EditingFixture.loadedText)
    try controller.checkResultIsShownAsModelled("undone")
    #expect(!undoManager.canUndo)
  }

  /// The colors follow every replacement at once, without lexing the result anew.
  @Test func colorsFollowTheReplacements() async throws {
    let controller = try Windows.controller(for: try await SyntaxFixture.merge())
    await SyntaxFixture.lexing(of: controller)
    let result = try controller.mergeResult
    let tokens = try #require(result.syntaxProvider)

    for (needle, replacement) in [("t", "/*\nq"), ("q", ""), ("/*", "*/ let x\n = \"")] {
      try Self.replace(needle, with: replacement, in: controller)
      #expect(result.syntaxProvider === tokens)
      try SyntaxFixture.expectTokens(of: result, asInLexOf: result.content.text, "\(needle)")
    }
  }

  /// Edits that the result did not plan, amid the replacements, keep those before them.
  @Test func unplannedEditAmidAReplacementKeepsWhatWasReplaced() async throws {
    let controller = try Windows.controller(for: try await EditingFixture.nineBlocks())
    let presentation = controller.presentation
    let pane = try controller.mergeResult
    presentation.paneSearchWillReplace(presentation.search)
    let match = (pane.documentView.string as NSString).range(of: "u8")
    pane.documentView.setSelectedRange(match)
    pane.documentView.insertText("v8", replacementRange: match)

    let edit = PaneEdit(range: 0..<2, text: "w0")
    let replacedTexts = pane.carryOut([edit])
    presentation.pane(pane, didCarryOut: [edit], replacing: replacedTexts)
    presentation.paneSearch(presentation.search, didReplaceAll: true)

    #expect(
      try presentation.mergeResult.text
        == EditingFixture.loadedText.replacing("u8", with: "v8").replacing("u0", with: "w0"))
    try controller.checkResultIsShownAsModelled()
  }

  /// A change that nobody announced amid the replacements keeps those before it.
  @Test func unannouncedChangeAmidAReplacementKeepsWhatWasReplaced() async throws {
    let undoManager = UndoManager()
    let controller = try Windows.controller(
      for: try await EditingFixture.nineBlocks(), undoManager: undoManager)
    let presentation = controller.presentation
    let textView = try controller.mergeResult.documentView
    presentation.paneSearchWillReplace(presentation.search)
    let match = (textView.string as NSString).range(of: "u8")
    textView.setSelectedRange(match)
    textView.insertText("v8", replacementRange: match)

    textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 2), with: "w0")
    presentation.paneSearch(presentation.search, didReplaceAll: true)
    // The history of undo ends once the window has shown the result anew.
    while undoManager.canUndo, !Task.isCancelled {
      await Task.yield()
    }

    #expect(
      try presentation.mergeResult.text
        == EditingFixture.loadedText.replacing("u8", with: "v8").replacing("u0", with: "w0"))
    try controller.checkResultIsShownAsModelled()
  }

  @Test func replacingOneMatchSaysNothingOfMatchesThatAreGone() async throws {
    try await FindPasteboard.preserving {
      let (controller, driver) = try await Self.window()
      let window = try #require(controller.window)
      defer { window.close() }
      try await Self.prepare(driver, replacing: "u", matches: 5, with: "w")
      let heard = driver.announcements
      #expect(heard.last == "5 matches in 1 pane")

      driver.perform(.replace)

      #expect(try controller.presentation.mergeResult.text.filter { $0 == "u" }.count == 4)
      // The matches went with the change of the text, which is no result of a search.
      #expect(driver.announcements == heard)
      #expect(controller.canPerform(.replaceAll))
    }
  }

  /// Find searches all panes and shows its first match in A; Find and Replace goes on in the
  /// result, where only the insertion point stands.
  @Test func replaceAfterFindInAllPanesReplacesTheNextMatchOfTheResult() async throws {
    try await FindPasteboard.preserving {
      let controller = try Windows.controller(for: try await EditingFixture.nineBlocks())
      let window = try #require(controller.window)
      defer { window.close() }
      let driver = SearchDriver(controller)
      let textView = try controller.resultTextView
      window.makeFirstResponder(textView)
      let end = (textView.string as NSString).range(of: "u0")
      textView.setSelectedRange(NSRange(location: NSMaxRange(end), length: 0))

      try driver.send(.find)
      try driver.type("u")
      await driver.waitForMatches { driver.search.panesWithMatches.count > 1 }
      try driver.send(.findAndReplace)
      try driver.typeReplacement("new")
      driver.perform(.replace)

      #expect(
        try controller.presentation.mergeResult.text
          == EditingFixture.loadedText.replacing("u2", with: "new2"))
      try controller.checkResultIsShownAsModelled()
    }
  }

  @Test func replaceIsAStepOfItsOwnAndTypingAfterItAnother() async throws {
    try await FindPasteboard.preserving {
      let (controller, driver) = try await Self.window()
      let window = try #require(controller.window)
      defer { window.close() }
      let undoManager = controller.sessionUndoManager
      try await Self.prepare(driver, replacing: "u8", matches: 1, with: "w8")
      driver.perform(.nextMatch)

      driver.perform(.replace)
      #expect(try controller.segmentTexts[8] == "w8\n")
      #expect(undoManager.undoActionName == "Replace")
      // The search found the text, so Replace All stays at hand after a replacement.
      #expect(controller.canPerform(.replaceAll))

      // Typing right where the replacement ended is a step of its own.
      let end = try NSMaxRange(
        (controller.mergeResult.documentView.string as NSString).range(of: "w8"))
      undoManager.beginUndoGrouping()
      try controller.type("!", over: end..<end, with: .insertText)
      undoManager.endUndoGrouping()
      let typed = try controller.segmentTexts
      #expect(typed[8] == "w8!\n")
      #expect(undoManager.undoActionName == "Typing")
      undoManager.undo()
      #expect(try controller.segmentTexts[8] == "w8\n")
      #expect(undoManager.undoActionName == "Replace")
      undoManager.undo()
      #expect(try controller.presentation.mergeResult.text == EditingFixture.loadedText)
    }
  }
}
