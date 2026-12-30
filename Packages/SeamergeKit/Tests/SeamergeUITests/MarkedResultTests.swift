import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// The result file of `git mergetool`, which holds the conflict markers that Git wrote into it, when
/// another app changes it: never does a marker come into the result.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct MarkedResultTests {
  /// A merge of files in a temporary folder with conflicts in the lines 40, 100 and 160 of 200,
  /// which Git marked in the file of the result.
  @MainActor
  private final class Fixture {
    static let conflictLines = [40, 100, 160]

    let folder: URL
    let prompts = PromptRecorder()
    let undoManager = UndoManager()
    let controller: SessionWindowController
    private(set) var outcomes: [SessionOutcome] = []

    init(pauseBetweenLooks: @escaping DiskWatch.Pause = {}) async throws {
      folder = FileManager.default.temporaryDirectory.appending(
        path: "MarkedResultTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let side = { (name: String) in
        LongFiles.text(
          Dictionary(
            uniqueKeysWithValues: Self.conflictLines.map { ($0, "line \($0) from \(name)") }))
      }
      for (name, text) in [
        ("base", LongFiles.base), ("a", side("A")), ("b", side("B")), ("result", Self.marked()),
      ] {
        try Data(text.utf8).write(to: folder.appending(path: "\(name).txt"))
      }
      let file = { [folder] (name: String) in
        SessionFile(url: folder.appending(path: "\(name).txt"), label: name)
      }
      let session = try await Session.loadMerge(
        base: file("base"), a: file("a"), b: file("b"), mode: .windowDefault)
      prompts.reloadsChangedResult = true
      controller = try Windows.controller(
        for: session,
        context: SessionContext(
          resultURL: folder.appending(path: "result.txt"), waitingCaller: .git),
        prompts: prompts, undoManager: undoManager, pauseBetweenLooks: pauseBetweenLooks)
      controller.onFinish = { [unowned self] in outcomes.append($0) }
      try #require(openConflictCount == 3)
    }

    isolated deinit {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("Could not remove \(folder.path): \(error)")
      }
    }

    /// The file as Git writes it, with `resolved` in place of the conflicts in the lines it names.
    static func marked(resolved: [Int: String] = [:]) -> String {
      let conflicts = conflictLines.map { line in
        (
          line,
          resolved[line]
            ?? "<<<<<<< HEAD\nline \(line) from B\n=======\nline \(line) from A\n>>>>>>> feature"
        )
      }
      return LongFiles.text(Dictionary(uniqueKeysWithValues: conflicts))
    }

    var resultURL: URL { folder.appending(path: "result.txt") }

    var openConflictCount: Int? { controller.presentation.result?.document.openConflictCount }

    var resultLines: [String] {
      get throws { try controller.presentation.mergeResult.text.components(separatedBy: "\n") }
    }

    /// Decides the first conflict for A.
    func decideFirstConflict() {
      controller.presentation.setCurrentBlock(controller.presentation.navigation.firstOpenConflict)
      controller.perform(.useA)
      controller.endEvent()
    }

    /// Has another app write `text` to the file of the result, and the window look at it.
    func write(_ text: String) async throws {
      try Data(text.utf8).write(to: resultURL)
      await controller.diskWatch.reloadChangedFiles()
      controller.endEvent()
    }
  }

  private static let notice = "markers in line 40 of changed result.txt"

  /// The use case from the first conflict to Done, with lines indented by `sed` meanwhile.
  ///
  /// Git's markers still stand in the file, so the window says that it keeps its version, and what
  /// the user decided and left open stays.
  @Test func fileWithMarkersIsNotReloadedAndSavingReplacesIt() async throws {
    let fixture = try await Fixture()
    fixture.decideFirstConflict()
    let before = try fixture.controller.presentation.mergeResult

    try await fixture.write(Fixture.marked().replacing("\nline 120\n", with: "\n  line 120\n"))

    #expect(fixture.prompts.questions == [Self.notice])
    let after = try fixture.controller.presentation.mergeResult
    #expect(after.text == before.text)
    #expect(after.document.segments == before.document.segments)
    #expect(fixture.openConflictCount == 2)

    // Looking again tells nothing new; Done asks as with any open conflict, and the file has the
    // markers of these two alone.
    await fixture.controller.diskWatch.reloadChangedFiles()
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    #expect(await fixture.controller.saveAndCloseWindow())
    #expect(fixture.prompts.questions == [Self.notice, "save with 2 open conflicts, Git"])
    let saved = try String(contentsOf: fixture.resultURL, encoding: .utf8)
    #expect(saved.components(separatedBy: "<<<<<<<").count == 3)
    #expect(!saved.contains("  line 120"))
    #expect(fixture.outcomes == [.saved])
  }

  /// The window tells of each further change, until the markers are gone: then it offers to reload
  /// the file, which holds what the other app made of every conflict.
  @Test func fileCanBeReloadedOnceItsMarkersAreGone() async throws {
    let fixture = try await Fixture()

    try await fixture.write(Fixture.marked(resolved: [40: "first"]))
    try await fixture.write(Fixture.marked(resolved: [40: "first", 100: "second"]))
    #expect(fixture.openConflictCount == 3)
    let resolved = Fixture.marked(resolved: [40: "first", 100: "second", 160: "third"])
    try await fixture.write(resolved)

    #expect(
      fixture.prompts.questions == [
        "markers in line 100 of changed result.txt", "markers in line 160 of changed result.txt",
        "reload changed result.txt",
      ])
    #expect(fixture.openConflictCount == 0)
    #expect(try fixture.controller.presentation.mergeResult.text == resolved)
    try fixture.controller.checkResultIsShownAsModelled()
  }

  /// Before saving, the user may leave the file to the other app; saving then asks again.
  @Test func savingOverAFileWithMarkersAsksFirst() async throws {
    let fixture = try await Fixture()
    fixture.controller.resolveOpenConflicts(with: [.b])
    let changed = Fixture.marked() + "new\n"
    try Data(changed.utf8).write(to: fixture.resultURL)
    fixture.prompts.keepsVersionOverMarkers = false

    #expect(await !fixture.controller.saveAndCloseWindow())
    #expect(try String(contentsOf: fixture.resultURL, encoding: .utf8) == changed)
    #expect(!fixture.controller.hasFinished)

    fixture.prompts.keepsVersionOverMarkers = true
    #expect(await fixture.controller.saveAndCloseWindow())
    #expect(fixture.prompts.questions == [Self.notice + ", saving", Self.notice + ", saving"])
    let result = try fixture.controller.presentation.mergeResult.text
    #expect(try String(contentsOf: fixture.resultURL, encoding: .utf8) == result)
    #expect(fixture.outcomes == [.saved])
  }

  /// Under Git, the sheet before saving also says what Git may do with the file.
  @Test(arguments: [Look.light, .dark])
  func sheetBeforeSavingUnderGitIsPictured(look: Look) throws {
    let alert = SessionSheets.markedFileAlert(
      "Login.swift", line: 40, beforeSaving: true, caller: .git)
    try Rendering.write(
      try Rendering.bitmap(of: alert, in: look), named: "not-reloaded-saving-git-\(look.name)")
    #expect(alert.informativeText.contains("Git may put back the file"))
  }

  /// Another app puts markers into the file while the window asks whether to reload it, as Git does
  /// that merges anew: the window says so instead of reloading, and saving asks no more.
  @Test func markersThatComeWhileTheWindowAsksAreNotReloaded() async throws {
    let fixture = try await Fixture()
    let before = try fixture.controller.presentation.mergeResult.text
    fixture.prompts.whileAskingToReloadChangedFile = {
      do {
        try Data((Fixture.marked() + "new\n").utf8).write(to: fixture.resultURL)
      } catch {
        Issue.record(error)
      }
    }

    try await fixture.write(LongFiles.text([60: "written elsewhere"]))

    #expect(fixture.prompts.questions == ["reload changed result.txt", Self.notice])
    #expect(try fixture.controller.presentation.mergeResult.text == before)
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    #expect(await fixture.controller.save())
    #expect(fixture.prompts.questions.count == 3)
  }

  // MARK: The file as it is at the click

  /// The sheet offers to reload the file as it is now: what another app writes while the sheet
  /// waits for an answer comes with it, without a second question.
  @Test func reloadTakesTheFileAsItIsOnceTheUserAnswers() async throws {
    let fixture = try await Fixture()
    let text = LongFiles.text([60: "written elsewhere"])
    fixture.prompts.whileAskingToReloadChangedFile = {
      do {
        try Data(text.utf8).write(to: fixture.resultURL)
      } catch {
        Issue.record(error)
      }
    }

    try await fixture.write(String(text.prefix(500)))
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed result.txt"])
    #expect(try fixture.controller.presentation.mergeResult.text == text)
  }

  /// A file that is gone as the user answers is taken as it was when the window asked.
  @Test func fileThatIsGoneAtTheClickIsTakenAsTheWindowAskedAboutIt() async throws {
    let fixture = try await Fixture()
    let text = LongFiles.text([60: "written elsewhere"])
    fixture.prompts.whileAskingToReloadChangedFile = {
      do {
        try FileManager.default.removeItem(at: fixture.resultURL)
      } catch {
        Issue.record(error)
      }
    }

    try await fixture.write(text)

    #expect(try fixture.controller.presentation.mergeResult.text == text)
  }

  /// A file that another app is writing as the user answers is taken once it is at rest.
  @Test func reloadWaitsForAFileThatIsBeingWritten() async throws {
    let quietTime = QuietTime()
    let fixture = try await Fixture(pauseBetweenLooks: { try await quietTime.wait() })
    let text = LongFiles.text([60: "written elsewhere"])
    let write = { (length: Int) in
      try Data(text.prefix(length).utf8).write(to: fixture.resultURL)
    }
    fixture.prompts.whileAskingToReloadChangedFile = {
      do { try write(900) } catch { Issue.record(error) }
    }

    try write(400)
    let reload = Task { await fixture.controller.diskWatch.reloadChangedFiles() }
    await quietTime.waitForWait { true }
    try write(text.count)
    quietTime.pass()
    await quietTime.waitForWait { true }
    quietTime.pass()
    await reload.value

    #expect(fixture.prompts.questions == ["reload changed result.txt"])
    #expect(try fixture.controller.presentation.mergeResult.text == text)
  }
}
