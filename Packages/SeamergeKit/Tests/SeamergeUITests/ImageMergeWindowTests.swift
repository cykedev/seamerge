import AppKit
import Foundation
import GitSupport
import ImageCompare
import MergeModel
import Testing
import UniformTypeIdentifiers

@testable import SeamergeUI

/// The window that merges images: it shows A, the base and B, takes the file the user chooses as
/// a whole, writes it on Done, and reports to Git how the merge ended.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageMergeWindowTests {
  /// What VoiceOver hears.
  private final class Announcements {
    var texts: [String] = []
  }

  /// The window that merges an icon, with a base unless `withBase` is false, once the images are
  /// compared, with what it reports to Git and tells VoiceOver.
  private static func window(
    withBase: Bool = true, prompts: PromptRecorder = PromptRecorder(),
    undoManager: UndoManager = UndoManager()
  ) async throws -> (
    SessionWindowController, ImageMerges.Files, Announcements, Outcomes
  ) {
    let files = try ImageMerges.write(withBase: withBase, in: try SampleImages.folder())
    let controller = try await ImageMerges.controller(
      files, prompts: prompts, undoManager: undoManager)
    await controller.phase.images?.waitForComparison()
    controller.stateDidChange()
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    let outcomes = Outcomes()
    controller.onFinish = { outcomes.reported.append($0) }
    return (controller, files, announcements, outcomes)
  }

  /// What the window reported to whoever waits for it.
  private final class Outcomes {
    var reported: [SessionOutcome] = []

    /// Whether the window reported `outcome`, once.
    func are(_ outcome: SessionOutcome) -> Bool {
      reported.count == 1 && reported[0] == outcome
    }
  }

  private static func bytes(_ url: URL?) throws -> Data {
    try Data(contentsOf: try #require(url))
  }

  @Test func imagesOfTheMergeStandInPlaceOfItsPanesWithoutAResult() async throws {
    let (controller, _, _, _) = try await Self.window()
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    #expect(Set(images.panes.keys) == [.a, .base, .b])
    #expect(controller.layout.resultPane == nil && controller.presentation.result == nil)
    #expect(controller.presentation.arrangement.sourceRoles == [.a, .base, .b])
    #expect(controller.toolbarCount == .wholeFile(isResolved: false))
    #expect(SessionToolbar.countText(controller.toolbarCount) == "1 Conflict Left")
    // There is no other conflict to step to; the arrows of the conflicts do not show.
    let toolbar = try #require(controller.window?.toolbar)
    #expect(toolbar.items.first { $0.itemIdentifier == .conflictNavigation }?.isHidden == true)
    #expect(controller.presentation.headers[.base]?.image != nil)
    // Each side is outlined where it changed the base: A at the top, B at the bottom.
    let changedByA = try #require(images.panes[.a]?.changes?.areas)
    let changedByB = try #require(images.panes[.b]?.changes?.areas)
    #expect(changedByA.allSatisfy { $0.y < 128 } && changedByB.allSatisfy { $0.y > 128 })
    #expect(images.panes[.base]?.changes == nil)
    #expect(images.changes == nil)
    #expect(controller.window?.subtitle.hasPrefix("1 change from A · 1 from B") == true)
  }

  @Test func withoutABaseTheSidesAreComparedWithEachOther() async throws {
    let (controller, _, _, _) = try await Self.window(withBase: false)
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    #expect(Set(images.panes.keys) == [.a, .b])
    #expect(images.panes[.a]?.changes?.areas.count == 2)
    #expect(images.panes[.a]?.changes == images.panes[.b]?.changes)
    #expect(!controller.canPerform(.useBase) && !controller.canPerform(.toggleBase))
    #expect(!controller.canPerform(.showSingleColumn) && !controller.canPerform(.nextChange))
  }

  @Test func hidingTheBaseGivesItsRoomToTheSides() async throws {
    let (controller, _, _, _) = try await Self.window()
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    let a = try #require(images.panes[.a])
    let before = a.roomForImage.width
    let base = try #require(images.panes[.base])
    controller.window?.makeFirstResponder(base)

    controller.perform(.toggleBase)
    controller.window?.contentView?.layoutSubtreeIfNeeded()
    #expect(!controller.layout.showsBase)
    #expect(images.panes[.base]?.isHiddenOrHasHiddenAncestor == true)
    #expect(a.roomForImage.width > before)
    #expect(controller.window?.firstResponder === images.panes[.b])
    #expect(controller.canPerform(.useBase))
  }

  @Test(arguments: [Role.a, .base, .b])
  func eachChoiceWritesExactlyTheBytesOfItsFileOnDone(role: Role) async throws {
    let (controller, files, _, outcomes) = try await Self.window()
    let chosen =
      switch role {
      case .a: files.a
      case .base: try #require(files.base)
      case .b: files.b
      }
    #expect(!controller.canPerform(.saveAndClose) && !controller.canPerform(.save))

    let toolbar = try #require(controller.window?.toolbar)
    let done = try #require(toolbar.items.first { $0.itemIdentifier == .done })
    #expect(!done.isEnabled && done.style == .plain)

    controller.perform(.use(role))
    #expect(controller.toolbarCount == .wholeFile(isResolved: true))
    #expect(done.isEnabled && done.style == .prominent)
    #expect(controller.canPerform(.saveAndClose) && controller.hasUnsavedChanges)
    #expect(controller.window?.isDocumentEdited == true)
    #expect(await controller.saveAndCloseWindow())

    #expect(try Self.bytes(files.output) == Self.bytes(chosen))
    let attributes = try FileManager.default.attributesOfItem(
      atPath: files.output.path(percentEncoded: false))
    #expect((attributes[.posixPermissions] as? Int) == 0o640)
    #expect(outcomes.are(.saved))
    #expect(controller.window?.isVisible != true)
  }

  @Test func saveWritesTheChoiceAndClosingThenAsksNothing() async throws {
    let prompts = PromptRecorder()
    let (controller, files, announcements, outcomes) = try await Self.window(prompts: prompts)
    controller.perform(.useA)
    #expect(controller.window?.isDocumentEdited == true)
    #expect(await controller.saveChosenImage())
    #expect(try Self.bytes(files.output) == Self.bytes(files.a))
    #expect(!controller.hasUnsavedChanges && !controller.canPerform(.useA))
    #expect(controller.window?.isDocumentEdited == false)
    #expect(announcements.texts.last == "Saved AppIcon.png")

    #expect(await controller.closeAskingFirst())
    #expect(prompts.questions.isEmpty)
    #expect(outcomes.are(.saved))
  }

  @Test func anotherChoiceAfterSavingIsUnsavedAgain() async throws {
    let prompts = PromptRecorder()
    prompts.unsavedChangesChoice = .discard
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    controller.perform(.useA)
    #expect(await controller.saveChosenImage())
    controller.perform(.useB)
    #expect(controller.hasUnsavedChanges && controller.window?.isDocumentEdited == true)

    #expect(await controller.closeAskingFirst())
    #expect(prompts.questions == ["close image merge AppIcon.png"])
    // Git gets what was written, and is told that the merge was not saved.
    #expect(try Self.bytes(files.output) == Self.bytes(files.a))
    #expect(outcomes.are(.cancelled))
  }

  @Test func aFileChangedByAnotherAppIsSavedOverOnlyAfterAsking() async throws {
    let prompts = PromptRecorder()
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    defer { controller.window?.close() }
    controller.perform(.useA)
    let changed = Data("changed by another app".utf8)
    try changed.write(to: files.output)

    #expect(!(await controller.saveChosenImage()))
    #expect(prompts.questions == ["overwrite changed AppIcon.png"])
    // The sheet says what Git may do with the file.
    #expect(prompts.overwritingCallers == [.git])
    #expect(try Self.bytes(files.output) == changed && controller.hasUnsavedChanges)

    // Declining is no consent for the next time: the change is still there and asked about.
    #expect(!(await controller.saveChosenImage()))
    #expect(prompts.questions.count == 2)
    #expect(try Self.bytes(files.output) == changed)

    prompts.overwritesChangedFile = true
    #expect(await controller.saveChosenImage())
    #expect(prompts.questions.count == 3)
    #expect(try Self.bytes(files.output) == Self.bytes(files.a))

    // What the window wrote itself is no change.
    controller.perform(.useB)
    #expect(await controller.saveChosenImage())
    #expect(prompts.questions.count == 3)
    #expect(try Self.bytes(files.output) == Self.bytes(files.b))
    #expect(outcomes.reported.isEmpty)
  }

  /// The window knows the file as it was before it read the sides, not as it is once it opens.
  @Test func aFileChangedWhileTheWindowOpensIsSavedOverOnlyAfterAsking() async throws {
    let prompts = PromptRecorder()
    let files = try ImageMerges.write(in: try SampleImages.folder())
    let changed = Data("changed by another app".utf8)
    let controller = try await ImageMerges.controller(files, prompts: prompts) {
      try changed.write(to: files.output)
    }
    defer { controller.window?.close() }
    controller.perform(.useA)

    #expect(!(await controller.saveChosenImage()))

    #expect(prompts.questions == ["overwrite changed AppIcon.png"])
    #expect(try Self.bytes(files.output) == changed)
  }

  /// Closing waits for the save under way, which reads the file before it writes: the window
  /// closes with the image written and reports it as saved.
  @Test func closingWhileTheImageIsSavedClosesOnceItIsSaved() async throws {
    let (controller, files, _, outcomes) = try await Self.window()
    controller.perform(.useA)
    var closing: Task<Bool, Never>?
    let saving = Task { await controller.saveChosenImage() }
    while controller.saves.state != .writing {
      await Task.yield()
    }
    let window = try #require(controller.window)
    #expect(!controller.windowShouldClose(window))
    closing = Task { await controller.closeAskingFirst() }

    #expect(await saving.value)
    #expect(await closing?.value == true)

    #expect(outcomes.are(.saved))
    #expect(try Self.bytes(files.output) == Self.bytes(files.a))
  }

  /// A window that the app closes as it quits has reported the merge as cancelled, so the save
  /// under way writes nothing any more.
  @Test func quittingBeforeTheImageIsWrittenLeavesTheFile() async throws {
    let (controller, files, _, outcomes) = try await Self.window()
    let before = try Self.bytes(files.output)
    controller.perform(.useA)
    let saving = Task { await controller.saveChosenImage() }
    while controller.saves.state != .writing {
      await Task.yield()
    }

    controller.closeAsTheAppQuits()

    #expect(await !saving.value)
    #expect(outcomes.are(.cancelled))
    #expect(try Self.bytes(files.output) == before)
  }

  /// An answer is about the file as it was when the window asked.
  @Test func aFurtherChangeWhileTheWindowAsksIsAskedAboutAsWell() async throws {
    let prompts = PromptRecorder()
    let (controller, files, _, _) = try await Self.window(prompts: prompts)
    defer { controller.window?.close() }
    controller.perform(.useA)
    try Data("changed by another app".utf8).write(to: files.output)
    let changedAgain = Data("changed once more".utf8)
    prompts.overwritesChangedFile = true
    prompts.whileAskingToOverwriteChangedFile = {
      guard prompts.questions.count == 1 else {
        prompts.overwritesChangedFile = false
        return
      }
      #expect(throws: Never.self) { try changedAgain.write(to: files.output) }
    }

    #expect(!(await controller.saveChosenImage()))

    #expect(prompts.questions == Array(repeating: "overwrite changed AppIcon.png", count: 2))
    #expect(try Self.bytes(files.output) == changedAgain)
  }

  /// There is nothing to save over where the merge names a file that does not exist yet, or one
  /// that went while the window was open.
  @Test(arguments: [false, true])
  func aMissingFileIsWrittenWithoutAsking(goesWhileOpen: Bool) async throws {
    let prompts = PromptRecorder()
    let files = try ImageMerges.write(in: try SampleImages.folder())
    if !goesWhileOpen {
      try FileManager.default.removeItem(at: files.output)
    }
    let controller = try await ImageMerges.controller(files, prompts: prompts)
    defer { controller.window?.close() }
    if goesWhileOpen {
      try FileManager.default.removeItem(at: files.output)
    }
    controller.perform(.useA)

    #expect(await controller.saveChosenImage())

    #expect(prompts.questions.isEmpty)
    #expect(try Self.bytes(files.output) == Self.bytes(files.a))
  }

  @Test func undoResetAndRedoTakeTheChoiceBackAndForth() async throws {
    let undo = UndoManager()
    undo.groupsByEvent = false
    let (controller, _, announcements, _) = try await Self.window(undoManager: undo)
    defer { controller.window?.close() }
    // One step of undo, as one event makes.
    func perform(_ command: SessionCommand) {
      undo.beginUndoGrouping()
      controller.perform(command)
      undo.endUndoGrouping()
    }
    #expect(!controller.canPerform(.resetChange))

    perform(.useB)
    #expect(controller.imageMerge?.chosen == .b)
    #expect(announcements.texts.last == "Using B. All Conflicts Resolved")
    #expect(undo.undoMenuItemTitle == "Undo Use B")
    perform(.useA)
    undo.undo()
    #expect(controller.imageMerge?.chosen == .b)
    undo.undo()
    #expect(controller.imageMerge?.chosen == nil)
    #expect(controller.toolbarCount == .wholeFile(isResolved: false))
    #expect(announcements.texts.last == "1 Conflict Left")
    undo.redo()
    #expect(controller.imageMerge?.chosen == .b)

    #expect(controller.canPerform(.resetChange))
    perform(.resetChange)
    #expect(controller.imageMerge?.chosen == nil && !controller.canPerform(.saveAndClose))
    #expect(undo.undoMenuItemTitle == "Undo Reset This Change")
    undo.undo()
    #expect(controller.imageMerge?.chosen == .b)
  }

  @Test func theButtonsOfTheHeadersActAsRadioButtons() async throws {
    let (controller, _, announcements, _) = try await Self.window()
    defer { controller.window?.close() }
    #expect(controller.presentation.headers.values.allSatisfy { $0.resultChoice == .offered })

    controller.layout.chooseSide(.b)
    #expect(controller.imageMerge?.chosen == .b)
    #expect(announcements.texts.last == "Using B. All Conflicts Resolved")
    #expect(controller.presentation.headers[.b]?.resultChoice == .taken)
    #expect(controller.presentation.headers[.a]?.resultChoice == .offered)
    #expect(ResultChoiceButton.chosenTitle(of: .b) == "Using B")

    // The button that is on stays on; another one switches the choice.
    controller.layout.chooseSide(.b)
    #expect(controller.imageMerge?.chosen == .b)
    controller.layout.chooseSide(.base)
    #expect(controller.imageMerge?.chosen == .base)
    #expect(controller.presentation.headers[.b]?.resultChoice == .offered)
  }

  @Test func theChoiceIsCheckedInTheMenuAndNamedForVoiceOver() async throws {
    let (controller, _, _, _) = try await Self.window()
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    controller.perform(.useBase)

    let item = NSMenuItem(
      title: SessionCommand.useBase.title, action: SessionCommand.useBase.action,
      keyEquivalent: "")
    _ = controller.validateUserInterfaceItem(item)
    #expect(item.state == .on)
    let other = NSMenuItem(
      title: SessionCommand.useA.title, action: SessionCommand.useA.action, keyEquivalent: "")
    #expect(controller.validateUserInterfaceItem(other) && other.state == .off)
    #expect(images.panes[.base]?.accessibilityLabel()?.hasSuffix("chosen as the result") == true)
    #expect(images.panes[.a]?.accessibilityLabel()?.contains("chosen") == false)
    #expect(controller.presentation.headers[.base]?.resultChoice == .taken)
    #expect(controller.presentation.headers[.a]?.resultChoice == .offered)
  }

  @Test func onlyTheChoicesAndTheCommandsOfTheImagesActInTheMergeOfImages() async throws {
    let (controller, _, _, _) = try await Self.window()
    defer { controller.window?.close() }
    for command in [
      SessionCommand.useA, .useBase, .useB, .leaveUnresolved, .zoomIn, .actualSize,
      .toggleScrollSynchronization, .toggleBase, .nextPane, .showDetails, .toggleFooter,
    ] {
      #expect(controller.canPerform(command), "\(command)")
    }
    for command in [
      SessionCommand.useAThenB, .useBThenA, .useNone, .toggleSourceA, .toggleSourceBase,
      .toggleSourceB, .resolveManually, .resetChange, .reopenAllConflicts, .resetAllDecisions,
      .resolveAllWithA, .resolveAllWithB, .nextConflict, .previousConflict, .nextChange,
      .previousChange, .firstChange, .lastChange, .swapSides, .showSingleColumn, .showOtherSide,
      .showAsText, .showAsImage, .showAsHex, .saveAs, .save, .saveAndClose, .find, .goToLine,
      .copyBlock, .exportPatch,
      .toggleResultMaximized, .compareExactly, .ignoreAllWhitespace,
    ] {
      #expect(!controller.canPerform(command), "\(command)")
    }
  }

  /// The toolbar of the merge offers the two views it can show, without Swipe and Toggle, as the
  /// merge of text offers no single column; the View menu keeps them, disabled.
  @Test func theToolbarOffersOnlyTheViewsOfAMerge() async throws {
    let (controller, _, _, _) = try await Self.window()
    defer { controller.window?.close() }
    let toolbar = try #require(controller.window?.toolbar)
    let group = try #require(
      toolbar.items.first { $0.itemIdentifier == .imageView } as? NSToolbarItemGroup)
    #expect(!group.isHidden)
    #expect(group.subitems.map(\.label) == ["Side by Side", "Highlight"])
    #expect(!group.subitems.contains { !$0.isEnabled })
    #expect(group.selectedIndex == 0)

    group.selectedIndex = 1
    controller.chooseImageView(group)
    #expect(controller.shownImageView == .highlight)
    controller.stateDidChange()
    #expect(group.selectedIndex == 1)

    for command in [SessionCommand.showSwipe, .showToggle] {
      let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
      #expect(!controller.validateUserInterfaceItem(item), "\(command)")
    }
    let diff = SessionToolbar(kind: .diff, doneStyle: .standard)
    #expect(diff.imageViews == ImageView.allCases)
  }

  @Test func sideArrowsAndNumbersOfBlockModeChooseASide() async throws {
    let (controller, _, _, _) = try await Self.window()
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)
    let window = try #require(controller.window)
    #expect(window.firstResponder === images.panes[.a] && controller.isInBlockMode)

    try press(SessionCommand.leftArrow, in: controller)
    #expect(controller.imageMerge?.chosen == .a)
    try press(SessionCommand.rightArrow, in: controller)
    #expect(controller.imageMerge?.chosen == .b)
    try press("2", in: controller)
    #expect(controller.imageMerge?.chosen == .base)
    // Return resolves a block of text by hand; beside images it does nothing.
    try press("\r", in: controller)
    #expect(window.firstResponder === images.panes[.a])
  }

  @Test func leaveUnresolvedWritesNothingAndReportsCancelled() async throws {
    let prompts = PromptRecorder()
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    let before = try Self.bytes(files.output)
    controller.leaveUnresolved(nil)
    #expect(prompts.questions.isEmpty)
    #expect(try Self.bytes(files.output) == before)
    #expect(outcomes.are(.cancelled))
  }

  @Test func leaveUnresolvedAsksFirstOnceASideIsChosen() async throws {
    let prompts = PromptRecorder()
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    let before = try Self.bytes(files.output)
    controller.perform(.useA)

    #expect(!(await controller.leaveImageMergeUnresolvedAskingFirst()))
    #expect(
      prompts.questions == ["leave image merge AppIcon.png unresolved, discarding the choice"])
    #expect(outcomes.reported.isEmpty && controller.imageMerge?.chosen == .a)

    prompts.leavesUnresolved = true
    #expect(await controller.leaveImageMergeUnresolvedAskingFirst())
    #expect(try Self.bytes(files.output) == before)
    #expect(outcomes.are(.cancelled))
  }

  @Test func closingWithoutAChoiceAsksWhetherToLeaveItUnresolved() async throws {
    let prompts = PromptRecorder()
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    let before = try Self.bytes(files.output)
    #expect(!(await controller.closeAskingFirst()))
    #expect(prompts.questions == ["leave image merge AppIcon.png unresolved"])
    #expect(outcomes.reported.isEmpty && controller.window?.isVisible == true)

    prompts.leavesUnresolved = true
    #expect(await controller.closeAskingFirst())
    #expect(try Self.bytes(files.output) == before)
    #expect(outcomes.are(.cancelled))
  }

  @Test func closingWithAnUnsavedChoiceAsksToSaveIt() async throws {
    let prompts = PromptRecorder()
    prompts.unsavedChangesChoice = .save
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    controller.perform(.useA)
    #expect(await controller.closeAskingFirst())
    #expect(prompts.questions == ["close image merge AppIcon.png"])
    #expect(try Self.bytes(files.output) == Self.bytes(files.a))
    #expect(outcomes.are(.saved))
  }

  @Test func closingWithoutSavingTheChoiceReportsCancelled() async throws {
    let prompts = PromptRecorder()
    prompts.unsavedChangesChoice = .discard
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    let before = try Self.bytes(files.output)
    controller.perform(.useA)
    #expect(await controller.closeAskingFirst())
    #expect(try Self.bytes(files.output) == before)
    #expect(outcomes.are(.cancelled))
  }

  @Test func quittingReportsWhetherTheChoiceWasWritten() async throws {
    let (saved, _, _, savedOutcomes) = try await Self.window()
    saved.perform(.useB)
    #expect(await saved.saveChosenImage())
    saved.closeAsTheAppQuits()
    #expect(savedOutcomes.are(.saved))

    let (unsaved, _, _, unsavedOutcomes) = try await Self.window()
    unsaved.perform(.useB)
    unsaved.closeAsTheAppQuits()
    #expect(unsavedOutcomes.are(.cancelled))
  }

  @Test func failedWritingSaysWhyAndKeepsTheWindowOpen() async throws {
    let prompts = PromptRecorder()
    let (controller, files, _, outcomes) = try await Self.window(prompts: prompts)
    defer { controller.window?.close() }
    controller.perform(.useA)
    let folder = files.output.deletingLastPathComponent()
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o500], ofItemAtPath: folder.path(percentEncoded: false))
    defer {
      try? FileManager.default.setAttributes(
        [.posixPermissions: 0o700], ofItemAtPath: folder.path(percentEncoded: false))
    }
    #expect(!(await controller.saveAndCloseWindow()))
    #expect(prompts.questions == ["failed saving AppIcon.png"])
    #expect(controller.hasUnsavedChanges && outcomes.reported.isEmpty)
  }

  @Test func aBinaryFileThatIsNoImageStillAsksInASheet() async throws {
    let folder = try SampleImages.folder()
    let files = try ImageMerges.write(in: folder)
    let other = folder.appending(path: "data.bin")
    try Data([0, 1, 2, 3]).write(to: other)
    let ofImages = await files.merge
    let merge = await BinaryMerge(
      base: ofImages.base, a: SessionFile(url: other, label: "AppIcon.png"), b: ofImages.b,
      output: files.output, found: FoundResultFile(at: files.output))
    let controller = try await SessionWindowController(
      binaryMerge: merge, context: SessionContext(resultURL: files.output, waitingCaller: .git),
      undoManager: UndoManager(), settings: .private())
    defer { controller.window?.close() }
    #expect(controller.sheetMerge != nil && controller.imageMerge == nil)
    #expect(controller.phase.images == nil)

    let images = try await SessionWindowController(
      binaryMerge: ofImages,
      context: SessionContext(resultURL: files.output, waitingCaller: .git),
      undoManager: UndoManager(), settings: .private())
    defer { images.window?.close() }
    #expect(images.sheetMerge == nil && images.imageMerge != nil)
    #expect(images.phase.images != nil)
  }

  @Test func anImageThatCannotBeDecodedSaysSoAndASideCanStillBeChosen() async throws {
    let folder = try SampleImages.folder()
    let draw = { (context: CGContext) in
      for row in 0..<48 {
        for column in 0..<64 {
          context.setFillColor(
            CGColor(
              srgbRed: CGFloat((row * 37 + column * 11) % 256) / 255,
              green: CGFloat((row * 7 + column * 53) % 256) / 255, blue: 0.5, alpha: 1))
          context.fill(CGRect(x: column * 10, y: row * 10, width: 10, height: 10))
        }
      }
    }
    let base = try SampleImages.write(
      width: 640, height: 480, as: .jpeg, named: "base.jpg", in: folder, draw: draw)
    let a = try SampleImages.write(
      width: 640, height: 480, as: .jpeg, named: "a.jpg", in: folder, draw: draw)
    let whole = try SampleImages.write(
      width: 640, height: 480, as: .jpeg, named: "whole.jpg", in: folder, draw: draw)
    let bytes = try Data(contentsOf: whole)
    let b = folder.appending(path: "b.jpg")
    try bytes.prefix(bytes.count * 6 / 10).write(to: b)
    let output = folder.appending(path: "photo.jpg")
    try FileManager.default.copyItem(at: b, to: output)
    let files = ImageMerges.Files(base: base, a: a, b: b, output: output)
    let controller = try await ImageMerges.controller(files)
    defer { controller.window?.close() }
    let images = try #require(controller.phase.images)

    await images.waitForComparison()

    #expect(controller.phase.images == nil && controller.phase.unavailable != nil)
    #expect(images.isClosed)
    #expect(controller.toolbarCount == .wholeFile(isResolved: false))
    #expect(!controller.canPerform(.zoomIn))
    controller.perform(.useA)
    #expect(controller.imageMerge?.chosen == .a)
    #expect(await controller.saveChosenImage())
    #expect(try Self.bytes(output) == Self.bytes(a))
  }
}
