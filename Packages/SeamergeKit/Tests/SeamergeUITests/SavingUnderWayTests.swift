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
