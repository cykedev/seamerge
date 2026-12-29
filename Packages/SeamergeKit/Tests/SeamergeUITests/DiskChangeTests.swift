import AppKit
import GitSupport
import MergeModel
import SyntaxKit
import Testing

@testable import SeamergeUI

/// Files that change on disk while their window is open, and other files chosen for a window.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct DiskChangeTests {
  static let base = "one\ntwo\nthree\nfour\nfive\n"
  static let a = "one\ntwo from A\nthree\nfour\nfive\n"
  static let b = "one\ntwo from B\nthree\nfour\nfive from B\n"

  /// A merge of files in a temporary folder, whose window has decided the conflict for B.
  @MainActor
  private final class Fixture {
    let folder: URL
    let prompts = PromptRecorder()
    let undoManager = UndoManager()
    private(set) var controller: SessionWindowController

    init(resultFile: Bool = false, waitingCaller: WaitingCaller? = nil) async throws {
      let folder = FileManager.default.temporaryDirectory.appending(
        path: "DiskChangeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      self.folder = folder
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      for (name, text) in [("base.txt", base), ("a.txt", a), ("b.txt", b)] {
        try Data(text.utf8).write(to: folder.appending(path: name))
      }
      let file = { (name: String) in SessionFile(url: folder.appending(path: name), label: name) }
      let session = try await Session.loadMerge(
        base: file("base.txt"), a: file("a.txt"), b: file("b.txt"), mode: .windowDefault)
      let resultURL = resultFile ? folder.appending(path: "result.txt") : nil
      if let resultURL {
        try Data("<<<<<<< conflict\n".utf8).write(to: resultURL)
      }
      controller = try Windows.controller(
        for: session, context: SessionContext(resultURL: resultURL, waitingCaller: waitingCaller),
        prompts: prompts,
        undoManager: undoManager)
      controller.presentation.setCurrentBlock(controller.presentation.navigation.firstOpenConflict)
      controller.perform(.useB)
      controller.endEvent()
    }

    isolated deinit {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("Could not remove \(folder.path): \(error)")
      }
    }

    func url(_ name: String) -> URL { folder.appending(path: name) }

    func text(of role: Role) -> String? {
      controller.presentation.changes.session.inputs[role]?.text
    }

    var conflict: Block? {
      controller.presentation.changes.blocks.first { $0.kind == .conflict }
    }

    var conflictState: Segment.State? {
      conflict.flatMap { controller.presentation.result?.document.segment(for: $0).state }
    }
  }

  @Test func sourceWrittenInPlaceIsReloadedWithItsDecisionsAndUndoBringsBackTheOldOne()
    async throws
  {
    let fixture = try await Fixture()
    let changed = "zero\n" + Self.a
    try Data(changed.utf8).write(to: fixture.url("a.txt"))

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.text(of: .a) == changed)
    #expect(fixture.conflictState == .chosen)
    #expect(fixture.prompts.questions.isEmpty)
    fixture.controller.endEvent()
    fixture.undoManager.undo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.text(of: .a) == Self.a)
    #expect(fixture.conflictState == .chosen)
  }

  @Test func sourceReloadedWithAnotherFirstLineIsColoredAsTheLanguageItNamesNow() async throws {
    let fixture = try await Fixture()
    let plain = fixture.controller.detectedLanguage
    let firstLine = "#!/bin/zsh"
    try Data((firstLine + "\n" + Self.b).utf8).write(to: fixture.url("b.txt"))

    await fixture.controller.diskWatch.reloadChangedFiles()

    let script = LanguageDescription(fileName: fixture.url("b.txt").path, firstLine: firstLine)
    #expect(script != plain)
    #expect(fixture.controller.detectedLanguage == script)
    #expect(fixture.controller.presentation.syntax.language == script)
  }

  @Test func sourceReplacedAtomicallyThatLosesADecisionAsksFirstAndOnlyOnce() async throws {
    let fixture = try await Fixture()
    let changed = Self.a.replacingOccurrences(of: "two from A", with: "two, now from A")
    try Data(changed.utf8).write(to: fixture.url("a.txt"), options: .atomic)

    await fixture.controller.diskWatch.reloadChangedFiles()
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload a.txt, 1 decisions"])
    #expect(fixture.text(of: .a) == Self.a)
    #expect(fixture.conflictState == .chosen)

    fixture.prompts.reloadsAnyway = true
    let again = changed + "six\n"
    try Data(again.utf8).write(to: fixture.url("a.txt"), options: .atomic)
    await fixture.controller.diskWatch.reloadChangedFiles()
    #expect(fixture.text(of: .a) == again)
    #expect(fixture.conflictState == .open)
  }

  @Test func decisionMadeWhileTheReloadPreparesThePanesIsKept() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "DiskChangeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("Could not remove \(folder.path): \(error)")
      }
    }
    let texts = [
      ("base.txt", "one\ntwo\nthree\nfour\nfive\nsix\n"),
      ("a.txt", "one\ntwo A\nthree\nfour\nfive A\nsix\n"),
      ("b.txt", "one\ntwo B\nthree\nfour\nfive B\nsix\n"),
    ]
    for (name, text) in texts {
      try Data(text.utf8).write(to: folder.appending(path: name))
    }
    let file = { (name: String) in SessionFile(url: folder.appending(path: name), label: name) }
    let prompts = PromptRecorder()
    prompts.reloadsAnyway = true
    let controller = try Windows.controller(
      for: try await Session.loadMerge(
        base: file("base.txt"), a: file("a.txt"), b: file("b.txt"), mode: .windowDefault),
      prompts: prompts)
    defer { controller.window?.close() }
    func conflicts() -> [Block] {
      controller.presentation.changes.blocks.filter { $0.kind == .conflict }
    }
    func state(of block: Block) -> Segment.State? {
      controller.presentation.result?.document.segment(for: block).state
    }
    let indices = controller.presentation.changes.blocks.indices.filter {
      controller.presentation.changes.blocks[$0].kind == .conflict
    }
    try #require(indices.count == 2)
    controller.presentation.setCurrentBlock(indices[0])
    controller.perform(.useB)
    var intervenes = true
    prompts.whileAskingToReload = {
      guard intervenes else { return }
      intervenes = false
      // Runs once the answer let the reload go on to make the new panes ready.
      Task { @MainActor in
        controller.presentation.setCurrentBlock(indices[1])
        controller.perform(.useA)
      }
    }
    try Data("one\ntwo, now A\nthree\nfour\nfive A\nsix\n".utf8).write(
      to: folder.appending(path: "a.txt"), options: .atomic)

    await controller.diskWatch.reloadChangedFiles()
    #expect(prompts.questions == ["reload a.txt, 1 decisions", "reload a.txt, 1 decisions"])
    let reloaded = conflicts()
    try #require(reloaded.count == 2)
    #expect(state(of: reloaded[0]) == .open)
    #expect(state(of: reloaded[1]) == .chosen)
  }

  @Test func deletedSourceLeavesTheWindowAsItIs() async throws {
    let fixture = try await Fixture()
    try FileManager.default.removeItem(at: fixture.url("a.txt"))

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.text(of: .a) == Self.a)
    #expect(fixture.conflictState == .chosen)
    #expect(fixture.prompts.questions.isEmpty)
  }

  @Test func resultChangedByAnotherAppAsksOnceAndKeepsTheWindowsVersion() async throws {
    let fixture = try await Fixture(resultFile: true)
    let text = fixture.controller.presentation.result?.text
    try Data("edited elsewhere\n".utf8).write(to: fixture.url("result.txt"))

    await fixture.controller.diskWatch.reloadChangedFiles()
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed result.txt"])
    #expect(fixture.controller.presentation.result?.text == text)
  }

  @Test func reloadingTheChangedResultTakesItsTextAsSavedAndUndoMakesItUnsavedAgain()
    async throws
  {
    let fixture = try await Fixture(resultFile: true)
    fixture.prompts.reloadsChangedResult = true
    let text = fixture.controller.presentation.result?.text
    try Data("edited elsewhere\n".utf8).write(to: fixture.url("result.txt"), options: .atomic)

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.controller.presentation.result?.text == "edited elsewhere\n")
    #expect(fixture.controller.window?.isDocumentEdited == false)
    fixture.controller.endEvent()
    fixture.undoManager.undo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.controller.presentation.result?.text == text)
    #expect(fixture.controller.window?.isDocumentEdited == true)
    fixture.undoManager.redo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.controller.window?.isDocumentEdited == false)
  }

  @Test func keepingMyVersionLeavesTheWindowUnsavedSoThatClosingAsksAndDoneWrites() async throws {
    let fixture = try await Fixture(resultFile: true)
    let controller = fixture.controller
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    #expect(await controller.save())
    #expect(controller.window?.isDocumentEdited == false)
    try Data("edited elsewhere\n".utf8).write(to: fixture.url("result.txt"))
    var outcomes: [SessionOutcome] = []
    controller.onFinish = { outcomes.append($0) }

    await controller.diskWatch.reloadChangedFiles()

    #expect(controller.window?.isDocumentEdited == true)
    #expect(await !controller.closeAskingFirst())
    #expect(fixture.prompts.questions.last == "close result.txt, 0 open")
    #expect(await controller.saveAndCloseWindow())
    #expect(try Data(contentsOf: fixture.url("result.txt")) != Data("edited elsewhere\n".utf8))
    #expect(outcomes.count == 1 && { if case .saved = outcomes[0] { true } else { false } }())
  }

  @Test func undoOfAReloadStaysWhenNothingChangesOnDiskAgain() async throws {
    let fixture = try await Fixture()
    let changed = "zero\n" + Self.a
    try Data(changed.utf8).write(to: fixture.url("a.txt"))
    await fixture.controller.diskWatch.reloadChangedFiles()
    fixture.controller.endEvent()

    fixture.undoManager.undo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.text(of: .a) == Self.a)
    #expect(fixture.undoManager.canRedo)
    fixture.undoManager.redo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.text(of: .a) == changed)
  }

  @Test func changeOnDiskWhileSavingIsReloadedOnlyAfterwards() async throws {
    let fixture = try await Fixture()
    let controller = fixture.controller
    let destination = fixture.url("merged.txt")
    fixture.prompts.destination = destination
    let shown = try #require(controller.presentation.result)
    let expected = shown.document.exportText(of: shown.text, labels: controller.conflictLabels)
    fixture.prompts.whileAskingWhereToSave = {
      do {
        try Data(("zero\n" + Self.a).utf8).write(to: fixture.url("a.txt"))
      } catch {
        Issue.record(error)
      }
      await controller.diskWatch.reloadChangedFiles()
    }

    #expect(await controller.save())

    #expect(try Data(contentsOf: destination) == Data(expected.utf8))
    #expect(controller.window?.isDocumentEdited == false)
    #expect(fixture.text(of: .a) == Self.a)
    await controller.diskWatch.reloadChangedFiles()
    // Once it has saved, the window looks again on its own, and may be reloading already.
    while controller.diskWatch.isReloading {
      await Task.yield()
    }
    #expect(fixture.text(of: .a) == "zero\n" + Self.a)
    #expect(controller.diskWatch.watchedURLs.contains(destination))
  }

  @Test func ownSavingIsNoChangeByAnotherApp() async throws {
    let fixture = try await Fixture(resultFile: true)
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    #expect(await fixture.controller.save())

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions.isEmpty)
  }

  @Test func otherFilesTakeThePlaceOfTheShownOnesAfterAskingAboutLostDecisions() async throws {
    let fixture = try await Fixture()
    let controller = fixture.controller
    let swapped = FileComparison(
      left: fixture.url("b.txt"), base: fixture.url("base.txt"), right: fixture.url("a.txt"))

    try await controller.changeFiles(to: swapped)
    #expect(fixture.prompts.questions == ["change files, 1 decisions"])
    #expect(fixture.text(of: .a) == Self.a)

    fixture.prompts.changesAnyway = true
    try await controller.changeFiles(to: swapped)
    #expect(fixture.text(of: .a) == Self.b)
    #expect(fixture.text(of: .b) == Self.a)
    #expect(controller.presentation.headers[.a]?.name == "b.txt")
    #expect(fixture.conflictState == .open)
    controller.endEvent()
    fixture.undoManager.undo()
    await fixture.controller.comparisonSwitcher.bringingBack?.value
    #expect(fixture.text(of: .a) == Self.a)
    #expect(controller.presentation.headers[.a]?.name == "a.txt")
  }

  @Test func filesThatCannotBeComparedChangeNothing() async throws {
    let fixture = try await Fixture()
    try Data([0, 1, 2]).write(to: fixture.url("binary.bin"))
    let comparison = FileComparison(
      left: fixture.url("binary.bin"), base: fixture.url("base.txt"), right: fixture.url("b.txt"))

    await #expect(throws: SessionLoadingError.binaryFile(fixture.url("binary.bin"))) {
      try await fixture.controller.changeFiles(to: comparison)
    }
    #expect(fixture.text(of: .a) == Self.a)
  }

  @Test func sheetOfChangeFilesOpensWithTheFilesInTheirRolesAndCancelChangesNothing()
    async throws
  {
    let fixture = try await Fixture()
    let controller = fixture.controller
    #expect(controller.canPerform(.changeFiles))

    controller.changeFiles(nil)

    let sheet = try #require(controller.changeFilesSheet)
    #expect(
      sheet.selection.comparison
        == FileComparison(
          left: fixture.url("a.txt"), base: fixture.url("base.txt"), right: fixture.url("b.txt")))
    #expect(sheet.openButton.title == "Change")
    #expect(sheet.openButton.isEnabled)
    sheet.clear(.base)
    #expect(!sheet.openButton.isEnabled)
    sheet.cancelOperation(nil)
    #expect(controller.window?.attachedSheet == nil)
    #expect(fixture.text(of: .a) == Self.a)
  }

  @Test func filesOfASessionThatGitStartedCannotBeChanged() async throws {
    let fixture = try await Fixture(resultFile: true, waitingCaller: .git)

    #expect(!fixture.controller.canPerform(.changeFiles))
  }
}

