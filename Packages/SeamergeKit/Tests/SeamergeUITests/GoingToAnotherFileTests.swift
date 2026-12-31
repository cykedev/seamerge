import AppKit
import FolderCompareTestSupport
import Foundation
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Going to another file, or closing, while the window works on the file in view: the window first
/// ends what it does, so that no change is lost and none lands in another file.
///
/// A copy, undo and a reload that asks are under way as soon as the call returns, or the question
/// comes, and cannot end before the test awaits something; nothing here depends on time.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct GoingToAnotherFileTests {
  private typealias Fixture = CollectionSavingTests.Fixture

  private static let service = CollectionSavingTests.service
  private static let foreign = Data("written by another app\n".utf8)

  /// A window that shows `path`, and the lines of a file until those of the next one are ready,
  /// however long that takes.
  private static func fixture(showing path: String) async throws -> Fixture {
    let fixture = try await Fixture()
    fixture.controller.fileWait = 3600
    try await fixture.show(path)
    return fixture
  }

  // MARK: While the next file is read

  /// P1: the changes of the file left were kept a second time, for the file chosen in between.
  @Test func copyStaysWithItsFileWhenTheUserGoesOnTwiceAtOnce() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    await fixture.copyAllToRight()

    try fixture.go(to: "VERSION")
    try fixture.go(to: Self.service)
    try await fixture.untilAtRest()

    #expect(fixture.markedPaths == ["README.md"])
    try await fixture.show("VERSION")
    #expect(try fixture.shownRight == fixture.right("VERSION"))
    try await fixture.show("README.md")
    #expect(try fixture.shownRight == fixture.left("README.md"))
  }

  /// A copy that lay with two files was written into one and taken back by the next Save, which
  /// wrote the file as it was before the user copied again.
  @Test(arguments: [false, true])
  func savedCopiesStayAsTheUserSavesAgain(isUnderWay: Bool) async throws {
    let fixture = try await Self.fixture(showing: Self.service)
    if isUnderWay {
      fixture.controller.presentation.jump(to: 0)
      fixture.controller.copyToRight(nil)
    } else {
      await fixture.copyFirstChange(toRight: true)
    }
    try fixture.go(to: "README.md")
    try fixture.go(to: "VERSION")
    try await fixture.untilAtRest()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    #expect(fixture.markedPaths == [Self.service, "README.md"])

    #expect(await fixture.controller.saveChangedFiles())
    let saved = try [Self.service, "README.md", "VERSION"].map(fixture.right)
    #expect(saved[0] != Data(SampleCollections.orderNew.utf8))
    #expect(try saved[1] == fixture.left("README.md"))
    #expect(fixture.markedPaths.isEmpty)

    #expect(await fixture.controller.saveChangedFiles())
    #expect(try [Self.service, "README.md", "VERSION"].map(fixture.right) == saved)
    try await fixture.show(Self.service)
    #expect(fixture.shownRight == saved[0])
    #expect(fixture.prompts.questions.isEmpty)
  }

  /// P2, and P3 with a third file: a copy of the lines left behind said that it went into the next
  /// file, and was lost or landed there.
  @Test(arguments: [false, true])
  func linesLeftBehindTakeNoCopy(goesOn: Bool) async throws {
    let fixture = try await Self.fixture(showing: Self.service)
    await fixture.copyFirstChange(toRight: true)
    let copied = try #require(fixture.shownRight)
    #expect(fixture.controller.allowsUndo && fixture.controller.canPerform(.copyAllChangesToRight))
    fixture.readings.holdNext()
    try fixture.go(to: "VERSION")
    await fixture.readings.untilHeld()
    let announcements = fixture.announcements()

    #expect(!fixture.controller.canPerform(.copyAllChangesToRight))
    #expect(!fixture.controller.canPerform(.compareExactly))
    #expect(!fixture.controller.allowsUndo)
    fixture.controller.copyAllChangesToRight(nil)
    if goesOn {
      try fixture.go(to: "README.md")
    }
    fixture.readings.release()
    await fixture.controller.comparisonSwitcher.copying?.value
    try await fixture.untilAtRest()

    #expect(!announcements.texts.contains { $0.hasPrefix("Copied") })
    #expect(fixture.markedPaths == [Self.service])
    if goesOn {
      #expect(try fixture.shownRight == fixture.right("README.md"))
      try await fixture.show("VERSION")
    }
    #expect(try fixture.shownRight == fixture.right("VERSION"))
    try await fixture.show(Self.service)
    #expect(fixture.shownRight == copied)
  }

  /// A reload of the file left would show it below the name of the next one.
  @Test func linesLeftBehindAreNotReloaded() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    fixture.readings.holdNext()
    try fixture.go(to: "VERSION")
    await fixture.readings.untilHeld()
    let shown = fixture.shownRight
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))

    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.shownRight == shown)
    fixture.readings.release()
    try await fixture.untilAtRest()
    #expect(try fixture.shownRight == fixture.right("VERSION"))
    // The window read the file before, and looks at it anew once it shows.
    try await fixture.show("README.md")
    try await Polling.until(
      { fixture.shownRight == Self.foreign }, remaining: "the file as it is on disk")
  }

  @Test func ignoreRulesChangedWhileTheNextFileIsReadHoldForIt() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    fixture.readings.holdNext()
    try fixture.go(to: "VERSION")
    await fixture.readings.untilHeld()

    let settings = fixture.controller.settings
    settings.enabledBuiltInIgnoreRules = [.timestamps]
    fixture.readings.release()

    let rules = settings.ignoreRules.filter(\.isEnabled)
    try #require(!rules.isEmpty)
    try await Polling.until(
      {
        fixture.shownPath == "VERSION"
          && fixture.controller.presentation.changes.session.ignoreRules == rules
      }, remaining: "the comparison with the rules")
  }

  // MARK: Closing

  /// P4: closing did not ask about a copy under way.
  @Test(arguments: [false, true])
  func closingAsksAboutACopyUnderWay(goesOn: Bool) async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    fixture.prompts.unsavedChangesChoice = .save
    let window = try #require(fixture.controller.window)

    fixture.controller.copyAllChangesToRight(nil)
    if goesOn {
      try fixture.go(to: "VERSION")
    }
    #expect(fixture.controller.hasUnsavedChanges, "Quitting asks as well")
    #expect(!fixture.controller.windowShouldClose(window))
    #expect(await fixture.controller.closeAskingFirst())

    #expect(fixture.prompts.questions == ["save changes to README.md"])
    #expect(try fixture.right("README.md") == fixture.left("README.md"))
    #expect(fixture.outcomes == ["saved"])
  }

  /// P4b: Save in the sheet wrote the earlier copy only.
  @Test func closingSavesTheCopyUnderWayWithTheEarlierOne() async throws {
    let fixture = try await Self.fixture(showing: "VERSION")
    fixture.prompts.unsavedChangesChoice = .save
    await fixture.copyAllToRight()
    try await fixture.show("README.md")

    fixture.controller.copyAllChangesToRight(nil)
    #expect(await fixture.controller.closeAskingFirst())

    #expect(fixture.prompts.questions == ["save changes to README.md, VERSION"])
    for path in ["README.md", "VERSION"] {
      #expect(try fixture.right(path) == fixture.left(path))
    }
  }

  /// A change copied while the window saves before it closes is asked about, too.
  @Test func copyMadeWhileTheWindowSavesBeforeClosingIsAskedAbout() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let controller = fixture.controller
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    fixture.prompts.unsavedChangesChoice = .save
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))
    fixture.prompts.whileAskingToReloadChangedFile = { controller.copyAllChangesToRight(nil) }

    #expect(await controller.closeAskingFirst())

    #expect(
      fixture.prompts.questions == [
        "save changes to README.md", "reload changed README.md", "save changes to VERSION",
      ])
    #expect(try fixture.right("VERSION") == fixture.left("VERSION"))
  }

  /// Git that stops, as after Control-C, leaves the window and its question: the copies are still
  /// the user's to save.
  @Test func questionStaysAndSavesOnceGitNoLongerWaits() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let controller = fixture.controller
    let window = try #require(controller.window)
    await fixture.copyAllToRight()
    let (prompts, sheets) = (fixture.prompts, SessionSheets())
    prompts.whileAskingToSaveChanges = {
      prompts.unsavedChangesChoice = await sheets.confirmSavingChanges(
        to: ["README.md"], in: window)
    }
    let closing = Task { await controller.closeAskingFirst() }
    try await Polling.until({ window.attachedSheet != nil }, remaining: "the sheet")
    let sheet = try #require(window.attachedSheet)

    controller.callerDisconnected()
    // What would end the sheet does so in one of these turns.
    for _ in 0..<20 {
      await Task.yield()
    }
    #expect(window.attachedSheet === sheet && window.isVisible)
    #expect(try fixture.right("README.md") != fixture.left("README.md"))

    let save = try #require(sheet.defaultButtonCell)
    #expect(save.title == SessionCommand.save.title)
    save.performClick(nil)
    #expect(await closing.value)
    #expect(try fixture.right("README.md") == fixture.left("README.md"))
    #expect(fixture.outcomes == ["saved"])
  }

  /// The window may close by another way while quitting waits for the answer of its sheet: to a
  /// reload that began before, or whether to save.
  ///
  /// The sheet ends with the window, and nothing is written.
  @Test(arguments: [false, true])
  func quittingGoesOnOnceTheWindowClosesOverItsSheet(reloads: Bool) async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let controller = fixture.controller
    let window = try #require(controller.window)
    await fixture.copyAllToRight()
    let onDisk = reloads ? Self.foreign : try fixture.right("README.md")
    try onDisk.write(to: fixture.folders.right.appending(path: "README.md"))
    let (prompts, sheets) = (fixture.prompts, SessionSheets())
    prompts.whileAskingToReloadChangedFile = {
      // The sheet opens only once quitting waits for the reload.
      while controller.changeWaiters.isEmpty, !Task.isCancelled {
        await Task.yield()
      }
      prompts.reloadsChangedResult = await sheets.confirmReloadingChangedFile(
        "README.md", consequence: .undoable, in: window)
    }
    prompts.whileAskingToSaveChanges = {
      prompts.unsavedChangesChoice = await sheets.confirmSavingChanges(
        to: ["README.md"], in: window)
    }

    let reloading = reloads ? Task { await controller.diskWatch.reloadChangedFiles() } : nil
    while reloads, !controller.diskWatch.isReloading {
      await Task.yield()
    }
    let quitting = Task { await controller.closeAskingFirst(asTheAppQuits: true) }
    try await Polling.until({ window.attachedSheet != nil }, remaining: "the sheet")
    controller.cancel()

    #expect(await quitting.value)
    await reloading?.value
    #expect(window.sheets.isEmpty && !window.isVisible)
    #expect(prompts.questions.count == 1)
    #expect(try fixture.right("README.md") == onDisk)
    #expect(fixture.outcomes == ["cancelled"])
  }

  @Test func windowThatClosedWhileItWorkedStaysClosed() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let controller = fixture.controller
    fixture.comparisons.holdNext()
    controller.compareExactly(nil)
    await fixture.comparisons.untilHeld()
    controller.cancel()

    let closing = Task { await controller.closeAskingFirst() }
    while controller.changeWaiters.isEmpty, !Task.isCancelled {
      await Task.yield()
    }
    fixture.comparisons.release()

    #expect(await closing.value)
    #expect(controller.window?.isVisible == false)
  }

  /// A question that ends with the window is no answer to write over the file.
  @Test func savingWritesNothingOverAForeignChangeOnceTheWindowClosed() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let controller = fixture.controller
    await fixture.copyAllToRight()
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))
    fixture.prompts.whileAskingToReloadChangedFile = { controller.cancel() }

    #expect(await !controller.saveChangedFiles())

    #expect(fixture.prompts.questions == ["reload changed README.md"])
    #expect(try fixture.right("README.md") == Self.foreign)
  }

  /// The window closes by another way while it saves before closing, and a change was copied
  /// meanwhile.
  @Test func windowThatClosedAsksNothingMore() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let (controller, prompts) = (fixture.controller, fixture.prompts)
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    prompts.unsavedChangesChoice = .save
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))
    let comparisons = fixture.comparisons
    prompts.whileAskingToReloadChangedFile = { [weak fixture] in
      await fixture?.copyAllToRight()
      // Keeps the window from asking again until it has closed.
      comparisons.holdNext()
      controller.compareExactly(nil)
    }

    let closing = Task { await controller.closeAskingFirst() }
    await comparisons.untilHeld()
    try await Polling.until({ controller.saves.state == .idle }, remaining: "the end of saving")
    #expect(controller.changedSides.changedFileNames == ["VERSION"])
    controller.cancel()
    comparisons.release()

    #expect(await closing.value)
    #expect(prompts.questions == ["save changes to README.md", "reload changed README.md"])
    #expect(controller.window?.isVisible == false)
  }

  // MARK: While the comparison changes

  /// P5: undo was lost, and the change it takes back was saved.
  @Test func undoEndsBeforeTheWindowGoesOn() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    await fixture.copyAllToRight()
    #expect(fixture.markedPaths == ["README.md"])

    fixture.controller.sessionUndoManager.undo()
    try fixture.go(to: "VERSION")
    try await fixture.untilAtRest()

    #expect(fixture.controller.presentation.headers[.b]?.name == "VERSION")
    #expect(fixture.markedPaths.isEmpty)
    #expect(!fixture.controller.hasUnsavedChanges)
    try await fixture.show("README.md")
    #expect(try fixture.shownRight == fixture.right("README.md"))
  }

  /// P6: the copy stayed although the user chose to reload the file, and was saved over it.
  @Test func reloadEndsBeforeTheWindowGoesOn() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    await fixture.copyAllToRight()
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))
    fixture.prompts.reloadsChangedResult = true
    fixture.prompts.whileAskingToReloadChangedFile = {
      #expect(throws: Never.self) { try fixture.go(to: "VERSION") }
    }

    await fixture.controller.diskWatch.reloadChangedFiles()
    try await fixture.untilAsked()
    try await fixture.untilAtRest()

    #expect(fixture.shownPath == "VERSION")
    #expect(fixture.markedPaths.isEmpty)
    #expect(await fixture.controller.saveChangedFiles())
    #expect(try fixture.right("README.md") == Self.foreign)
    try await fixture.show("README.md")
    #expect(fixture.shownRight == Self.foreign)
    #expect(fixture.prompts.questions == ["reload changed README.md"])
  }

  /// The file reloaded in the course of saving landed below the name of the file chosen meanwhile.
  @Test func reloadWhileSavingEndsBeforeTheWindowGoesOn() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    await fixture.copyAllToRight()
    fixture.prompts.reloadsChangedResult = true
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))

    var hasEnded = false
    let saving = Task {
      defer { hasEnded = true }
      return await fixture.controller.saveChangedFiles()
    }
    // Until the answer is there and the file is compared anew.
    while !fixture.controller.diskWatch.isReloading, !hasEnded {
      await Task.yield()
    }
    try #require(!hasEnded)
    try fixture.go(to: "VERSION")
    #expect(await !saving.value)
    try await fixture.untilAtRest()

    #expect(fixture.shownPath == "VERSION")
    #expect(try fixture.shownRight == fixture.right("VERSION"))
    #expect(fixture.markedPaths.isEmpty)
    #expect(try fixture.right("README.md") == Self.foreign)
  }

  /// P8: a switch that ended once the user was back showed the file as it was before another app
  /// changed it.
  @Test func switchThatEndsOnceTheUserIsBackShowsTheFileOnDisk() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    fixture.comparisons.holdNext()
    fixture.controller.compareExactly(nil)
    await fixture.comparisons.untilHeld()

    // A window that went on at once would be there and back, and have read the file anew, before
    // the switch ends.
    try fixture.go(to: "VERSION")
    await fixture.controller.fileLoad?.value
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))
    // As the window hears it from the folders, sooner or later.
    fixture.controller.collectionNavigator?.filesChangedOnDisk()
    try fixture.go(to: "README.md")
    await fixture.controller.fileLoad?.value
    fixture.comparisons.release()
    try await fixture.untilAtRest()
    await fixture.controller.diskWatch.reloadChangedFiles()
    try await fixture.untilAtRest()

    #expect(fixture.shownPath == "README.md")
    #expect(fixture.shownRight == Self.foreign)
    #expect(fixture.controller.comparisonOptions.mode == .exact)
    #expect(fixture.markedPaths.isEmpty)
  }

  /// P9: another app changed the file while it was left with a copy under way, and saving wrote
  /// over that unasked.
  @Test func savingACopyThatEndedOnTheWayAsksAboutAForeignChange() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    fixture.prompts.reloadsChangedResult = true

    fixture.controller.copyAllChangesToRight(nil)
    try fixture.go(to: "VERSION")
    try Self.foreign.write(to: fixture.folders.right.appending(path: "README.md"))
    try await fixture.untilAtRest()
    #expect(fixture.markedPaths == ["README.md"])
    #expect(await !fixture.controller.saveChangedFiles())

    #expect(fixture.prompts.questions == ["reload changed README.md"])
    #expect(try fixture.right("README.md") == Self.foreign)
  }

  /// P10: the choice of a mode was lost, though VoiceOver told one.
  @Test func modeChosenRightBeforeGoingOnHoldsForTheNextFile() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let announcements = fixture.announcements()

    fixture.controller.compareExactly(nil)
    try fixture.go(to: "VERSION")
    try await fixture.untilAtRest()

    #expect(announcements.texts.contains { $0.hasPrefix("Exact") })
    #expect(!announcements.texts.contains { $0.hasPrefix("Ignore") })
    #expect(fixture.shownPath == "VERSION")
    #expect(fixture.controller.comparisonOptions.mode == .exact)
    #expect(try fixture.shownRight == fixture.right("VERSION"))
  }

  /// P11: the sides put the other way round while a copy runs keep their files.
  @Test func sidesSwappedWhileACopyIsUnderWayKeepTheirFiles() async throws {
    let fixture = try await Self.fixture(showing: "README.md")

    fixture.controller.copyAllChangesToRight(nil)
    fixture.controller.swapSides(nil)
    try fixture.go(to: "VERSION")
    try await fixture.untilAtRest()

    #expect(fixture.markedPaths == ["README.md"])
    try await fixture.show("README.md")
    #expect(try fixture.shownRight == fixture.left("README.md"))
    #expect(fixture.controller.changedSides.editedSides == [.b])
  }

  // MARK: Which file comes next

  @Test func listFollowsAtOnceAndTheLastChoiceCounts() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    let list = try #require(fixture.controller.collectionLayout?.fileList)
    let navigator = try #require(fixture.controller.collectionNavigator)
    let index = navigator.fileIndex
    let next = try #require(navigator.neighborIndex(forward: true))
    let row = list.tableView.selectedRow

    fixture.controller.copyAllChangesToRight(nil)
    fixture.controller.showNextFile(nil)
    #expect(list.tableView.selectedRow > row)
    #expect(navigator.selectedIndex == next && navigator.fileIndex == index)
    fixture.controller.showPreviousFile(nil)
    #expect(list.tableView.selectedRow == row)
    fixture.controller.showPreviousFile(nil)
    let last = try #require(navigator.selectedIndex)
    try #require(last != index && last != next)
    try await fixture.untilAtRest()

    #expect(navigator.fileIndex == last && list.tableView.selectedRow < row)
    let inputs = fixture.controller.presentation.changes.session.inputs
    #expect(inputs.a.url == navigator.shownFile?.old.url)
    #expect(inputs.b.url == navigator.shownFile?.new.url)
    #expect(fixture.markedPaths == ["README.md"])
  }

  @Test func fileThatGoesWhileACopyIsUnderWayLeavesTheNextOneAsItIs() async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    fixture.comparisons.holdNext()
    fixture.controller.compareExactly(nil)
    await fixture.comparisons.untilHeld()
    for folder in [fixture.folders.left, fixture.folders.right] {
      try FileManager.default.removeItem(at: folder.appending(path: "README.md"))
    }
    await FolderWindowTests.wait(for: fixture.collection) {
      !$0.files.contains { $0.path == "README.md" }
    }

    fixture.comparisons.release()
    try await fixture.untilAtRest()

    let shown = try #require(fixture.controller.collectionNavigator?.shownFile)
    #expect(shown.path == fixture.shownPath && shown.path != "README.md")
    #expect(fixture.controller.presentation.changes.session.inputs.b.url == shown.new.url)
    #expect(fixture.markedPaths.isEmpty)
  }

  /// The older version alone is left of a file with copied changes, while the window works on it:
  /// the copies go, as they do at any other time.
  @Test(arguments: [false, true])
  func fileWhoseSideGoesWhileTheWindowWorksIsReadAnew(goesOn: Bool) async throws {
    let fixture = try await Self.fixture(showing: "README.md")
    await fixture.copyAllToRight()
    fixture.comparisons.holdNext()
    fixture.controller.compareExactly(nil)
    await fixture.comparisons.untilHeld()
    if goesOn {
      try fixture.go(to: "VERSION")
    }
    try FileManager.default.removeItem(at: fixture.folders.right.appending(path: "README.md"))
    await FolderWindowTests.wait(for: fixture.collection) {
      $0.files.contains { $0.path == "README.md" && $0.change == .deleted }
    }

    fixture.comparisons.release()
    try await fixture.untilAtRest()

    let shown = try #require(fixture.controller.collectionNavigator?.shownFile)
    #expect(shown.path == (goesOn ? "VERSION" : "README.md"))
    #expect(fixture.controller.presentation.changes.session.inputs.b.url == shown.new.url)
    #expect(fixture.markedPaths.isEmpty)
    #expect(!fixture.controller.hasUnsavedChanges)
  }

  /// A file without lines has nothing to lose, and its bytes may take long to compare.
  @Test func windowLeavesBytesAtOnce() async throws {
    let folders = try SampleFolders()
    for (name, bytes) in [("a.bin", BinaryFiles.database(20)), ("b.txt", Data("b\n".utf8))] {
      try bytes.write(to: folders.left.appending(path: name))
      try (bytes + bytes).write(to: folders.right.appending(path: name))
    }
    let controller = try await Windows.controller(for: await FileCollection.compared(folders))
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    try #require(controller.phase.hex != nil)

    await controller.diskWatch.whileReloading {
      controller.showFile(at: 1)
      #expect(controller.collectionNavigator?.shownFile?.path == "b.txt")
      await controller.fileLoad?.value
    }

    #expect(controller.shownPath == "b.txt")
    #expect(controller.presentation.changes.session.inputs.b.text == "b\nb\n")
  }
}

