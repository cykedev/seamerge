import AppKit
import MergeModel
import Testing

@testable import SeamergeUI

/// The keys of the sheets of a session window: Return chooses the default button; Escape and
/// Command-Period choose Cancel.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SheetKeyTests {
  /// A key as the keyboard sends it.
  struct Key: Sendable, CustomTestStringConvertible {
    let characters: String
    let code: UInt16
    let modifiers: NSEvent.ModifierFlags

    static let carriageReturn = Key(characters: "\r", code: 36, modifiers: [])
    static let escape = Key(characters: "\u{1B}", code: 53, modifiers: [])
    static let commandPeriod = Key(characters: ".", code: 47, modifiers: .command)
    static let commandD = Key(characters: "d", code: 2, modifiers: .command)

    var testDescription: String {
      switch code {
      case 36: "Return"
      case 53: "Escape"
      case 2: "Command-D"
      default: "Command-Period"
      }
    }
  }

  /// Shows the sheet that `ask` puts up on a window of its own, presses `key` and returns the
  /// answer.
  ///
  /// Escape, Command-Period and Command-D go through the app, as the keyboard's do. Return is a
  /// key equivalent, which the app gives only to the key window, and a window without a screen
  /// never is one; the button that holds Return is pressed instead.
  private func answer<Answer: Sendable>(
    pressing key: Key, to ask: @escaping @MainActor (SessionSheets, NSWindow) async -> Answer
  ) async throws -> Answer {
    let window = Self.window()
    defer { window.close() }
    let answer = Task { await ask(SessionSheets(), window) }
    while window.attachedSheet == nil, !Task.isCancelled {
      await Task.yield()
    }
    let sheet = try #require(window.attachedSheet)
    let buttons = Self.buttons(in: try #require(sheet.contentView))
    if key.code == Key.carriageReturn.code {
      // The window gives Return to its default button.
      let button = try #require(
        sheet.defaultButtonCell, "\(buttons.map { ($0.title, $0.keyEquivalent) })")
      button.performClick(nil)
    } else {
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: key.modifiers, timestamp: 0,
          windowNumber: sheet.windowNumber, context: nil, characters: key.characters,
          charactersIgnoringModifiers: key.characters, isARepeat: false, keyCode: key.code))
      NSApplication.shared.sendEvent(event)
      if window.attachedSheet != nil {
        _ = sheet.performKeyEquivalent(with: event)
      }
    }
    if window.attachedSheet != nil {
      Issue.record("The sheet ignored \(key.testDescription)")
      buttons.last?.performClick(nil)
    }
    return await answer.value
  }

  /// A window for a sheet to hang on, which turns transparent with its sheet once it shows.
  private static func window() -> NSWindow {
    TransparentWindows.turnOn()
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    return window
  }

  /// The texts that the sheet `ask` puts up shows, after which Escape closes it.
  private func texts<Answer: Sendable>(
    of ask: @escaping @MainActor (SessionSheets, NSWindow) async -> Answer
  ) async throws -> [String] {
    let window = Self.window()
    defer { window.close() }
    let answer = Task { await ask(SessionSheets(), window) }
    while window.attachedSheet == nil, !Task.isCancelled {
      await Task.yield()
    }
    let sheet = try #require(window.attachedSheet)
    let content = try #require(sheet.contentView)
    let texts = Self.fields(in: content).map(\.stringValue) + Self.buttons(in: content).map(\.title)
    Self.buttons(in: content).last?.performClick(nil)
    _ = await answer.value
    return texts
  }

  /// A window that closes ends its sheets, which answers neither yes nor what loses anything.
  @Test func sheetsThatEndWithTheirWindowAnswerNothing() async throws {
    func ended<Answer: Sendable>(
      _ ask: @escaping @MainActor (SessionSheets, NSWindow) async -> Answer
    ) async throws -> Answer {
      let window = Self.window()
      defer { window.close() }
      let answer = Task { await ask(SessionSheets(), window) }
      while window.attachedSheet == nil, !Task.isCancelled {
        await Task.yield()
      }
      window.cancelSheets()
      return await answer.value
    }

    let name = "story.txt"
    let choices = [
      try await ended { await $0.confirmSavingChanges(to: [name], in: $1) },
      try await ended {
        await $0.confirmClosing(name, openConflictCount: 0, caller: .git, in: $1)
      },
      try await ended { await $0.confirmClosing(imageMerge: name, caller: .git, in: $1) },
    ]
    #expect(choices == [.cancel, .cancel, .cancel])
    let confirmed = [
      try await ended {
        await $0.confirmReloadingChangedFile(name, consequence: .undoable, in: $1)
      },
      try await ended { await $0.confirmOverwritingChangedFile(name, caller: .git, in: $1) },
      try await ended {
        await $0.keepVersion(
          overMarkersIn: name, line: 1, beforeSaving: true, caller: .git, in: $1)
      },
      try await ended { await $0.offerUTF8(saving: name, in: .isoLatin1, in: $1) },
      try await ended {
        await $0.confirmLeavingUnresolved(
          imageMerge: name, discardingChoice: true, caller: .git, in: $1)
      },
      try await ended { await $0.confirmDiscarding(1, in: $1) },
      try await ended { await $0.confirmReloading(name, discarding: 1, in: $1) },
    ]
    #expect(!confirmed.contains(true))
    let conflicts = try await ended {
      await $0.confirmSavingWithOpenConflicts(
        1, gitTakesItAsResolved: true, readsBackAsWritten: true, in: $1)
    }
    #expect(conflicts == .cancel)
    #expect(
      try await ended { await $0.chooseSide(ofBinaryFile: name, a: "a", b: "b", in: $1) } == nil)
  }

  @Test func sheetsNameGitOnlyWhereGitWaits() async throws {
    let mentionsGit = { (texts: [String]) in texts.contains { $0.contains("Git") } }

    for caller in [WaitingCaller.commandLine, nil] {
      let closing = try await texts {
        await $0.confirmClosing("story.txt", openConflictCount: 1, caller: caller, in: $1)
      }
      #expect(!mentionsGit(closing), "\(String(describing: caller))")
    }
    #expect(
      !mentionsGit(
        try await texts {
          await $0.confirmSavingWithOpenConflicts(
            2, gitTakesItAsResolved: false, readsBackAsWritten: true, in: $1)
        }))

    #expect(
      mentionsGit(
        try await texts {
          await $0.confirmClosing("story.txt", openConflictCount: 1, caller: .git, in: $1)
        }))
    for caller in [WaitingCaller.git, .commandLine] {
      let saving = try await texts {
        await $0.keepVersion(
          overMarkersIn: "story.txt", line: 4, beforeSaving: true, caller: caller, in: $1)
      }
      #expect(mentionsGit(saving) == (caller == .git))
    }
    #expect(
      mentionsGit(
        try await texts {
          await $0.confirmSavingWithOpenConflicts(
            2, gitTakesItAsResolved: true, readsBackAsWritten: true, in: $1)
        }))
  }

  /// The text fields in `view` and its descendants.
  private static func fields(in view: NSView) -> [NSTextField] {
    view.subviews.flatMap { subview in
      (subview as? NSTextField).map { [$0] } ?? fields(in: subview)
    }
  }

  /// The buttons in `view` and its descendants.
  private static func buttons(in view: NSView) -> [NSButton] {
    view.subviews.flatMap { subview in
      (subview as? NSButton).map { [$0] } ?? buttons(in: subview)
    }
  }

  /// The sheets whose default button is Cancel, which keeps what would be lost; each tells
  /// whether to go ahead.
  static let cautiousSheets: [@MainActor (SessionSheets, NSWindow) async -> Bool] = [
    { await $0.confirmDiscarding(3, in: $1) },
    { await $0.confirmResettingAll(discardingHandwritingIn: 2, in: $1) },
    { await $0.confirmReloading("main", discarding: 1, in: $1) },
    { await $0.confirmChangingFiles(discarding: 1, in: $1) },
    {
      await $0.confirmLeavingUnresolved(
        imageMerge: "logo.png", discardingChoice: true, caller: .git, in: $1)
    },
    {
      await $0.confirmLeavingUnresolved(
        imageMerge: "logo.png", discardingChoice: false, caller: .commandLine, in: $1)
    },
  ]

  @Test(arguments: [Key.carriageReturn, .escape, .commandPeriod])
  func everyKeyOfASheetThatWouldLoseWorkKeepsIt(key: Key) async throws {
    for (index, ask) in Self.cautiousSheets.enumerated() {
      let goesAhead = try await answer(pressing: key, to: ask)
      #expect(!goesAhead, "sheet \(index)")
    }
  }

  @Test func sheetBeforeSavingWithOpenConflictsGoesOnWithReturnAndCancelsWithTheOthers()
    async throws
  {
    let ask: @MainActor (SessionSheets, NSWindow) async -> OpenConflictsChoice = {
      await $0.confirmSavingWithOpenConflicts(
        2, gitTakesItAsResolved: true, readsBackAsWritten: true, in: $1)
    }
    #expect(try await answer(pressing: .carriageReturn, to: ask) == .goToNextConflict)
    #expect(try await answer(pressing: .escape, to: ask) == .cancel)
    #expect(try await answer(pressing: .commandPeriod, to: ask) == .cancel)
  }

  @Test func sheetBeforeClosingSavesWithReturnDiscardsWithCommandDAndCancelsWithTheOthers()
    async throws
  {
    let ask: @MainActor (SessionSheets, NSWindow) async -> UnsavedChangesChoice = {
      await $0.confirmClosing("story.txt", openConflictCount: 1, caller: .git, in: $1)
    }
    #expect(try await answer(pressing: .carriageReturn, to: ask) == .save)
    #expect(try await answer(pressing: .commandD, to: ask) == .discard)
    #expect(try await answer(pressing: .escape, to: ask) == .cancel)
    #expect(try await answer(pressing: .commandPeriod, to: ask) == .cancel)
  }

  @Test func sheetBeforeSavingOverAFileWithMarkersSavesWithReturnAndNotWithCommandD() async throws {
    let ask: @MainActor (SessionSheets, NSWindow) async -> Bool = {
      await $0.keepVersion(
        overMarkersIn: "story.txt", line: 4, beforeSaving: true, caller: .git, in: $1)
    }
    #expect(try await answer(pressing: .carriageReturn, to: ask))
    #expect(try await !answer(pressing: .commandD, to: ask))
  }

  @Test func sheetThatAFileWithMarkersIsNotReloadedHasOneButton() async throws {
    let ask: @MainActor (SessionSheets, NSWindow) async -> Bool = {
      await $0.keepVersion(
        overMarkersIn: "story.txt", line: 4, beforeSaving: false, caller: .git, in: $1)
    }
    #expect(try await answer(pressing: .carriageReturn, to: ask))
    #expect(
      try await texts(of: ask).filter { ["Keep My Version", "Don’t Save"].contains($0) } == [
        "Keep My Version"
      ])
  }

  @Test func sheetBeforeClosingAMergeOfImagesSavesWithReturnDiscardsWithCommandD() async throws {
    let ask: @MainActor (SessionSheets, NSWindow) async -> UnsavedChangesChoice = {
      await $0.confirmClosing(imageMerge: "logo.png", caller: .git, in: $1)
    }
    #expect(try await answer(pressing: .carriageReturn, to: ask) == .save)
    #expect(try await answer(pressing: .commandD, to: ask) == .discard)
    #expect(try await answer(pressing: .escape, to: ask) == .cancel)
    #expect(try await answer(pressing: .commandPeriod, to: ask) == .cancel)
  }

  /// As when another app changed the file of a result of text, Return keeps the version of the
  /// window.
  @Test func sheetBeforeSavingOverAChangedImageKeepsTheVersionOfTheWindowWithReturn()
    async throws
  {
    let ask: @MainActor (SessionSheets, NSWindow) async -> Bool = {
      await $0.confirmOverwritingChangedFile("logo.png", caller: .git, in: $1)
    }
    #expect(try await answer(pressing: .carriageReturn, to: ask))
    #expect(!(try await answer(pressing: .commandD, to: ask)))
    let texts = try await texts(of: ask)
    #expect(texts.contains("“logo.png” was changed by another app."))
    // The sheet also stands before a side of any other binary file is written.
    #expect(!texts.contains { $0.contains("image") })
    #expect(texts.suffix(2) == ["Keep My Version", "Don’t Save"])
  }

  /// Seamerge itself never touches the file unless it saves; what Git does with a file left
  /// unresolved depends on its settings, so the sheet only says that it may put back the old one.
  @Test func sheetBeforeSavingOverAChangedFileSaysWhatBecomesOfItOtherwise() async throws {
    let choices =
      "Keep your version to save the side you chose over it. If you don’t save, Seamerge leaves the file as it is."
    let git = SessionSheets.overwritingChangedFileAlert("logo.png", caller: .git)
    #expect(
      git.informativeText
        == "\(choices) If you then leave the merge unresolved, Git may put back the file as it was before this window opened."
    )
    for caller in [WaitingCaller.commandLine, nil] {
      let alert = SessionSheets.overwritingChangedFileAlert("logo.png", caller: caller)
      #expect(alert.informativeText == choices)
    }
  }

  @Test func sheetsOfAMergeOfImagesPromiseNoKeptWork() async throws {
    let closing = try await texts {
      await $0.confirmClosing(imageMerge: "logo.png", caller: .git, in: $1)
    }
    #expect(closing.contains("Do you want to save the merge of “logo.png”?"))
    #expect(closing.contains("If you don’t save, Git keeps the file unresolved."))
    #expect(closing.suffix(3) == ["Save", "Don’t Save", "Cancel"])
    let discarding = try await texts {
      await $0.confirmLeavingUnresolved(
        imageMerge: "logo.png", discardingChoice: true, caller: .git, in: $1)
    }
    #expect(discarding.contains("Do you want to leave “logo.png” unresolved?"))
    #expect(discarding.contains("The side you chose isn’t kept. Git keeps the file unresolved."))
    #expect(discarding.suffix(2) == ["Cancel", "Leave Unresolved"])
    let open = try await texts {
      await $0.confirmLeavingUnresolved(
        imageMerge: "logo.png", discardingChoice: false, caller: .commandLine, in: $1)
    }
    #expect(open.contains("No side is chosen yet."))
    #expect(!open.contains { $0.contains("Git") || $0.contains("kept") })
    for texts in [closing, discarding, open] {
      #expect(!texts.contains { $0.contains("Your work in this window is kept") })
    }
  }
}