/// The merge of a file that is not text.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct BinaryMergeTests {
  private func window(
    _ prompts: PromptRecorder, folder: URL, waitingCaller: WaitingCaller? = nil
  ) async throws -> (SessionWindowController, BinaryMerge) {
    let a = folder.appending(path: "a.png")
    let b = folder.appending(path: "b.png")
    try Data([0x89, 0x50, 0, 1]).write(to: a)
    try Data([0x89, 0x50, 0, 2]).write(to: b)
    let output = folder.appending(path: "logo.png")
    try Data([0x89, 0x50, 0, 3]).write(to: output)
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: output.path)
    let merge = await BinaryMerge(
      a: SessionFile(url: a, label: "logo.png"), b: SessionFile(url: b, label: "logo.png"),
      output: output, found: FoundResultFile(at: output))
    let git = GitContext(
      remote: MergeSide(name: .reference("feature")), local: MergeSide(name: .reference("main")))
    let session = try await merge.emptySession()
    let controller = SessionWindowController(
      session: session, content: .binaryMerge(merge),
      context: SessionContext(resultURL: output, git: git, waitingCaller: waitingCaller),
      undoManager: UndoManager(),
      settings: .private(), environment: .recording(prompts: prompts))
    return (controller, merge)
  }

  private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "BinaryMergeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  @Test func takingASideWritesItsBytesKeepsThePermissionsAndReportsSaved() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b]
    let (controller, merge) = try await window(prompts, folder: folder)
    var outcomes: [SessionOutcome] = []
    controller.onFinish = { outcomes.append($0) }

    await controller.askWhichSideToTake()

    #expect(prompts.questions == ["binary logo.png: use main or feature"])
    #expect(try Data(contentsOf: merge.output) == Data([0x89, 0x50, 0, 2]))
    let attributes = try FileManager.default.attributesOfItem(atPath: merge.output.path)
    #expect((attributes[.posixPermissions] as? Int) == 0o640)
    #expect(outcomes.count == 1 && { if case .saved = outcomes[0] { true } else { false } }())
  }

  /// Another app may write the file while the window opens or its sheet waits for an answer: the
  /// side is written over that change only after asking, and declining leads back to the sides.
  @Test(arguments: [false, true])
  func sideIsWrittenOverAChangeByAnotherAppOnlyAfterAsking(overwrites: Bool) async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b, nil]
    prompts.overwritesChangedFile = overwrites
    let (controller, merge) = try await window(prompts, folder: folder)
    var outcomes: [SessionOutcome] = []
    controller.onFinish = { outcomes.append($0) }
    let changed = Data([0, 9, 9])
    try changed.write(to: merge.output)

    await controller.askWhichSideToTake()

    let asked = ["binary logo.png: use main or feature", "overwrite changed logo.png"]
    #expect(prompts.questions == asked + (overwrites ? [] : [asked[0]]))
    #expect(
      try Data(contentsOf: merge.output) == (overwrites ? Data([0x89, 0x50, 0, 2]) : changed))
    #expect(outcomes == [overwrites ? .saved : .cancelled])
  }

  /// The question before writing over a change says what Git may do with the file, if Git waits.
  @Test(arguments: [WaitingCaller.git, .commandLine, nil])
  func questionBeforeWritingOverAChangeKnowsWhoWaits(caller: WaitingCaller?) async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b, nil]
    let (controller, merge) = try await window(prompts, folder: folder, waitingCaller: caller)
    try Data([0, 9, 9]).write(to: merge.output)

    await controller.askWhichSideToTake()

    #expect(prompts.overwritingCallers == [caller])
  }

  /// A window that closes before the side is written reports the merge as cancelled, so the file
  /// stays as it is.
  ///
  /// The window reads the file between the choice and the writing.
  @Test func closingBeforeTheSideIsWrittenLeavesTheFile() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b]
    let (controller, merge) = try await window(prompts, folder: folder)
    let before = try Data(contentsOf: merge.output)
    var outcomes: [SessionOutcome] = []
    controller.onFinish = { outcomes.append($0) }
    prompts.whileChoosingSide = { [weak controller] in
      Task { controller?.window?.performClose(nil) }
    }

    await controller.askWhichSideToTake()

    #expect(outcomes == [.cancelled])
    #expect(try Data(contentsOf: merge.output) == before)
  }

  /// A file that cannot be read any more may hold anything: it counts as changed, not as missing.
  @Test func sideIsWrittenOverAFileThatCannotBeReadOnlyAfterAsking() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b, nil]
    let (controller, merge) = try await window(prompts, folder: folder)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: merge.output.path)

    await controller.askWhichSideToTake()

    #expect(prompts.questions.contains("overwrite changed logo.png"))
  }

  /// Declining to save over a change is no consent for the next side the user takes.
  @Test func decliningIsAskedAboutAgainWithTheNextSide() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b, .b, .a, nil]
    let (controller, merge) = try await window(prompts, folder: folder)
    let changed = Data([0, 9, 9])
    try changed.write(to: merge.output)

    await controller.askWhichSideToTake()

    #expect(prompts.questions.filter { $0 == "overwrite changed logo.png" }.count == 3)
    #expect(try Data(contentsOf: merge.output) == changed)
  }

  /// The merge knows the file as it was found before the sides were read, not as it is once the
  /// window is made.
  @Test func changeSinceTheFileWasFoundIsAskedAbout() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let output = folder.appending(path: "logo.png")
    try Data([0, 3]).write(to: output)
    let found = FoundResultFile(at: output)
    let changed = Data([0, 9])
    try changed.write(to: output)
    let side = { (byte: UInt8) in
      SessionFile(url: output, label: "logo.png", contents: Data([0, byte]))
    }
    let merge = await BinaryMerge(a: side(1), b: side(2), output: output, found: found)
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b, nil]
    let controller = SessionWindowController(
      session: try await merge.emptySession(), content: .binaryMerge(merge),
      context: SessionContext(resultURL: output), undoManager: UndoManager(),
      settings: .private(), environment: .recording(prompts: prompts))

    await controller.askWhichSideToTake()

    #expect(prompts.questions.contains("overwrite changed logo.png"))
    #expect(try Data(contentsOf: output) == changed)
  }

  @Test func furtherChangeWhileTheWindowAsksAboutOneIsAskedAboutAsWell() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b, nil]
    prompts.overwritesChangedFile = true
    let (controller, merge) = try await window(prompts, folder: folder)
    try Data([0, 9]).write(to: merge.output)
    let changedAgain = Data([0, 9, 9])
    prompts.whileAskingToOverwriteChangedFile = {
      guard prompts.questions.count == 2 else {
        prompts.overwritesChangedFile = false
        return
      }
      #expect(throws: Never.self) { try changedAgain.write(to: merge.output) }
    }

    await controller.askWhichSideToTake()

    #expect(prompts.questions.filter { $0 == "overwrite changed logo.png" }.count == 2)
    #expect(try Data(contentsOf: merge.output) == changedAgain)
  }

  /// There is nothing to save over in a file that does not exist.
  @Test func sideIsWrittenIntoAMissingFileWithoutAsking() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    prompts.binaryChoices = [.b]
    let (controller, merge) = try await window(prompts, folder: folder)
    try FileManager.default.removeItem(at: merge.output)

    await controller.askWhichSideToTake()

    #expect(prompts.questions == ["binary logo.png: use main or feature"])
    #expect(try Data(contentsOf: merge.output) == Data([0x89, 0x50, 0, 2]))
  }

  /// A side of a file with conflict markers comes with its bytes, which taking it writes into
  /// that file.
  @Test func takingASideThatLiesInNoFileWritesItsBytes() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let output = folder.appending(path: "story.txt")
    try Data("<<<<<<< a\n".utf8).write(to: output)
    let side = { (bytes: [UInt8]) in
      SessionFile(url: output, label: "story.txt", contents: Data(bytes))
    }
    let merge = await BinaryMerge(
      a: side([0, 1]), b: side([0, 2]), output: output, found: FoundResultFile(at: output))

    #expect(await ImageSides.read(merge) == nil)
    #expect(try await merge.emptyMerge().inputs.values.allSatisfy { $0.url == nil })
    try merge.take(.b)

    #expect(try Data(contentsOf: output) == Data([0, 2]))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["story.txt"])
  }

  /// Whether a side that comes with its bytes is an image is told from these, not from the file
  /// it was taken from.
  @Test func sidesThatLieInNoFileAreImagesByTheirBytes() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let files = try ImageMerges.write(withBase: false, in: folder)
    let text = folder.appending(path: "story.txt")
    try Data("text\n".utf8).write(to: text)
    let side = { (image: URL) in
      SessionFile(url: text, label: "story.txt", contents: try Data(contentsOf: image))
    }

    let images = await ImageSides.read(
      await BinaryMerge(
        a: try side(files.a), b: try side(files.b), output: text,
        found: FoundResultFile(at: text)))
    #expect(images != nil)
  }

  /// The two sides differ, but not line by line: the subtitle counts no changes, and VoiceOver
  /// reads the title alone.
  @Test func sidesThatDifferCountNoChanges() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let (controller, merge) = try await window(PromptRecorder(), folder: folder)
    defer { controller.window?.close() }
    try #require(try Data(contentsOf: merge.a.url) != Data(contentsOf: merge.b.url))

    let window = try #require(controller.window)
    #expect(window.subtitle == "")
    #expect(window.accessibilityTitle() == "logo.png")
  }

  @Test func leavingItUnresolvedWritesNothingAndReportsCancelled() async throws {
    let folder = try temporaryFolder()
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let prompts = PromptRecorder()
    let (controller, merge) = try await window(prompts, folder: folder)
    var outcomes: [SessionOutcome] = []
    controller.onFinish = { outcomes.append($0) }

    await controller.askWhichSideToTake()

    #expect(try Data(contentsOf: merge.output) == Data([0x89, 0x50, 0, 3]))
    #expect(outcomes.count == 1 && { if case .cancelled = outcomes[0] { true } else { false } }())
    #expect(!controller.canPerform(.save))
  }
}