extension CollectionSavingTests.Fixture {
  /// The texts that VoiceOver hears.
  @MainActor
  final class Announcements {
    fileprivate(set) var texts: [String] = []
  }

  /// Goes to the file at `path` as a click in the list does, without waiting for it.
  func go(to path: String) throws {
    controller.showFile(at: try #require(collection.files.firstIndex { $0.path == path }))
  }

  /// The file whose name the window bears.
  var shownPath: String {
    controller.shownPath
  }

  /// Listens to what VoiceOver hears from now on.
  func announcements() -> Announcements {
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    return announcements
  }

  /// Waits until the window has asked something.
  func untilAsked() async throws {
    try await Polling.until({ !prompts.questions.isEmpty }, remaining: "a question")
  }

  /// Waits until the window shows the file chosen last, and neither compares nor reloads it.
  func untilAtRest() async throws {
    try await controller.untilAtRest()
  }
}

extension SessionWindowController {
  /// Waits until the window shows the file chosen last, and neither compares, reloads nor saves.
  func untilAtRest() async throws {
    try await Polling.until(
      {
        !isChangingComparison && collectionNavigator?.goesToAnotherFile != true
          && !waitsForComparison && saves.state == .idle
          && shownPath == collectionNavigator?.shownFile?.path
      }, lookingEvery: .milliseconds(1), remaining: "the window to be at rest")
  }
}
