import AppKit
import ByteCompare
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import Synchronization
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Any file as its bytes with View > Show As > Hex, and back: at the same change, with the copied
/// changes that are not saved and their steps of undo.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ShowAsTests {
  /// A file of settings whose third change puts a no-break space in place of a space, which no one
  /// sees among the lines.
  private static let settings: (old: String, new: String) = {
    var old = (1...120).map { "option\($0) = value \($0)" }
    var new = old
    new[9] = "option10 = off"
    new[49] = "option50 = another value"
    old[89] = "title = Kahler Asten"
    new[89] = "title = Kahler\u{A0}Asten"
    new.insert("option111b = inserted", at: 111)
    func text(_ lines: [String]) -> String { lines.joined(separator: "\n") + "\n" }
    return (text(old), text(new))
  }()

  private func settingsWindow(
    undoManager: UndoManager = UndoManager(), prompts: PromptRecorder = PromptRecorder(),
    settings: UserSettings = .private(),
    compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing,
    window: SessionWindow = SessionWindow()
  ) async throws -> SessionWindowController {
    try Windows.controller(
      for: try await WritableComparisons.diff(old: Self.settings.old, new: Self.settings.new),
      prompts: prompts, undoManager: undoManager, settings: settings, compareBytes: compareBytes,
      window: window)
  }

  /// The bytes of the current change on `side` that stand out.
  private func changedBytes(on side: Side, of hex: HexPanes) throws -> [UInt8] {
    try hex.visibleRows.filter(\.isCurrent).flatMap { row in
      try HexReading.row(at: row.row, on: side, of: hex).cells.compactMap { cell in
        if case .byte(let byte, isHighlighted: true) = cell { byte } else { nil }
      }
    }
  }

  // MARK: Two lines that look the same

  /// The use case that any text shows its bytes for: at a line that looks the same on both sides,
  /// Show As > Hex opens at the same change, where `20` stands beside `C2 A0`, and Show As > Text
  /// leads back to where the lines stood.
  @Test func linesThatLookTheSameShowWhereTheirBytesDiffer() async throws {
    let controller = try await settingsWindow()
    let window = try #require(controller.window)
    defer { window.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    // Long enough to scroll, with every line shown.
    controller.showAllLines(nil)
    controller.selectNextChange(nil)
    controller.selectNextChange(nil)
    #expect(controller.toolbarCount == .changes(current: 2, total: 4))
    let right = try #require(controller.layout.sourcePane(.b))
    window.makeFirstResponder(right.documentView)
    let offset = Windows.scrollOffset(of: right)
    #expect(offset > 0)
    #expect(controller.showAsItems == ["✓Text", "(Image)", "Hex"])

    try await controller.choose(.hex)

    let hex = try #require(controller.phase.hex)
    #expect(controller.toolbarCount == .changes(current: 2, total: 4))
    #expect(try changedBytes(on: .a, of: hex) == [0x20])
    #expect(try changedBytes(on: .b, of: hex) == [0xC2, 0xA0])
    #expect(window.firstResponder === hex.panes[.b]?.focusView)
    #expect(controller.showAsItems == ["Text", "(Image)", "✓Hex"])

    try await controller.choose(.text)

    #expect(controller.phase.hex == nil)
    #expect(controller.toolbarCount == .changes(current: 2, total: 4))
    #expect(Windows.scrollOffset(of: right) == offset)
    #expect(!right.isHidden && window.firstResponder === right.documentView)
    #expect(controller.canPerform(.find) && controller.canPerform(.toggleInvisibles))
    #expect(announcements.suffix(2) == ["Hex. 4 Changes", "Text. 4 Changes"])
  }

  /// Whoever scrolled on from the current change finds the lines where they were.
  @Test func linesStayWhereTheUserScrolledThem() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    controller.showAllLines(nil)
    controller.selectNextChange(nil)
    let pane = try #require(controller.presentation.leadingPane)
    pane.scroll(toPlaceRowAtReadingLine: 110, motion: .cut)
    let offset = Windows.scrollOffset(of: pane)
    #expect(!pane.showsWhole(rows: pane.content.blocks[1].rows))

    try await controller.choose(.hex)
    #expect(controller.phase.hex?.current == 1)
    try await controller.choose(.text)

    #expect(controller.presentation.currentBlock == 1)
    #expect(Windows.scrollOffset(of: pane) == offset)
  }

  @Test func changeReachedAmongTheBytesIsTheOneAmongTheLines() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    try await controller.choose(.hex)
    controller.selectLastChange(nil)

    try await controller.choose(.text)

    #expect(controller.presentation.currentBlock == 3)
    let pane = try #require(controller.presentation.leadingPane)
    #expect(pane.showsWhole(rows: pane.content.blocks[3].rows))
  }

  /// A line that the comparison mode counts as equal has a change of its own among the bytes, whose
  /// line comes into view.
  @Test func changeThatTheModeIgnoresLeadsToItsLine() async throws {
    var new = (1...120).map { "line \($0)" }
    let old = new
    new[4] = "line five"
    new[99] = "line  100"
    let session = try await SampleDiffs.diff(
      old: old.joined(separator: "\n"), new: new.joined(separator: "\n"),
      mode: .ignoreWhitespaceAmount)
    let settings = UserSettings.private()
    settings.comparisonMode = .ignoreWhitespaceAmount
    let controller = try Windows.controller(for: session, settings: settings)
    defer { controller.window?.close() }
    #expect(controller.toolbarCount == .changes(current: 0, total: 1))
    try await controller.choose(.hex)
    #expect(controller.toolbarCount == .changes(current: 0, total: 2))
    controller.selectNextChange(nil)

    try await controller.choose(.text)

    let pane = try #require(controller.presentation.leadingPane)
    #expect(pane.showsWhole(rows: 99..<100))
  }

  /// A change of the bytes that ends where a changed line begins belongs to the line before.
  @Test func changeOfTheLineEndingBeforeIsNotThatOfTheLine() async throws {
    let session = try await SampleDiffs.diff(
      old: "one\ra long line that begins the same 1\n",
      new: "one\na long line that begins the same 2\n", mode: .ignoreLineEndings)
    let controller = try Windows.controller(for: session)
    defer { controller.window?.close() }
    #expect(controller.toolbarCount == .changes(current: 0, total: 1))

    try await controller.choose(.hex)

    #expect(controller.toolbarCount == .changes(current: 1, total: 2))
    let hex = try #require(controller.phase.hex)
    #expect(try changedBytes(on: .b, of: hex) == Array("2".utf8))
  }

  @Test func singleColumnGivesWayToBytesAndComesBack() async throws {
    let settings = UserSettings.private()
    settings.showsSingleColumn = true
    let controller = try await settingsWindow(settings: settings)
    defer { controller.window?.close() }
    controller.selectNextChange(nil)
    try #require(controller.layout.showsSingleColumn)

    try await controller.choose(.hex)
    #expect(!controller.layout.showsSingleColumn && controller.phase.hex?.current == 1)
    try await controller.choose(.text)
    #expect(controller.layout.showsSingleColumn && controller.presentation.currentBlock == 1)
  }

  /// The rules of Settings that changed while the bytes showed hold for the lines once these are back.
  @Test func linesFollowTheIgnoreRulesOnceTheyShowAgain() async throws {
    let settings = UserSettings.private()
    let session = try await SampleDiffs.diff(
      old: "2026-11-14 09:12:01 start\nlink\n", new: "2026-11-15 13:40:23 start\nsign\n",
      label: "build.log")
    let controller = try Windows.controller(for: session, settings: settings)
    defer { controller.window?.close() }
    try await controller.choose(.hex)
    settings.enabledBuiltInIgnoreRules = [.timestamps]
    #expect(controller.presentation.changes.session.ignoreRules.isEmpty)

    try await controller.choose(.text)
    try await Polling.until(
      { !controller.presentation.changes.session.ignoreRules.isEmpty }, remaining: "the rules")
  }

  // MARK: Encodings

  /// The exact mode ends lines at a CR alone only where all of them end so.
  @Test func loneCRWithinALineOfTheExactModeEndsNone() async throws {
    let session = try await SampleDiffs.diff(
      old: "one\rtwo\nthree\nfour\n", new: "one\rtwo\nthree\n4\n", mode: .exact)
    let block = try #require(session.blocks.first { $0.kind == .changed })
    #expect(await LineOffsets(session).place(of: block) == BytePlace(old: 14, new: 14))
  }

  /// The files of ``everyChangeHasItsPlaceInTheBytes(form:)``.
  enum Form: String, CaseIterable {
    case utf8, utf8WithMark, utf16LittleEndian, utf16BigEndian, utf32, windows1252, crlf, cr

    /// `text` in the form.
    func bytes(of text: String) throws -> Data {
      func encoded(_ encoding: String.Encoding) throws -> Data {
        try #require(text.data(using: encoding))
      }
      switch self {
      case .utf8: return Data(text.utf8)
      case .utf8WithMark: return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
      case .utf16LittleEndian: return Data([0xFF, 0xFE]) + (try encoded(.utf16LittleEndian))
      case .utf16BigEndian: return Data([0xFE, 0xFF]) + (try encoded(.utf16BigEndian))
      case .utf32: return Data([0xFF, 0xFE, 0, 0]) + (try encoded(.utf32LittleEndian))
      case .windows1252: return try encoded(.windowsCP1252)
      case .crlf: return Data(text.replacing("\n", with: "\r\n").utf8)
      case .cr: return Data(text.replacing("\n", with: "\r").utf8)
      }
    }
  }

  /// Whatever the encoding, the line endings and the characters before it, each change of the lines
  /// leads to the change of the bytes that holds its first byte that differs, and back.
  @Test(arguments: Form.allCases, ComparisonMode.allCases)
  func everyChangeHasItsPlaceInTheBytes(form: Form, mode: ComparisonMode) async throws {
    let wide = form == .windows1252 ? "Größe – fünf €" : "Größe 👩‍🚀 fünf € 漢字"
    var old = (0..<60).map { "\($0) \(wide) \($0 * 7)" }
    var new = old
    new[3] = "3 changed \(wide) 21"
    new[20] = "20 \(wide) other"
    new.remove(at: 40)
    old[58] = "58 at the end"
    let session = try await Session.diff(
      old: SourceFile(bytes: try form.bytes(of: old.joined(separator: "\n")), label: "a.txt"),
      new: SourceFile(bytes: try form.bytes(of: new.joined(separator: "\n")), label: "b.txt"),
      mode: mode)
    let controller = try Windows.controller(for: session)
    defer { controller.window?.close() }
    let blocks = controller.presentation.changes.blocks
    try #require(blocks.count == 4)
    for (index, block) in blocks.enumerated() {
      controller.presentation.jump(to: index)
      try await controller.choose(.hex)
      let hex = try #require(controller.phase.hex)
      #expect(hex.current == index)
      guard case .lines(let offsets) = hex.sides.contents else {
        Issue.record("The bytes are those of lines")
        return
      }
      // The bytes from the start of the block on, decoded, begin with its first line.
      let place = offsets.place(of: block)
      let rest = session.inputs.a.bytes.dropFirst(place.old)
      let line = try form.bytes(of: old[block.a.lowerBound])
      let mark = try form.bytes(of: "").count
      #expect(rest.starts(with: line.dropFirst(mark)), "change \(index)")
      #expect(offsets.line(at: place.old, in: .a) == block.a.lowerBound)
      controller.selectFirstChange(nil)
      controller.selectNextChange(nil)
      try await controller.choose(.text)
      #expect(controller.presentation.currentBlock == 1)
    }
  }

  // MARK: Copied changes

  /// The bytes are those that Save would write; nothing of the copy is lost on the way there and
  /// back, and undo still takes it back.
  @Test func copiedChangesStayUnsavedWhileTheirBytesShow() async throws {
    let undoManager = UndoManager()
    let controller = try await settingsWindow(undoManager: undoManager)
    let window = try #require(controller.window)
    defer { window.close() }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    let copied = controller.presentation.changes.session.inputs.b.bytes
    #expect(copied != Data(Self.settings.new.utf8) && controller.hasUnsavedChanges)

    try await controller.choose(.hex)

    let hex = try #require(controller.phase.hex)
    #expect(hex.changeCount == 3 && hex.sides.byteCount(of: .b) == copied.count)
    #expect(controller.hasUnsavedChanges && window.isDocumentEdited)
    #expect(controller.presentation.headers[.b]?.isEdited == true)
    #expect(controller.canPerform(.save) && controller.canPerform(.saveAndClose))
    #expect(!controller.windowShouldClose(window))

    try await controller.choose(.text)

    #expect(controller.presentation.changes.session.inputs.b.bytes == copied)
    #expect(controller.hasUnsavedChanges && undoManager.canUndo)
    undoManager.undo()
    try await controller.untilShown(as: .text)
    #expect(
      controller.presentation.changes.session.inputs.b.bytes == Data(Self.settings.new.utf8))
    #expect(!controller.hasUnsavedChanges)
  }

  /// Another alignment compares the bytes that the window holds, not those on disk.
  @Test func copiedChangesStayAsTheBytesLineUpInAnotherWay() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    let copied = controller.presentation.changes.session.inputs.b.bytes
    try await controller.choose(.hex)
    let hex = try #require(controller.phase.hex)

    controller.compareByOffset(nil)
    try await Polling.until({ controller.phase.hex !== hex }, remaining: "the bytes by offset")

    #expect(controller.phase.hex?.sides.comparison.alignment == .offset)
    #expect(controller.phase.hex?.sides.byteCount(of: .b) == copied.count)
    #expect(controller.hasUnsavedChanges)
    controller.swapSides(nil)
    try await controller.choose(.text)
    #expect(controller.presentation.changes.session.inputs.b.bytes == copied)
    #expect(controller.presentation.arrangement.leadingSide == .b && controller.hasUnsavedChanges)
  }

  @Test func undoAndRedoShowInTheBytes() async throws {
    let undoManager = UndoManager()
    let controller = try await settingsWindow(undoManager: undoManager)
    let window = try #require(controller.window)
    defer { window.close() }
    window.setContentSize(window.contentMinSize)
    window.contentView?.layoutSubtreeIfNeeded()
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    let pane = try #require(controller.presentation.leadingPane)
    pane.scroll(toPlaceRowAtReadingLine: 50, motion: .cut)
    let row = pane.rowAtReadingLine.row
    #expect(row == 50)
    try await controller.choose(.hex)
    #expect(controller.phase.hex?.changeCount == 3)

    undoManager.undo()
    try await Polling.until(
      { controller.phase.hex?.changeCount == 4 }, remaining: "the change that undo brought back")
    #expect(!controller.hasUnsavedChanges)
    // The lines stay where they stand below the bytes.
    try await controller.choose(.text)
    #expect(pane.rowAtReadingLine.row == row)
    try await controller.choose(.hex)
    undoManager.redo()
    try await Polling.until(
      { controller.phase.hex?.changeCount == 3 }, remaining: "the change that redo took away")
    #expect(controller.hasUnsavedChanges)
  }

  @Test func saveWritesTheCopiedChangesFromBesideTheirBytes() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    let file = controller.presentation.changes.session.inputs.b
    try await controller.choose(.hex)

    #expect(await controller.saveChangedFiles())

    #expect(try Data(contentsOf: try #require(file.url)) == file.bytes)
    #expect(!controller.hasUnsavedChanges && controller.phase.hex != nil)
  }

  // MARK: Files that change on disk

  @Test func textThatChangesOnDiskShowsItsNewBytes() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    try await controller.choose(.hex)
    let url = try #require(controller.presentation.changes.session.inputs.b.url)

    try Data((Self.settings.new + "one more line\n").utf8).write(to: url)
    await controller.diskWatch.reloadChangedFiles()
    try await Polling.until(
      { controller.phase.hex?.changeCount == 5 }, remaining: "the bytes of the new line")
    #expect(controller.phase.hex?.current == 0)
    try await controller.choose(.text)
    #expect(controller.toolbarCount == .changes(current: 0, total: 5))

    // The file is no text any more, but still has bytes.
    try await controller.choose(.hex)
    try BinaryFiles.database(400).write(to: url)
    await controller.diskWatch.reloadChangedFiles()
    try await Polling.until(
      { controller.phase.hex?.sides.byteCount(of: .b) == 400 }, remaining: "the bytes on disk")
    #expect(controller.showAsItems == ["(Text)", "(Image)", "✓Hex"])
  }

  /// A file that the window saved, and that is text again after another app wrote it twice, has no
  /// changes of the user's.
  @Test func fileReadAnewHasNoUnsavedChanges() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    #expect(await controller.saveChangedFiles())
    try await controller.choose(.hex)
    let url = try #require(controller.presentation.changes.session.inputs.b.url)

    for bytes in [BinaryFiles.database(400), Data("another text\n".utf8)] {
      try bytes.write(to: url)
      await controller.diskWatch.reloadChangedFiles()
      try await Polling.until(
        { controller.phase.hex?.sides.byteCount(of: .b) == bytes.count },
        remaining: "the bytes on disk")
    }

    #expect(controller.phase.hex?.sides.holdsLines == true)
    #expect(!controller.hasUnsavedChanges)
    try await controller.choose(.text)
    #expect(controller.presentation.changes.session.inputs.b.text == "another text\n")
  }

  /// A file that is read anew leaves no step of undo behind, which would bring back copied changes
  /// that the window does not know as unsaved.
  @Test(arguments: [true, false])
  func fileReadAnewTakesTheStepsOfUndoAlong(holdsNULByte: Bool) async throws {
    let text = Data(Self.settings.new.utf8)
    let bytes = holdsNULByte ? Data("nul\0\n".utf8) + text : text
    let controller =
      holdsNULByte
      ? try await BinaryFiles.window(
        of: try BinaryFiles.comparison(old: Data(Self.settings.old.utf8), new: bytes))
      : try await settingsWindow()
    defer { controller.window?.close() }
    let undoManager = controller.sessionUndoManager
    let url = try #require(controller.presentation.changes.session.inputs.b.url)
    if holdsNULByte {
      try await controller.choose(.text)
    }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    undoManager.undo()
    try await controller.untilShown(as: .text)
    #expect(undoManager.canRedo)
    try await controller.choose(.hex)

    for bytes in [BinaryFiles.database(400), bytes + Data("more\n".utf8)] {
      try bytes.write(to: url)
      await controller.diskWatch.reloadChangedFiles()
      try await Polling.until(
        { controller.phase.hex?.sides.byteCount(of: .b) == bytes.count },
        remaining: "the bytes on disk")
      #expect(!undoManager.canUndo && !undoManager.canRedo)
    }
    try await controller.choose(.text)
    #expect(!undoManager.canRedo && !controller.hasUnsavedChanges)
  }

  /// A choice right after the bytes were to line up otherwise wins: they do not come back.
  @Test func linesStayInViewThoughTheBytesWereToLineUpOtherwise() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    try await controller.choose(.hex)

    controller.perform(
      controller.byteAlignment == .offset ? .alignInsertedBytes : .compareByOffset)
    controller.perform(.showAsText)
    #expect(controller.shownView == .text && controller.readingAnew == nil)
    for _ in 0..<50 { await Task.yield() }

    #expect(controller.shownView == .text && controller.readingAnew == nil)
  }

  /// Bytes that the file had before, as those of a build that alternates, are a change all the same.
  @Test func fileThatChangesBackAndForthIsReadEachTime() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    let url = try #require(controller.presentation.changes.session.inputs.b.url)
    let (binary, text) = (BinaryFiles.database(400), Data("another text\n".utf8))

    for bytes in [binary, text, binary, text] {
      try bytes.write(to: url)
      await controller.diskWatch.reloadChangedFiles()
      #expect(controller.shownView == (bytes == binary ? .hex : .text))
      if bytes == text {
        #expect(controller.presentation.changes.session.inputs.b.bytes == text)
      }
    }
  }

  /// Reload does what it says also where the file is no text any more: the copy goes, and the bytes
  /// show, whether the lines were in view or their bytes.
  @Test(
    arguments: [FileView.text, .hex], [Data("nul\0byte in text\n".utf8), Data([0xFF, 0, 1, 2])])
  func reloadOfAFileThatIsNoTextAnyMoreShowsItsBytes(view: FileView, bytes: Data) async throws {
    let prompts = PromptRecorder()
    prompts.reloadsChangedResult = true
    let controller = try await settingsWindow(prompts: prompts)
    defer { controller.window?.close() }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    if view != .text {
      try await controller.choose(view)
    }
    let url = try #require(controller.presentation.changes.session.inputs.b.url)

    try bytes.write(to: url)
    await controller.diskWatch.reloadChangedFiles()

    #expect(prompts.questions == ["reload changed Greeting.swift, no undo"])
    #expect(!controller.sessionUndoManager.canUndo)
    #expect(controller.phase.hex?.sides.byteCount(of: .b) == bytes.count)
    #expect(controller.phase.hex?.sides.holdsLines == false && !controller.hasUnsavedChanges)
  }

  /// While the window reads the bytes after Reload, nothing can be copied, undone or carried out
  /// again: it would go with the lines, unasked and without a step of undo.
  @Test(arguments: [FileView.text, .hex])
  func nothingChangesTheLinesWhileReloadReadsTheBytes(view: FileView) async throws {
    let prompts = PromptRecorder()
    prompts.reloadsChangedResult = true
    let (goesOn, reading) = AsyncStream.makeStream(of: Never.self)
    let waits = Mutex(false)
    let controller = try await settingsWindow(
      prompts: prompts,
      compareBytes: { old, new, alignment, report in
        if waits.withLock(\.self) {
          for await _ in goesOn {}
        }
        return try await HexSides.standardComparing(old, new, alignment, report)
      })
    defer { controller.window?.close() }
    let copies: [SessionCommand] = [
      .copyToRight, .copyToLeft, .copyAllChangesToRight, .copyAllChangesToLeft,
    ]
    var seams: [PaneSeam] { controller.layout.seams }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    #expect(copies.allSatisfy(controller.canPerform) && controller.allowsUndo)
    if view != .text {
      try await controller.choose(view)
    }
    let url = try #require(controller.presentation.changes.session.inputs.b.url)

    try Data([0xFF, 0, 1, 2]).write(to: url)
    waits.withLock { $0 = true }
    let saving = Task { await controller.saveChangedFiles() }
    try await Polling.until({ controller.readingAnew != nil }, remaining: "the reading")
    #expect(!copies.contains(where: controller.canPerform))
    #expect(seams.allSatisfy { !$0.copyButtonsAreEnabled })
    #expect(!controller.allowsUndo)
    // Another comparison of the bytes would end the reading.
    #expect(!controller.canPerform(.compareByOffset) && controller.offeredViews.isEmpty)
    controller.copyToLeft(nil)
    #expect(controller.comparisonSwitcher.copying == nil)
    reading.finish()
    #expect(await !saving.value)

    #expect(controller.phase.hex?.sides.byteCount(of: .b) == 4 && !controller.hasUnsavedChanges)
    // Once the lines are back, so are the commands and the buttons.
    try Data(Self.settings.new.utf8).write(to: url)
    await controller.diskWatch.reloadChangedFiles()
    if view != .text {
      try await controller.choose(.text)
    }
    #expect(controller.shownView == .text && copies.allSatisfy(controller.canPerform))
    #expect(!seams.isEmpty && seams.allSatisfy(\.copyButtonsAreEnabled))
  }

  /// Copies on the other side would go with the lines, so the window says why it does not reload.
  @Test func copiedChangesOfTheOtherSideKeepTheLines() async throws {
    let prompts = PromptRecorder()
    prompts.reloadsChangedResult = true
    let controller = try await settingsWindow(prompts: prompts)
    defer { controller.window?.close() }
    controller.copyToLeft(nil)
    await controller.comparisonSwitcher.copying?.value
    let inputs = controller.presentation.changes.session.inputs
    try await controller.choose(.hex)

    try BinaryFiles.database(400).write(to: try #require(inputs.b.url))
    await controller.diskWatch.reloadChangedFiles()

    #expect(prompts.questions == ["failed reading: “Greeting.swift” isn’t a text file."])
    #expect(controller.presentation.changes.session.inputs.a.bytes == inputs.a.bytes)
    #expect(controller.hasUnsavedChanges && controller.changedSides.editedSides == [.a])
  }

  /// Another app changes a file with copied changes: the window asks, as beside the lines.
  @Test func changeOnDiskAsksAboutCopiedChangesBesideTheirBytes() async throws {
    let prompts = PromptRecorder()
    let controller = try await settingsWindow(prompts: prompts)
    defer { controller.window?.close() }
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    try await controller.choose(.hex)
    let url = try #require(controller.presentation.changes.session.inputs.b.url)
    let copied = controller.presentation.changes.session.inputs.b.bytes

    try BinaryFiles.database(400).write(to: url)
    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.presentation.changes.session.inputs.b.bytes == copied)
    #expect(controller.hasUnsavedChanges && controller.phase.hex != nil)
  }

  // MARK: Text with NUL bytes

  /// The use case of a text that a NUL byte makes no text: the window says so above its bytes, whose
  /// first change is the `00`, and the button beside it shows the lines.
  @Test func textWithANULByteSaysSoAndShowsItsLines() async throws {
    let old = (1...80).map { "station \($0): ok" }.joined(separator: "\n")
    let new = old.replacing("station 30: ok", with: "station 30:\0ok")
    let files = try BinaryFiles.comparison(
      old: Data(old.utf8), new: Data(new.utf8), label: "stations.txt")
    let controller = try await BinaryFiles.window(of: files)
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    #expect(try changedBytes(on: .b, of: hex) == [0])
    let note = try #require(descendants(of: controller.layout.view).first { $0 is HexNoteView })
    let field = try #require(note.subviews.compactMap { $0 as? NSTextField }.first)
    #expect(field.stringValue == "This file is UTF-8 text with 1 NUL byte.")
    let button = try #require(note.subviews.compactMap { $0 as? NSButton }.first)
    #expect(button.title == "Show as Text" && note.bounds.contains(button.frame))
    #expect(controller.showAsItems == ["Text", "(Image)", "✓Hex"])

    NSApplication.shared.sendAction(try #require(button.action), to: controller, from: button)
    try await controller.untilShown(as: .text)

    #expect(controller.toolbarCount == .changes(current: 0, total: 1))
    #expect(controller.presentation.changes.blocks.first?.b == 29..<30)
    #expect(controller.presentation.changes.session.inputs.b.text == new)
    let pane = try #require(controller.presentation.leadingPane)
    #expect(pane.showsWhole(rows: pane.content.blocks[0].rows))
    #expect(!descendants(of: controller.layout.view).contains { $0 is HexNoteView })

    // Saved by another app, it stays the text that the user chose to see.
    try Data(new.replacing("station 70: ok", with: "station 70: off").utf8).write(to: files.new.url)
    await controller.diskWatch.reloadChangedFiles()
    try await controller.untilShown(as: .text)
    #expect(controller.toolbarCount == .changes(current: 0, total: 2))
  }

  @Test func filesOfZerosAreNoText() async throws {
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: Data(count: 400), new: Data(count: 200) + Data(repeating: 1, count: 200)))
    defer { controller.window?.close() }
    #expect(controller.phase.hex?.sides.note?.offersText != true)
    // The menu still offers what is possible.
    #expect(controller.showAsItems == ["Text", "(Image)", "✓Hex"])
  }

  // MARK: Images

  @Test func imageShowsItsBytesAndItselfAgain() async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let controller = try await SampleImages.controller(old: old, new: new)
    defer { controller.window?.close() }
    #expect(controller.showAsItems == ["(Text)", "✓Image", "Hex"])

    try await controller.choose(.hex)
    let hex = try #require(controller.phase.hex)
    #expect(
      try HexReading.row(at: 0, on: .a, of: hex).cells[1] == .byte(0x50, isHighlighted: false))
    #expect(controller.showAsItems == ["(Text)", "Image", "✓Hex"])

    try await controller.choose(.image)
    #expect(controller.phase.images?.panes[.a]?.image != nil)
  }

  @Test func drawingShowsAsTextImageAndHex() async throws {
    let session = try await SampleDiffs.diff(
      old: SampleImages.svg(color: "#3366cc"), new: SampleImages.svg(color: "#cc3366"),
      label: "Icons/dot.svg")
    let controller = try Windows.controller(for: session)
    defer { controller.window?.close() }
    #expect(controller.showAsItems == ["✓Text", "Image", "Hex"])
    try await controller.choose(.image)
    #expect(controller.showAsItems == ["Text", "✓Image", "Hex"])
    try await controller.choose(.hex)
    #expect(controller.showAsItems == ["Text", "Image", "✓Hex"])
    #expect(controller.phase.hex?.sides.holdsLines == true)
    try await controller.choose(.image)
    #expect(controller.phase.images?.sides.areDrawings == true)
    #expect(controller.imageDisplay.showsDrawingsAsImages)
    // The bytes are those of one file; the text and the drawing hold for every SVG file.
    try await controller.choose(.hex)
    #expect(controller.imageDisplay.showsDrawingsAsImages)
    try await controller.choose(.text)
    #expect(!controller.imageDisplay.showsDrawingsAsImages)
    #expect(controller.presentation.currentBlock == 0)
  }

  /// The last choice wins over one whose outcome is still under way.
  @Test func laterChoiceEndsTheOneBefore() async throws {
    let session = try await SampleDiffs.diff(
      old: SampleImages.svg(color: "#3366cc"), new: SampleImages.svg(color: "#cc3366"),
      label: "Icons/dot.svg")
    let controller = try Windows.controller(for: session)
    defer { controller.window?.close() }
    controller.showAsImage(nil)
    let drawing = try #require(controller.imageDisplay.drawing)
    try await controller.choose(.hex)
    #expect(drawing.isCancelled)

    try await controller.choose(.text)
    controller.showAsHex(nil)
    let reading = try #require(controller.readingAnew)
    controller.showAsText(nil)
    #expect(reading.isCancelled && controller.readingAnew == nil)
    #expect(controller.shownView == .text)
  }

  // MARK: Footer

  /// The pop-up button of the language offers the views below the languages, and beside bytes and
  /// images them alone, so that plain text has nothing more to show at rest.
  @Test func footerOffersTheViewsWithTheLanguages() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    let button = controller.content.footer.syntaxChoiceButton
    func shownTitles() -> [String] {
      button.itemArray.filter { !$0.isHidden && !$0.isSeparatorItem }.map(\.title)
    }
    #expect(button.title == "Swift" && button.accessibilityLabel() == "Syntax")
    #expect(shownTitles().first == "Automatic (Swift)")
    #expect(shownTitles().suffix(4) == ["Show As", "Text", "Image", "Hex"])
    #expect(button.itemArray.last { $0.state == .on }?.title == "Text")

    let hex = try #require(button.itemArray.last)
    NSApplication.shared.sendAction(try #require(hex.action), to: controller, from: hex)
    try await controller.untilShown(as: .hex)

    #expect(!button.isHidden && button.title == "Hex")
    #expect(button.accessibilityLabel() == "Show As")
    #expect(shownTitles() == ["Text", "Image", "Hex"] && hex.state == .on)
    let footer = controller.content.footer
    footer.layoutSubtreeIfNeeded()
    let toggle = try #require(footer.button(of: .collapsedLines))
    #expect(button.frame.minX >= footer.comparisonModeButton.frame.maxX)
    #expect(toggle.frame.minX >= button.frame.maxX)

    // Files that show as bytes alone offer no choice, and neither does a merge.
    let binary = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: BinaryFiles.stations().old, new: BinaryFiles.stations().new))
    defer { binary.window?.close() }
    #expect(binary.content.footer.syntaxChoiceButton.isHidden)
    let merge = try Windows.controller(for: try await EditingFixture.nineBlocks())
    defer { merge.window?.close() }
    #expect(merge.content.footer.syntaxChoiceButton.itemArray.last?.isHidden == true)
  }

  // MARK: Windows of several files, merges and patches

  /// Each file keeps its view, its place and its copied changes while the window shows another.
  @Test func eachFileOfTheWindowKeepsItsView() async throws {
    let folders = try SampleFolders()
    try folders.write("a.txt", left: Self.settings.old, right: Self.settings.new)
    try folders.write("b.txt", left: "one\ntwo\n", right: "one\n2\n")
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    func show(_ path: String) async throws {
      controller.showFile(at: try #require(collection.files.firstIndex { $0.path == path }))
      await controller.fileLoad?.value
    }
    try await show("a.txt")
    controller.copyToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    try await controller.choose(.hex)
    controller.selectLastChange(nil)
    let place = try #require(controller.phase.hex?.place)

    try await show("b.txt")
    #expect(controller.shownView == .text)
    #expect(controller.changedSides.hasChangedFiles)
    try await show("a.txt")

    let hex = try #require(controller.phase.hex)
    #expect(hex.place == place && hex.changeCount == 3)
    #expect(controller.hasUnsavedChanges && controller.presentation.headers[.b]?.isEdited == true)
    try await controller.choose(.text)
    #expect(controller.presentation.currentBlock == 2 && controller.hasUnsavedChanges)
    try await show("b.txt")
    try await show("a.txt")
    #expect(controller.shownView == .text && controller.presentation.currentBlock == 2)

    // The lines stand where they did as well, though the bytes hid them meanwhile.
    let window = try #require(controller.window)
    window.setContentSize(window.contentMinSize)
    window.contentView?.layoutSubtreeIfNeeded()
    let pane = try #require(controller.presentation.leadingPane)
    pane.scroll(toPlaceRowAtReadingLine: 100, motion: .cut)
    let offset = Windows.scrollOffset(of: pane)
    #expect(offset > 0)
    try await controller.choose(.hex)
    try await show("b.txt")
    try await show("a.txt")
    try await controller.choose(.text)
    #expect(Windows.scrollOffset(of: pane) == offset)
  }

  /// Next Change goes on to the next file from the last change of the bytes as it does from that of
  /// the lines, and Previous Change comes back to the bytes.
  @Test func jumpsGoOnThroughFilesThatShowTheirBytes() async throws {
    let folders = try SampleFolders()
    try folders.write("a.txt", left: Self.settings.old, right: Self.settings.new)
    try folders.write("b.txt", left: "one\ntwo\n", right: "one\n2\n")
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    try #require(controller.shownPath == "a.txt")
    try await controller.choose(.hex)
    controller.selectLastChange(nil)
    // The last change comes back into view after scrolling on.
    #expect(controller.canPerform(.lastChange) && controller.canPerform(.firstChange))

    controller.selectNextChange(nil)
    await controller.fileLoad?.value
    #expect(controller.shownPath == "b.txt" && controller.shownView == .text)

    controller.selectPreviousChange(nil)
    await controller.fileLoad?.value
    #expect(controller.shownPath == "a.txt" && controller.shownView == .hex)
    #expect(controller.toolbarCount == .changes(current: 3, total: 4))
    controller.selectFirstChange(nil)
    #expect(controller.toolbarCount == .changes(current: 0, total: 4))
  }

  @Test func mergeOffersNoOtherView() async throws {
    let controller = try Windows.controller(for: try await EditingFixture.nineBlocks())
    defer { controller.window?.close() }
    #expect(controller.showAsItems == ["✓(Text)", "(Image)", "(Hex)"])
  }

  /// The patch of a file is that of its lines, whichever way the window shows them.
  @Test func patchIsTheSameBesideTheBytes() async throws {
    let controller = try await settingsWindow()
    defer { controller.window?.close() }
    let patch = try await controller.patchContent.text()
    try await controller.choose(.hex)
    #expect(controller.canPerform(.exportPatch) && controller.canPerform(.copyPatch))
    #expect(try await controller.patchContent.text() == patch)
  }

  private func descendants(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
  }
}
