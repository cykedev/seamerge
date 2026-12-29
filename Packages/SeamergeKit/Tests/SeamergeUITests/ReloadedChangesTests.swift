import AppKit
import MergeModel
import PaneKit
import SessionStorageTestSupport
import Testing
import TextBasics

@testable import SeamergeUI
@testable import SessionStorage

/// A result file in which another app changed a few lines, as a formatter does: reloading it
/// takes those lines alone, and shows them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ReloadedChangesTests {
  /// A long merge whose only conflict is decided for B and which is saved, with its last lines
  /// in view.
  private static func savedMerge() async throws -> LongFiles {
    let files = try await LongFiles(.mergetool)
    files.controller.presentation.setCurrentBlock(
      files.controller.presentation.navigation.firstOpenConflict)
    await files.perform(.useB)
    #expect(await files.controller.save())
    try scrollToTheEnd(of: files)
    return files
  }

  private static func scrollToTheEnd(of files: LongFiles) throws {
    let result = try files.controller.mergeResult
    result.documentView.scroll(CGPoint(x: 0, y: result.documentView.frame.height))
    files.controller.window?.contentView?.layoutSubtreeIfNeeded()
  }

  /// The text of the result file with each line of `changes` in place of the one it names.
  private static func text(
    of files: LongFiles, changing changes: KeyValuePairs<String, String>
  ) throws -> String {
    try changes.reduce(String(contentsOf: files.file, encoding: .utf8)) { text, change in
      text.replacing("\n\(change.key)\n", with: "\n\(change.value)\n")
    }
  }

  @Test func linesThatAFormatterChangesAreAllThatAReloadTakes() async throws {
    let files = try await Self.savedMerge()
    let presentation = files.controller.presentation
    let before = try (text: presentation.mergeResult.text, presentation.mergeResult.document)
    let hiddenLines = presentation.collapsed.runs.map(\.rows)
    try #require(hiddenLines.count == 3)
    let formatted = ["  line 40", "  line 60", "  line 80"]

    try await files.write(
      Self.text(
        of: files,
        changing: [
          "line 40": formatted[0], "line 60": formatted[1], "line 80": formatted[2],
        ]))

    #expect(files.prompts.questions == ["reload changed result.txt"])
    let result = try presentation.mergeResult
    #expect(try result.text == String(contentsOf: files.file, encoding: .utf8))
    // The decision stands, and only the block of the three lines counts as typed.
    #expect(
      result.document.segments.map(\.state) == [
        .untouched, .chosen, .edited, .auto, .untouched, .auto, .untouched,
      ])
    // The first of them is in view, and each stands out in the block that opened.
    let pane = try files.controller.mergeResult
    let rows = try formatted.map(files.resultRow(of:))
    #expect(pane.showsWhole(rows: rows[0]..<rows[0] + 1))
    for source in files.controller.layout.sourcePanes.map(\.pane) {
      let lines = source.documentView.string.components(separatedBy: "\n")
      let row = try #require(lines.firstIndex(of: "line 40"))
      #expect(source.showsWhole(rows: row..<row + 1))
    }
    #expect(pane.content.rowTints.filter { $0.value == .handwritten }.keys.sorted() == rows)
    #expect(presentation.collapsed.runs.map(\.rows) == Array(hiddenLines.dropFirst()))
    try files.check("reloaded")

    await files.undo()
    #expect(try presentation.mergeResult.text == before.text)
    #expect(try presentation.mergeResult.document.segments == before.1.segments)
    try files.check("undone")
    await files.redo()
    #expect(try presentation.mergeResult.text == result.text)
    #expect(try presentation.mergeResult.document.segments == result.document.segments)
    try files.check("redone")
  }

  /// Reload, undo and redo go to the first changed line, unless one of the changed lines is in
  /// view.
  @Test func changedLinesComeIntoViewUnlessOneOfThemIs() async throws {
    let files = try await Self.savedMerge()
    let pane = try files.controller.mergeResult
    let isInView = { (line: String) in
      let row = try files.resultRow(of: line)
      return pane.showsWhole(rows: row..<row + 1)
    }

    try await files.write(Self.text(of: files, changing: ["line 40": "line forty"]))
    #expect(try isInView("line forty"))
    try Self.scrollToTheEnd(of: files)
    await files.undo()
    #expect(try isInView("line 40"))
    try Self.scrollToTheEnd(of: files)
    await files.redo()
    #expect(try isInView("line forty"))

    try Self.scrollToTheEnd(of: files)
    let place = Windows.scrollOffset(of: pane)
    #expect(try isInView("line 151"))
    try await files.write(
      Self.text(of: files, changing: ["line 60": "line sixty", "line 151": "line one-five-one"]))
    #expect(try isInView("line one-five-one"))
    #expect(Windows.scrollOffset(of: pane) == place)
  }

  /// A formatter that indents every line leaves nothing to tell the lines of one block from those
  /// of the next: deciding the conflict that was still open adds its line and takes none away.
  @Test func decisionAfterAFormatterChangedEveryLineTakesNoneAway() async throws {
    let files = try await LongFiles(.mergetool)
    let presentation = files.controller.presentation
    try #require(presentation.currentBlock == 0)
    let formatted = LongFiles.base.split(separator: "\n").map { "  \($0)\n" }.joined()

    try await files.write(formatted)
    #expect(try presentation.mergeResult.text == formatted)
    #expect(presentation.currentBlock == 0)
    await files.perform(.useB)

    let lines = try presentation.mergeResult.text.split(separator: "\n")
    #expect(lines.count { $0 == "line 3 from B" } == 1)
    #expect(lines.filter { $0 != "line 3 from B" } == formatted.split(separator: "\n"))
    try files.check("decided")
  }

  /// A file that ends its lines otherwise has no other lines: the result is written so from now
  /// on, and everything else stays.
  @Test func fileThatOnlyEndsItsLinesOtherwiseKeepsEveryDecision() async throws {
    let files = try await Self.savedMerge()
    let presentation = files.controller.presentation
    let segments = try presentation.mergeResult.document.segments
    let text = try String(contentsOf: files.file, encoding: .utf8).replacing("\n", with: "\r\n")

    try await files.write(text)

    #expect(try presentation.mergeResult.document.segments == segments)
    #expect(files.controller.saving?.format.lineEnding == .crlf)
    #expect(await files.controller.save())
    #expect(try Data(contentsOf: files.file) == Data(text.utf8))
  }

  /// The window moves as undo does, so VoiceOver hears as much: how many places changed, and
  /// where the current block is if it is another one now.
  @Test func voiceOverHearsHowManyPlacesAReloadChanged() async throws {
    let files = try await Self.savedMerge()
    var announcements: [String] = []
    files.controller.presentation.announce = { announcements.append($0) }

    try await files.write(Self.text(of: files, changing: ["line 40": "a", "line 60": "b"]))
    #expect(announcements == ["Reloaded: 2 changed places. All Conflicts Resolved"])

    files.controller.presentation.setCurrentBlock(0)
    announcements = []
    try await files.write(Self.text(of: files, changing: ["line 150 from B": "c"]))
    #expect(announcements.count == 1)
    let outcome = "Reloaded: 1 changed place. All Conflicts Resolved. "
    #expect(announcements.first?.hasPrefix(outcome) == true)
    #expect(files.controller.presentation.currentBlock == 2)

    announcements = []
    let text = try String(contentsOf: files.file, encoding: .utf8)
    try await files.write(text.replacing("\n", with: "\r\n"))
    #expect(announcements == ["Reloaded: no lines changed. All Conflicts Resolved"])
  }

  /// A merge that opens again with the text of a shorter file shows the same place in the result
  /// and in the panes above.
  @Test func shorterTextPutBackLiesBesideTheLinesItBelongsTo() async throws {
    let work = WorkFolder()
    let left = try await LongFiles(.mergetool, work: work)
    left.controller.presentation.setCurrentBlock(1)
    try await left.write(LongFiles.text(lineCount: 140))
    work.timer.fire()
    await left.controller.workKeeper?.lastOperation?.value
    let inputs = left.controller.presentation.changes.session.inputs
    let kept = try #require(try await work.work(of: inputs))

    let files = try await LongFiles(.mergetool, work: work)
    files.controller.restore(EarlierWork(key: MergeKey(inputs), work: kept))
    files.controller.endEvent()
    files.controller.window?.contentView?.layoutSubtreeIfNeeded()

    let result = try files.controller.mergeResult
    let presentation = files.controller.presentation
    // The line that both sides of the current block replaced lies in view in every pane.
    let row = try files.resultRow(of: "line 100")
    #expect(result.showsWhole(rows: row..<row + 1))
    for (_, pane) in files.controller.layout.sourcePanes {
      let block = pane.content.blocks[1].rows
      #expect(pane.showsWhole(rows: block))
    }
    #expect(try presentation.mergeResult.document.segments.last?.state == .edited)
  }

  /// The window compares the texts while the user goes on; the reload then takes the file over
  /// the result as it is by then.
  @Test func decisionMadeWhileTheTextsAreComparedBelongsToTheResultBefore() async throws {
    let files = try await LongFiles(.mergetool)
    let presentation = files.controller.presentation
    files.prompts.whileAskingToReloadChangedFile = {
      // Runs as soon as the window waits for the comparison.
      Task {
        presentation.setCurrentBlock(0)
        files.controller.perform(.useA)
        files.controller.endEvent()
      }
    }
    let text = LongFiles.text([60: "written elsewhere"])

    try await files.write(text)

    #expect(try presentation.mergeResult.text == text)
    await files.undo()
    #expect(try presentation.mergeResult.document.segments[1].state == .chosen)
    #expect(try presentation.mergeResult.text.contains("line 3 from A\n"))
    await files.undo()
    #expect(try presentation.mergeResult.document.openConflictCount == 1)
    #expect(!files.undoManager.canUndo)
  }

  /// A window that closes meanwhile takes nothing over and leaves the file.
  @Test func windowThatClosesWhileTheTextsAreComparedLeavesTheFile() async throws {
    let files = try await LongFiles(.mergetool)
    var outcomes: [SessionOutcome] = []
    files.controller.onFinish = { outcomes.append($0) }
    let loaded = try files.controller.presentation.mergeResult.text
    files.prompts.whileAskingToReloadChangedFile = {
      Task { files.controller.cancel() }
    }
    let text = LongFiles.text([60: "written elsewhere"])

    try await files.write(text)

    #expect(outcomes == [.cancelled])
    #expect(try files.controller.presentation.mergeResult.text == loaded)
    #expect(try String(contentsOf: files.file, encoding: .utf8) == text)
  }

  // MARK: A file that another app is still writing

  /// A merge of files in a temporary folder whose result file another app writes piece by piece,
  /// while the window waits in a time that the test passes.
  private static func mergeWaitingForItsFile() async throws -> (LongFiles, QuietTime) {
    let quietTime = QuietTime()
    let files = try await LongFiles(.mergetool, pauseBetweenLooks: { try await quietTime.wait() })
    files.controller.watchFiles()
    return (files, quietTime)
  }

  /// The window asks once, when the command is done, and reload takes the whole text.
  @Test func fileThatACommandStillWritesIsAskedAboutOnceItIsDone() async throws {
    let (files, quietTime) = try await Self.mergeWaitingForItsFile()
    let text = LongFiles.text([60: "written elsewhere"])
    let watch = files.controller.diskWatch

    try Data().write(to: files.file)
    watch.filesMayHaveChanged()
    for piece in [text.prefix(400), text.prefix(900), text[...]] {
      await quietTime.waitForWait { true }
      #expect(files.prompts.questions.isEmpty)
      try Data(piece.utf8).write(to: files.file)
      quietTime.pass()
    }
    await quietTime.waitForWait { true }
    quietTime.pass()
    while files.prompts.questions.isEmpty || watch.isReloading, !Task.isCancelled {
      await Task.yield()
    }

    #expect(files.prompts.questions == ["reload changed result.txt"])
    #expect(try files.controller.presentation.mergeResult.text == text)
  }

  /// Saving never waits: a change that the window has not asked about yet is asked about before
  /// anything is written, and not again afterwards.
  @Test func savingWhileTheFileIsBeingWrittenAsksAtOnce() async throws {
    let (files, quietTime) = try await Self.mergeWaitingForItsFile()
    await files.perform(.resolveAllWithB)
    let text = LongFiles.text([60: "written elsewhere"])
    try Data(text.utf8).write(to: files.file)
    let watch = files.controller.diskWatch
    watch.filesMayHaveChanged()
    await quietTime.waitForWait { true }

    #expect(await !files.controller.save())

    #expect(files.prompts.questions == ["reload changed result.txt"])
    #expect(try String(contentsOf: files.file, encoding: .utf8) == text)
    #expect(try files.controller.presentation.mergeResult.text == text)
    quietTime.pass()
    await watch.reloadChangedFiles()
    #expect(files.prompts.questions.count == 1)
  }
}
