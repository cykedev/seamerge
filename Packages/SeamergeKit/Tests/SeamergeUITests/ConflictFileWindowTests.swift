import AppKit
import GitSupport
import MergeModel
import Testing
import TextBasics

@testable import SeamergeUI

/// The window of a file with conflict markers: it saves into the file, leaves it unresolved
/// without anyone waiting, and reads the file anew when another app changes it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ConflictFileWindowTests {
  /// A file of `count` conflicts, one in every third line, in the default style of Git.
  nonisolated static func conflicts(_ count: Int) -> String {
    (1...count).map {
      "line \($0)\n<<<<<<< HEAD\nmine \($0)\n=======\ntheirs \($0)\n>>>>>>> feature\n"
    }.joined() + "end\n"
  }

  /// A file with conflict markers in a temporary folder and the window that merges its sides.
  @MainActor
  private final class Fixture {
    let folder: URL
    let file: URL
    let prompts = PromptRecorder()
    let undoManager = UndoManager()
    private(set) var outcomes: [SessionOutcome] = []
    private(set) var controller: SessionWindowController

    init(_ text: String, waitingCaller: WaitingCaller? = .commandLine) async throws {
      folder = FileManager.default.temporaryDirectory.appending(
        path: "ConflictFileWindowTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      file = folder.appending(path: "story.txt")
      try Data(text.utf8).write(to: file)
      controller = try await Self.open(
        file, waitingCaller: waitingCaller, prompts: prompts, undoManager: undoManager)
      controller.onFinish = { [weak self] in self?.outcomes.append($0) }
    }

    /// Opens a window for the sides of `file` as the app opens one for the command line.
    static func open(
      _ file: URL, waitingCaller: WaitingCaller?, prompts: PromptRecorder,
      undoManager: UndoManager = UndoManager()
    ) async throws -> SessionWindowController {
      try Windows.controller(
        for: try await session(of: file),
        context: SessionContext(resultURL: file, waitingCaller: waitingCaller, conflictFile: file),
        prompts: prompts, undoManager: undoManager)
    }

    /// The merge of the sides of `file`, which come with their bytes.
    static func session(of file: URL) async throws -> Session {
      let sides = try await ConflictFile.read(file)
      let side = { (bytes: Data) in
        SessionFile(url: file, label: file.lastPathComponent, contents: bytes)
      }
      return try await Session.loadMerge(
        base: sides.base.map(side), a: side(sides.a), b: side(sides.b), mode: .windowDefault)
    }

    isolated deinit {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("Could not remove \(folder.path): \(error)")
      }
    }

    var text: String {
      get throws { String(decoding: try Data(contentsOf: file), as: UTF8.self) }
    }

    /// The names of the files beside the file with conflict markers.
    var otherFiles: [String] {
      get throws {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path)
          .filter { $0 != file.lastPathComponent }
      }
    }

    var openConflictCount: Int? { controller.presentation.result?.document.openConflictCount }

    /// Decides the conflicts with the numbers `numbers`, counted from 0, for A.
    func chooseA(inConflicts numbers: some Sequence<Int>) {
      let blocks = controller.presentation.changes.blocks
      let conflicts = blocks.indices.filter { blocks[$0].kind == .conflict }
      for number in numbers {
        controller.presentation.setCurrentBlock(conflicts[number])
        controller.perform(.useA)
        controller.endEvent()
      }
    }
  }

  /// Bedienfall: forty conflicts, fifteen resolved, saved with markers, the window closed and
  /// the file opened again: the other twenty-five are open, the resolved ones are in the text.
  @Test func savingWithMarkersLeavesTheOpenConflictsForTheNextOpening() async throws {
    let fixture = try await Fixture(Self.conflicts(40))
    try #require(fixture.openConflictCount == 40)
    fixture.chooseA(inConflicts: 0..<15)
    fixture.prompts.openConflictsChoice = .saveWithMarkers

    #expect(await fixture.controller.save())

    #expect(fixture.prompts.questions == ["save with 25 open conflicts"])
    #expect(try ConflictFile(contentsOf: fixture.file).conflictCount == 25)
    let saved = try fixture.text
    #expect(saved.hasPrefix("line 1\ntheirs 1\nline 2\ntheirs 2\n"), "\(saved.prefix(300))")
    fixture.controller.close()
    let reopened = try await Fixture.open(
      fixture.file, waitingCaller: .commandLine, prompts: PromptRecorder())
    #expect(reopened.presentation.result?.document.openConflictCount == 25)
    reopened.cancel()
  }

  /// Resolved text that looks like conflict markers, as an example in a text about Git, would
  /// read back as a conflict of its own: the sheet says so before anything is written.
  @Test func sheetBeforeSavingSaysWhenResolvedTextLooksLikeConflictMarkers() async throws {
    let example = "<<<<<<< HEAD\na\n=======\nb\n>>>>>>> f\n"
    let fixture = try await Fixture(
      "<<<<<<<< mine\ndoc\n========\n\(example)>>>>>>>> theirs\nmiddle\n"
        + "<<<<<<< mine\nx\n=======\ny\n>>>>>>> theirs\n")
    try #require(fixture.openConflictCount == 2)
    fixture.chooseA(inConflicts: 0..<1)
    fixture.prompts.openConflictsChoice = .cancel

    #expect(await !fixture.controller.save())

    #expect(fixture.prompts.questions == ["save with 1 open conflicts, reads back otherwise"])
    #expect(try fixture.text.hasPrefix("<<<<<<<< mine\n"))

    fixture.prompts.openConflictsChoice = .saveWithMarkers
    #expect(await fixture.controller.save())
    #expect(try ConflictFile(contentsOf: fixture.file).conflictCount == 2)
    fixture.controller.cancel()
  }

  /// Resolved text with a lone line that opens a conflict breaks the markers of the file: the
  /// sheet says so as well.
  @Test func sheetBeforeSavingSaysWhenResolvedTextBreaksTheMarkers() async throws {
    let fixture = try await Fixture(
      "<<<<<<<< mine\ndoc\n========\n<<<<<<< x\n>>>>>>>> theirs\nmiddle\n"
        + "<<<<<<< mine\nx\n=======\ny\n>>>>>>> theirs\n")
    try #require(fixture.openConflictCount == 2)
    fixture.chooseA(inConflicts: 0..<1)
    fixture.prompts.openConflictsChoice = .cancel

    #expect(await !fixture.controller.save())

    #expect(fixture.prompts.questions == ["save with 1 open conflicts, reads back otherwise"])
    fixture.controller.cancel()
  }

  /// The warning names no Git and stands after what saving with markers does.
  @Test func warningOfMarkersThatReadBackOtherwiseFollowsTheConsequence() {
    let plain = SessionSheets.openConflictsAlert(1, gitTakesItAsResolved: false)
    let warned = SessionSheets.openConflictsAlert(
      1, gitTakesItAsResolved: false, readsBackAsWritten: false)
    let git = SessionSheets.openConflictsAlert(
      1, gitTakesItAsResolved: true, readsBackAsWritten: false)

    #expect(warned.messageText == plain.messageText)
    #expect(warned.informativeText.hasPrefix(plain.informativeText + " "))
    #expect(warned.informativeText.contains("looks like conflict markers"))
    #expect(!warned.informativeText.contains("Git"))
    #expect(git.informativeText.contains("Git then treats the file as resolved. Some"))
    #expect(warned.buttons.map(\.title) == plain.buttons.map(\.title))
  }

  @Test func resolvedFileIsSavedIntoTheFileTheMarkersCameFrom() async throws {
    let fixture = try await Fixture(Self.conflicts(3))
    fixture.chooseA(inConflicts: 0..<3)

    #expect(await fixture.controller.saveAndCloseWindow())

    #expect(
      try fixture.text == "line 1\ntheirs 1\nline 2\ntheirs 2\nline 3\ntheirs 3\nend\n")
    #expect(fixture.outcomes == [.saved])
    #expect(try fixture.otherFiles.isEmpty)
    #expect(fixture.prompts.questions.isEmpty)
  }

  /// Without a waiting command, as when the file came from the Finder, the file keeps its
  /// markers all the same; Change Files has no files to change.
  @Test(arguments: [WaitingCaller.commandLine, nil])
  func leaveUnresolvedClosesWithoutSavingAndKeepsTheMarkers(
    caller: WaitingCaller?
  ) async throws {
    let original = Self.conflicts(2)
    let fixture = try await Fixture(original, waitingCaller: caller)
    fixture.chooseA(inConflicts: [0])
    #expect(fixture.controller.canPerform(.leaveUnresolved))
    #expect(!fixture.controller.canPerform(.changeFiles))

    fixture.controller.perform(.leaveUnresolved)

    #expect(fixture.outcomes == [.cancelled])
    #expect(try fixture.text == original)
    #expect(try fixture.otherFiles.isEmpty)
  }

  @Test func mergeOfFilesWithoutAWaitingCommandCannotBeLeftUnresolved() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    var context = fixture.controller.context
    context.conflictFile = nil
    context.waitingCaller = nil
    fixture.controller.context = context

    #expect(!fixture.controller.canPerform(.leaveUnresolved))
    fixture.controller.cancel()
  }

  @Test func fileChangedByAnotherAppIsReadAnewWithTheDecisionsOfTheSameBlocks() async throws {
    let fixture = try await Fixture(Self.conflicts(2))
    fixture.chooseA(inConflicts: [1])
    fixture.prompts.reloadsChangedResult = true
    let changed = "a new first line\n" + Self.conflicts(2)
    try Data(changed.utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed story.txt"])
    let inputs = fixture.controller.presentation.changes.session.inputs
    #expect(inputs.a.text?.hasPrefix("a new first line\nline 1\ntheirs 1\n") == true)
    #expect(fixture.openConflictCount == 1)
    #expect(fixture.controller.isResultEdited)
    #expect(try fixture.otherFiles.isEmpty)
    fixture.controller.cancel()
  }

  /// Reading the markers anew takes the line endings and the byte order mark of the file along,
  /// in the same step of undo as the sides.
  @Test func reloadedFileWithMarkersKeepsTheFormatAnotherAppGaveIt() async throws {
    let fixture = try await Fixture(Self.conflicts(1), waitingCaller: nil)
    let before = try #require(fixture.controller.saving?.format)
    let format = ResultFormat(encoding: .utf8, writesByteOrderMark: true, lineEnding: .crlf)
    try format.encode(Self.conflicts(1)).write(to: fixture.file)
    fixture.prompts.reloadsChangedResult = true

    await fixture.controller.diskWatch.reloadChangedFiles()
    fixture.controller.endEvent()
    #expect(fixture.controller.saving?.format == format)

    fixture.undoManager.undo()
    #expect(!fixture.controller.allowsUndo, "The comparison before is on its way back")
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    fixture.controller.endEvent()
    #expect(fixture.controller.saving?.format == before)
    #expect(!fixture.undoManager.canUndo)
    fixture.undoManager.redo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    fixture.controller.endEvent()
    #expect(fixture.controller.saving?.format == format)

    fixture.controller.perform(.resolveAllWithA)
    fixture.controller.endEvent()
    #expect(await fixture.controller.save())
    #expect(
      try Data(contentsOf: fixture.file) == format.encode("line 1\ntheirs 1\nend\n"))
    fixture.controller.cancel()
  }

  /// The file may gain a base and lose it again while the window is open.
  @Test func baseOfTheFileComesAndGoesWithAReload() async throws {
    let fixture = try await Fixture("<<<<<<< HEAD\nmine\n=======\ntheirs\n>>>>>>> f\n")
    fixture.prompts.reloadsChangedResult = true
    let inputs = { fixture.controller.presentation.changes.session.inputs }

    try Data("<<<<<<< H\nmine\n||||||| o\nold\n=======\ntheirs\n>>>>>>> f\n".utf8)
      .write(to: fixture.file)
    await fixture.controller.diskWatch.reloadChangedFiles()
    #expect(inputs().base?.text == "old\n")

    try Data("<<<<<<< H\nmine 2\n=======\ntheirs\n>>>>>>> f\n".utf8).write(to: fixture.file)
    await fixture.controller.diskWatch.reloadChangedFiles()
    #expect(inputs().base == nil)
    #expect(inputs().b.text == "mine 2\n")
    #expect(try fixture.otherFiles.isEmpty)
    fixture.controller.cancel()
  }

  /// The sides lie in no file: the window watches the file with the markers alone, no command
  /// leads to a path that is not there, and the details of a side name the file.
  @Test func sidesHaveNoPathOfTheirOwn() async throws {
    let fixture = try await Fixture(
      "<<<<<<< HEAD\nmine\n||||||| base\nold\n=======\ntheirs\n>>>>>>> feature\n")
    let controller = fixture.controller
    controller.watchFiles()

    #expect(controller.presentation.changes.session.inputs.values.allSatisfy { $0.url == nil })
    #expect(controller.diskWatch.watchedURLs == [fixture.file])
    for role in [Role.base, .a, .b] {
      #expect(controller.headerMenu(for: role) == nil)
      #expect(controller.presentation.headers[role]?.details.location == "story.txt")
    }
    #expect(controller.headerMenu(for: nil)?.items.count == 2)
    #expect(controller.fileComparison == nil)
    #expect(!controller.canPerform(.changeFiles))
    #expect(controller.canPerform(.openInEditor))
    #expect(controller.editableFileURL == fixture.file)
    #expect(controller.window?.representedURL == fixture.file)
    controller.cancel()
  }

  /// A side is read into memory once: the merge holds the very bytes it came with, not a copy.
  @Test func bytesOfASideAreNotCopiedAsTheyAreCompared() async throws {
    let sides = try ConflictFile(bytes: Data(Self.conflicts(100).utf8))
    let side = { (bytes: Data) in
      SessionFile(url: URL(filePath: "/tmp/story.txt"), label: "story.txt", contents: bytes)
    }
    let session = try await Session.loadMerge(
      base: nil, a: side(sides.a), b: side(sides.b), mode: .windowDefault)

    let address = { (data: Data) in data.withUnsafeBytes { $0.baseAddress } }
    #expect(address(session.inputs.a.bytes) == address(sides.a))
    #expect(address(session.inputs.b.bytes) == address(sides.b))
  }

  /// Another app may change the file after its sides were read and before the window fills.
  ///
  /// Save asks about the change even if it comes before the window has offered to reload the
  /// file: only keeping the window's version writes over it, and Reload reads the markers anew.
  @Test(arguments: [false, true])
  func savingAsksAboutAFileThatChangedWhileTheWindowOpened(reloads: Bool) async throws {
    let fixture = try await Fixture(Self.conflicts(2))
    let session = try await Fixture.session(of: fixture.file)
    let found = FoundResultFile(at: fixture.file)
    let changed = "a new first line\n" + Self.conflicts(2)
    try Data(changed.utf8).write(to: fixture.file)
    let prompts = PromptRecorder()
    prompts.reloadsChangedResult = reloads
    let controller = try Windows.controller(
      for: session, content: .pending(PendingComparison { .success(session) }, keepingWorkIn: nil),
      context: SessionContext(resultURL: fixture.file, conflictFile: fixture.file),
      prompts: prompts)
    controller.foundResultFile = found
    await controller.phase.filling?.value
    #expect(controller.foundResultFile == nil, "The window holds these bytes only once")
    controller.perform(.resolveAllWithA)
    controller.endEvent()

    #expect(await controller.save() == !reloads)

    #expect(prompts.questions == ["reload changed story.txt"])
    let result = "line 1\ntheirs 1\nline 2\ntheirs 2\nend\n"
    #expect(try fixture.text == (reloads ? changed : result))
    #expect(
      controller.presentation.result?.text == (reloads ? "a new first line\n" : "") + result)
    #expect(controller.presentation.result?.document.openConflictCount == 0)
    #expect(
      controller.presentation.changes.session.inputs.a.text
        == (reloads ? "a new first line\n" : "") + result)
    controller.cancel()
    fixture.controller.cancel()
  }

  /// The window offers to reload the file once it shows, since it asks in a sheet, and not
  /// before; one that no app changed asks nothing.
  @Test(arguments: [false, true])
  func fileThatChangedWhileTheWindowOpenedIsAskedAboutOnceItShows(changes: Bool) async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    let session = try await Fixture.session(of: fixture.file)
    let found = FoundResultFile(at: fixture.file)
    if changes {
      try Data("other\n".utf8).write(to: fixture.file)
    }
    let prompts = PromptRecorder()
    let controller = try Windows.controller(
      for: session, content: .pending(PendingComparison { .success(session) }, keepingWorkIn: nil),
      context: SessionContext(resultURL: fixture.file, conflictFile: fixture.file),
      prompts: prompts)
    controller.foundResultFile = found
    await controller.phase.filling?.value
    #expect(controller.looksAtResultFileOnceShown)
    #expect(prompts.questions.isEmpty)

    controller.showWindow(nil)

    #expect(!controller.looksAtResultFileOnceShown)
    if changes {
      try await Polling.until(
        { !prompts.questions.isEmpty }, remaining: "the question about the file")
    }
    await controller.diskWatch.reloadChangedFiles()
    #expect(prompts.questions == (changes ? ["reload changed story.txt"] : []))
    controller.cancel()
    fixture.controller.cancel()
  }

  /// Declining to lose a decision keeps the window as it was.
  @Test func reloadThatWouldLoseADecisionAndIsDeclinedChangesNothing() async throws {
    let fixture = try await Fixture(
      "<<<<<<< HEAD\nmine\n||||||| base\nold\n=======\ntheirs\n>>>>>>> feature\nend\n")
    fixture.chooseA(inConflicts: [0])
    let sides = { fixture.controller.presentation.changes.session.inputs.mapValues(\.bytes) }
    let sidesBefore = sides()
    fixture.prompts.reloadsChangedResult = false
    try Data("<<<<<<< HEAD\nmine, now\n=======\ntheirs\n>>>>>>> feature\nend\n".utf8)
      .write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed story.txt, 1 decisions"])
    #expect(sides() == sidesBefore)
    #expect(sidesBefore.base != nil)
    #expect(fixture.openConflictCount == 0)
    fixture.controller.cancel()
  }

  /// The question about the file says how many decisions reloading loses, so that no second one
  /// follows; one step of undo brings them back.
  @Test func reloadThatLosesADecisionAsksOnce() async throws {
    let fixture = try await Fixture(Self.conflicts(2))
    fixture.chooseA(inConflicts: [0, 1])
    fixture.prompts.reloadsChangedResult = true
    try Data(Self.conflicts(2).replacing("mine 1", with: "mine, now").utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed story.txt, 1 decisions"])
    #expect(fixture.openConflictCount == 1)
    fixture.controller.endEvent()
    fixture.undoManager.undo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.openConflictCount == 0)
    fixture.controller.cancel()
  }

  /// Another app changes the file once more while the window asks, so that reloading loses more
  /// than the question said: the window asks about that, and declining keeps everything.
  @Test func decisionThatTheQuestionDidNotNameIsAskedAbout() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    fixture.chooseA(inConflicts: [0])
    fixture.prompts.reloadsChangedResult = true
    let changed = Self.conflicts(1).replacing("mine 1", with: "mine, now")
    fixture.prompts.whileAskingToReloadChangedFile = {
      do { try Data(changed.utf8).write(to: fixture.file) } catch { Issue.record(error) }
    }
    try Data((Self.conflicts(1) + "more\n").utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(
      fixture.prompts.questions == ["reload changed story.txt", "reload story.txt, 1 decisions"])
    #expect(fixture.openConflictCount == 0)
    fixture.controller.cancel()
  }

  /// Saving asks again about a change that the window could not take over, as markers that are
  /// broken, rather than writing over it; the look at the disk does not ask again.
  @Test func changeThatWasNotTakenIsNotSavedOver() async throws {
    let fixture = try await Fixture("<<<<<<< HEAD\nmine\n=======\ntheirs\n>>>>>>> feature\nend\n")
    fixture.chooseA(inConflicts: [0])
    fixture.prompts.reloadsChangedResult = true
    let changed = "<<<<<<< HEAD\nmine\n"
    try Data(changed.utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()
    await fixture.controller.diskWatch.reloadChangedFiles()
    let asked = fixture.prompts.questions
    #expect(asked.count == 2)
    #expect(await !fixture.controller.save())

    #expect(fixture.prompts.questions == asked + asked)
    #expect(try fixture.text == changed)
    #expect(fixture.openConflictCount == 0)

    fixture.prompts.reloadsChangedResult = false
    #expect(await fixture.controller.save())
    #expect(try fixture.text == "theirs\nend\n")
    fixture.controller.cancel()
  }

  /// Reloading a file that another app resolved takes its text as the result, as for any merge.
  ///
  /// The window shows it, and undo brings back the user's own work.
  @Test(arguments: [nil, WaitingCaller.commandLine])
  func fileWhoseConflictsAnotherAppResolvedGivesTheResult(caller: WaitingCaller?) async throws {
    let fixture = try await Fixture(Self.conflicts(2), waitingCaller: caller)
    fixture.chooseA(inConflicts: [0])
    let before = fixture.controller.presentation.result?.text
    fixture.prompts.reloadsChangedResult = true
    let resolved = "line 1\nresolved elsewhere\nend\n"
    try Data(resolved.utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed story.txt"])
    #expect(fixture.controller.presentation.result?.text == resolved)
    #expect(fixture.openConflictCount == 0)
    // Only saving tells a command that waits that the merge is done.
    #expect(fixture.controller.isResultEdited == (caller != nil))
    #expect(fixture.outcomes.isEmpty)

    fixture.controller.endEvent()
    fixture.undoManager.undo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.controller.presentation.result?.text == before)
    #expect(fixture.openConflictCount == 1)
    #expect(fixture.controller.isResultEdited)
    fixture.controller.cancel()
  }

  /// The user has resolved and saved the file, and a formatter writes it: its text shows in the
  /// window, whether the window looks at the file or the user saves once more.
  @Test(arguments: [false, true])
  func savedFileThatAnotherAppChangesShowsTheChange(asItSaves: Bool) async throws {
    let fixture = try await Fixture(Self.conflicts(1), waitingCaller: nil)
    fixture.controller.perform(.resolveAllWithA)
    fixture.controller.endEvent()
    #expect(await fixture.controller.save())
    fixture.prompts.reloadsChangedResult = true
    let formatted = "line 1\n  theirs 1\nend\n"
    try Data(formatted.utf8).write(to: fixture.file)

    if asItSaves {
      #expect(await !fixture.controller.save())
    } else {
      await fixture.controller.diskWatch.reloadChangedFiles()
    }

    #expect(fixture.prompts.questions == ["reload changed story.txt"])
    #expect(fixture.controller.presentation.result?.text == formatted)
    #expect(!fixture.controller.isResultEdited)
    #expect(try fixture.text == formatted)
    fixture.controller.cancel()
  }

  /// Quitting with Save and then Reload stops: the window stays open to show what another app
  /// wrote.
  @Test func quittingStopsToShowTheFileThatAnotherAppResolved() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    fixture.controller.perform(.resolveAllWithA)
    fixture.controller.endEvent()
    fixture.prompts.unsavedChangesChoice = .save
    fixture.prompts.reloadsChangedResult = true
    try Data("resolved elsewhere\n".utf8).write(to: fixture.file)

    #expect(await !fixture.controller.closeAskingFirst(asTheAppQuits: true))

    #expect(!fixture.controller.hasFinished)
    #expect(fixture.controller.presentation.result?.text == "resolved elsewhere\n")
    #expect(try fixture.text == "resolved elsewhere\n")
    fixture.controller.cancel()
  }

  @Test func fileWithBrokenMarkersAfterAChangeSaysWhereAndKeepsTheWindow() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    fixture.prompts.reloadsChangedResult = true
    try Data("line 1\n<<<<<<< HEAD\nmine 1\n".utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(
      fixture.prompts.questions == [
        "reload changed story.txt",
        "failed reading: The conflict markers in “story.txt” are broken.",
      ])
    #expect(fixture.outcomes.isEmpty)
    #expect(fixture.openConflictCount == 1)
    fixture.controller.cancel()
  }

  /// Markers that another app left without a whole conflict never become text of the result.
  ///
  /// The window says so and keeps its version, as in any other merge.
  @Test(arguments: [
    // Every line indented, as a formatter does.
    (conflicts(2).replacing("\n", with: "\n  "), 2),
    ("line 1\nown\n>>>>>>> feature\nline 2\nown\nend\n", 3),
    (conflicts(2).replacing("<<<<<<< HEAD\n", with: ""), 5),
    ("line 1\nown\n||||||| base\nline 2\nown\nend\n", 3),
  ])
  func markersLeftWithoutAWholeConflictAreNotReloaded(changed: String, line: Int) async throws {
    let fixture = try await Fixture(Self.conflicts(2))
    fixture.chooseA(inConflicts: [0])
    let before = try #require(fixture.controller.presentation.result)
    fixture.prompts.reloadsChangedResult = true
    try Data(changed.utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["markers in line \(line) of changed story.txt"])
    let after = try #require(fixture.controller.presentation.result)
    #expect(after.text == before.text)
    #expect(after.document.segments == before.document.segments)
    #expect(fixture.openConflictCount == 1)

    // Saving asks about the open conflict, not again about the file.
    #expect(await !fixture.controller.save())
    #expect(fixture.prompts.questions.count == 2)
    #expect(try fixture.text == changed)
    fixture.controller.cancel()
  }

  /// Another app breaks the markers while the window asks: it says so once, and does not ask about
  /// the same file again.
  @Test func markersThatBreakWhileTheWindowAsksAreToldOnce() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    fixture.prompts.reloadsChangedResult = true
    fixture.prompts.whileAskingToReloadChangedFile = {
      do {
        try Data("<<<<<<< HEAD\nmine\n".utf8).write(to: fixture.file)
      } catch {
        Issue.record(error)
      }
    }
    try Data((Self.conflicts(1) + "more\n").utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(
      fixture.prompts.questions == [
        "reload changed story.txt",
        "failed reading: The conflict markers in “story.txt” are broken.",
      ])
    fixture.controller.cancel()
  }

  /// A file in the default style of Git has no base: the window merges two sides, every conflict
  /// a block, with the names of the markers in the headers and no word about the missing base.
  @Test(arguments: Look.all)
  func mergeOfAFileWithoutABaseIsPictured(look: Look) async throws {
    let fixture = try await Fixture(Self.conflicts(3), waitingCaller: nil)
    fixture.controller.cancel()
    let session = try await Fixture.session(of: fixture.file)
    let git = GitContext(
      remote: MergeSide(name: .reference("feature")), local: MergeSide(name: .reference("main")),
      hasCommonAncestor: false)
    let controller = try Windows.controller(
      for: session,
      context: SessionContext(resultURL: fixture.file, git: git, conflictFile: fixture.file),
      options: DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true))
    let window = try #require(controller.window)
    Rendering.prepare(window, size: WindowMetrics.defaultContentSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    window.contentView?.layoutSubtreeIfNeeded()

    try Rendering.write(
      try Rendering.bitmap(of: window), named: "conflict-file-window-\(look.name)")
    #expect(!window.subtitle.contains("Git"))
    #expect(!window.subtitle.localizedCaseInsensitiveContains("base"))
    controller.cancel()
  }

  /// The sheets of a file with conflict markers name no Git, since no Git waits for it.
  @Test(arguments: [Look.light, .dark])
  func sheetsOfAFileWithConflictMarkersArePictured(look: Look) throws {
    let alerts: [(String, NSAlert)] = [
      ("open-conflicts", SessionSheets.openConflictsAlert(2, gitTakesItAsResolved: false)),
      (
        "open-conflicts-reading-back-otherwise",
        SessionSheets.openConflictsAlert(2, gitTakesItAsResolved: false, readsBackAsWritten: false)
      ),
      (
        "closing",
        SessionSheets.closingAlert("Login.swift", openConflictCount: 2, caller: .commandLine)
      ),
      (
        "broken-markers",
        SessionSheets.failedReadingAlert(
          .malformedConflictMarkers(
            URL(filePath: "/r/Login.swift"),
            ConflictMarkupError(line: 12, problem: .missingSeparator)))
      ),
      (
        "reloading-discards-decisions",
        SessionSheets.reloadingChangedFileAlert(
          "Login.swift", consequence: .discardsDecisions(2))
      ),
      (
        "not-reloaded",
        SessionSheets.markedFileAlert(
          "Login.swift", line: 40, beforeSaving: false, caller: .commandLine)
      ),
      (
        "not-reloaded-saving",
        SessionSheets.markedFileAlert(
          "Login.swift", line: 40, beforeSaving: true, caller: .commandLine)
      ),
    ]
    for (name, alert) in alerts {
      try Rendering.write(
        try Rendering.bitmap(of: alert, in: look), named: "conflict-file-\(name)-\(look.name)")
      let texts = [alert.messageText, alert.informativeText] + alert.buttons.map(\.title)
      #expect(!texts.joined().contains("Git"), "\(name)")
    }
  }
}
