import AppKit
import GitSupport
import MergeModel
import SessionStorage
import Testing
import TextBasics

@testable import SeamergeUI

/// The window of a file with conflict markers: it saves into the file, leaves it unresolved
/// without anyone waiting, and reads the file anew when another app changes it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ConflictFileWindowTests {
  /// A file of `count` conflicts, one in every third line, in the default style of Git.
  static func conflicts(_ count: Int) -> String {
    (1...count).map {
      "line \($0)\n<<<<<<< HEAD\nmine \($0)\n=======\ntheirs \($0)\n>>>>>>> feature\n"
    }.joined() + "end\n"
  }

  /// A file with conflict markers in a temporary folder, the copy of its sides and the window
  /// that merges them.
  @MainActor
  private final class Fixture {
    let folder: URL
    let file: URL
    let cache: ConflictCache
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
      cache = ConflictCache(
        folder: folder.appending(path: "Conflicts", directoryHint: .isDirectory))
      controller = try await Self.open(
        file, cache: cache, waitingCaller: waitingCaller, prompts: prompts,
        undoManager: undoManager)
      controller.onFinish = { [weak self] in self?.outcomes.append($0) }
    }

    /// Opens a window for the sides of `file` as the app opens one for the command line.
    static func open(
      _ file: URL, cache: ConflictCache, waitingCaller: WaitingCaller?, prompts: PromptRecorder,
      undoManager: UndoManager = UndoManager()
    ) async throws -> SessionWindowController {
      let copy = try await cache.keep(sidesOf: file)
      let side = { (url: URL) in SessionFile(url: url, label: file.lastPathComponent) }
      let session = try await Session.loadMerge(
        base: copy.base.map(side), a: side(copy.a), b: side(copy.b), mode: .windowDefault)
      return try Windows.controller(
        for: session,
        context: SessionContext(resultURL: file, waitingCaller: waitingCaller, conflicts: copy),
        prompts: prompts, undoManager: undoManager)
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

    var copies: [String] {
      get throws {
        let path = cache.folder.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: path)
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
      fixture.file, cache: fixture.cache, waitingCaller: .commandLine, prompts: PromptRecorder())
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
    #expect(try fixture.copies.isEmpty)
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
    #expect(try fixture.copies.isEmpty)
  }

  @Test func mergeOfFilesWithoutAWaitingCommandCannotBeLeftUnresolved() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    var context = fixture.controller.context
    context.conflicts = nil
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
    fixture.controller.cancel()
  }

  /// Declining to lose a decision keeps the window and the copies of the sides as they were.
  @Test func reloadThatWouldLoseADecisionAndIsDeclinedChangesNeitherWindowNorCopies()
    async throws
  {
    let fixture = try await Fixture(
      "<<<<<<< HEAD\nmine\n||||||| base\nold\n=======\ntheirs\n>>>>>>> feature\nend\n")
    fixture.chooseA(inConflicts: [0])
    let copy = try #require(fixture.controller.context.conflicts)
    let copied = try [copy.a, try #require(copy.base), copy.b].map { try Data(contentsOf: $0) }
    fixture.prompts.reloadsChangedResult = true
    fixture.prompts.reloadsAnyway = false
    try Data("<<<<<<< HEAD\nmine, now\n=======\ntheirs\n>>>>>>> feature\nend\n".utf8)
      .write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(
      fixture.prompts.questions == ["reload changed story.txt", "reload story.txt, 1 decisions"])
    #expect(fixture.controller.context.conflicts == copy)
    #expect(
      try [copy.a, try #require(copy.base), copy.b].map { try Data(contentsOf: $0) } == copied)
    #expect(fixture.controller.presentation.changes.session.inputs.base != nil)
    #expect(fixture.openConflictCount == 0)
    fixture.controller.cancel()
  }

  @Test func fileWhoseConflictsAnotherAppResolvedOffersToClose() async throws {
    let fixture = try await Fixture(Self.conflicts(1))
    fixture.prompts.reloadsChangedResult = true
    fixture.prompts.closesWithoutConflicts = true
    try Data("line 1\ntheirs 1\nend\n".utf8).write(to: fixture.file)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(
      fixture.prompts.questions == [
        "reload changed story.txt", "close story.txt without conflicts",
      ])
    #expect(fixture.outcomes == [.saved])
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

  /// A file in the default style of Git has no base: the window merges two sides, every conflict
  /// a block, with the names of the markers in the headers and no word about the missing base.
  @Test(arguments: Look.all)
  func mergeOfAFileWithoutABaseIsPictured(look: Look) async throws {
    let fixture = try await Fixture(Self.conflicts(3), waitingCaller: nil)
    fixture.controller.cancel()
    let copy = try await fixture.cache.keep(sidesOf: fixture.file)
    let side = { (url: URL) in SessionFile(url: url, label: fixture.file.lastPathComponent) }
    let session = try await Session.loadMerge(
      base: nil, a: side(copy.a), b: side(copy.b), mode: .windowDefault)
    let git = GitContext(
      remote: MergeSide(name: .reference("feature")), local: MergeSide(name: .reference("main")),
      hasCommonAncestor: false)
    let controller = try Windows.controller(
      for: session,
      context: SessionContext(resultURL: fixture.file, git: git, conflicts: copy),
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
      ("without-conflicts", SessionSheets.withoutConflictsAlert("Login.swift")),
      (
        "broken-markers",
        SessionSheets.failedReadingAlert(
          .malformedConflictMarkers(
            URL(filePath: "/r/Login.swift"),
            ConflictMarkupError(line: 12, problem: .missingSeparator)))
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
