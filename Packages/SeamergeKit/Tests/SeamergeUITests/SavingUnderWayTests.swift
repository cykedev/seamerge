import AppKit
import MergeModel
import Testing
import TextBasics

@testable import SeamergeUI

/// What the user can do while a window saves, which goes on away from the main actor: editing
/// goes on and counts as unsaved, closing waits for the save, saving again saves afterwards, and
/// a format chosen meanwhile stays.
///
/// Most tests act while the window asks whether to reload a file that another app changed: the
/// window has taken what it writes by then, and writes it once the sheet is answered. Others act
/// while the window exports or writes away from the main actor: from a sheet before, they hand
/// the main actor a task, which runs as soon as saving lets go of it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SavingUnderWayTests {
  /// The result of the merge of `SavingTests` with its conflict resolved by B.
  private static let resolved = Data(SavingTests.lines("line 5 from main").utf8)

  /// A merge whose conflict is resolved and whose result file another app has changed.
  private static func merge() async throws -> SavingTests.Fixture {
    let fixture = try await SavingTests.Fixture("merge")
    fixture.controller.resolveOpenConflicts(with: [.b])
    try Data("edited elsewhere\n".utf8).write(to: fixture.resultURL)
    return fixture
  }

  /// Types `text` at the start of the result of the window of `controller`.
  private static func type(_ text: String, in controller: SessionWindowController?) {
    #expect(throws: Never.self) { try controller?.type(text, over: 0..<0, with: .insertText) }
  }

  /// A comparison whose newer file took a copied change and was changed by another app since.
  private static func comparison() async throws -> ComparisonSavingTests.Fixture {
    let fixture = try await ComparisonSavingTests.Fixture()
    await fixture.copy(.copyToRight)
    try Data("written by another app\n".utf8).write(to: fixture.right)
    return fixture
  }

  /// Has another app write `change` into the file at `url` while `prompts` asks about the change
  /// before, which the window's version is kept over; the question after it reloads the file.
  private static func write(_ change: Data, to url: URL, whileAskingFirst prompts: PromptRecorder) {
    prompts.whileAskingToReloadChangedFile = {
      guard prompts.questions.count == 1 else {
        prompts.reloadsChangedResult = true
        return
      }
      #expect(throws: Never.self) { try change.write(to: url) }
    }
  }

  /// An answer is about the file as it was when the window asked, also for a file with conflict
  /// markers.
  @Test(arguments: [false, true])
  func furtherChangeOfTheResultWhileTheWindowAsksIsAskedAboutAsWell(
    hasConflictFile: Bool
  ) async throws {
    let fixture = try await Self.merge()
    if hasConflictFile {
      fixture.controller.context.conflictFile = fixture.resultURL
    }
    let changedAgain = Data("edited once more\n".utf8)
    Self.write(changedAgain, to: fixture.resultURL, whileAskingFirst: fixture.prompts)

    #expect(await !fixture.controller.save())

    #expect(fixture.prompts.questions == Array(repeating: "reload changed story.txt", count: 2))
    #expect(try fixture.written == changedAgain)
    #expect(fixture.controller.presentation.result?.text == "edited once more\n")
  }

  @Test func furtherChangeOfACopiedFileWhileTheWindowAsksIsAskedAboutAsWell() async throws {
    let fixture = try await Self.comparison()
    let changedAgain = Data("written once more\n".utf8)
    Self.write(changedAgain, to: fixture.right, whileAskingFirst: fixture.prompts)

    #expect(await !fixture.controller.saveChangedFiles())

    #expect(fixture.prompts.questions == Array(repeating: "reload changed right.txt", count: 2))
    #expect(try fixture.bytes(of: fixture.right) == changedAgain)
    #expect(fixture.shown(.b) == changedAgain)
  }

  @Test func changeOfACopiedFileWhileUTF8IsOfferedIsAskedAbout() async throws {
    let quoted = "\u{201C}a\u{201D}\n"
    let fixture = try await ComparisonSavingTests.Fixture(
      old: Data("\(quoted)\u{2713} done\n".utf8),
      new: try #require("\(quoted)old\n".data(using: .windowsCP1252)))
    await fixture.copy(.copyToRight)
    let changed = Data("written by another app\n".utf8)
    fixture.prompts.savesAsUTF8 = true
    fixture.prompts.reloadsChangedResult = true
    fixture.prompts.whileOfferingUTF8 = { [right = fixture.right] in
      #expect(throws: Never.self) { try changed.write(to: right) }
    }

    #expect(await !fixture.controller.saveChangedFiles())

    #expect(
      fixture.prompts.questions == [
        "save right.txt as UTF-8 instead of Windows 1252", "reload changed right.txt",
      ])
    #expect(try fixture.bytes(of: fixture.right) == changed)
    #expect(fixture.shown(.b) == changed)
  }

  /// The result is worked out away from the main actor before the last look at the file, not
  /// after it.
  @Test func changeWhileTheResultIsExportedIsAskedAbout() async throws {
    let fixture = try await SavingTests.Fixture("merge")
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    let changed = Data("edited elsewhere\n".utf8)
    fixture.prompts.whileAskingToSaveWithOpenConflicts = { [resultURL = fixture.resultURL] in
      Task { #expect(throws: Never.self) { try changed.write(to: resultURL) } }
    }
    fixture.prompts.reloadsChangedResult = true

    #expect(await !fixture.controller.save())

    #expect(fixture.prompts.questions.last == "reload changed story.txt")
    #expect(try fixture.written == changed)
  }

  /// A window that the app closes as it quits has reported the merge as cancelled, so the save
  /// under way writes nothing any more.
  @Test func quittingWhileTheResultIsExportedLeavesTheFile() async throws {
    let fixture = try await SavingTests.Fixture("merge")
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    let before = try fixture.written
    fixture.prompts.whileAskingToSaveWithOpenConflicts = { [weak controller = fixture.controller] in
      Task { controller?.closeAsTheAppQuits() }
    }

    #expect(await !fixture.controller.save())

    #expect(fixture.outcomeNames == ["cancelled"])
    #expect(try fixture.written == before)
  }

  /// The encoding of the file on disk is worked out away from the main actor before the last look
  /// at the file, not after it.
  @Test func changeOfACopiedFileWhileItsEncodingIsRecognizedIsAskedAbout() async throws {
    let fixture = try await Self.comparison()
    let changedAgain = Data("written once more\n".utf8)
    fixture.prompts.whileAskingToReloadChangedFile = {
      [right = fixture.right, prompts = fixture.prompts] in
      guard prompts.questions.count == 1 else {
        prompts.reloadsChangedResult = true
        return
      }
      Task { #expect(throws: Never.self) { try changedAgain.write(to: right) } }
    }

    #expect(await !fixture.controller.saveChangedFiles())

    #expect(fixture.prompts.questions == Array(repeating: "reload changed right.txt", count: 2))
    #expect(try fixture.bytes(of: fixture.right) == changedAgain)
  }

  /// Choosing to reload a file that cannot be is no consent to save over it, neither now nor the
  /// next time.
  ///
  /// The file is no text any more.
  @Test func resultFileThatCannotBeReloadedIsNotSavedOver() async throws {
    let fixture = try await Self.merge()
    let binary = Data([0, 1, 2])
    try binary.write(to: fixture.resultURL)
    fixture.prompts.reloadsChangedResult = true

    #expect(await !fixture.controller.save())
    let asked = ["reload changed story.txt", "failed reading: “story.txt” isn’t a text file."]
    #expect(fixture.prompts.questions == asked)
    await fixture.controller.diskWatch.reloadChangedFiles()
    #expect(fixture.prompts.questions == asked, "Only saving asks again")
    #expect(await !fixture.controller.save())

    #expect(fixture.prompts.questions == asked + asked)
    #expect(try fixture.written == binary)
    #expect(fixture.controller.isResultEdited)

    // Once the window has saved, the same bytes are a new change.
    fixture.prompts.reloadsChangedResult = false
    #expect(await fixture.controller.save())
    let count = fixture.prompts.questions.count
    try binary.write(to: fixture.resultURL)
    await fixture.controller.diskWatch.reloadChangedFiles()
    #expect(fixture.prompts.questions.count == count + 1)
  }

  /// A file that another app made binary is reloaded as what it is now, its bytes, and never saved
  /// over.
  @Test func copiedFileThatBecameBinaryIsReloadedAndNotSavedOver() async throws {
    let fixture = try await Self.comparison()
    let binary = Data([0, 1, 2])
    try binary.write(to: fixture.right)
    fixture.prompts.reloadsChangedResult = true

    #expect(await !fixture.controller.saveChangedFiles(), "Reloading saves nothing")
    #expect(fixture.controller.phase.hex?.sides.byteCount(of: .b) == binary.count)
    #expect(!fixture.isEdited)
    _ = await fixture.controller.saveChangedFiles()
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(
      fixture.prompts.questions == ["reload changed right.txt, no undo"], "Nothing is left to ask")
    #expect(try fixture.bytes(of: fixture.right) == binary)
  }

  @Test func typingWhileTheResultIsSavedStaysAndCountsAsUnsaved() async throws {
    let fixture = try await Self.merge()
    let controller = fixture.controller
    fixture.prompts.whileAskingToReloadChangedFile = { [weak controller] in
      #expect(controller?.canPerform(.leaveUnresolved) == false)
      #expect(throws: Never.self) { try controller?.type("typed ", over: 0..<0, with: .insertText) }
    }

    #expect(await controller.save())

    #expect(try fixture.written == Self.resolved)
    #expect(controller.presentation.result?.text.hasPrefix("typed line 1") == true)
    #expect(controller.isResultEdited)
    #expect(controller.window?.isDocumentEdited == true)
    #expect(controller.canPerform(.leaveUnresolved))
  }

  @Test func typingWhileTheResultIsExportedStaysAndCountsAsUnsaved() async throws {
    let fixture = try await SavingTests.Fixture("merge")
    let controller = fixture.controller
    fixture.prompts.openConflictsChoice = .saveWithMarkers
    let before = try #require(controller.presentation.result?.text)
    fixture.prompts.whileAskingToSaveWithOpenConflicts = { [weak controller] in
      Task { Self.type("typed ", in: controller) }
    }

    #expect(await controller.save())

    #expect(controller.presentation.result?.text == "typed " + before)
    #expect(try !String(decoding: fixture.written, as: UTF8.self).hasPrefix("typed"))
    #expect(controller.isResultEdited)
    #expect(controller.window?.isDocumentEdited == true)
  }

  @Test func typingWhileTheResultIsWrittenStaysAndCountsAsUnsaved() async throws {
    let fixture = try await SavingTests.Fixture("merge")
    let controller = fixture.controller
    controller.resolveOpenConflicts(with: [.b])
    controller.choose(.encoding(.isoLatin1))
    try controller.type("€ ", over: 0..<0, with: .insertText)
    fixture.prompts.savesAsUTF8 = true
    fixture.prompts.whileOfferingUTF8 = { [weak controller] in
      Task { Self.type("typed ", in: controller) }
    }

    #expect(await controller.save())

    #expect(try fixture.written == Data("€ ".utf8) + Self.resolved)
    #expect(controller.presentation.result?.text.hasPrefix("typed € ") == true)
    #expect(controller.isResultEdited)
  }

  @Test func closingWhileTheResultIsSavedClosesOnceItIsSavedWithoutAsking() async throws {
    let fixture = try await Self.merge()
    let controller = fixture.controller
    let window = try #require(controller.window)
    var closing: Task<Bool, Never>?
    fixture.prompts.whileAskingToReloadChangedFile = { [weak controller] in
      #expect(controller?.windowShouldClose(window) == false)
      closing = Task { await controller?.closeAskingFirst() ?? false }
    }

    #expect(await controller.save())

    #expect(await closing?.value == true)
    #expect(try fixture.written == Self.resolved)
    #expect(fixture.prompts.questions == ["reload changed story.txt"])
    #expect(fixture.outcomeNames == ["saved"])
    #expect(window.isVisible == false)
  }

  @Test func closingWhileTheResultIsSavedAsksAboutWhatWasTypedMeanwhile() async throws {
    let fixture = try await Self.merge()
    let controller = fixture.controller
    fixture.prompts.unsavedChangesChoice = .discard
    var closing: Task<Bool, Never>?
    fixture.prompts.whileAskingToReloadChangedFile = { [weak controller] in
      #expect(throws: Never.self) { try controller?.type("typed ", over: 0..<0, with: .insertText) }
      closing = Task { await controller?.closeAskingFirst() ?? false }
    }

    #expect(await controller.save())

    #expect(await closing?.value == true)
    #expect(try fixture.written == Self.resolved)
    #expect(
      fixture.prompts.questions == ["reload changed story.txt", "close story.txt, 0 open, Git"])
    #expect(fixture.outcomeNames == ["cancelled"])
  }

  @Test func saveAndCloseAsksAboutWhatWasTypedWhileTheResultWasSaved() async throws {
    let fixture = try await Self.merge()
    let controller = fixture.controller
    fixture.prompts.whileAskingToReloadChangedFile = { [weak controller] in
      #expect(throws: Never.self) { try controller?.type("typed ", over: 0..<0, with: .insertText) }
    }

    #expect(await !controller.saveAndCloseWindow())

    #expect(try fixture.written == Self.resolved)
    #expect(
      fixture.prompts.questions == ["reload changed story.txt", "close story.txt, 0 open, Git"])
    #expect(fixture.outcomeNames.isEmpty)
    #expect(controller.window?.isDocumentEdited == true)
  }

  @Test func savingWhileTheResultIsSavedSavesAfterItWhatTheWindowShowsThen() async throws {
    let fixture = try await Self.merge()
    let controller = fixture.controller
    var saving: Task<Bool, Never>?
    fixture.prompts.whileAskingToReloadChangedFile = { [weak controller] in
      #expect(throws: Never.self) { try controller?.type("typed ", over: 0..<0, with: .insertText) }
      saving = Task { await controller?.save() ?? false }
    }

    #expect(await controller.save())
    #expect(try fixture.written == Self.resolved)
    #expect(await saving?.value == true)

    #expect(try fixture.written == Data("typed ".utf8) + Self.resolved)
    #expect(!controller.isResultEdited)
    #expect(fixture.prompts.questions == ["reload changed story.txt"])
  }

  @Test func formatChosenWhileTheResultIsSavedStaysForTheNextSave() async throws {
    let fixture = try await Self.merge()
    let controller = fixture.controller
    fixture.prompts.whileAskingToReloadChangedFile = { [weak controller] in
      controller?.choose(.lineEnding(.crlf))
    }

    #expect(await controller.save())

    #expect(try fixture.written == Self.resolved)
    #expect(controller.saving?.format.lineEnding == .crlf)
    #expect(controller.layout.resultHeader?.format?.lineEnding == .crlf)
    #expect(controller.isResultEdited)
    #expect(await controller.save())
    let crlf = SavingTests.lines("line 5 from main").replacingOccurrences(of: "\n", with: "\r\n")
    #expect(try fixture.written == Data(crlf.utf8))
  }

  @Test func copyingWhileTheFilesAreSavedStaysAndCountsAsUnsaved() async throws {
    let fixture = try await Self.comparison()
    let copied = try #require(fixture.shown(.b))
    fixture.prompts.whileAskingToReloadChangedFile = { [weak fixture] in
      await fixture?.copy(.copyToRight)
    }

    #expect(await fixture.controller.saveChangedFiles())

    #expect(try fixture.bytes(of: fixture.right) == copied)
    #expect(fixture.shown(.b) == Data(ComparisonSavingTests.old.utf8))
    #expect(fixture.isEdited)
    #expect(fixture.headerSaysEdited(.b))
  }

  @Test func copyingWhileTheFilesAreWrittenStaysAndCountsAsUnsaved() async throws {
    let fixture = try await Self.comparison()
    let copied = try #require(fixture.shown(.b))
    fixture.prompts.whileAskingToReloadChangedFile = { [weak fixture] in
      Task { await fixture?.copy(.copyToRight) }
    }

    #expect(await fixture.controller.saveChangedFiles())
    await fixture.controller.comparisonSwitcher.copying?.value

    #expect(try fixture.bytes(of: fixture.right) == copied)
    #expect(fixture.shown(.b) == Data(ComparisonSavingTests.old.utf8))
    #expect(fixture.isEdited)
  }

  @Test func closingWhileTheFilesAreSavedClosesOnceTheyAreSavedWithoutAsking() async throws {
    let fixture = try await Self.comparison()
    let copied = try #require(fixture.shown(.b))
    let window = try #require(fixture.controller.window)
    var closing: Task<Bool, Never>?
    fixture.prompts.whileAskingToReloadChangedFile = { [weak fixture] in
      #expect(fixture?.controller.windowShouldClose(window) == false)
      closing = Task { await fixture?.controller.closeAskingFirst() ?? false }
    }

    #expect(await fixture.controller.saveChangedFiles())

    #expect(await closing?.value == true)
    #expect(try fixture.bytes(of: fixture.right) == copied)
    #expect(fixture.prompts.questions == ["reload changed right.txt"])
    #expect(fixture.outcomes == ["saved"])
  }

  @Test func savingWhileTheFilesAreSavedSavesAfterThemWhatTheWindowShowsThen() async throws {
    let fixture = try await Self.comparison()
    var saving: Task<Bool, Never>?
    fixture.prompts.whileAskingToReloadChangedFile = { [weak fixture] in
      await fixture?.copy(.copyToRight)
      saving = Task { await fixture?.controller.saveChangedFiles() ?? false }
    }

    #expect(await fixture.controller.saveChangedFiles())
    #expect(await saving?.value == true)

    #expect(try fixture.bytes(of: fixture.right) == Data(ComparisonSavingTests.old.utf8))
    #expect(!fixture.isEdited)
    #expect(fixture.prompts.questions == ["reload changed right.txt"])
  }
}
